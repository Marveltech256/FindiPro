-- Additive: does not replace existing marketplace policies or edit user rows.
-- Enroll reviewed administrators explicitly; profile role flags alone are not trusted.
begin;
set local lock_timeout='3s';
create schema if not exists provider_admin;
revoke all on schema provider_admin from public,anon,authenticated;
alter default privileges in schema provider_admin revoke execute on functions from public;
create table if not exists provider_admin.administrators (
  profile_id uuid primary key references public.profiles(id)
);
create table if not exists provider_admin.creations (
  command_id uuid primary key,
  administrator_id uuid not null references public.profiles(id),
  fingerprint text not null,
  data jsonb not null,
  status text not null default 'reserved' check(status in ('reserved','complete','active')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists provider_creation_email on provider_admin.creations(lower(data->>'email'));
revoke all on all tables in schema provider_admin from public,anon,authenticated;

-- Insert supported columns only, preserving database defaults on other columns
-- across legacy schema variants. Targets are fixed by the caller below.
create or replace function provider_admin.insert_record(target regclass,payload jsonb) returns void
language plpgsql set search_path=pg_catalog as $$
declare columns text;
begin
  select string_agg(format('%I',a.attname),',' order by a.attnum) into columns
    from pg_attribute a where a.attrelid=target and a.attnum>0 and not a.attisdropped
      and a.attgenerated='' and a.attidentity='' and payload ? a.attname;
  execute format('insert into %s (%s) select %s from jsonb_populate_record(null::%s,$1)',target,columns,columns,target) using payload;
end $$;

create or replace function public.admin_provision_provider(p_subject text,p_command uuid,p_data jsonb,p_fingerprint text,p_step text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid; entry provider_admin.creations; common jsonb;
begin
  -- This RPC accepts only the service role; the Edge handler verifies Firebase.
  if coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb->>'role' is distinct from 'service_role' then
    raise exception 'Service role required' using errcode='42501'; end if;
  if p_subject is null or length(p_subject) not between 1 and 128 then
    raise exception 'Invalid subject' using errcode='42501'; end if;
  select p.id into actor from public.profiles p
    join provider_admin.administrators a on a.profile_id=p.id
    where p.firebase_uid=p_subject and not coalesce(p.is_blocked,false) and p.role='admin'
      and (select count(*) from public.profiles u where u.firebase_uid=p_subject)=1;
  if actor is null then raise exception 'Administrator access required' using errcode='42501'; end if;
  if p_step not in ('reserve','resume','complete','activate','cancel') or p_step is null or p_command is null
    or p_data is null or jsonb_typeof(p_data)<>'object' or p_fingerprint is null or p_fingerprint!~'^[0-9a-f]{64}$' then
    raise exception 'Invalid request' using errcode='22023'; end if;
  -- Serialize retries by email as well as request ID: reopened forms have a new
  -- UUID but must still resolve to the original provider identity.
  perform pg_advisory_xact_lock(hashtextextended('provider-email:'||lower(p_data->>'email'),0));
  perform pg_advisory_xact_lock(hashtextextended('provider-create:'||p_command::text,0));
  select * into entry from provider_admin.creations where command_id=p_command for update;
  if found then
    if entry.administrator_id<>actor or entry.fingerprint<>p_fingerprint or entry.data<>p_data then
      raise exception 'Creation request already used' using errcode='23505'; end if;
  else
    if p_step not in ('reserve','resume') then raise exception 'Reserve request first' using errcode='22023'; end if;
    select * into entry from provider_admin.creations
      where lower(data->>'email')=lower(p_data->>'email') for update;
    if found then
      if entry.administrator_id=actor and entry.fingerprint=p_fingerprint and entry.data=p_data then
        return jsonb_build_object('uid',entry.command_id::text,'status',entry.status);
      end if;
      if entry.administrator_id=actor and entry.status<>'active' then
        raise exception 'An unfinished creation already uses this email' using errcode='55000';
      end if;
      raise exception 'Email already exists' using errcode='23505';
    end if;
    if p_step='resume' then
      raise exception 'No matching unfinished creation' using errcode='55000';
    end if;
    if exists(select 1 from public.profiles p where lower(p.email)=lower(p_data->>'email')) then
      raise exception 'Email already exists' using errcode='23505'; end if;
    if (select count(*) from provider_admin.creations c where c.administrator_id=actor and c.created_at>now()-interval '1 hour')>=30 then
      raise exception 'Creation limit reached' using errcode='53300'; end if;
    insert into provider_admin.creations(command_id,administrator_id,fingerprint,data)
      values(p_command,actor,p_fingerprint,p_data) returning * into entry;
  end if;
  if p_step='complete' and entry.status='reserved' then
    common := jsonb_build_object('id',p_command,'firebase_uid',p_command::text,
      'full_name',p_data->>'name','email',p_data->>'email','phone',p_data->>'phone',
      'uid',p_command::text,'role','provider','country_code',p_data->>'country_code',
      'category',p_data->>'category','location',p_data->>'location',
      'about',p_data->>'about','bio',p_data->>'about','plan','basic',
      'verified',false,'is_verified',false,'premium',false,'is_premium',false,
      'verification_status','unverified','subscription_status','inactive',
      'is_admin',false,'is_blocked',false,'is_approved',true,'created_at',now(),'updated_at',now());
    perform provider_admin.insert_record('public.profiles'::regclass,common);
    perform provider_admin.insert_record('public.providers'::regclass,common||jsonb_build_object(
      'user_id',p_command,'uid',p_command::text,'category',p_data->>'category',
      'business_name',nullif(p_data->>'business_name',''),'location',p_data->>'location',
      'service_country',p_data->>'country_code',
      'service_cities',jsonb_build_array(coalesce(nullif(p_data->>'service_city',''),p_data->>'location')),
      'latitude',p_data->'latitude','longitude',p_data->'longitude','service_radius_km',25,
      'about',p_data->>'about','bio',p_data->>'about','skills',p_data->'skills',
      'years_experience',(p_data->>'years_experience')::integer,'price_range',p_data->>'price_range',
      'available',true,'rating',0,'review_count',0,'images','[]'::jsonb));
    update provider_admin.creations set status='complete',updated_at=now() where command_id=p_command;
    entry.status:='complete';
  elsif p_step='activate' and entry.status='complete' then
    update provider_admin.creations set status='active',updated_at=now() where command_id=p_command;
    entry.status:='active';
  elsif p_step='cancel' and entry.status='reserved' then
    -- Only after Firebase definitively rejects signup without creating a user.
    delete from provider_admin.creations where command_id=p_command;
    entry.status:='cancelled';
  end if;
  return jsonb_build_object('uid',p_command::text,'status',entry.status);
end $$;
revoke all on function provider_admin.insert_record(regclass,jsonb) from public,anon,authenticated;
revoke all on function public.admin_provision_provider(text,uuid,jsonb,text,text) from public,anon,authenticated;
grant execute on function public.admin_provision_provider(text,uuid,jsonb,text,text) to service_role;
commit;

-- In the hosted SQL Editor, replace the placeholder with the reviewed admin's
-- profiles.id UUID (not their Firebase UID); do not enroll providers/clients.
-- insert into provider_admin.administrators(profile_id) values ('REVIEWED_ADMIN_PROFILE_UUID');
