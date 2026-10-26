import { PGlite } from '../../.dart_tool/security-tools/node_modules/@electric-sql/pglite/dist/index.js';
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
// Embedded, disposable PostgreSQL only. This never connects to Supabase.
const db=new PGlite();
const c='11111111-1111-4111-8111-111111111111', p='22222222-2222-4222-8222-222222222222', stranger='33333333-3333-4333-8333-333333333333';
const job='44444444-4444-4444-8444-444444444444', job2='55555555-5555-4555-8555-555555555555';
try {
await db.exec(`
create role anon;create role authenticated;create role service_role;
create table public.profiles(id uuid primary key,firebase_uid text,role text,full_name text,avatar_url text,phone text,
 is_blocked boolean default false,verified boolean default false,is_verified boolean default false,verification_status text);
create table public.providers(id uuid primary key,user_id uuid,verified boolean,is_verified boolean,verification_status text);
create table public.jobs(id uuid primary key,customer_id uuid,status text,created_at timestamptz default now());
create table public.job_assignments(id uuid default gen_random_uuid(),job_id uuid,provider_id uuid,technician_id uuid);
create table public.businesses(id uuid primary key,owner_id uuid);
create table public.bookings(id uuid primary key,customer_id uuid,client_id uuid,provider_id uuid,business_id uuid,status text,created_at timestamptz default now());
create table public.hire_requests(id uuid primary key,client_id uuid,provider_id uuid,status text,created_at timestamptz default now());
create table public.reviews(id uuid primary key default gen_random_uuid(),customer_id uuid,provider_id uuid,job_id uuid,booking_id uuid,rating int check(rating between 1 and 5),comment text,created_at timestamptz default now());
create table public.verification_requests(id uuid primary key default gen_random_uuid(),provider_id uuid,provider_name text,national_id_number text,
 id_front_url text,id_back_url text,business_doc_url text,status text,notes text,created_at timestamptz default now(),updated_at timestamptz);
create table public.reports(id uuid primary key default gen_random_uuid(),reporter_id uuid,reported_user_id uuid,booking_id uuid,reason text,details text,status text);
create table public.blocked_users(user_id uuid,blocked_user_id uuid,primary key(user_id,blocked_user_id));
create table public.messages(id uuid primary key default gen_random_uuid(),sender_id uuid,receiver_id uuid,message text);
insert into profiles(id,firebase_uid,role,full_name) values('${c}','customer','customer','Customer'),('${p}','provider','provider','Provider'),('${stranger}','outsider','provider','Other');
insert into providers(id,user_id) values('${p}','${p}');
insert into jobs values('${job}','${c}','completed',now()-interval '3 days'),('${job2}','${c}','pending',now()-interval '2 days');
insert into job_assignments(job_id,provider_id,technician_id) values('${job}','${p}','${p}'),('${job2}','${p}','${p}');
insert into bookings(id,customer_id,client_id,provider_id,status,created_at) values('${job}','${c}','${c}','${p}','completed',now()-interval '3 days');
insert into hire_requests values('${job}','${c}','${p}','completed',now()-interval '3 days');
-- Existing legacy reviews are retained, but duplicate/unlinked reviews must not inflate evidence.
insert into reviews(customer_id,provider_id,job_id,rating,comment,created_at) values('${c}','${p}','${job}',5,'A helpful professional who fixed our plumbing.',now()-interval '1 day');
insert into reviews(customer_id,provider_id,booking_id,rating,comment) values('${c}','${p}','${job}',1,'Duplicate legacy mirror');
insert into reviews(customer_id,provider_id,rating,comment) values('${stranger}','${p}',1,'Unlinked legacy entry');
insert into reviews(customer_id,provider_id,job_id,rating,comment) values('${c}','${stranger}','${job2}',5,'Invalid prior provider claim');
`);
const sql=await readFile(new URL('../manual/09_trust_reputation.sql',import.meta.url),'utf8');
await db.exec(sql);
let summary=async()=> (await db.query('select get_provider_trust($1) as v',[p])).rows[0].v;
assert.deepEqual(await summary(),{
 completed_jobs:1,eligible_requests:2,answered_requests:1,completed_job_reviews:1,completed_job_rating:5,
 identity_status:'unverified',business_credentials_reviewed:false,reviewed_at:null,verification_country:null,
});
const review=(customer,provider,j,b,h)=>db.query('insert into reviews(customer_id,provider_id,job_id,booking_id,hire_request_id,rating,comment) values($1,$2,$3,$4,$5,5,$6)',[customer,provider,j,b,h,'A helpful professional who fixed our plumbing.']);
await assert.rejects(review(c,p,null,null,null),/completed service/);
await assert.rejects(review(c,p,job2,null,null),/completed service/);
await assert.rejects(review(stranger,p,job,null,null),/completed service/);
await assert.rejects(review(c,stranger,job,null,null),/completed service/);
await assert.rejects(review(p,p,job,null,null),/completed service/);
await assert.rejects(review(c,p,job,null,null),/already reviewed/);
await assert.rejects(review(c,p,null,null,job),/already reviewed/);
await db.query("update jobs set status='completed' where id=$1",[job2]);
await review(c,p,job2,null,null);
assert.equal((await summary()).completed_job_reviews,2);
assert.equal((await summary()).completed_jobs,2);
assert.equal((await db.query('select count(*)::int as n from trust_support.review_signals')).rows[0].n,1);
// Failed claim inserts are rolled back and cannot poison another work's review.
await assert.rejects(db.query("update reviews set job_id=$1 where comment='Unlinked legacy entry'",[job2]),/reassigned/);
const request=(await db.query("insert into verification_requests(provider_id,provider_name,id_front_url,status,country_code) values($1,'Provider','storage://documents/provider/id.jpg','pending','UG') returning id",[p])).rows[0].id;
assert.equal((await summary()).identity_status,'pending');
await assert.rejects(db.query('update verification_requests set business_reviewed=true,status=$1 where id=$2',['approved',request]),/Business evidence/);
await db.query("update verification_requests set status='approved' where id=$1",[request]);
assert.equal((await summary()).identity_status,'approved');
assert.equal((await summary()).business_credentials_reviewed,false);
assert.equal((await db.query('select verified from profiles where id=$1',[p])).rows[0].verified,true);
await assert.rejects(db.query("update verification_requests set id_front_url='changed' where id=$1",[request]),/immutable/);
// A newer pending request supersedes the old badge, even if old booleans were true.
await db.query("insert into verification_requests(provider_id,provider_name,id_front_url,status,created_at) values($1,'Provider','front','pending',now()+interval '1 second')",[p]);
assert.equal((await summary()).identity_status,'pending');
assert.equal((await db.query('select verified from profiles where id=$1',[p])).rows[0].verified,false);
await db.query('insert into blocked_users values($1,$2)',[c,p]);
await assert.rejects(db.query("insert into messages(sender_id,receiver_id,message) values($1,$2,'test')",[c,p]),/unavailable/);
await assert.rejects(db.query("insert into messages(sender_id,receiver_id,message) values($1,$2,'test')",[p,c]),/unavailable/);
await db.query("insert into reports(reporter_id,reported_user_id,job_id,reason,details,report_kind) values($1,$2,$3,'Service dispute','The service was not delivered as agreed.','dispute')",[c,p,job]);
await assert.rejects(db.query("insert into reports(reporter_id,reported_user_id,job_id,reason,details,report_kind) values($1,$2,$3,'Service dispute','The service was not delivered as agreed.','dispute')",[stranger,p,job]),/shared service/);
await db.query("update profiles set phone='0700000000' where id in($1,$2)",[p,stranger]);
assert.equal((await db.query('select count(*)::int as n from trust_support.account_signals')).rows[0].n,2);
assert.equal((await db.query('select is_blocked from profiles where id=$1',[p])).rows[0].is_blocked,false);
await db.exec('set role anon');
assert.ok((await summary()).completed_jobs>=2);
await assert.rejects(db.exec('select * from trust_support.account_signals'),/permission denied/);
await assert.rejects(db.exec(`select trust_support.review_eligible('${c}','${p}','${job}',null,null)`),/permission denied/);
await db.exec('reset role');
// The script is rerunnable; existing rows and moderation evidence remain intact.
await db.exec(sql);
assert.equal((await summary()).completed_job_reviews,2);
console.log('Trust SQL passed: linked reviews, mirror/duplicate protection, aggregate metrics, verification consistency, blocking, disputes and private moderation signals.');
} catch(error) {console.error(error.message); if(error.position) console.error('SQL position:',error.position);process.exitCode=1;} finally {await db.close();}
