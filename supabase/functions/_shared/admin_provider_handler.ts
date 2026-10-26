import { authenticate, cors, errorResponse, HttpError, json, readJson } from './backend.ts';
import { firebaseAdmin } from './firebase_admin.ts';
import { deliverProviderInvitations, type InvitationChannel } from './provider_invitation.ts';

const categories = new Set(['Plumbing','Electrical','Cleaning','Mechanic','Painting','Gardening','Carpentry','Moving','Beauty','Construction','IT & Technology','Household Items','Other']);
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
export function providerDetails(body: Record<string, unknown>): Record<string, unknown> {
  const text = (key: string, max: number, required = false): string => {
    if (body[key] !== undefined && typeof body[key] !== 'string') throw new HttpError(400, `Invalid ${key}`);
    const value = String(body[key] ?? '').trim();
    if (value.length > max || (required && !value)) throw new HttpError(400, `Invalid ${key}`);
    return value;
  };
  const data = {
    name: text('name',200,true), email: text('email',254,true).toLowerCase(),
    phone: text('phone',16), business_name: text('business_name',200),
    category: text('category',100,true), location: text('location',200,true),
    country_code: text('country_code',2,true).toUpperCase(), about: text('about',2000),
    price_range: text('price_range',100), years_experience: body.years_experience,
    skills: body.skills ?? [],
  };
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(data.email) || (data.phone!==''&&!/^\+[1-9][0-9]{7,14}$/.test(data.phone)) ||
      !/^[A-Z]{2}$/.test(data.country_code) || !categories.has(data.category) ||
      !Number.isInteger(data.years_experience) || Number(data.years_experience)<0 || Number(data.years_experience)>80 ||
      !Array.isArray(data.skills) || data.skills.length>30 || data.skills.some(s=>typeof s!=='string'||!s.trim()||s.length>100)) {
    throw new HttpError(400,'Invalid provider details');
  }
  data.skills = [...new Set((data.skills as string[]).map(s=>s.trim()))];
  // Optional for requests from installed older builds; preserve their fingerprint.
  const coverage: Record<string, unknown> = {};
  if (body.service_city !== undefined) coverage.service_city = text('service_city',200,true);
  if (body.latitude !== undefined || body.longitude !== undefined) {
    if (typeof body.latitude !== 'number' || !Number.isFinite(body.latitude) || Math.abs(body.latitude)>90 ||
        typeof body.longitude !== 'number' || !Number.isFinite(body.longitude) || Math.abs(body.longitude)>180)
      throw new HttpError(400,'Invalid service location coordinates');
    coverage.latitude=body.latitude; coverage.longitude=body.longitude;
  }
  return {...data,...coverage};
}

