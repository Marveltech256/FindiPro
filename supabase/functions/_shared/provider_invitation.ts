import { adminRequest, HttpError } from './backend.ts';
import { firebaseAdmin } from './firebase_admin.ts';
import { sendGmailInvitation } from './gmail_invitation_transport.ts';
import { findiproWebUrl, findiproSupportEmail, invitationText, invitationHtml, providerInvitationSubject, type ProviderInvitationMessage } from './provider_invitation_template.ts';

export {findiproAppUrl,findiproWebUrl,invitationText,invitationHtml} from './provider_invitation_template.ts';
export type InvitationChannel = 'email';
type Claim = { send: boolean; status: string; attempt?: string; name?: string; email?: string };
type Delivery = {status:string; messageId?:string};
type Dependencies = {
  journal: (args: Record<string,unknown>) => Promise<unknown>;
  firebase: typeof firebaseAdmin;
  env: (key:string) => string|undefined;
  fetch: typeof fetch;
  sendGmail?: (message:ProviderInvitationMessage,password:string)=>Promise<Delivery>;
};

export async function deliverProviderInvitations(subject:string,command:string,channels:InvitationChannel[],deps:Dependencies = {
  journal:args=>adminRequest('/rest/v1/rpc/admin_provider_invitation','POST',args),
  firebase:firebaseAdmin,env:key=>Deno.env.get(key),fetch:globalThis.fetch,
}):Promise<Record<string,string>> {
  if(channels.length!==1||channels[0]!=='email')throw new HttpError(400,'Only email invitations are supported');
  let setup:Promise<string>|undefined;
  const getSetupLink=(email:string)=>setup??=deps.firebase('sendOobCode',{
    requestType:'PASSWORD_RESET',email,returnOobLink:true,continueUrl:findiproWebUrl,
  }).then(result=>{
    if(typeof result.oobLink!=='string'||new URL(result.oobLink).protocol!=='https:')throw new Error('Setup link unavailable');
    return result.oobLink;
  });
  const entries=await Promise.all(channels.map(async channel=>{
    const base={p_subject:subject,p_command:command,p_channel:channel};
    let claim:Claim;
    try { claim=await deps.journal({...base,p_action:'claim'}) as Claim; }
    catch { return [channel,'unavailable']; }
    if(!claim.send)return [channel,claim.status];
    let delivery:Delivery={status:'failed'};
    const emailKey=deps.env('RESEND_API_KEY'),from=deps.env('FINDIPRO_INVITE_FROM');
    const gmailPassword=deps.env('FINDIPRO_GMAIL_APP_PASSWORD');
    const configured=!!(emailKey&&from);
    if(gmailPassword) {
      let message:ProviderInvitationMessage|undefined;
      try {
        const link=await getSetupLink(claim.email!);
        message={to:claim.email!,subject:providerInvitationSubject,
          text:invitationText(claim.name!,claim.email!,link),html:invitationHtml(claim.name!,claim.email!,link),
          messageId:`<provider-invite.${command}.${claim.attempt}@findipro-7fe13.web.app>`};
      } catch {delivery={status:'failed'};}
      if(message) {
        try {delivery=await (deps.sendGmail??sendGmailInvitation)(message,gmailPassword);}
        catch {delivery={status:'unknown'};}
      }
    }
    else if(!configured) {
      // Firebase can deliver its secure setup email using the existing server
      // credentials. Resend is optional for the branded welcome/Play Store email.
      try {
        await deps.firebase('sendOobCode',{
          requestType:'PASSWORD_RESET',email:claim.email!,returnOobLink:false,
          continueUrl:findiproWebUrl,canHandleCodeInApp:false,
        });
        delivery={status:'submitted'};
      } catch(error) {
        delivery={status:error instanceof HttpError && [400,401,403,404,429].includes(error.status)
          ?'failed':'unknown'};
      }
    }
    else {
      let text:string|undefined,html:string|undefined;
      try {
        const link=await getSetupLink(claim.email!);
        text=invitationText(claim.name!,claim.email!,link);html=invitationHtml(claim.name!,claim.email!,link);
      }
      catch { delivery={status:'failed'}; } // No outbound message was attempted.
      if(text) {
        try {
          const response=await deps.fetch('https://api.resend.com/emails',{
                method:'POST',headers:{authorization:`Bearer ${emailKey}`,'content-type':'application/json',
                  'Idempotency-Key':`provider-invite/${command}/email/${claim.attempt}`},
                body:JSON.stringify({from,to:[claim.email],reply_to:findiproSupportEmail,subject:providerInvitationSubject,text,html}),
                signal:AbortSignal.timeout(12000),
              });
          if(response.ok) {
            const body=await response.json();
            const id=body.id;
            delivery=typeof id==='string'&&id
              ?{status:'submitted',messageId:id}
              :{status:'unknown'};
          } else delivery={status:response.status>=500?'unknown':'failed'};
        } catch { delivery={status:'unknown'}; } // Provider may have accepted it.
      }
    }
    try {
      const finished=await deps.journal({...base,p_action:'finish',p_attempt:claim.attempt,
        p_status:delivery.status,p_message_id:delivery.messageId??null}) as {status:string};
      return [channel,finished.status];
    } catch { return [channel,'unknown']; }
  }));
  return Object.fromEntries(entries);
}
