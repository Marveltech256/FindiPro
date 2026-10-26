import { readFile,writeFile } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
const root=new URL('../../.dart_tool/security-tools/',import.meta.url);
const source=new URL('../functions/_shared/',import.meta.url);
for(const name of ['backend','firebase_admin','provider_invitation','provider_invitation_template','gmail_invitation_transport']) {
  let code=(await readFile(new URL(name+'.ts',source),'utf8')).replaceAll('npm:jose@6.2.12','jose').replaceAll('npm:nodemailer@10.2.1','nodemailer');
  for(const imported of ['backend','firebase_admin','provider_invitation_template','gmail_invitation_transport'])code=code.replaceAll(`./${imported}.ts`,`./invite-test-${imported}.ts`);
  await writeFile(new URL('invite-test-'+name+'.ts',root),code);
}
await writeFile(new URL('invite-test-runner.ts',root),`
import assert from 'node:assert/strict';
import { deliverProviderInvitations,findiproAppUrl } from './invite-test-provider_invitation.ts';
import { HttpError } from './invite-test-backend.ts';
import { invitationText,invitationHtml,findiproSupportEmail,providerInvitationSubject,providerInvitationFrom } from './invite-test-provider_invitation_template.ts';
import { sendGmailInvitation } from './invite-test-gmail_invitation_transport.ts';
const command='22222222-2222-4222-8222-222222222222';
let state={},outbound=[],links=0,mode='ok',finishFails=false,nativeEmails=0;
const secrets={RESEND_API_KEY:'fixture-email-key',FINDIPRO_INVITE_FROM:'FindiPro <invite@example.com>'};
const deps={
 env:k=>secrets[k],
 journal:async(args)=>{
   assert.equal(args.p_subject,'admin');assert.equal(args.p_command,command);
   const channel=args.p_channel;
   if(args.p_action==='finish'){
     if(finishFails){finishFails=false;throw new Error('lost acknowledgement');}
     state[channel]=args.p_status;return{status:state[channel]};
   }
   if(['submitted','pending','unknown'].includes(state[channel]))return{send:false,status:state[channel]};
   state[channel]='pending';return{send:true,status:'pending',attempt:crypto.randomUUID(),name:'Jane Provider',email:'jane@example.com'};
 },
 firebase:async(path,args)=>{
   assert.equal(path,'sendOobCode');assert.equal(args.email,'jane@example.com');
   assert.equal(args.requestType,'PASSWORD_RESET');assert.equal(args.continueUrl,'https://findipro-7fe13.web.app/');
   if(args.returnOobLink===false) {
     nativeEmails++; assert.equal(args.canHandleCodeInApp,false);
     if(mode==='native-reject')throw new HttpError(400,'Rejected');
     if(mode==='native-timeout')throw new Error('Unknown acceptance');
     return{};
   }
   links++; assert.equal(args.returnOobLink,true);
   if(mode==='link-error')throw new Error('Unavailable');
   return{oobLink:'https://findipro-7fe13.firebaseapp.com/__/auth/action?oobCode=fixture-secret'};
 },
 fetch:async(url,options)=>{
   outbound.push({url,options});
   if(mode==='timeout')throw new Error('Provider response lost');
   assert.equal(url,'https://api.resend.com/emails');
     assert.equal(options.headers.authorization,'Bearer fixture-email-key');
     assert.ok(options.headers['Idempotency-Key'].startsWith('provider-invite/'+command+'/email/'));
     const email=JSON.parse(options.body);assert.deepEqual(email.to,['jane@example.com']);
     assert.ok(email.text.includes(findiproAppUrl));assert.ok(email.text.includes('oobCode=fixture-secret'));
     assert.ok(email.text.includes('Jane Provider'));assert.ok(!email.text.includes('long-test-password'));
     assert.ok(email.html.includes('Set up your password'));assert.ok(email.html.includes('mailto:'+findiproSupportEmail));
     assert.equal(email.reply_to,findiproSupportEmail);assert.equal(email.subject,providerInvitationSubject);
     return new Response(JSON.stringify({id:'email-id'}),{status:mode==='email-reject'?403:200});
 },
};
await assert.rejects(deliverProviderInvitations('admin',command,['sms'],deps),e=>e.status===400);
await assert.rejects(deliverProviderInvitations('admin',command,['email','sms'],deps),e=>e.status===400);
assert.deepEqual(state,{});assert.equal(outbound.length,0);
let result=await deliverProviderInvitations('admin',command,['email'],deps);
assert.deepEqual(result,{email:'submitted'});assert.equal(links,1);assert.equal(outbound.length,1);
assert.ok(!JSON.stringify(result).includes('fixture-secret'));
outbound=[];await deliverProviderInvitations('admin',command,['email'],deps);assert.equal(outbound.length,0);
state={};outbound=[];mode='email-reject';result=await deliverProviderInvitations('admin',command,['email'],deps);
assert.deepEqual(result,{email:'failed'});
mode='ok';outbound=[];result=await deliverProviderInvitations('admin',command,['email'],deps);
assert.deepEqual(result,{email:'submitted'});assert.equal(outbound.length,1);
state={};outbound=[];links=0;
result=await deliverProviderInvitations('admin',command,['email'],{...deps,env:()=>undefined});
assert.deepEqual(result,{email:'submitted'});assert.equal(outbound.length,0);assert.equal(links,0);assert.equal(nativeEmails,1);
await deliverProviderInvitations('admin',command,['email'],{...deps,env:()=>undefined});assert.equal(nativeEmails,1);
state={};mode='native-reject';result=await deliverProviderInvitations('admin',command,['email'],{...deps,env:()=>undefined});
assert.equal(result.email,'failed');
state={};mode='native-timeout';result=await deliverProviderInvitations('admin',command,['email'],{...deps,env:()=>undefined});
assert.equal(result.email,'unknown');const attempted=nativeEmails;
await deliverProviderInvitations('admin',command,['email'],{...deps,env:()=>undefined});assert.equal(nativeEmails,attempted);
state={};outbound=[];mode='timeout';result=await deliverProviderInvitations('admin',command,['email'],deps);
assert.equal(result.email,'unknown');await deliverProviderInvitations('admin',command,['email'],deps);assert.equal(outbound.length,1);
state={};outbound=[];mode='link-error';result=await deliverProviderInvitations('admin',command,['email'],deps);
assert.equal(result.email,'failed');assert.equal(outbound.length,0);
state={};outbound=[];mode='ok';finishFails=true;result=await deliverProviderInvitations('admin',command,['email'],deps);
assert.equal(result.email,'unknown');await deliverProviderInvitations('admin',command,['email'],deps);assert.equal(outbound.length,1);
result=await deliverProviderInvitations('admin',command,['email'],{...deps,journal:async()=>{throw new Error('Missing migration');}});
assert.equal(result.email,'unavailable');

const setup='https://findipro-7fe13.firebaseapp.com/__/auth/action?mode=resetPassword&oobCode=fixture-secret';
const text=invitationText('Jane Provider','jane@example.com',setup);
const html=invitationHtml('Jane <img src=x onerror=alert(1)>','jane@example.com',setup);
for(const content of ['Greetings from the FindiPro team','listing your business on FindiPro is completely free',
  'Complete your business profile',findiproSupportEmail,findiproAppUrl,'Connecting People with Trusted Local Services']) {
  assert.ok(text.includes(content));assert.ok(html.includes(content));
}
assert.ok(html.includes('&lt;img'));assert.ok(!html.includes('<img src=x'));assert.ok(html.includes('&amp;oobCode='));
assert.throws(()=>invitationHtml('Jane','jane@example.com','javascript:alert(1)'));

let gmailSends=0;
const gmailDeps={...deps,env:k=>k==='FINDIPRO_GMAIL_APP_PASSWORD'?'abcdefghijklmnop':secrets[k],
 sendGmail:async(message,password)=>{
   gmailSends++;assert.equal(password,'abcdefghijklmnop');assert.equal(message.to,'jane@example.com');
   assert.equal(message.subject,providerInvitationSubject);assert.ok(message.html.includes('fixture-secret'));
   assert.ok(message.text.includes('listing your business on FindiPro is completely free'));
   assert.ok(message.messageId.startsWith('<provider-invite.'+command+'.'));
   if(mode==='gmail-timeout')throw new Error('Ambiguous delivery');
   return{status:mode==='gmail-reject'?'failed':'submitted',messageId:message.messageId};
 }};
state={};mode='ok';outbound=[];const nativeBefore=nativeEmails;
result=await deliverProviderInvitations('admin',command,['email'],gmailDeps);
assert.equal(result.email,'submitted');assert.equal(gmailSends,1);assert.equal(outbound.length,0);assert.equal(nativeEmails,nativeBefore);
await deliverProviderInvitations('admin',command,['email'],gmailDeps);assert.equal(gmailSends,1);
state={};mode='gmail-reject';result=await deliverProviderInvitations('admin',command,['email'],gmailDeps);
assert.equal(result.email,'failed');mode='ok';result=await deliverProviderInvitations('admin',command,['email'],gmailDeps);
assert.equal(result.email,'submitted');assert.equal(gmailSends,3);
state={};mode='gmail-timeout';result=await deliverProviderInvitations('admin',command,['email'],gmailDeps);
assert.equal(result.email,'unknown');const gmailAttempted=gmailSends;
await deliverProviderInvitations('admin',command,['email'],gmailDeps);assert.equal(gmailSends,gmailAttempted);
assert.equal(outbound.length,0);assert.equal(nativeEmails,nativeBefore);
state={};mode='link-error';result=await deliverProviderInvitations('admin',command,['email'],gmailDeps);
assert.equal(result.email,'failed');assert.equal(gmailSends,gmailAttempted);

const message={to:'jane@example.com',subject:providerInvitationSubject,text,html,messageId:'<fixture@findipro-7fe13.web.app>'};
let closed=0,smtpCalls=0;
const transport=(scenario)=>options=>{
 assert.equal(options.host,'smtp.gmail.com');assert.equal(options.port,465);assert.equal(options.secure,true);
 assert.equal(options.auth.user,findiproSupportEmail);assert.equal(options.auth.pass,'abcdefghijklmnop');
 assert.equal(options.tls.minVersion,'TLSv1.2');assert.equal(options.debug,false);assert.equal(options.logger,false);
 assert.equal(options.disableFileAccess,true);assert.equal(options.disableUrlAccess,true);
 return{sendMail:async mail=>{smtpCalls++;assert.equal(mail.from,providerInvitationFrom);assert.equal(mail.replyTo,findiproSupportEmail);
   assert.equal(mail.to,'jane@example.com');assert.ok(mail.html.includes('Greetings from the FindiPro team'));
   if(scenario==='auth')throw{code:'EAUTH',command:'AUTH PLAIN',responseCode:535};
   if(scenario==='connection')throw{code:'ETIMEDOUT',command:'CONN'};
   if(scenario==='timeout')throw{code:'ETIMEDOUT',command:'DATA',message:'private protocol response'};
   if(scenario==='rejected')return{accepted:[],rejected:['jane@example.com']};
   if(scenario==='empty')return{};
   return{accepted:['jane@example.com'],messageId:'<accepted@example.com>'};
 },close:()=>{closed++;}};
};
assert.deepEqual(await sendGmailInvitation(message,'abcd efgh ijkl mnop',transport('ok')),{status:'submitted',messageId:'<accepted@example.com>'});
for(const [scenario,expected]of [['auth','failed'],['connection','failed'],['timeout','unknown'],['rejected','failed'],['empty','unknown']]) {
 assert.deepEqual(await sendGmailInvitation(message,'abcdefghijklmnop',transport(scenario)),{status:expected});
}
assert.equal(closed,6);assert.equal(smtpCalls,6);
assert.deepEqual(await sendGmailInvitation(message,'not-an-app-password',()=>{throw new Error('Must not connect');}),{status:'failed'});
console.log('Invitation delivery passed: welcome HTML/text, escaping, Gmail sender/TLS, SMTP error handling, fallback compatibility, and duplicate-safe journal retries.');
`);
const result=spawnSync(process.execPath,['--experimental-transform-types',fileURLToPath(new URL('invite-test-runner.ts',root))],{encoding:'utf8'});
process.stdout.write(result.stdout??'');process.stderr.write(result.stderr??'');process.exitCode=result.status??1;