type Dependencies = {
  authenticate: typeof authenticate;
  rpc: (args: Record<string, unknown>) => Promise<unknown>;
  firebase: typeof firebaseAdmin;
  invite?: typeof deliverProviderInvitations;
};
async function creationFingerprint(data:Record<string,unknown>,password:string):Promise<string> {
  const digest=new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(JSON.stringify([data,password]))));
  return [...digest].map(b=>b.toString(16).padStart(2,'0')).join('');
}
export async function providerRpc(args: Record<string, unknown>): Promise<unknown> {
  const base = Deno.env.get('SUPABASE_URL'), key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!base || !key) throw new HttpError(503,'Backend configuration unavailable');
  const response = await fetch(`${base}/rest/v1/rpc/admin_provision_provider`, {
    method:'POST',headers:{apikey:key,authorization:`Bearer ${key}`,'content-type':'application/json'},
    body:JSON.stringify(args),signal:AbortSignal.timeout(10000),
  });
  if (!response.ok) {
    const failure = await response.json().catch(()=>({}));
    if (failure.code==='42501') throw new HttpError(403,'Administrator access required');
    if (failure.code==='23505') throw new HttpError(409,'Email or request already exists');
    if (failure.code==='55000') throw new HttpError(409,'An unfinished provider creation already uses this email. Retry with the original details and initial password');
    if (failure.code==='22023') throw new HttpError(400,'Invalid creation request');
    if (failure.code==='53300') throw new HttpError(429,'Please wait before adding more providers');
    throw new HttpError(503,'Provider creation could not be confirmed. Retry the same request');
  }
  return response.json();
}
export function adminProviderHandler(deps: Dependencies = {
  authenticate, firebase: firebaseAdmin, rpc: providerRpc,
}) {
  return async (req: Request): Promise<Response> => {
    if (req.method==='OPTIONS') return new Response('ok',{headers:cors});
    if (req.method!=='POST') return json({error:'Method not allowed'},405);
    try {
      const actor = await deps.authenticate(req);
      const body = await readJson(req);
      if (typeof body.command_id!=='string' || !uuid.test(body.command_id)) throw new HttpError(400,'Creation request ID required');
      if (typeof body.password!=='string' || body.password.length<12 || body.password.length>128) throw new HttpError(400,'Use a password of 12 to 128 characters');
      let data = providerDetails(body);
      const channels=body.invitation_channels??['email'];
      if(!Array.isArray(channels)||channels.length!==1||channels[0]!=='email')
        throw new HttpError(400,'Only email invitations are supported');
      // Persist only a request fingerprint, never the password. A stable UUID
      // recovers after an ambiguous network failure at any provisioning step.
      const fingerprint = await creationFingerprint(data,body.password);
      const args = {p_subject:actor.sub,p_command:body.command_id,p_data:data,p_fingerprint:fingerprint};
      const call = async (p_step: string) => await deps.rpc({...args,p_step}) as {uid:string,status:string};
      // The service-only RPC verifies the subject against a private admin
      // allowlist and a unique, unblocked profile before any Firebase mutation.
      let reserved: {uid:string,status:string};
      try { reserved=await call('reserve'); }
      catch(error) {
        if(!(error instanceof HttpError) || error.status!==409 ||
          !error.message.startsWith('An unfinished provider creation') ||
          !['service_city','latitude','longitude'].some(key=>key in data))throw error;
        // An older installed form reserved this request before coverage fields
        // existed. Prove its original fingerprint, without creating a new row
        // or silently changing its saved details/password.
        const legacy={...data};
        for(const key of ['service_city','latitude','longitude'])delete legacy[key];
        const legacyArgs={...args,p_data:legacy,p_fingerprint:await creationFingerprint(legacy,body.password),p_step:'resume'};
        reserved=await deps.rpc(legacyArgs) as {uid:string,status:string};
        data=legacy;args.p_data=legacy;args.p_fingerprint=legacyArgs.p_fingerprint;
      }
      // A reopened form can recover the same identity via its email/fingerprint.
      // Every later step must use that canonical ID, never the new form UUID.
      args.p_command = reserved.uid;
      const finish=async()=>{
        let invitations:Record<string,string>;
        try { invitations=await (deps.invite??deliverProviderInvitations)(actor.sub,reserved.uid,channels as InvitationChannel[]); }
        catch { invitations=Object.fromEntries(channels.map(c=>[c,'unavailable'])); }
        return json({uid:reserved.uid,invitations});
      };
      if (reserved.status==='active') return await finish();
      const lookup = await deps.firebase('lookup',{localId:[reserved.uid]});
      const users = lookup.users as Record<string,unknown>[] | undefined;
      if (!users?.length) {
        try {
          await deps.firebase('signUp',{localId:reserved.uid,email:data.email,
            password:body.password,displayName:data.name,disabled:true,emailVerified:false});
        } catch(error) {
          if (!(error instanceof HttpError) || ![400,409].includes(error.status)) throw error;
          // Concurrent retry may have created this same reserved identity.
          const retry = await deps.firebase('lookup',{localId:[reserved.uid]});
          const matches = retry.users as Record<string,unknown>[] | undefined;
          if (!matches?.length) { await call('cancel'); throw error; }
          if (matches.length!==1 || matches[0].email!==data.email) throw new HttpError(409,'Account identity conflict');
        }
      } else if (users.length!==1 || users[0].email!==data.email) {
        throw new HttpError(409,'Account identity conflict');
      }
      await call('complete'); // Both marketplace rows commit atomically.
      // Recheck authorization before enabling the newly created account.
      await deps.firebase('update',{localId:reserved.uid,disabled:false,
        customAttributes:JSON.stringify({role:'authenticated'})});
      const enabled=await deps.firebase('lookup',{localId:[reserved.uid]});
      const accounts=enabled.users as Record<string,unknown>[]|undefined;
      if(accounts?.length!==1 || accounts[0].localId!==reserved.uid ||
        accounts[0].email!==data.email || accounts[0].disabled===true)
        throw new HttpError(503,'Provider sign-in setup could not be confirmed. Retry the same request');
      await call('activate');
      return await finish();
    } catch (error) { return errorResponse(error); }
  };
}
