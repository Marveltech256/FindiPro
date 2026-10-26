import { fileURLToPath } from 'node:url';
﻿// Tests the actual handler/JWT source with mocked external I/O. Only npm specifier
// and local import paths are adapted for Node's built-in TypeScript execution.
import { readFile,mkdir,writeFile } from 'node:fs/promises';import { spawnSync } from 'node:child_process';
const root=new URL('../../.dart_tool/security-tools/',import.meta.url);await mkdir(root,{recursive:true});
const backend=(await readFile(new URL('../functions/_shared/backend.ts',import.meta.url),'utf8')).replace('npm:jose@6.2.12','jose');
await writeFile(new URL('market-test-backend.ts',root),backend);
const adapter=(await readFile(new URL('../functions/_shared/marketplace_backend.ts',import.meta.url),'utf8')).replace('./backend.ts','./market-test-backend.ts');
await writeFile(new URL('market-test-adapter.ts',root),adapter);
const handler=(await readFile(new URL('../functions/_shared/marketplace_handler.ts',import.meta.url),'utf8')).replace('./backend.ts','./market-test-backend.ts').replace('./marketplace_backend.ts','./market-test-adapter.ts');
await writeFile(new URL('market-test-handler.ts',root),handler);
const runner=`
import assert from 'node:assert/strict';
import { generateKeyPair,SignJWT } from 'jose';
import { marketplaceHandler,canonicalActor } from './market-test-handler.ts';
import { verifyFirebaseToken,HttpError } from './market-test-backend.ts';
import { workflowRequest } from './market-test-adapter.ts';
const actor='11111111-1111-4111-8111-111111111111',work='44444444-4444-4444-8444-444444444444';
const {privateKey,publicKey}=await generateKeyPair('RS256');
const token=await new SignJWT({sub:actor,auth_time:Math.floor(Date.now()/1000)}).setProtectedHeader({alg:'RS256'}).setIssuer('https://securetoken.google.com/findipro-7fe13').setAudience('findipro-7fe13').setIssuedAt().setExpirationTime('5m').sign(privateKey);
assert.equal((await verifyFirebaseToken(token,'findipro-7fe13',async()=>publicKey)).sub,actor);
await assert.rejects(verifyFirebaseToken(token,'wrong-project',async()=>publicKey),HttpError);
await assert.rejects(verifyFirebaseToken(token+'changed','findipro-7fe13',async()=>publicKey),HttpError);
let calls=[];let blocked=false;let recent=true;
const dependencies={
 authenticate:async(req)=>{const bearer=req.headers.get('authorization');if(!bearer)throw new HttpError(401,'Authentication required');const identity=await verifyFirebaseToken(bearer.slice(7),'findipro-7fe13',async()=>publicKey);return {...identity,auth_time:recent?identity.auth_time:'not-a-date'};},
 rows:async(table,filters)=>{assert.equal(table,'profiles');assert.equal(filters.id,'eq.'+actor);assert.equal(filters.firebase_uid,'eq.'+actor);return[{id:actor,is_blocked:blocked}];},
 adminRequest:async(path,method,data)=>{calls.push({path,data});if(path.endsWith('marketplace_gate'))return true;if(path.includes('/upload/sign/'))return {url:'/object/upload/sign/job-evidence/file?token=fixture'};if(path.endsWith('marketplace_read'))return data.p_op==='own_files'?[]:{id:work,photo_urls:[]};return{created:true};},
 baseUrl:()=> 'https://fixture.supabase.co',
};
const handle=marketplaceHandler(dependencies);
const request=(body,auth=true)=>new Request('https://fixture/functions/v1/marketplace-workflow',{method:'POST',headers:{'content-type':'application/json',...(auth?{authorization:'Bearer '+token}:{})},body:JSON.stringify(body)});
assert.equal((await handle(request({op:'create',command_id:work,data:{actor_id:'forged'}},false))).status,401);
assert.equal((await handle(request({op:'create',command_id:work,data:{actor_id:'forged'}}))).status,200);
assert.equal(calls.at(-1).data.p_actor,actor);
assert.equal(calls.at(-1).data.p_command,work);
assert.equal((await handle(request({op:'create',data:{}}))).status,400);
blocked=true;assert.equal((await handle(request({op:'list'}))).status,403);blocked=false;
assert.equal((await handle(request({op:'arbitrary_sql',data:{}}))).status,400);
assert.equal((await handle(request({op:'upload',data:{job_id:'../escape',photo_id:work}}))).status,400);
let upload=await handle(request({op:'upload',data:{job_id:work,photo_id:work}}));assert.equal(upload.status,200);let uploadBody=await upload.json();assert.ok(uploadBody.path.startsWith(actor+'/'+work+'/'));assert.equal(uploadBody.token,'fixture');
const before=calls.length;assert.equal((await handle(request({op:'purge_own',command_id:'invalid'}))).status,400);assert.ok(!calls.slice(before).some(c=>c.path.includes('/storage/')));
recent=false;assert.equal((await handle(request({op:'purge_own',command_id:work}))).status,401);recent=true;
assert.equal((await handle(request({op:'quote_send',command_id:work,data:{quotation_id:work}}))).status,200);assert.ok(calls.at(-1).path.endsWith('marketplace_quote'));
// HTTP classification must not treat timeouts/server errors as a rolled-back validation.
const realFetch=globalThis.fetch;globalThis.Deno={env:{get:(key)=>key==='SUPABASE_URL'?'https://fixture':key==='SUPABASE_SERVICE_ROLE_KEY'?'test-service-key':undefined}};
try{
 for(const [code,message,status]of [['P0001','Invalid job transition',422],['P0001','Command identity was reused',409],['42501','private detail',403],['XX000','private detail',503]]){
  globalThis.fetch=async()=>new Response(JSON.stringify({code,message,details:'must never leak'}),{status:400});
  await assert.rejects(workflowRequest('/rest/v1/rpc/marketplace_command','POST',{}),e=>e.status===status&&!e.message.includes('private detail'));
 }
}finally{globalThis.fetch=realFetch;}
console.log('Workflow endpoint passed: signed JWT validation, actor binding, blocked accounts, command IDs, upload paths, deletion freshness and safe error classification.');
console.log('Cross-language actor fixture:',await canonicalActor('firebase-fixture'));
`;
await writeFile(new URL('market-test-runner.ts',root),runner);
const result=spawnSync(process.execPath,['--experimental-transform-types',fileURLToPath(new URL('market-test-runner.ts',root))],{encoding:'utf8'});
process.stdout.write(result.stdout??'');process.stderr.write(result.stderr??'');process.exitCode=result.status??1;
