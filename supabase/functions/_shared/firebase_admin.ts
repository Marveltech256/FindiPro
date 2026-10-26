import { importPKCS8, SignJWT } from 'npm:jose@6.2.12';
import { HttpError } from './backend.ts';
let cached: { token: string; expires: number } | null = null;
export async function firebaseAdmin(path: 'lookup'|'update'|'delete'|'signUp'|'sendOobCode', body: Record<string, unknown>): Promise<Record<string, unknown>> {
  const project=Deno.env.get('FIREBASE_PROJECT_ID') ?? 'findipro-7fe13';
  let account:Record<string,unknown>;
  try {
    account=JSON.parse(Deno.env.get('FIREBASE_SERVICE_ACCOUNT') ?? '{}');
    if(!account || typeof account!=='object' || Array.isArray(account))throw new Error('Invalid configuration');
  } catch { throw new HttpError(503,'Firebase administration is not configured'); }
  if (account.project_id!==project || typeof account.private_key!=='string' || typeof account.client_email!=='string') throw new HttpError(503,'Firebase administration is not configured');
  const now=Math.floor(Date.now()/1000);
  if (!cached || cached.expires<now+60) {
    const key=await importPKCS8(account.private_key,'RS256');
    const assertion=await new SignJWT({scope:'https://www.googleapis.com/auth/identitytoolkit'})
      .setProtectedHeader({alg:'RS256'}).setIssuer(account.client_email).setSubject(account.client_email)
      .setAudience('https://oauth2.googleapis.com/token').setIssuedAt(now).setExpirationTime(now+3600).sign(key);
    const response=await fetch('https://oauth2.googleapis.com/token',{method:'POST',body:new URLSearchParams({
      grant_type:'urn:ietf:params:oauth:grant-type:jwt-bearer',assertion}),signal:AbortSignal.timeout(10000)});
    if(!response.ok) {
      const failure=await response.json().catch(()=>({}));
      const code=typeof failure.error==='string' && /^[a-z_]{1,40}$/.test(failure.error)
        ?failure.error:'unavailable';
      throw new HttpError(503,`Firebase authorization failed (${code})`);
    }
    const result=await response.json();
    if(typeof result.access_token!=='string') throw new HttpError(503,'Firebase administration unavailable');
    cached={token:result.access_token,expires:now+Number(result.expires_in ?? 3600)};
  }
  // Use the same privileged create endpoint as the Firebase Admin SDK.
  const endpoint=path==='signUp' ? `projects/${project}/accounts` : `projects/${project}/accounts:${path}`;
  const payload={...body};
  // The create endpoint accepts `disabled`; accounts:update calls it
  // `disableUser`. Translate the Admin-SDK-style option at this boundary.
  if(path==='update' && typeof payload.disabled==='boolean') {
    payload.disableUser=payload.disabled;delete payload.disabled;
  }
  const response=await fetch(`https://identitytoolkit.googleapis.com/v1/${endpoint}`,{
    method:'POST',headers:{authorization:`Bearer ${cached.token}`,'content-type':'application/json'},
    body:JSON.stringify(payload),signal:AbortSignal.timeout(10000)});
  if(!response.ok) {
    const failure=await response.json().catch(()=>({}));
    if(path==='delete' && failure?.error?.message==='USER_NOT_FOUND') return {};
    if(path==='signUp' && ['EMAIL_EXISTS','DUPLICATE_LOCAL_ID'].includes(failure?.error?.message)) throw new HttpError(409,'Email or account already exists');
    if(path==='signUp' && /^(INVALID_EMAIL|WEAK_PASSWORD|PASSWORD_DOES_NOT_MEET_REQUIREMENTS)/.test(failure?.error?.message??'')) throw new HttpError(400,'Check the email and password requirements');
    if(path==='sendOobCode' && response.status>=400 && response.status<500)
      throw new HttpError(response.status,'Firebase rejected the setup email request');
    const code=[failure?.error?.status,failure?.error?.message].find(value=>
      typeof value==='string' && /^[A-Z][A-Z_]{0,63}$/.test(value)) ?? `HTTP_${response.status}`;
    throw new HttpError(503,`Firebase account operation failed (${code})`);
  }
  return response.json();
}
