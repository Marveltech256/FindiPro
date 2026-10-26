import { HttpError } from './backend.ts';
/** Only this workflow maps rolled-back SQL validation to a definitive 422.
 * Transport/server failures remain ambiguous and must reuse the command UUID. */
export async function workflowRequest(path:string,method='GET',body?:unknown):Promise<unknown>{
 const base=Deno.env.get('SUPABASE_URL'),key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
 if(!base||!key)throw new HttpError(503,'Backend configuration unavailable');
 const response=await fetch(base+path,{method,headers:{apikey:key,authorization:`Bearer ${key}`,'Content-Type':'application/json',Prefer:'return=representation'},body:body===undefined?undefined:JSON.stringify(body),signal:AbortSignal.timeout(10000)});
 if(!response.ok){
  if(path.startsWith('/rest/v1/rpc/marketplace_')){
   const failure=await response.json().catch(()=>({})) as {code?:string,message?:string};
   if(failure.code==='P0001'&&failure.message?.toLowerCase().includes('reused'))throw new HttpError(409,'This command identity was already used. Refresh before retrying.');
   if(failure.code==='42501')throw new HttpError(403,'This action is not permitted for your account.');
   if(failure.code==='P0001'||failure.code?.startsWith('22')||failure.code==='23502'||failure.code==='23514')throw new HttpError(422,'The action was rejected. Refresh the record and check the submitted details.');
   if(failure.code==='23505')throw new HttpError(409,'This record already exists. Refresh before retrying.');
  }
  throw new HttpError(503,'The operation could not be confirmed. Retry with the same command identity.');
 }
 return response.status===204?null:response.json();
}
