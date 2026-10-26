import { workflowRequest } from './marketplace_backend.ts';
import { adminRequest, authenticate, cors, errorResponse, HttpError, json, readJson, rows } from './backend.ts';
export const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
export async function canonicalActor(subject:string):Promise<string>{
 if(uuid.test(subject))return subject.toLowerCase();
 const ns=Uint8Array.from('6ba7b8119dad11d180b400c04fd430c8'.match(/../g)!.map(x=>parseInt(x,16)));
 const name=new TextEncoder().encode(`findipro:user:${subject}`);const data=new Uint8Array(ns.length+name.length);data.set(ns);data.set(name,ns.length);
 const hash=new Uint8Array(await crypto.subtle.digest('SHA-1',data));hash[6]=(hash[6]&15)|80;hash[8]=(hash[8]&63)|128;
 const hex=[...hash.slice(0,16)].map(x=>x.toString(16).padStart(2,'0')).join('');return `${hex.slice(0,8)}-${hex.slice(8,12)}-${hex.slice(12,16)}-${hex.slice(16,20)}-${hex.slice(20)}`;
}
const writes=new Set(['create','transition','propose_schedule','decide_schedule','case_open','case_decide','hours_save','country_save','quote_request','quote_send','quote_decide']);
const reads=new Set(['work','list','countries','hours','admin','quotes','quote']);
type Dependencies={authenticate:typeof authenticate,adminRequest:typeof adminRequest,rows:typeof rows,baseUrl:()=>string};
export function marketplaceHandler(deps:Dependencies={authenticate,adminRequest:workflowRequest,rows,baseUrl:()=>Deno.env.get('SUPABASE_URL')??''}){
 return async(req:Request):Promise<Response>=>{
  if(req.method==='OPTIONS')return new Response('ok',{headers:cors});
  if(req.method!=='POST')return json({error:'Method not allowed'},405);
  try{
   const identity=await deps.authenticate(req);const actor=await canonicalActor(identity.sub);
   const body=await readJson(req);const op=String(body.op??'');
   const profiles=await deps.rows('profiles',{id:`eq.${actor}`,firebase_uid:`eq.${identity.sub}`,select:'id,is_blocked'});
   if(profiles.length!==1||(profiles[0].is_blocked===true&&op!=='purge_own'))throw new HttpError(403,'Account unavailable');
   const data=body.data??{};
   if(!data||typeof data!=='object'||Array.isArray(data))throw new HttpError(400,'Object data required');
   const payload=data as Record<string,unknown>;
   const command=String(body.command_id??'');
   const rpc=async(name:string,args:unknown)=>await deps.adminRequest(`/rest/v1/rpc/${name}`,'POST',args);
   const gate=await rpc('marketplace_gate',{p_actor:actor,p_scope:op==='upload'?'upload':'read'});
   if(gate!==true)throw new HttpError(429,'Please wait before retrying');
   if(op==='upload'){
    const job=String(payload.job_id??'');const photo=String(payload.photo_id??'');const ext=String(payload.extension??'jpg');
    if(!uuid.test(job)||!uuid.test(photo)||!['jpg','jpeg','png'].includes(ext))throw new HttpError(400,'Invalid photograph reference');
    const path=`${actor}/${job}/${photo}.${ext}`;
    const signed=await deps.adminRequest(`/storage/v1/object/upload/sign/job-evidence/${path}`,'POST',{}) as {url?:string};
    const target=new URL(`${deps.baseUrl()}/storage/v1${signed.url??''}`);const token=target.searchParams.get('token');
    if(!signed.url||!token)throw new HttpError(503,'Unable to prepare photograph upload');
    return json({path,token});
   }
   if(op==='purge_own'){
    if(typeof identity.auth_time!=='number'||!Number.isFinite(identity.auth_time)||Date.now()/1000-identity.auth_time>300||identity.auth_time>Date.now()/1000+5)throw new HttpError(401,'Sign in again before deleting account data');
    if(!uuid.test(command))throw new HttpError(400,'Stable command id required');
    const files=await rpc('marketplace_read',{p_actor:actor,p_op:'own_files',p_data:{}}) as string[];
    for(let offset=0;offset<files.length;offset+=50){
     const batch=files.slice(offset,offset+50);if(batch.some(p=>!p.startsWith(`${actor}/`)))throw new HttpError(403,'Invalid file ownership');
     await deps.adminRequest('/storage/v1/object/job-evidence','DELETE',{prefixes:batch});
    }
    if(!uuid.test(command))throw new HttpError(400,'Stable command id required');
    return json(await rpc('marketplace_command',{p_actor:actor,p_command:command,p_op:op,p_data:{}}));
   }
   if(writes.has(op)){
    if(!uuid.test(command))throw new HttpError(400,'Stable command id required');
    return json(await rpc(op.startsWith('quote_')?'marketplace_quote':'marketplace_command',{p_actor:actor,p_command:command,p_op:op,p_data:payload}));
   }
   if(!reads.has(op))throw new HttpError(400,'Unknown operation');
   const result=await rpc('marketplace_read',{p_actor:actor,p_op:op,p_data:payload});
   if(op==='quote'&&result&&typeof result==='object'){
    const q=result as Record<string,unknown>;const path=q.attachment_url;
    if(typeof path==='string'&&path.startsWith('storage://job-evidence/')){
     const relative=path.slice('storage://job-evidence/'.length);if(!/^[0-9a-f-]{36}\/[0-9a-f-]{36}\/[0-9a-f-]{36}\.(jpg|jpeg|png)$/.test(relative))throw new HttpError(400,'Invalid document path');
     const signed=await deps.adminRequest(`/storage/v1/object/sign/job-evidence/${relative}`,'POST',{expiresIn:300}) as {signedURL:string};
     q.attachment_url=`${deps.baseUrl()}/storage/v1${signed.signedURL}`;
    }
   }
   if(op==='work'&&result&&typeof result==='object'){
    const value=result as Record<string,unknown>;const details=value.details as Record<string,unknown>|null;
    const sign=async(paths:unknown)=>await Promise.all((Array.isArray(paths)?paths:[]).slice(0,5).map(async(path)=>{
     if(typeof path!=='string'||!/^[0-9a-f-]{36}\/[0-9a-f-]{36}\/[0-9a-f-]{36}\.(jpg|jpeg|png)$/.test(path))throw new HttpError(400,'Invalid photo path');
     const signed=await deps.adminRequest(`/storage/v1/object/sign/job-evidence/${path}`,'POST',{expiresIn:300}) as {signedURL:string};
     return `${deps.baseUrl()}/storage/v1${signed.signedURL}`;
    }));
    value.photo_urls=await sign(details?.photos);
    for(const entry of (value.cases??[]) as Record<string,unknown>[])entry.photo_urls=await sign(entry.photos);
   }
   return json(result);
  }catch(error){return errorResponse(error);}
 };
}
