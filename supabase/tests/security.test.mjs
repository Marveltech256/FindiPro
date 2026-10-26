// Runs entirely in an embedded, disposable PostgreSQL database. No live URL.
import { PGlite } from '../../.dart_tool/security-tools/node_modules/@electric-sql/pglite/dist/index.js';
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';

const db = new PGlite();
await db.exec(`
 create role anon; create role authenticated; create role service_role bypassrls;
 create table profiles(id uuid primary key, firebase_uid text unique, role text,
   full_name text, email text, is_admin boolean default false, is_blocked boolean default false,
   verified boolean default false, is_verified boolean default false, verification_status text,
   plan text, premium boolean, is_premium boolean, subscription_status text);
 create table providers(id uuid primary key,user_id uuid,firebase_uid text,uid text,role text,
   full_name text,available boolean default true,is_approved boolean default true,is_blocked boolean default false,
   verified boolean,is_verified boolean,verification_status text,rating numeric,review_count int,
   plan text,premium boolean,is_premium boolean,subscription_status text);
 create table messages(id uuid primary key,sender_id text,receiver_id text,message text,is_read boolean,read_at timestamptz);
 create table notifications(id uuid primary key,user_id text,body text,is_read boolean,read_at timestamptz);
 create table bookings(id uuid primary key,client_id text,provider_id text,status text);
 create table provider_subscriptions(id uuid primary key,provider_id text,plan text);
 create schema storage;
 create table storage.buckets(id text primary key,public boolean);
 create table storage.objects(id uuid primary key,bucket_id text,name text);
 alter table storage.objects enable row level security;
 grant usage on schema public,storage to anon,authenticated,service_role;
 grant all on all tables in schema public,storage to anon,authenticated,service_role;
 create policy legacy_open on storage.objects for all using(true) with check(true);
 insert into profiles(id,firebase_uid,role,full_name) values
 ('11111111-1111-4111-8111-111111111111','alice','customer','Alice'),
 ('22222222-2222-4222-8222-222222222222','bob','provider','Bob'),
 ('33333333-3333-4333-8333-333333333333','admin','admin','Admin');
 insert into providers(id,user_id,firebase_uid,role) values
 ('22222222-2222-4222-8222-222222222222','22222222-2222-4222-8222-222222222222','bob','provider');
 insert into messages values('44444444-4444-4444-8444-444444444444','alice','bob','private message',false,null);
 insert into storage.buckets values('documents',true),('avatars',true),('quotations',true);
 insert into storage.objects values('55555555-5555-4555-8555-555555555555','documents','alice/private.jpg');
`);
await db.exec(await readFile(new URL('../migrations/202610140001_secure_marketplace.sql', import.meta.url), 'utf8'));

async function asUser(uid) {
  await db.exec('reset role');
  await db.query('select set_config($1,$2,false)', ['request.jwt.claims', JSON.stringify(uid ? {
    iss:'https://securetoken.google.com/findipro-7fe13',aud:'findipro-7fe13',sub:uid,role:'authenticated',
  } : {})]);
  await db.exec('set role authenticated');
}
async function count(sql) { return (await db.query(sql)).rows.length; }
await asUser(null);
assert.equal(await count('select * from profiles'),0);
assert.equal(await count('select * from messages'),0);
assert.equal(await count('select * from storage.objects'),0);
await asUser('alice');
assert.equal(await count('select * from profiles'),1);
assert.equal(await count('select * from messages'),1);
assert.equal(await count('select * from storage.objects'),1);
await assert.rejects(db.exec("update profiles set role='admin'"),/Protected/);
await assert.rejects(db.exec("insert into profiles(id,firebase_uid,role) values(gen_random_uuid(),'mallory','admin')"),/Invalid|policy/);
await assert.rejects(db.exec("update messages set message='forged'"),/Only read/);
await assert.rejects(db.exec("update messages set is_read=true"),/recipient/);
await assert.rejects(db.exec("insert into provider_subscriptions values(gen_random_uuid(),'alice','premium')"),/permission/);
await asUser('bob');
assert.equal(await count('select * from storage.objects'),0);
await db.exec('update messages set is_read=true');
await assert.rejects(db.exec('update providers set verified=true'),/Protected/);
await asUser('admin');
assert.equal(await count('select * from profiles'),3);
await db.exec("update providers set verified=true,verification_status='approved'");
await db.exec('reset role');
assert.equal((await db.query("select public from storage.buckets where id='documents'")).rows[0].public,false);
await db.exec(await readFile(new URL('../migrations/202610140002_atomic_requests.sql', import.meta.url), 'utf8'));
const providerId='22222222-2222-4222-8222-222222222222';
const requestId='66666666-6666-4666-8666-666666666666';
const payload={serviceNeeded:'Plumbing',notes:'Fix a pipe',clientName:'Alice'};
await asUser('alice');
const create=()=>db.query('select create_hire_request($1,$2,$3) as result',[requestId,providerId,payload]);
assert.equal((await create()).rows[0].result.created,true);
assert.equal((await create()).rows[0].result.created,false);
assert.equal(await count('select * from bookings'),1);
await assert.rejects(db.query('select transition_hire_request($1,$2)',[requestId,'accepted']),/cannot perform/);
await asUser('bob');
await assert.rejects(db.query('select transition_hire_request($1,$2)',[requestId,'completed']),/not permitted/);
for(const status of ['accepted','in_progress','completed']) {
  assert.equal((await db.query('select transition_hire_request($1,$2) as result',[requestId,status])).rows[0].result.changed,true);
}
assert.equal((await db.query('select transition_hire_request($1,$2) as result',[requestId,'completed'])).rows[0].result.changed,false);
await asUser('alice');
await assert.rejects(db.query('select transition_hire_request($1,$2)',[requestId,'cancelled']),/not permitted/);
await db.exec('reset role');
await db.exec("alter table bookings add constraint simulate_failure check(service_needed <> 'simulate failure')");
await asUser('alice');
const failedId='77777777-7777-4777-8777-777777777777';
await assert.rejects(db.query('select create_hire_request($1,$2,$3)',[failedId,providerId,{serviceNeeded:'simulate failure'}]),/simulate_failure/);
assert.equal(await count(`select * from jobs where id='${failedId}'`),0);
assert.equal(await count(`select * from job_assignments where id='${failedId}'`),0);
await db.close();
console.log('PostgreSQL authorization, protected fields, message isolation and private storage checks passed.');
