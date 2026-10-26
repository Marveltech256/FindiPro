-- Additive compatibility columns; existing UUID/TEXT columns are not converted.
begin;
create table if not exists public.jobs(id uuid primary key default gen_random_uuid());
create table if not exists public.bookings(id uuid primary key default gen_random_uuid());
create table if not exists public.job_assignments(id uuid primary key default gen_random_uuid());
alter table public.jobs add column if not exists customer_id text;
alter table public.jobs add column if not exists provider_id text;
alter table public.jobs add column if not exists title text;
alter table public.jobs add column if not exists description text;
alter table public.jobs add column if not exists address text;
alter table public.jobs add column if not exists status text default 'requested';
alter table public.jobs add column if not exists created_at timestamptz default now();
alter table public.jobs add column if not exists updated_at timestamptz default now();
alter table public.bookings add column if not exists client_id text;
alter table public.bookings add column if not exists customer_id text;
alter table public.bookings add column if not exists provider_id text;
alter table public.bookings add column if not exists client_name text;
alter table public.bookings add column if not exists provider_name text;
alter table public.bookings add column if not exists service_needed text;
alter table public.bookings add column if not exists notes text;
alter table public.bookings add column if not exists status text default 'requested';
alter table public.bookings add column if not exists location text;
alter table public.bookings add column if not exists requested_date timestamptz;
alter table public.bookings add column if not exists job_id text;
alter table public.bookings add column if not exists request_payload jsonb;
alter table public.bookings add column if not exists created_at timestamptz default now();
alter table public.bookings add column if not exists updated_at timestamptz default now();
alter table public.job_assignments add column if not exists job_id text;
alter table public.job_assignments add column if not exists provider_id text;
alter table public.job_assignments add column if not exists technician_id text;
alter table public.job_assignments add column if not exists status text default 'assigned';
alter table public.job_assignments add column if not exists assigned_at timestamptz default now();

-- Internal record writer adapts JSON to existing column types. Identifiers come
-- only from a fixed table allowlist and PostgreSQL's own schema metadata.
create or replace function private.insert_record(p_table text,p_data jsonb) returns jsonb
language plpgsql set search_path=pg_catalog,public as $$
declare cols text; result jsonb;
begin
  if p_table not in ('jobs','bookings','job_assignments','notifications') then raise exception 'Invalid table'; end if;
  select string_agg(format('%I',column_name),',') into cols from information_schema.columns
    where table_schema='public' and table_name=p_table and p_data ? column_name;
  execute format('insert into public.%I as t (%s) select %s from jsonb_populate_record(null::public.%I,$1) returning to_jsonb(t)',
    p_table,cols,cols,p_table) into result using p_data;
  return result;
end $$;
revoke all on function private.insert_record(text,jsonb) from public,anon,authenticated;

create or replace function public.create_hire_request(p_request_id uuid,p_provider_id text,p_payload jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare actor text:=private.actor_id(); provider jsonb; existing jsonb; row_data jsonb;
  title text:=trim(coalesce(p_payload->>'serviceNeeded','')); stamp text:=now()::text;
begin
  if actor is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if p_provider_id=actor or private.is_actor(p_provider_id) then raise exception 'You cannot hire yourself'; end if;
  if length(title) not between 1 and 200 or length(coalesce(p_payload->>'notes',''))>5000 then
    raise exception 'Invalid service request'; end if;
  if p_request_id is null or jsonb_typeof(p_payload)<>'object' then raise exception 'Request ID and payload are required'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_id::text,0));
  select to_jsonb(b) into existing from public.bookings b where b.id::text=p_request_id::text;
  if existing is not null then
    if not private.participant(existing,array['client_id','customer_id']) or existing->>'provider_id'<>p_provider_id
        or existing->'request_payload' is distinct from p_payload then
      raise exception 'Request ID belongs to a different request' using errcode='42501'; end if;
    return jsonb_build_object('booking_id',p_request_id,'job_id',existing->>'job_id','created',false);
  end if;
  select to_jsonb(p) into provider from public.providers p where p.id::text=p_provider_id for update;
  if provider is null or coalesce((provider->>'is_blocked')::boolean,false)
      or not coalesce((provider->>'is_approved')::boolean,true)
      or not coalesce((provider->>'available')::boolean,true)
      or not exists(select 1 from public.profiles u where u.id::text=p_provider_id and not coalesce(u.is_blocked,false)) then
    raise exception 'This provider is not available for new requests'; end if;
  row_data:=jsonb_build_object('id',p_request_id,'customer_id',actor,'client_id',actor,
    'provider_id',p_provider_id,'title',title,'description',p_payload->>'notes','address',p_payload->>'location',
    'status','requested','created_at',stamp,'updated_at',stamp);
  perform private.insert_record('jobs',row_data);
  perform private.insert_record('job_assignments',jsonb_build_object('id',p_request_id,'job_id',p_request_id,
    'provider_id',p_provider_id,'technician_id',p_provider_id,'status','assigned','assigned_at',stamp));
  perform private.insert_record('bookings',row_data||jsonb_build_object('job_id',p_request_id,'request_payload',p_payload,
    'service_needed',title,'client_name',p_payload->>'clientName','client_phone',p_payload->>'clientPhone',
    'provider_name',provider->>'full_name','location',p_payload->>'location','notes',p_payload->>'notes',
    'requested_date',p_payload->>'requestedDate'));
  if to_regclass('public.notifications') is not null then
    perform private.insert_record('notifications',jsonb_build_object('id',gen_random_uuid(),'user_id',p_provider_id,
      'title','New Hire Request','body','A customer requested '||title||'.','type','hire_request',
      'data',jsonb_build_object('request_id',p_request_id),'created_at',stamp,'is_read',false));
  end if;
  return jsonb_build_object('booking_id',p_request_id,'job_id',p_request_id,'created',true);
