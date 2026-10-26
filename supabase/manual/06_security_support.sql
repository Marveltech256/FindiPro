-- FINDIPRO: hosted Supabase SQL Editor, PostgreSQL 17.
-- PREPARATION ONLY: does not replace current policies or change bucket visibility.
-- No local database required. No user rows deleted or rewritten.
begin;
set local lock_timeout='3s';
set local statement_timeout='30s';

create schema if not exists findipro_security;
revoke all on schema findipro_security from public,anon,authenticated;
grant usage on schema findipro_security to anon,authenticated,service_role;
alter default privileges in schema findipro_security revoke execute on functions from public;

-- A private allowlist, independent of client-editable role/is_admin markers.
-- Never automatically trusts the existing admin row. A project administrator
-- must add the reviewed profile UUID using the SQL Editor before activation.
create table if not exists findipro_security.administrators (
  profile_id uuid primary key references public.profiles(id)
);
revoke all on findipro_security.administrators from public,anon,authenticated;
grant all on findipro_security.administrators to service_role;

create or replace function findipro_security.firebase_subject() returns text
language sql stable set search_path=pg_catalog as $$
  select case when j->>'iss'='https://securetoken.google.com/findipro-7fe13'
    and j->>'aud'='findipro-7fe13' and j->>'role'='authenticated'
    and length(j->>'sub') between 1 and 128
    then j->>'sub' end
  from (select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb j) claims
$$;

-- This does not cryptographically verify arbitrary JWT text. The Supabase
-- gateway must FIRST verify the token through its Firebase integration.
-- Native Supabase email OTP sessions are deliberately not mapped by email to
-- Firebase marketplace profiles; email equality is not proof of account ownership.
create or replace function findipro_security.actor_id() returns uuid
language sql stable security definer set search_path=pg_catalog as $$
  select p.id from public.profiles p
  where p.firebase_uid=findipro_security.firebase_subject()
    and not coalesce(p.is_blocked,false)
    and (select count(*) from public.profiles x where x.firebase_uid=p.firebase_uid)=1
$$;
create or replace function findipro_security.owns(value text) returns boolean
language sql stable set search_path=pg_catalog as $$
  select findipro_security.actor_id() is not null and
    value in (findipro_security.actor_id()::text,findipro_security.firebase_subject())
$$;
create or replace function findipro_security.is_administrator() returns boolean
language sql stable security definer set search_path=pg_catalog as $$
  select exists(select 1 from findipro_security.administrators a
    where a.profile_id=findipro_security.actor_id())
$$;
create or replace function findipro_security.business_owner(value text) returns boolean
language sql stable security definer set search_path=pg_catalog as $$
  select exists(select 1 from public.businesses b where b.id::text=value
    and findipro_security.owns(b.owner_id::text))
$$;
create or replace function findipro_security.job_customer(value text) returns boolean
language sql stable security definer set search_path=pg_catalog as $$
  select exists(select 1 from public.jobs j where j.id::text=value
    and findipro_security.owns(j.customer_id::text))
$$;
create or replace function findipro_security.job_provider(value text) returns boolean
language sql stable security definer set search_path=pg_catalog as $$
  select exists(select 1 from public.job_assignments a where a.job_id::text=value
    and (findipro_security.owns(a.provider_id::text) or findipro_security.owns(a.technician_id::text)))
$$;
create or replace function findipro_security.matches(row_data jsonb,keys text[]) returns boolean
language sql stable set search_path=pg_catalog as $$
  select exists(select 1 from unnest(keys) k where findipro_security.owns(row_data->>k))
$$;

create or replace function public.findipro_request_security_context() returns jsonb
language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object(
    'firebase_claims_present',findipro_security.firebase_subject() is not null,
    'unique_unblocked_profile',findipro_security.actor_id() is not null,
    'reviewed_administrator',findipro_security.is_administrator())
$$;
revoke all on function public.findipro_request_security_context() from public;
grant execute on function public.findipro_request_security_context() to anon,authenticated;

-- Shared atomic rate counters for the prepared Edge handler, not a trigger on
-- Supabase Auth. Creating a counter does NOT rate-limit any endpoint by itself.
create table if not exists findipro_security.function_limits (
  scope text not null,subject_hash text not null,window_start bigint not null,
  hits integer not null,expires_at timestamptz not null,
  primary key(scope,subject_hash,window_start)
);
create index if not exists findipro_function_limits_expiry_idx
  on findipro_security.function_limits(expires_at);
revoke all on findipro_security.function_limits from public,anon,authenticated;
grant all on findipro_security.function_limits to service_role;
create or replace function public.consume_function_limit(p_scope text,p_subject text,p_limit integer,p_seconds integer)
returns boolean language plpgsql security definer set search_path=pg_catalog as $$
declare w bigint; n integer;
begin
  if p_scope is null or length(p_scope) not between 1 and 100 or
    p_subject is null or length(p_subject) not between 1 and 512 or
    p_limit is null or p_limit not between 1 and 1000 or
    p_seconds is null or p_seconds not between 1 and 86400 then
    raise exception 'Invalid rate-limit parameters'; end if;
  w:=floor(extract(epoch from statement_timestamp())/p_seconds)::bigint;
  insert into findipro_security.function_limits values(p_scope,md5(p_subject),w,1,
    to_timestamp((w+1)*p_seconds)+interval '1 day')
  on conflict(scope,subject_hash,window_start) do update
    set hits=least(findipro_security.function_limits.hits+1,p_limit+1) returning hits into n;
  -- Bound maintenance per request, including expired counters from other scopes.
  delete from findipro_security.function_limits where ctid in (
    select ctid from findipro_security.function_limits
    where expires_at<statement_timestamp() order by expires_at limit 100);
  return n<=p_limit;
end $$;
revoke all on function public.consume_function_limit(text,text,integer,integer) from public,anon,authenticated;
grant execute on function public.consume_function_limit(text,text,integer,integer) to service_role;

revoke all on all functions in schema findipro_security from public;
grant execute on all functions in schema findipro_security to anon,authenticated,service_role;
commit;

-- Expected: false, false. Never expose a rate-limit RPC to application clients.
select has_function_privilege('anon','public.consume_function_limit(text,text,integer,integer)','execute') as anon_can_change_limits,
  has_function_privilege('authenticated','public.consume_function_limit(text,text,integer,integer)','execute') as authenticated_can_change_limits;

-- IDENTITY CHECK, from a SIGNED-IN APP request (not from SQL Editor):
-- await SupabaseConfig.client.rpc('findipro_request_security_context');
-- firebase_claims_present AND unique_unblocked_profile must both be true for
-- each signed-in marketplace account. An unsigned request must return false.
-- SQL Editor uses a privileged database session; it cannot verify app headers.

-- ADMIN BOOTSTRAP: inspect your own admin account privately in the dashboard,
-- then run with its reviewed UUID (never automatically select every role=admin):
-- INSERT INTO findipro_security.administrators(profile_id)
-- VALUES ('YOUR_REVIEWED_ADMIN_PROFILE_UUID'::uuid) ON CONFLICT DO NOTHING;
