import { PGlite } from '../../.dart_tool/security-tools/node_modules/@electric-sql/pglite/dist/index.js';
import { readFile, writeFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

// Run production PostgreSQL and the production endpoint with isolated I/O.
const db = new PGlite();
const admin = '11111111-1111-4111-8111-111111111111';
const command = '22222222-2222-4222-8222-222222222222';
const other = '33333333-3333-4333-8333-333333333333';
const details = {name:'Jane Provider',email:'jane@example.com',phone:'+256700123456',category:'Plumbing',
  business_name:'Jane Plumbing',location:'Bukoto Ntinda Road',service_city:'Kampala',latitude:0.3476,longitude:32.5825,country_code:'UG',about:'Repairs',price_range:'UGX 50000',years_experience:5,skills:['Repairs']};
try {
  await db.exec(`create role anon; create role authenticated; create role service_role;
    create table profiles(id uuid primary key,firebase_uid text,role text,full_name text,email text,phone text,
      country_code text,verified boolean,is_verified boolean,verification_status text,premium boolean,is_premium boolean,
      plan text,subscription_status text,is_admin boolean default false,is_blocked boolean default false,is_approved boolean,
      created_at timestamptz,updated_at timestamptz,legacy_default text not null default 'preserved');
    create table providers(like profiles including defaults including constraints,primary key(id),
      foreign key(id) references profiles(id),user_id uuid,uid text,category text,location text,service_country text,
      service_cities text[],business_name text,about text,bio text,years_experience integer,skills text[],price_range text,
      latitude double precision,longitude double precision,service_radius_km numeric,
      available boolean,rating numeric,review_count integer,images text[]);
    insert into profiles(id,firebase_uid,role)values('${admin}','admin-subject','admin'),('${other}','client-subject','customer');`);
  await db.exec(await readFile(new URL('../manual/11_admin_provider_creation.sql',import.meta.url),'utf8'));
  const rpc = async (subject,id,step,data=details,fp='a'.repeat(64)) =>
    (await db.query('select admin_provision_provider($1,$2,$3,$4,$5) r',[subject,id,data,fp,step])).rows[0].r;
  await assert.rejects(rpc('admin-subject',command,'reserve'),/Service role/);
  await db.exec(`select set_config('request.jwt.claims','{"role":"service_role"}',false)`);
  // A public admin marker is insufficient without private enrollment.
  await assert.rejects(rpc('admin-subject',command,'reserve'),/Administrator/);
  await db.query('insert into provider_admin.administrators values($1)',[admin]);
  await assert.rejects(rpc('client-subject',command,'reserve'),/Administrator/);
  await db.query('update profiles set is_blocked=true where id=$1',[admin]);
  await assert.rejects(rpc('admin-subject',command,'reserve'),/Administrator/);
  await db.query('update profiles set is_blocked=false where id=$1',[admin]);
  assert.equal((await rpc('admin-subject',command,'reserve')).status,'reserved');
  await assert.rejects(rpc('admin-subject',command,'reserve',{...details,name:'Changed'}),/already used/);
  assert.deepEqual(await rpc('admin-subject',other,'reserve'),{uid:command,status:'reserved'});
  await assert.rejects(rpc('admin-subject',other,'reserve',details,'b'.repeat(64)),/unfinished creation/);
  await assert.rejects(rpc('admin-subject',other,'reserve',{...details,location:'Changed address'}),/unfinished creation/);
  await db.query("update profiles set role='admin' where id=$1",[other]);
  await db.query('insert into provider_admin.administrators values($1)',[other]);
  await assert.rejects(rpc('client-subject',other,'reserve'),/Email already exists/);
  await db.query('delete from provider_admin.administrators where profile_id=$1',[other]);
  await db.query("update profiles set role='customer' where id=$1",[other]);
  // A provider insert failure rolls back the profile and provisioning state.
  await db.exec("alter table providers add constraint reject_fixture check(full_name<>'Jane Provider')");
  await assert.rejects(rpc('admin-subject',command,'complete'),/reject_fixture/);
  assert.equal((await db.query('select count(*)::int n from profiles where id=$1',[command])).rows[0].n,0);
  assert.equal((await rpc('admin-subject',command,'reserve')).status,'reserved');
  await db.exec('alter table providers drop constraint reject_fixture');
  assert.equal((await rpc('admin-subject',command,'complete')).status,'complete');
  assert.equal((await rpc('admin-subject',command,'complete')).status,'complete');
  const row = (await db.query('select * from providers where id=$1',[command])).rows[0];
  assert.equal(row.firebase_uid,command); assert.equal(row.user_id,command);
  assert.deepEqual(row.service_cities,['Kampala']); assert.equal(row.latitude,details.latitude);
  assert.equal(row.longitude,details.longitude); assert.equal(row.available,true);
  assert.equal(row.country_code,'UG'); assert.equal(Number(row.service_radius_km),25);
  assert.equal(row.role,'provider'); assert.equal(row.plan,'basic'); assert.equal(row.verified,false);
  assert.equal(row.is_admin,false); assert.equal(row.available,true); assert.equal(row.is_approved,true);
  assert.equal(row.legacy_default,'preserved'); assert.deepEqual(row.skills,['Repairs']);
  assert.equal((await rpc('admin-subject',command,'activate')).status,'active');
  assert.equal((await rpc('admin-subject',command,'reserve')).status,'active');
  await db.exec('set role authenticated');
  await assert.rejects(rpc('admin-subject',command,'reserve'),/permission denied/);
  await db.exec('reset role');
  assert.deepEqual(await rpc('admin-subject',other,'reserve'),{uid:command,status:'active'});
  await assert.rejects(rpc('admin-subject',other,'reserve',{...details,name:'Changed name'}),/Email already exists/);
  const next={...details,email:'second@example.com'};
  await assert.rejects(rpc('admin-subject',other,'resume',next),/No matching unfinished/);
  assert.equal((await db.query('select count(*)::int n from provider_admin.creations where command_id=$1',[other])).rows[0].n,0);
  await rpc('admin-subject',other,'reserve',next);
  assert.equal((await rpc('admin-subject',other,'cancel',next)).status,'cancelled');
  await rpc('admin-subject',other,'reserve',next,'b'.repeat(64));
  await db.exec(await readFile(new URL('../manual/12_provider_invitations.sql',import.meta.url),'utf8'));
  const invite=async(subject,cmd,channel,action,attempt=null,status=null)=>(await db.query(
    'select admin_provider_invitation($1,$2,$3,$4,$5,$6,null) r',[subject,cmd,channel,action,attempt,status])).rows[0].r;
  await assert.rejects(invite('client-subject',command,'email','claim'),/Administrator/);
  await assert.rejects(invite('admin-subject',other,'email','claim'),/Active creation/);
  const claim=await invite('admin-subject',command,'email','claim');
  assert.equal(claim.send,true);assert.equal(claim.email,details.email);assert.equal(claim.name,details.name);
  assert.equal((await invite('admin-subject',command,'email','claim')).send,false);
  await assert.rejects(invite('admin-subject',command,'email','finish',other,'submitted'),/Invalid invitation completion/);
  assert.equal((await invite('admin-subject',command,'email','finish',claim.attempt,'submitted')).status,'submitted');
  assert.equal((await invite('admin-subject',command,'email','claim')).send,false);
  await assert.rejects(invite('admin-subject',command,'sms','claim'),/Invalid invitation action/);
  await db.query("update provider_admin.invitations set status='failed' where command_id=$1 and channel='email'",[command]);
  const retry=await invite('admin-subject',command,'email','claim');
  assert.notEqual(claim.attempt,retry.attempt);
  await invite('admin-subject',command,'email','finish',retry.attempt,'unknown');
  assert.deepEqual(await invite('admin-subject',command,'email','claim'),{send:false,status:'unknown'});
  await db.query("update provider_admin.invitations set status='pending',claimed_at=now()-interval '6 minutes' where command_id=$1 and channel='email'",[command]);
  assert.deepEqual(await invite('admin-subject',command,'email','claim'),{send:false,status:'unknown'});
  await db.query("update provider_admin.invitations set status='failed',attempts=5 where command_id=$1 and channel='email'",[command]);
  assert.equal((await invite('admin-subject',command,'email','claim')).status,'rate_limited');
  await db.query('update profiles set is_blocked=true where id=$1',[admin]);
  await assert.rejects(invite('admin-subject',command,'email','claim'),/Administrator/);
  await db.query('update profiles set is_blocked=false where id=$1',[admin]);
  await db.exec('set role authenticated');
  await assert.rejects(invite('admin-subject',command,'email','claim'),/permission denied/);
  await db.exec('reset role');
  console.log('SQL passed: private admin authorization, blocked users, grants, atomic rollback, defaults, duplicates and retry safety.');
} finally { await db.close(); }

// Match the existing security-tools harness for Node's TypeScript runner.
const root = new URL('../../.dart_tool/security-tools/',import.meta.url);
const source = new URL('../functions/_shared/',import.meta.url);
for (const name of ['backend','firebase_admin','provider_invitation','admin_provider_handler','provider_invitation_template','gmail_invitation_transport']) {
  let code = (await readFile(new URL(name+'.ts',source),'utf8')).replaceAll('npm:jose@6.2.12','jose').replaceAll('npm:nodemailer@10.2.1','nodemailer');
  for (const imported of ['backend','firebase_admin','provider_invitation','provider_invitation_template','gmail_invitation_transport']) code=code.replaceAll(`./${imported}.ts`,`./provider-test-${imported}.ts`);
  await writeFile(new URL(`provider-test-${name}.ts`,root),code);
}
await writeFile(new URL('provider-test-runner.ts',root),`
import assert from 'node:assert/strict';
import { adminProviderHandler, providerRpc, providerDetails } from './provider-test-admin_provider_handler.ts';
import { HttpError } from './provider-test-backend.ts';
import { firebaseAdmin } from './provider-test-firebase_admin.ts';
import { generateKeyPair, exportPKCS8 } from 'jose';
const command='${command}'; const data=${JSON.stringify(details)};
const body={...data,command_id:command,password:'long-test-password'};
const req=(value=body,auth=true)=>new Request('https://fixture',{method:'POST',headers:auth?{authorization:'Bearer test'}:{},body:JSON.stringify(value)});
let status='none', fail='', calls=[], commandCalls=[], user=null, denied=false, ignoreEnable=false;
const handler=adminProviderHandler({
 authenticate:async(req)=>{if(!req.headers.has('authorization'))throw new HttpError(401,'Required');return{sub:'admin'};},
 rpc:async(args)=>{calls.push(args.p_step);commandCalls.push([args.p_step,args.p_command]);if(denied)throw new HttpError(403,'Denied');
   if(args.p_step===fail){fail='';throw new Error('Connection lost');}
   if(args.p_step==='reserve'&&status==='none')status='reserved';
   if(args.p_step==='complete'&&status==='reserved')status='complete';
   if(args.p_step==='activate')status='active';
   if(args.p_step==='cancel')status='none';
   return{uid:command,status};},
 firebase:async(path,args)=>{calls.push(path);if(path==='lookup')return user?{users:[user]}:{};
   if(path===fail){fail='';throw new Error('Connection lost');}
   if(path==='signUp'){assert.equal(args.disabled,true);assert.equal(args.emailVerified,false);user={localId:command,email:args.email,disabled:true};return{localId:command};}
   if(path==='update'){assert.equal(status,'complete');assert.equal(args.customAttributes,'{"role":"authenticated"}');if(!ignoreEnable)user.disabled=false;}
   return{};},
 invite:async(subject,id,channels)=>{assert.equal(status,'active');assert.equal(id,command);return Object.fromEntries(channels.map(c=>[c,'submitted']));},
});
assert.equal((await handler(req(body,false))).status,401);
assert.equal((await handler(req({...body,password:'short'}))).status,400);
assert.equal((await handler(req({...body,category:'Forged category'}))).status,400);
assert.equal((await handler(req({...body,skills:['x'.repeat(101)]}))).status,400);
assert.equal((await handler(req({...body,years_experience:1.5}))).status,400);
assert.equal((await handler(req({...body,latitude:91}))).status,400);
assert.equal((await handler(req({...body,longitude:'32'}))).status,400);
assert.equal((await handler(req({...body,service_city:''}))).status,400);
const oldBody={...body};delete oldBody.service_city;delete oldBody.latitude;delete oldBody.longitude;
const oldDetails=providerDetails(oldBody);assert.ok(!('service_city' in oldDetails));assert.ok(!('latitude' in oldDetails));
assert.equal((await handler(req({...body,invitation_channels:['forged']}))).status,400);
assert.equal((await handler(req({...body,phone:'',invitation_channels:['sms']}))).status,400);
assert.equal((await handler(req({...body,invitation_channels:['email','sms']}))).status,400);
assert.equal(providerDetails({...body,phone:''}).phone,'');
denied=true;calls=[];assert.equal((await handler(req())).status,403);assert.deepEqual(calls,['reserve']);denied=false;
fail='complete';assert.equal((await handler(req())).status,503);assert.equal(user.disabled,true);
calls=[];assert.equal((await handler(req())).status,200);assert.ok(!calls.includes('signUp'));assert.equal(user.disabled,false);
calls=[];const repeated=await handler(req());assert.equal(repeated.status,200);assert.deepEqual(calls,['reserve']);assert.equal((await repeated.json()).invitations.email,'submitted');
status='none';user=null;fail='update';assert.equal((await handler(req())).status,503);assert.equal(status,'complete');
assert.equal((await handler(req())).status,200);assert.equal(status,'active');
status='none';user=null;commandCalls=[];
const recovered=await handler(req({...body,command_id:'${other}'}));
assert.equal(recovered.status,200);assert.equal((await recovered.json()).uid,command);
assert.deepEqual(commandCalls,[['reserve','${other}'],['complete',command],['activate',command]]);
status='none';user=null;ignoreEnable=true;
assert.equal((await handler(req())).status,503);assert.equal(status,'complete');assert.equal(user.disabled,true);
ignoreEnable=false;assert.equal((await handler(req())).status,200);assert.equal(user.disabled,false);
const legacyCalls=[];
const legacyHandler=adminProviderHandler({
 authenticate:async()=>({sub:'admin'}),
 rpc:async(args)=>{
   legacyCalls.push(args.p_step);
   if(args.p_step==='reserve')throw new HttpError(409,'An unfinished provider creation already uses this email. Retry with the original details and initial password');
   assert.ok(!('service_city' in args.p_data));assert.ok(!('latitude' in args.p_data));
   if(args.p_step!=='resume')assert.equal(args.p_command,command);
   return{uid:command,status:args.p_step==='resume'?'reserved':args.p_step==='complete'?'complete':'active'};
 },
 firebase:async(path,args)=>path==='lookup'?{users:[{localId:command,email:data.email,disabled:false}]}:{},
 invite:async()=>({email:'submitted'}),
});
assert.equal((await legacyHandler(req({...body,command_id:'${other}'}))).status,200);
assert.deepEqual(legacyCalls,['reserve','resume','complete','activate']);
const normalized=providerDetails({...body,email:'JANE@EXAMPLE.COM',country_code:'ug',is_admin:true,verified:true});
assert.equal(normalized.email,'jane@example.com');assert.equal(normalized.country_code,'UG');assert.ok(!('is_admin' in normalized));assert.ok(!('verified' in normalized));
globalThis.Deno={env:{get:k=>k==='SUPABASE_URL'?'https://fixture':k==='SUPABASE_SERVICE_ROLE_KEY'?'test-service-key':undefined}};
for(const [code,status]of [['42501',403],['23505',409],['55000',409],['22023',400],['53300',429],['XX000',503]]){
 globalThis.fetch=async()=>new Response(JSON.stringify({code,message:'private database detail'}),{status:400});
 await assert.rejects(providerRpc({}),e=>e.status===status&&!e.message.includes('private database detail'));
}
for(const raw of ['{invalid json}',JSON.stringify(null),JSON.stringify('path/to/serviceAccountKey.json'),'{}']) {
 globalThis.Deno={env:{get:k=>k==='FIREBASE_SERVICE_ACCOUNT'?raw:undefined}};
 globalThis.fetch=async()=>{throw new Error('Invalid configuration must not reach the network');};
 await assert.rejects(firebaseAdmin('lookup',{localId:[command]}),e=>e.status===503&&e.message==='Firebase administration is not configured');
}
const keys=await generateKeyPair('RS256',{extractable:true});
const account={project_id:'findipro-7fe13',client_email:'fixture@example.com',private_key:await exportPKCS8(keys.privateKey)};
globalThis.Deno={env:{get:k=>k==='FIREBASE_SERVICE_ACCOUNT'?JSON.stringify(account):k==='FIREBASE_PROJECT_ID'?'findipro-7fe13':undefined}};
let createCalls=0,updateCalls=0;
globalThis.fetch=async(url,options)=>{
 if(url==='https://oauth2.googleapis.com/token')return new Response(JSON.stringify({access_token:'fixture-token',expires_in:3600}));
 if(url==='https://identitytoolkit.googleapis.com/v1/projects/findipro-7fe13/accounts:update'){
   const payload=JSON.parse(options.body);assert.equal(payload.disableUser,false);assert.ok(!('disabled' in payload));
   assert.equal(payload.localId,command);updateCalls++;return new Response(JSON.stringify({localId:command}));
 }
 assert.equal(url,'https://identitytoolkit.googleapis.com/v1/projects/findipro-7fe13/accounts');
 assert.equal(options.headers.authorization,'Bearer fixture-token');
 const payload=JSON.parse(options.body);assert.equal(payload.localId,command);assert.equal(payload.disabled,true);
 createCalls++;return new Response(JSON.stringify({localId:command}));
};
assert.equal((await firebaseAdmin('signUp',{localId:command,email:data.email,password:body.password,disabled:true})).localId,command);
assert.equal(createCalls,1);
await firebaseAdmin('update',{localId:command,disabled:false,customAttributes:'{"role":"authenticated"}'});
assert.equal(updateCalls,1);
console.log('Endpoint passed: authorization before Firebase, validation, safe field projection, resumable creation and safe error messages.');
`);
const result=spawnSync(process.execPath,['--experimental-transform-types',fileURLToPath(new URL('provider-test-runner.ts',root))],{encoding:'utf8'});
process.stdout.write(result.stdout??'');process.stderr.write(result.stderr??'');process.exitCode=result.status??1;
