import { authenticate, cors, errorResponse, HttpError, json, rateLimit } from '../_shared/backend.ts';
import { firebaseAdmin } from '../_shared/firebase_admin.ts';
Deno.serve(async req=>{
  if(req.method==='OPTIONS') return new Response('ok',{headers:cors});
  if(req.method!=='POST') return json({error:'Method not allowed'},405);
  try {
    const identity=await authenticate(req);
    await rateLimit('identity:claim',identity.sub,5);
    const result=await firebaseAdmin('lookup',{localId:[identity.sub]});
    const users=result.users as Record<string,unknown>[] | undefined;
    if(!users?.length || users[0].disabled===true) throw new HttpError(403,'Account unavailable');
    const existing=JSON.parse(String(users[0].customAttributes ?? '{}'));
    if(existing.role!=='authenticated') await firebaseAdmin('update',{
      localId:identity.sub,customAttributes:JSON.stringify({...existing,role:'authenticated'}),
    });
    return json({refresh_token_required:existing.role!=='authenticated'});
  } catch(error) { return errorResponse(error); }
});