end $$;
revoke all on function public.create_hire_request(uuid,text,jsonb) from public;
grant execute on function public.create_hire_request(uuid,text,jsonb) to anon,authenticated;

create or replace function public.transition_hire_request(p_request_id text,p_status text,p_source text default 'bookings')
returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare row_data jsonb; previous text; linked text; is_customer boolean; is_provider boolean;
begin
  if private.actor_id() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if p_source not in ('bookings','hire_requests','jobs','job_assignments') then raise exception 'Invalid request source'; end if;
  if p_status not in ('accepted','in_progress','completed','cancelled','declined','rejected') then raise exception 'Invalid status'; end if;
  execute format('select to_jsonb(t) from public.%I t where id::text=$1 for update',p_source) into row_data using p_request_id;
  if row_data is null then raise exception 'Request not found'; end if;
  is_customer:=private.participant(row_data,array['customer_id','client_id']);
  is_provider:=private.participant(row_data,array['provider_id','technician_id']);
  if not private.is_admin() and not (is_provider or (is_customer and p_status='cancelled')) then
    raise exception 'You cannot perform this status change' using errcode='42501'; end if;
  previous:=row_data->>'status';
  if previous=p_status then return jsonb_build_object('changed',false); end if;
  if not private.is_admin() and not (
    (previous in ('pending','requested','assigned') and p_status in ('accepted','declined','rejected','cancelled')) or
    (previous in ('accepted','confirmed') and p_status in ('in_progress','cancelled')) or
    (previous='in_progress' and p_status in ('completed','cancelled'))) then
    raise exception 'This status transition is not permitted'; end if;
  execute format('update public.%I set status=$1 where id::text=$2',p_source) using p_status,p_request_id;
  linked:=case when p_source='jobs' then p_request_id else row_data->>'job_id' end;
  if linked is not null then
    update public.jobs set status=p_status,updated_at=now() where id::text=linked;
    update public.job_assignments set status=p_status where job_id::text=linked;
    update public.bookings set status=p_status,updated_at=now() where job_id::text=linked;
  end if;
  return jsonb_build_object('changed',true,'previous_status',previous,'status',p_status);
end $$;
revoke all on function public.transition_hire_request(text,text,text) from public;
grant execute on function public.transition_hire_request(text,text,text) to anon,authenticated;

-- Tables created above must also have RLS and no direct client mutations.
do $$ declare t text; p record; begin
  foreach t in array array['jobs','bookings','job_assignments'] loop
    execute format('alter table public.%I enable row level security',t);
    for p in select policyname from pg_policies where schemaname='public' and tablename=t loop
      execute format('drop policy %I on public.%I',p.policyname,t); end loop;
    execute format('create policy findipro_read on public.%I for select to anon,authenticated using
      (private.participant(to_jsonb(%I),array[''customer_id'',''client_id'',''provider_id'',''technician_id'']))',t,t);
    execute format('grant select on public.%I to anon,authenticated',t);
    execute format('revoke insert,update,delete on public.%I from anon,authenticated',t);
  end loop;
end $$;
commit;
