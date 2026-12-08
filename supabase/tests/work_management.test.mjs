import { PGlite } from '../../.dart_tool/security-tools/node_modules/@electric-sql/pglite/dist/index.js';
import { readFile } from 'node:fs/promises';import assert from 'node:assert/strict';
const db=new PGlite();
const customer='11111111-1111-4111-8111-111111111111',provider='22222222-2222-4222-8222-222222222222',other='33333333-3333-4333-8333-333333333333';
const work='44444444-4444-4444-8444-444444444444',second='55555555-5555-4555-8555-555555555555';
let serial=1;const id=()=>`90000000-0000-4000-8000-${String(serial++).padStart(12,'0')}`;
const command=async(actor,op,data,cmd=id())=>(await db.query('select marketplace_command($1,$2,$3,$4)as r',[actor,cmd,op,data])).rows[0].r;
const quote=async(actor,op,data,cmd=id())=>(await db.query('select marketplace_quote($1,$2,$3,$4)as r',[actor,cmd,op,data])).rows[0].r;
const read=async(actor,op,data={})=>(await db.query('select marketplace_read($1,$2,$3)as r',[actor,op,data])).rows[0].r;
try{
await db.exec(`
create role anon;create role authenticated;create role service_role;
create table public.profiles(id uuid primary key,firebase_uid text,role text,full_name text,avatar_url text,is_approved boolean default true,is_blocked boolean default false);
create table public.providers(id uuid primary key,user_id uuid,country_code text,service_country text,available boolean default true,is_blocked boolean default false,is_approved boolean default true,full_name text,avatar_url text,category text,location text,about text,bio text,skills text[],images text[],rating numeric,review_count integer,latitude numeric,longitude numeric,service_radius_km numeric,service_cities text[],service_regions text[]);
create table public.jobs(id uuid primary key default gen_random_uuid(),customer_id uuid not null,title text not null,description text,address text,city text,status text not null,currency text not null default 'UGX',estimated_price numeric,created_at timestamptz not null default now(),updated_at timestamptz not null default now());
create table public.job_assignments(id uuid primary key default gen_random_uuid(),job_id uuid not null,technician_id uuid not null,provider_id uuid,status text not null,assigned_at timestamptz,created_at timestamptz default now());
create table public.blocked_users(user_id uuid,blocked_user_id uuid);
create table public.notifications(id uuid primary key default gen_random_uuid(),user_id uuid,title text,body text,type text,data jsonb,created_at timestamptz);
create table public.quotations(id uuid primary key,quotation_number text,client_id text,client_name text,provider_id text,provider_name text,title text,description text,status text,currency text,items jsonb,subtotal numeric,tax numeric,discount numeric,total_amount numeric,notes text,attachment_url text,is_uploaded_document boolean,valid_until timestamptz,created_at timestamptz,updated_at timestamptz);
create table public.verification_requests(id uuid primary key default gen_random_uuid(),provider_id uuid,provider_name text,status text,id_front_url text,created_at timestamptz default now());
create schema storage;create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text);
alter table storage.objects enable row level security;alter table storage.buckets enable row level security;
grant usage on schema storage to anon,authenticated;grant all on all tables in schema storage to anon,authenticated;
create policy old_open on storage.objects for all using(true)with check(true);create policy old_open on storage.buckets for all using(true)with check(true);
insert into storage.buckets values('avatars','avatars',true,null,null);
insert into profiles(id,firebase_uid,role,full_name)values('${customer}','customer','customer','Customer'),('${provider}','provider','provider','Provider'),('${other}','other','admin','Other');
insert into providers(id,user_id,country_code,service_country)values('${provider}','${provider}','UG','UG');
`);
const sql=await readFile(new URL('../manual/10_work_management.sql',import.meta.url),'utf8');await db.exec(sql);
const payload={job_id:work,provider_id:provider,country_code:'UG',city:'Kampala',address:'Service address',title:'Repair sink',description:'The kitchen sink is leaking.',preferred_start:new Date(Date.now()+172800000).toISOString(),request_notes:'Customer budget preference; appointment requires agreement.',photos:[]};
await db.query("update providers set category='Plumbing',latitude=0.31,longitude=32.58 where id=$1",[provider]);
let discovery=(await db.query("select marketplace_discovery('UG')as r")).rows[0].r;assert.equal(discovery.providers.length,1);assert.ok(!JSON.stringify(discovery).includes('firebase_uid'));
assert.equal((await db.query("select marketplace_discovery('KE')as r")).rows[0].r.providers.length,0);
// Distance no longer hides distant providers: a client in Nairobi still sees the Kampala provider.
assert.equal((await db.query("select marketplace_discovery('UG',null,20,-1.28,36.82)as r")).rows[0].r.providers.length,1);
assert.equal((await db.query("select marketplace_discovery('',null,20,-1.28,36.82)as r")).rows[0].r.providers.length,1);
// Multi-region/multi-country global distance ordering, pagination without duplicates/gaps, null coords last, and eligibility.
const pNear='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1';
const pMid='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2';
const pCross='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3';
const pNoCoord='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa4';
const pBlocked='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa5';
const pUnapproved='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa6';
await db.query(`insert into profiles(id,firebase_uid,role,full_name,is_approved,is_blocked) values
  ($1,'pnear','provider','Near Kampala',true,false),
  ($2,'pmid','provider','Jinja Provider',true,false),
  ($3,'pcross','provider','Nairobi Provider',true,false),
  ($4,'pnocoord','provider','Unlocated Provider',true,false),
  ($5,'pblocked','provider','Suspended Provider',true,true),
  ($6,'punapproved','provider','Rejected Provider',false,false)`,
  [pNear,pMid,pCross,pNoCoord,pBlocked,pUnapproved]);
await db.query(`insert into providers(id,user_id,country_code,service_country,category,latitude,longitude,service_radius_km,available,is_approved,is_blocked) values
  ($1,$1,'UG','UG','Plumbing',0.3476,32.5825,5,true,true,false),
  ($2,$2,'UG','UG','Plumbing',0.4244,33.2041,5,true,true,false),
  ($3,$3,'KE','KE','Plumbing',-1.2864,36.8172,5,true,true,false),
  ($4,$4,'UG','UG','Plumbing',null,null,5,true,true,false),
  ($5,$5,'UG','UG','Plumbing',0.3476,32.5825,25,true,true,true),
  ($6,$6,'UG','UG','Plumbing',0.3476,32.5825,25,true,false,false)`,
  [pNear,pMid,pCross,pNoCoord,pBlocked,pUnapproved]);
const collected=[];let cursor=null;
do{
  const page=(await db.query("select marketplace_discovery('UG',$1,2,0.3476,32.5825,null,null,null,'Plumbing',null,true) as r",[cursor])).rows[0].r;
  collected.push(...page.providers.map(x=>x.id));
  cursor=page.next_cursor;
}while(cursor);
assert.deepEqual(collected,[pNear,provider,pMid,pCross,pNoCoord]);
assert.equal(new Set(collected).size,collected.length);
assert.ok(!collected.includes(pBlocked));
assert.ok(!collected.includes(pUnapproved));
await db.query("delete from providers where id=any($1)",[[pNear,pMid,pCross,pNoCoord,pBlocked,pUnapproved]]);
await db.query("delete from profiles where id=any($1)",[[pNear,pMid,pCross,pNoCoord,pBlocked,pUnapproved]]);
const creation=id();assert.equal((await command(customer,'create',payload,creation)).job_id,work);
assert.equal((await command(customer,'create',payload,creation)).job_id,work);
assert.equal((await db.query('select count(*)::int n from jobs')).rows[0].n,1);
assert.equal((await read(customer,'work',{job_id:work})).details.request_notes,payload.request_notes??'');
assert.equal(new Date((await read(customer,'work',{job_id:work})).details.preferred_start).toISOString(),payload.preferred_start);
await assert.rejects(command(customer,'create',{...payload,title:'Different work'},creation),/reused/);
await assert.rejects(command(other,'transition',{job_id:work,status:'accepted'}),/Shared/);
await assert.rejects(command(customer,'transition',{job_id:work,status:'accepted'}),/Provider action/);
await command(provider,'transition',{job_id:work,status:'accepted'});
await assert.rejects(command(provider,'transition',{job_id:work,status:'in_progress'}),/agree the schedule/);
await assert.rejects(command(provider,'transition',{job_id:work,status:'completed'}),/transition/);
const start=new Date(Date.now()+86400000).toISOString(),end=new Date(Date.now()+90000000).toISOString();
const proposal=await command(customer,'propose_schedule',{job_id:work,starts_at:start,ends_at:end,details:'Repair the sink and check the seals.'});
await assert.rejects(command(customer,'decide_schedule',{job_id:work,proposal_id:proposal.proposal_id,decision:'accepted'}),/other participant/);
await command(provider,'decide_schedule',{job_id:work,proposal_id:proposal.proposal_id,decision:'accepted'});
assert.ok((await read(customer,'work',{job_id:work})).details.schedule_start);
await command(customer,'create',{...payload,job_id:second});await command(provider,'transition',{job_id:second,status:'accepted'});
const overlap=await command(customer,'propose_schedule',{job_id:second,starts_at:start,ends_at:end,details:'Second job.'});
await assert.rejects(command(provider,'decide_schedule',{job_id:second,proposal_id:overlap.proposal_id,decision:'accepted'}),/already has/);
await command(provider,'transition',{job_id:work,status:'in_progress'});
await assert.rejects(command(customer,'transition',{job_id:work,status:'cancelled',reason:'Changed plans'}),/Cancellation/);
await command(provider,'transition',{job_id:work,status:'completed'});
await assert.rejects(command(other,'case_open',{job_id:work,kind:'dispute',description:'Unrelated account complaint'}),/Shared/);
const dispute=await command(customer,'case_open',{job_id:work,kind:'dispute',description:'The sink still leaks after the repair.',photos:[]});
await assert.rejects(read(other,'admin'),/Reviewed administrator/);
await db.query('insert into marketplace_support.administrators values($1)',[other]);
const operations=await read(other,'admin');assert.equal(operations.countries.length,9);assert.equal(operations.signal_counts,null);assert.equal(operations.verification_queue.length,0);
await db.exec("create schema trust_support;create table trust_support.account_signals(reasons text[]);create table trust_support.review_signals(reasons text[]);insert into trust_support.account_signals values(array['shared_contact_requires_review']);");assert.equal((await read(other,'admin')).signal_counts[0].signals,1);
await command(other,'case_decide',{job_id:work,case_id:dispute.case_id,expected_status:'open',status:'investigating',resolution:'Reviewing the supporting evidence.'});
assert.equal((await read(customer,'work',{job_id:work})).cases[0].status,'investigating');
await command(provider,'hours_save',{timezone:'Africa/Kampala',hours:[{day:1,start:'09:00',end:'17:00'}]});
await assert.rejects(command(provider,'hours_save',{timezone:'Africa/Kampala',hours:[{day:1}]}),/required/);
await assert.rejects(command(provider,'hours_save',{timezone:'Africa/Kampala',hours:[{day:1,start:'19:00',end:'17:00'}]}),/hours/);
const q=await quote(customer,'quote_request',{provider_id:provider,client_id:customer,job_id:work,title:'Sink repair',description:'Replacement seals and labor.'});
const sent=await quote(provider,'quote_send',{quotation_id:q.id,title:'Revised scope',description:'Replacement seals and installation labor.',currency:'UGX',items:[{description:'Labor',quantity:2,unit_price:10000,kind:'labor'},{description:'Seal',quantity:1,unit_price:5000,kind:'materials'}],tax:0,discount:1000,estimated_duration_minutes:120,valid_until:new Date(Date.now()+86400000).toISOString(),total_amount:1});
assert.equal(sent.title,'Revised scope');assert.equal(sent.total_amount,24000);assert.equal(sent.estimated_duration_minutes,120);
await assert.rejects(quote(other,'quote_decide',{quotation_id:q.id,status:'accepted'}),/Customer decision/);
await quote(customer,'quote_decide',{quotation_id:q.id,status:'accepted'});
await assert.rejects(quote(provider,'quote_send',{quotation_id:q.id,currency:'UGX',items:[]}),/open quotation/);
// A quotation decision alone never silently creates a booking.
const beforeStandalone=(await db.query('select count(*)::int n from jobs')).rows[0].n;
const standalone=await quote(customer,'quote_request',{provider_id:provider,client_id:customer,title:'Replace seal',description:'Labor and a replacement seal.'});
const prepared=await quote(provider,'quote_send',{quotation_id:standalone.id,currency:'UGX',items:[{description:'Seal and labor',quantity:1,unit_price:300,kind:'service'}],tax:0,discount:0,valid_until:new Date(Date.now()+86400000).toISOString()});
await quote(customer,'quote_decide',{quotation_id:standalone.id,status:'accepted'});
assert.equal((await db.query('select count(*)::int n from jobs')).rows[0].n,beforeStandalone);
const booked=id();await command(customer,'create',{...payload,job_id:booked,title:prepared.title,description:prepared.description,accepted_quotation_id:prepared.id});
assert.equal((await db.query('select estimated_price::int n from jobs where id=$1',[booked])).rows[0].n,300);
await assert.rejects(command(customer,'create',{...payload,job_id:id(),title:prepared.title,description:prepared.description,accepted_quotation_id:prepared.id}),/cannot be booked again/);
await command(other,'country_save',{country_code:'UG',requests_enabled:false,discovery_enabled:false,quotations_enabled:false});
await assert.rejects(command(customer,'create',{...payload,job_id:id()}),/unavailable in this country/);
await assert.rejects(read(provider,'admin'),/Reviewed administrator/);
await db.query("insert into storage.objects(bucket_id,name)values('job-evidence',$1),('avatars','public-avatar.jpg')",[provider+'/test.jpg']);
await db.exec('grant select,insert,update,delete on jobs,job_assignments,quotations to anon');
await db.exec('set role anon');
await assert.rejects(db.query("update jobs set managed_by_workflow=false where id=$1",[work]),/authenticated work-management/);
await assert.rejects(db.query("update job_assignments set provider_id=$1 where job_id=$2",[other,work]),/authenticated work-management/);
await assert.rejects(db.query("update quotations set status='sent'where id=$1",[q.id]),/authenticated work-management/);
assert.equal((await db.query("select count(*)::int n from storage.objects where bucket_id='job-evidence'")).rows[0].n,0);
assert.equal((await db.query("select count(*)::int n from storage.objects where bucket_id='avatars'")).rows[0].n,1);
assert.equal((await db.query("update storage.buckets set public=true where id='job-evidence' returning id")).rows.length,0);
assert.equal((await db.query("select marketplace_discovery('UG')as r")).rows[0].r.discovery_enabled,false);
await assert.rejects(read(customer,'work',{job_id:work}),/permission denied/);
await assert.rejects(command(customer,'transition',{job_id:second,status:'cancelled',reason:'not needed'}),/permission denied/);
await db.exec('reset role');await db.exec(sql);
console.log('Work SQL passed: atomic/idempotent creation, participant checks, transitions, bilateral scheduling, overlaps, disputes, hours, quotation totals, country flags and RPC grants.');
}catch(e){console.error(e.message);if(e.position)console.error('SQL position',e.position);if(e.where)console.error(e.where);process.exitCode=1;}finally{await db.close();}
