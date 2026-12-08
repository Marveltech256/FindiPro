-- Hosted additive release. No payments, wallet, escrow or legacy RLS changes.
-- Deploy the authenticated marketplace-workflow function before enabling
-- FINDIPRO_WORKFLOWS. Existing permissive legacy table policies remain a
-- separate security dependency; this command API does not repair those policies.
begin;
set local lock_timeout='3s';
set local statement_timeout='60s';
create schema if not exists marketplace_support;
revoke all on schema marketplace_support from public,anon,authenticated;
alter default privileges in schema marketplace_support revoke execute on functions from public;
create table if not exists marketplace_support.administrators(profile_id uuid primary key references public.profiles(id));
-- Deliberately no automatic enrollment from editable profile.role/is_admin.
create table if not exists marketplace_support.countries(
 code text primary key check(code~'^[A-Z]{2}$'),currency text not null check(currency~'^[A-Z]{3}$'),
 discovery_enabled boolean not null default true,requests_enabled boolean not null default true,
 quotations_enabled boolean not null default true,support_message text not null default '',
 updated_at timestamptz not null default now());
insert into marketplace_support.countries(code,currency) values
 ('UG','UGX'),('KE','KES'),('TZ','TZS'),('RW','RWF'),('NG','NGN'),('GH','GHS'),('ZA','ZAR'),('US','USD'),('GB','GBP') on conflict do nothing;
create table if not exists marketplace_support.work_details(
 job_id uuid primary key references public.jobs(id) on delete cascade,
 country_code text not null references marketplace_support.countries(code),city text not null,
 photos text[] not null default '{}',accepted_quotation_id uuid references public.quotations(id),schedule_start timestamptz,schedule_end timestamptz,
 agreed_details text not null default '',agreed_proposer_id uuid,created_at timestamptz not null default now());
alter table marketplace_support.work_details add column if not exists accepted_quotation_id uuid references public.quotations(id);
alter table marketplace_support.work_details add column if not exists agreed_proposer_id uuid;
alter table marketplace_support.work_details add column if not exists preferred_start timestamptz;
alter table marketplace_support.work_details add column if not exists request_notes text not null default '';
create table if not exists marketplace_support.schedule_proposals(
 id uuid primary key,job_id uuid not null references public.jobs(id) on delete cascade,
 proposer_id uuid not null references public.profiles(id),starts_at timestamptz not null,ends_at timestamptz not null,
 details text not null default '',status text not null default 'pending' check(status in('pending','accepted','rejected','withdrawn')),
 created_at timestamptz not null default now(),check(ends_at>starts_at));
create table if not exists marketplace_support.working_hours(
 provider_id uuid primary key references public.profiles(id),timezone text not null,
 hours jsonb not null default '[]',updated_at timestamptz not null default now());
create table if not exists marketplace_support.cases(
 id uuid primary key,job_id uuid not null references public.jobs(id),opened_by uuid not null references public.profiles(id),
 kind text not null check(kind in('dispute','fraud','service_issue')),description text not null,photos text[] not null default '{}',
 status text not null default 'open' check(status in('open','investigating','resolved','dismissed')),
 resolution text not null default '',created_at timestamptz not null default now(),updated_at timestamptz not null default now());
create table if not exists marketplace_support.events(
 id bigint generated always as identity primary key,job_id uuid references public.jobs(id),actor_id uuid references public.profiles(id),
 kind text not null,data jsonb not null default '{}',created_at timestamptz not null default now());
create table if not exists marketplace_support.commands(
 actor_id uuid not null,command_id uuid not null,operation text not null,payload jsonb not null,result jsonb not null,
 created_at timestamptz not null default now(),primary key(actor_id,command_id));
create index if not exists marketplace_commands_recent on marketplace_support.commands(actor_id,created_at);
create index if not exists marketplace_cases_job on marketplace_support.cases(job_id,created_at desc);
create index if not exists marketplace_schedule_job on marketplace_support.schedule_proposals(job_id,created_at desc);
revoke all on all tables in schema marketplace_support from public,anon,authenticated;
-- Private tables have no app-facing grants even if public-schema defaults are permissive.
do $$declare t record;begin
 for t in select tablename from pg_tables where schemaname='marketplace_support' loop
  execute format('alter table marketplace_support.%I enable row level security',t.tablename);
 end loop;
end $$;
alter table public.jobs add column if not exists managed_by_workflow boolean not null default false;
alter table public.quotations add column if not exists managed_by_workflow boolean not null default false;
alter table public.quotations add column if not exists estimated_duration_minutes integer;
alter table public.quotations add column if not exists job_id uuid references public.jobs(id);

create table if not exists marketplace_support.request_limits(actor_id uuid not null,scope text not null,window_start timestamptz not null,hits integer not null,primary key(actor_id,scope,window_start));
revoke all on marketplace_support.request_limits from public,anon,authenticated;
alter table marketplace_support.request_limits enable row level security;
create or replace function public.marketplace_gate(p_actor uuid,p_scope text)returns boolean
language plpgsql security definer set search_path=pg_catalog as $$declare allowed boolean;cap integer;begin
 cap:=case p_scope when 'read' then 120 when 'upload' then 10 else 0 end;
 if cap=0 then return false;end if;
 delete from marketplace_support.request_limits where window_start<now()-interval '1 day';
 insert into marketplace_support.request_limits(actor_id,scope,window_start,hits)values(p_actor,p_scope,date_trunc('minute',now()),1)
 on conflict(actor_id,scope,window_start)do update set hits=marketplace_support.request_limits.hits+1 where marketplace_support.request_limits.hits<cap returning true into allowed;
 return coalesce(allowed,false);
end $$;
revoke all on function public.marketplace_gate(uuid,text)from public,anon,authenticated;
grant execute on function public.marketplace_gate(uuid,text)to service_role;

-- Invoker guard protects records created by the new workflow even while old
-- table policies remain permissive. Legacy rows retain their existing behavior.
create or replace function marketplace_support.guard_managed()returns trigger
language plpgsql set search_path=pg_catalog as $$declare managed boolean:=false;begin
 if current_user in('postgres','supabase_admin','service_role')then if tg_op='DELETE'then return old;else return new;end if;end if;
 if tg_table_name='job_assignments'then
  if tg_op<>'INSERT'then select coalesce(bool_or(j.managed_by_workflow),false)into managed from public.jobs j where j.id=old.job_id;end if;
  if tg_op<>'DELETE'then managed:=managed or exists(select 1 from public.jobs j where j.id=new.job_id and j.managed_by_workflow);end if;
 else
  if tg_op<>'INSERT'then managed:=old.managed_by_workflow;end if;
  if tg_op<>'DELETE'then managed:=managed or new.managed_by_workflow;end if;
 end if;
 if managed then raise exception 'Use the authenticated work-management endpoint'using errcode='42501';end if;
 if tg_op='DELETE'then return old;else return new;end if;
end $$;
drop trigger if exists findipro_guard_managed on public.jobs;
create trigger findipro_guard_managed before insert or update or delete on public.jobs for each row execute function marketplace_support.guard_managed();
drop trigger if exists findipro_guard_managed on public.job_assignments;
create trigger findipro_guard_managed before insert or update or delete on public.job_assignments for each row execute function marketplace_support.guard_managed();
drop trigger if exists findipro_guard_managed on public.quotations;
create trigger findipro_guard_managed before insert or update or delete on public.quotations for each row execute function marketplace_support.guard_managed();

create or replace function marketplace_support.provider_of(j uuid,p uuid) returns boolean
language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from public.job_assignments a where a.job_id=j and(a.provider_id=p or a.technician_id=p))
$$;
create or replace function marketplace_support.participant(j uuid,p uuid) returns boolean
language sql stable security definer set search_path=pg_catalog as $$
 select exists(select 1 from public.jobs x where x.id=j and x.customer_id=p) or marketplace_support.provider_of(j,p)
$$;
create or replace function marketplace_support.check_photos(actor uuid,photos text[]) returns void
language plpgsql stable security definer set search_path=pg_catalog as $$declare path text;begin
 if cardinality(photos)>5 then raise exception 'At most five photographs';end if;
 foreach path in array photos loop
  if path !~ ('^'||actor::text||'/[0-9a-f-]{36}/[0-9a-f-]{36}[.](jpg|jpeg|png)$') or
    not exists(select 1 from storage.objects o where o.bucket_id='job-evidence' and o.name=path) then
   raise exception 'Upload your photograph before attaching it';end if;
 end loop;
end $$;

-- SERVICE ONLY. actor_id is resolved from a cryptographically verified Firebase
-- token by the Edge Function, never accepted from the mobile request body.
create or replace function public.marketplace_command(p_actor uuid,p_command uuid,p_op text,p_data jsonb default '{}') returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare prior marketplace_support.commands;result jsonb;work public.jobs;provider uuid;job uuid;
 country marketplace_support.countries;proposal marketplace_support.schedule_proposals;case_row marketplace_support.cases;
 start_time timestamptz;end_time timestamptz;photo_paths text[];item jsonb;day integer;days integer[]:='{}';
 state text;reason text;is_admin boolean;recipient uuid;accepted_quote public.quotations;
begin
 if not exists(select 1 from public.profiles where id=p_actor and(not coalesce(is_blocked,false)or p_op='purge_own')) then raise exception 'Account unavailable' using errcode='42501';end if;
 is_admin:=exists(select 1 from marketplace_support.administrators where profile_id=p_actor);
 if p_op not in('create','transition','propose_schedule','decide_schedule','case_open','case_decide','hours_save','country_save','purge_own') then raise exception 'Unknown command';end if;
 if p_command is null then raise exception 'A stable command id is required';end if;
 if octet_length(p_data::text)>16000 then raise exception 'Command is too large';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_actor::text||p_command::text,0));
 select * into prior from marketplace_support.commands where actor_id=p_actor and command_id=p_command;
 if found then
  if prior.operation<>p_op or prior.payload<>p_data then raise exception 'Command id was reused for different content';end if;
  return prior.result;
 end if;
 if(select count(*) from marketplace_support.commands where actor_id=p_actor and created_at>now()-interval '1 minute')>=30 then raise exception 'Too many requests' using errcode='P0001';end if;
 if p_op='create' then
  provider:=(p_data->>'provider_id')::uuid;job:=(p_data->>'job_id')::uuid;
  if provider is null or job is null or provider=p_actor then raise exception 'Choose another provider';end if;
  if not exists(select 1 from public.profiles where id=provider and role in('provider','technician') and not coalesce(is_blocked,false)) or
    not exists(select 1 from public.providers where(id=provider or user_id=provider) and coalesce(available,true) and not coalesce(is_blocked,false)) then raise exception 'Provider is unavailable';end if;
  if exists(select 1 from public.blocked_users where(user_id=p_actor and blocked_user_id=provider)or(user_id=provider and blocked_user_id=p_actor)) then raise exception 'Contact unavailable' using errcode='42501';end if;
  select * into country from marketplace_support.countries where code=p_data->>'country_code';
  if not found or not country.requests_enabled then raise exception 'New requests are unavailable in this country';end if;
  if not exists(select 1 from public.providers v where(v.id=provider or v.user_id=provider) and
    upper(coalesce(nullif(trim(v.service_country),''),v.country_code))=country.code) then raise exception 'Provider country does not match service country';end if;
  if length(trim(coalesce(p_data->>'title','')))<3 or length(p_data->>'title')>200 or
     length(trim(coalesce(p_data->>'description','')))<10 or length(p_data->>'description')>5000 or
     length(trim(coalesce(p_data->>'city','')))<2 or length(p_data->>'city')>100 or
     length(trim(coalesce(p_data->>'address','')))<3 or length(p_data->>'address')>500 then raise exception 'Describe the problem, city and service address';end if;
  if p_data->>'accepted_quotation_id' is not null then
   select * into accepted_quote from public.quotations where id=(p_data->>'accepted_quotation_id')::uuid for update;
   if not found or accepted_quote.status<>'accepted' or accepted_quote.client_id<>p_actor::text or accepted_quote.provider_id<>provider::text or accepted_quote.job_id is not null or accepted_quote.currency<>country.currency then raise exception 'This accepted quotation cannot be booked again';end if;
   if trim(p_data->>'title')<>trim(accepted_quote.title) or trim(p_data->>'description')<>trim(accepted_quote.description)then raise exception 'Keep the agreed quotation scope when booking';end if;
  end if;
  photo_paths:=array(select jsonb_array_elements_text(coalesce(p_data->'photos','[]')));
  perform marketplace_support.check_photos(p_actor,photo_paths);
  insert into public.jobs(id,customer_id,title,description,address,city,status,currency,created_at,updated_at,managed_by_workflow)
   values(job,p_actor,trim(p_data->>'title'),trim(p_data->>'description'),trim(p_data->>'address'),trim(p_data->>'city'),'requested',country.currency,now(),now(),true);
  insert into public.job_assignments(job_id,technician_id,provider_id,status,assigned_at) values(job,provider,provider,'assigned',now());
  insert into marketplace_support.work_details(job_id,country_code,city,photos,accepted_quotation_id,preferred_start,request_notes)values(job,country.code,trim(p_data->>'city'),photo_paths,accepted_quote.id,(p_data->>'preferred_start')::timestamptz,left(coalesce(p_data->>'request_notes',''),6000));
  if accepted_quote.id is not null then update public.quotations set job_id=job where id=accepted_quote.id;update public.jobs set estimated_price=accepted_quote.total_amount where id=job;end if;
  insert into public.notifications(user_id,title,body,type,data,created_at) values(provider,'New service request','A customer sent a service request.','hire_request',jsonb_build_object('job_id',job,'i18n_key','work_request'),now());
  result:=jsonb_build_object('job_id',job,'created',true);
 elsif p_op in('hours_save','country_save') then
  if p_op='country_save' then
   if not is_admin then raise exception 'Reviewed administrator required' using errcode='42501';end if;
   update marketplace_support.countries set discovery_enabled=(p_data->>'discovery_enabled')::boolean,
    requests_enabled=(p_data->>'requests_enabled')::boolean,quotations_enabled=(p_data->>'quotations_enabled')::boolean,
    support_message=left(coalesce(p_data->>'support_message',''),500),updated_at=now() where code=p_data->>'country_code';
   if not found then raise exception 'Country is not configured';end if;
  else
   if not exists(select 1 from public.profiles where id=p_actor and role in('provider','technician')) then raise exception 'Provider required' using errcode='42501';end if;
   if p_data->>'timezone' is null or p_data->'hours' is null then raise exception 'Working hours are required';end if;
   if not exists(select 1 from pg_timezone_names where name=p_data->>'timezone') or jsonb_typeof(p_data->'hours')<>'array' or jsonb_array_length(p_data->'hours')>7 then raise exception 'Use a timezone and up to seven working days';end if;
   for item in select * from jsonb_array_elements(p_data->'hours') loop
    day:=(item->>'day')::integer;
    if day is null or item->>'start' is null or item->>'end' is null then raise exception 'Day and hours are required';end if;
    if day<1 or day>7 or day=any(days) or (item->>'start') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or
      (item->>'end') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or item->>'start'>=item->>'end' then raise exception 'Use unique weekdays and valid same-day hours';end if;
    days:=array_append(days,day);
   end loop;
   insert into marketplace_support.working_hours(provider_id,timezone,hours)values(p_actor,p_data->>'timezone',p_data->'hours')
    on conflict(provider_id)do update set timezone=excluded.timezone,hours=excluded.hours,updated_at=now();
  end if;
  result:=jsonb_build_object('saved',true);
 elsif p_op='purge_own' then
  delete from marketplace_support.cases where opened_by=p_actor;
  update marketplace_support.work_details set agreed_details='',agreed_proposer_id=null where agreed_proposer_id=p_actor;
  delete from marketplace_support.schedule_proposals where proposer_id=p_actor;
  delete from marketplace_support.working_hours where provider_id=p_actor;
  update marketplace_support.work_details d set photos='{}',city='',agreed_details='',preferred_start=null,request_notes='' where exists(select 1 from public.jobs j where j.id=d.job_id and j.customer_id=p_actor);
  delete from marketplace_support.commands where actor_id=p_actor;
  delete from marketplace_support.events where actor_id=p_actor;
  delete from marketplace_support.request_limits where actor_id=p_actor;
  result:=jsonb_build_object('purged',true);
 else
  job:=(p_data->>'job_id')::uuid;
  select * into work from public.jobs where id=job for update;
  if not found or(not marketplace_support.participant(job,p_actor) and not is_admin) then raise exception 'Shared service record required' using errcode='42501';end if;
  if p_op='transition' then
   state:=p_data->>'status';if state is null or state not in('accepted','declined','in_progress','completed','cancelled') then raise exception 'Invalid status';end if;reason:=trim(coalesce(p_data->>'reason',''));
   if work.status=state then result:=jsonb_build_object('changed',false);
   else
    if state='cancelled' then
     if work.status not in('requested','pending','assigned','accepted','confirmed') or length(reason)<5 or length(reason)>1000 then raise exception 'Cancellation before work starts requires a reason; use a dispute after work starts';end if;
    elsif not marketplace_support.provider_of(job,p_actor) then raise exception 'Provider action required' using errcode='42501';
    elsif not((work.status in('requested','pending','assigned') and state in('accepted','declined'))or(work.status in('accepted','confirmed')and state='in_progress')or(work.status='in_progress'and state='completed'))then raise exception 'Invalid job transition';end if;
    if state='in_progress' and not exists(select 1 from marketplace_support.work_details where job_id=job and schedule_start is not null and schedule_end is not null)then raise exception 'Both parties must agree the schedule before work starts';end if;
    update public.jobs set status=state,updated_at=now() where id=job;
    update public.job_assignments set status=state where job_id=job;
    result:=jsonb_build_object('changed',true,'status',state);
   end if;
  elsif p_op='propose_schedule' then
   if not marketplace_support.participant(job,p_actor) then raise exception 'Participant required' using errcode='42501';end if;
   if work.status not in('accepted','confirmed') then raise exception 'Agree a schedule after accepting the request and before starting work';end if;
   start_time:=(p_data->>'starts_at')::timestamptz;end_time:=(p_data->>'ends_at')::timestamptz;
   if start_time is null or end_time is null or start_time<=now() or start_time>now()+interval '18 months' or end_time<=start_time or end_time>start_time+interval '7 days' then raise exception 'Choose a future start and valid end';end if;
   if length(coalesce(p_data->>'details',''))>3000 then raise exception 'Schedule details too long';end if;
   update marketplace_support.schedule_proposals set status='withdrawn' where job_id=job and status='pending';
   insert into marketplace_support.schedule_proposals(id,job_id,proposer_id,starts_at,ends_at,details)values(p_command,job,p_actor,start_time,end_time,coalesce(p_data->>'details',''));
   result:=jsonb_build_object('proposal_id',p_command);
  elsif p_op='decide_schedule' then
   if work.status not in('accepted','confirmed') then raise exception 'Schedule can no longer be changed';end if;
   select * into proposal from marketplace_support.schedule_proposals where id=(p_data->>'proposal_id')::uuid and job_id=job for update;
   if not found or proposal.status<>'pending' or proposal.proposer_id=p_actor then raise exception 'The other participant must decide the current proposal';end if;
   if (proposal.proposer_id=work.customer_id)=(p_actor=work.customer_id) then raise exception 'The other party must agree';end if;
   if p_data->>'decision' is null or p_data->>'decision' not in('accepted','rejected') then raise exception 'Invalid schedule decision';end if;
   if proposal.starts_at<=now() then raise exception 'This proposal is in the past';end if;
   if p_data->>'decision'='accepted' then
    -- Serialize accepted schedules across every assigned provider to avoid overlap races.
    for provider in select distinct coalesce(a.provider_id,a.technician_id) from public.job_assignments a where a.job_id=job order by 1 loop
      perform pg_advisory_xact_lock(hashtextextended('schedule:'||provider::text,0));
    end loop;
    -- Only participants can accept, including reviewed administrators who are participants.
    if not marketplace_support.participant(job,p_actor) then raise exception 'Participant required' using errcode='42501';end if;
    if exists(select 1 from marketplace_support.work_details d join public.jobs j on j.id=d.job_id
      where d.job_id<>job and j.status in('accepted','confirmed','in_progress') and d.schedule_start<proposal.ends_at and d.schedule_end>proposal.starts_at
      and exists(select 1 from public.job_assignments a join public.job_assignments b on a.technician_id=b.technician_id where a.job_id=job and b.job_id=d.job_id)) then raise exception 'Provider already has an agreed job in that interval';end if;
    update marketplace_support.work_details set schedule_start=proposal.starts_at,schedule_end=proposal.ends_at,agreed_details=proposal.details,agreed_proposer_id=proposal.proposer_id where job_id=job;
   end if;
   update marketplace_support.schedule_proposals set status=p_data->>'decision' where id=proposal.id;
   result:=jsonb_build_object('saved',true);
  elsif p_op='case_open' then
   if not marketplace_support.participant(job,p_actor) then raise exception 'Participant required' using errcode='42501';end if;
   if length(trim(coalesce(p_data->>'description','')))<10 or length(p_data->>'description')>5000 then raise exception 'Describe the issue';end if;
   photo_paths:=array(select jsonb_array_elements_text(coalesce(p_data->'photos','[]')));perform marketplace_support.check_photos(p_actor,photo_paths);
   insert into marketplace_support.cases(id,job_id,opened_by,kind,description,photos) values(p_command,job,p_actor,p_data->>'kind',trim(p_data->>'description'),photo_paths);
   result:=jsonb_build_object('case_id',p_command);
  elsif p_op='case_decide' then
   if not is_admin then raise exception 'Reviewed administrator required' using errcode='42501';end if;
   select * into case_row from marketplace_support.cases where id=(p_data->>'case_id')::uuid and job_id=job for update;
   if not found or case_row.status not in('open','investigating') or case_row.status<>p_data->>'expected_status' or
    p_data->>'status' not in('investigating','resolved','dismissed') or p_data->>'status'=case_row.status or length(trim(coalesce(p_data->>'resolution','')))<10 then raise exception 'Case changed or review notes are missing';end if;
   update marketplace_support.cases set status=p_data->>'status',resolution=left(trim(p_data->>'resolution'),5000),updated_at=now() where id=case_row.id;
   result:=jsonb_build_object('saved',true);
  end if;
  if not(p_op='transition'and result->>'changed'='false')then
   insert into marketplace_support.events(job_id,actor_id,kind,data)values(job,p_actor,p_op,p_data-array['photos','description']);
   for recipient in select distinct x from unnest(array[work.customer_id]||array(select coalesce(a.provider_id,a.technician_id)from public.job_assignments a where a.job_id=job))x where x is not null and x<>p_actor loop
    insert into public.notifications(user_id,title,body,type,data,created_at)values(recipient,'Job updated','Open the service record to view its current status.','work_update',jsonb_build_object('job_id',job,'i18n_key','work_update'),now());
   end loop;
  end if;
 end if;
 if result is null then raise exception 'Unsupported operation';end if;
 insert into marketplace_support.commands(actor_id,command_id,operation,payload,result)values(p_actor,p_command,p_op,p_data,result);
 return result;
end $$;
revoke all on function public.marketplace_command(uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.marketplace_command(uuid,uuid,text,jsonb) to service_role;

create or replace function public.marketplace_read(p_actor uuid,p_op text,p_data jsonb default '{}')returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare job uuid;result jsonb;is_admin boolean;signals jsonb;
begin
 if not exists(select 1 from public.profiles where id=p_actor and not coalesce(is_blocked,false)) then raise exception 'Account unavailable' using errcode='42501';end if;
 is_admin:=exists(select 1 from marketplace_support.administrators where profile_id=p_actor);
 if p_op='quotes' then
  select coalesce(jsonb_agg(to_jsonb(q)),'[]')into result from(select * from public.quotations where client_id=p_actor::text or provider_id=p_actor::text order by created_at desc,id desc limit 100)q;
 elsif p_op='quote' then
  select to_jsonb(q)into result from public.quotations q where id=(p_data->>'quotation_id')::uuid and(client_id=p_actor::text or provider_id=p_actor::text);
 elsif p_op='countries' then select coalesce(jsonb_agg(to_jsonb(c)order by code),'[]')into result from marketplace_support.countries c;
 elsif p_op='hours' then select coalesce((select to_jsonb(h)from marketplace_support.working_hours h where provider_id=p_actor),'{}')into result;
 elsif p_op='list' then
  select coalesce(jsonb_agg(row),'[]')into result from(
   select to_jsonb(j)||jsonb_build_object('source_table','jobs','client_id',j.customer_id,'service_needed',j.title,'location',j.address,'provider_id',
    (select coalesce(a.provider_id,a.technician_id)from public.job_assignments a where a.job_id=j.id order by a.created_at,a.id limit 1))as row
   from public.jobs j where exists(select 1 from marketplace_support.work_details d where d.job_id=j.id) and marketplace_support.participant(j.id,p_actor)
    and(p_data->>'before' is null or (j.created_at,j.id)<((p_data->>'before')::timestamptz,(p_data->>'before_id')::uuid))
   order by j.created_at desc,j.id desc limit 50
  )x;
 elsif p_op='work' then
  job:=(p_data->>'job_id')::uuid;
  if not marketplace_support.participant(job,p_actor)and not is_admin then raise exception 'Participant required' using errcode='42501';end if;
  select to_jsonb(j)||jsonb_build_object('details',(select to_jsonb(d)from marketplace_support.work_details d where d.job_id=j.id),
   'provider_id',(select coalesce(a.provider_id,a.technician_id)from public.job_assignments a where a.job_id=j.id order by a.created_at,a.id limit 1),
   'proposals',(select coalesce(jsonb_agg(to_jsonb(s)order by s.created_at desc),'[]')from marketplace_support.schedule_proposals s where s.job_id=j.id),
   'cases',(select coalesce(jsonb_agg(to_jsonb(c)order by c.created_at desc),'[]')from marketplace_support.cases c where c.job_id=j.id),
   'events',(select coalesce(jsonb_agg(to_jsonb(e)order by e.created_at),'[]')from marketplace_support.events e where e.job_id=j.id))into result
   from public.jobs j where j.id=job;
 elsif p_op='admin' then
  if not is_admin then raise exception 'Reviewed administrator required' using errcode='42501';end if;
  result:=jsonb_build_object('countries',(select coalesce(jsonb_agg(to_jsonb(c)order by code),'[]')from marketplace_support.countries c),
   'metrics',(select coalesce(jsonb_agg(to_jsonb(m)),'[]')from(select d.country_code,d.city,count(*)as requests,count(*)filter(where j.status='completed')as completed,
     count(*)filter(where j.status='cancelled')as cancelled from marketplace_support.work_details d join public.jobs j on j.id=d.job_id where d.created_at>=now()-interval '90 days'and(p_data->>'country_code' is null or d.country_code=p_data->>'country_code')group by d.country_code,d.city order by count(*)desc limit 1000)m),
   'cases',(select coalesce(jsonb_agg(to_jsonb(c)),'[]')from(select c.* from marketplace_support.cases c join marketplace_support.work_details d on d.job_id=c.job_id where(p_data->>'country_code' is null or d.country_code=p_data->>'country_code')order by c.created_at desc limit 100)c),
   'repeat_reports',(select coalesce(jsonb_agg(to_jsonb(r)),'[]')from(select case when c.opened_by=j.customer_id then (select coalesce(a.provider_id,a.technician_id)from public.job_assignments a where a.job_id=j.id order by a.id limit 1) else j.customer_id end as reported_profile,count(*)as cases from marketplace_support.cases c join public.jobs j on j.id=c.job_id group by 1 having count(*)>2)r));
  result:=result||jsonb_build_object('verification_queue',(
   select coalesce(jsonb_agg(to_jsonb(v)),'[]')from(select r.id,r.provider_name,to_jsonb(r)->>'country_code' as country_code,r.status,r.created_at
    from public.verification_requests r where r.status='pending'and(p_data->>'country_code' is null or to_jsonb(r)->>'country_code'=p_data->>'country_code')order by r.created_at limit 100)v),
   'unclassified_verifications',(select count(*)from public.verification_requests r where r.status='pending'and nullif(to_jsonb(r)->>'country_code','')is null));
  if to_regclass('trust_support.account_signals')is not null and to_regclass('trust_support.review_signals')is not null then
   execute 'select coalesce(jsonb_agg(to_jsonb(x)),''[]'')from(select reason,count(*)as signals from(select unnest(reasons)as reason from trust_support.account_signals union all select unnest(reasons)from trust_support.review_signals)s group by reason order by reason)x' into signals;
  end if;
  result:=result||jsonb_build_object('signal_counts',signals);
 elsif p_op='own_files' then
  select coalesce(jsonb_agg(name),'[]')into result from storage.objects where bucket_id='job-evidence' and split_part(name,'/',1)=p_actor::text;
 else raise exception 'Unknown read';end if;
 return result;
end $$;
revoke all on function public.marketplace_read(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.marketplace_read(uuid,text,jsonb) to service_role;
create or replace function public.marketplace_quote(p_actor uuid,p_command uuid,p_op text,p_data jsonb) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare q public.quotations;prior marketplace_support.commands;provider uuid;customer uuid;job uuid;country marketplace_support.countries;
 item jsonb;quantity numeric;price numeric;v_subtotal numeric:=0;v_tax numeric;v_discount numeric;duration integer;state text;result jsonb;no_change boolean:=false;accepted_id uuid;
begin
 if not exists(select 1 from public.profiles where id=p_actor and not coalesce(is_blocked,false)) then raise exception 'Account unavailable' using errcode='42501';end if;
 if p_command is null or p_op not in('quote_request','quote_send','quote_decide') or octet_length(p_data::text)>16000 then raise exception 'Invalid quotation command';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_actor::text||p_command::text,0));
 select * into prior from marketplace_support.commands where actor_id=p_actor and command_id=p_command;
 if found then if prior.operation<>p_op or prior.payload<>p_data then raise exception 'Command identity was reused';end if;return prior.result;end if;
 if(select count(*)from marketplace_support.commands where actor_id=p_actor and created_at>now()-interval '1 minute')>=30 then raise exception 'Too many requests';end if;
 if p_op='quote_request' then
  provider:=(p_data->>'provider_id')::uuid;customer:=(p_data->>'client_id')::uuid;job:=(p_data->>'job_id')::uuid;
  if not exists(select 1 from public.profiles where id=provider and role in('provider','technician')and not coalesce(is_blocked,false))then raise exception 'Provider unavailable';end if;
  if provider is null or customer is null or provider=customer or p_actor not in(provider,customer) then raise exception 'Quotation participant required' using errcode='42501';end if;
  if exists(select 1 from public.blocked_users where(user_id=customer and blocked_user_id=provider)or(user_id=provider and blocked_user_id=customer))then raise exception 'Contact unavailable' using errcode='42501';end if;
  if job is not null and not exists(select 1 from public.jobs where id=job and customer_id=customer and marketplace_support.provider_of(job,provider)) then raise exception 'Quotation requires a shared job';end if;
  if p_actor=provider and job is null then raise exception 'Open the service request before creating a new quotation';end if;
  if length(trim(coalesce(p_data->>'title','')))<3 or length(p_data->>'title')>200 or length(trim(coalesce(p_data->>'description','')))<5 or length(p_data->>'description')>5000 then raise exception 'Describe the quoted service';end if;
  select c.* into country from marketplace_support.countries c where c.code=(select upper(coalesce(nullif(trim(v.service_country),''),v.country_code)) from public.providers v where(v.id=provider or v.user_id=provider)and not coalesce(v.is_blocked,false)limit 1);
  if not found or not country.quotations_enabled then raise exception 'New quotations are unavailable for this country';end if;
  insert into public.quotations(id,quotation_number,client_id,client_name,provider_id,provider_name,job_id,title,description,status,currency,items,subtotal,tax,discount,total_amount,created_at,updated_at,managed_by_workflow)
   values(p_command,'QT-'||upper(substr(replace(p_command::text,'-',''),1,12)),customer::text,coalesce((select full_name from public.profiles where id=customer),'Customer'),provider::text,
    coalesce((select full_name from public.profiles where id=provider),'Provider'),job,trim(p_data->>'title'),trim(p_data->>'description'),'requested',country.currency,'[]',0,0,0,0,now(),now(),true)returning * into q;
 else
  select * into q from public.quotations where id=(p_data->>'quotation_id')::uuid for update;
  if not found then raise exception 'Quotation unavailable';end if;
  if p_op='quote_send' then
   if q.provider_id<>p_actor::text or q.status not in('requested','sent')then raise exception 'Only the provider can prepare an open quotation' using errcode='42501';end if;
   if not exists(select 1 from marketplace_support.countries c join public.providers v on upper(coalesce(nullif(trim(v.service_country),''),v.country_code))=c.code
     where(v.id=p_actor or v.user_id=p_actor)and c.quotations_enabled)then raise exception 'New quotations paused';end if;
   if length(coalesce(p_data->>'title',''))>200 or length(coalesce(p_data->>'description',''))>5000 then raise exception 'Quotation scope is too long';end if;
   if p_data->>'currency' is distinct from q.currency then raise exception 'Quotation currency cannot be changed';end if;
   if jsonb_typeof(p_data->'items')<>'array' or jsonb_array_length(p_data->'items')not between 1 and 100 then raise exception 'Add itemized labor and materials';end if;
   for item in select * from jsonb_array_elements(p_data->'items')loop
    quantity:=(item->>'quantity')::numeric;price:=(item->>'unit_price')::numeric;
    if quantity is null or price is null or quantity::text in('NaN','Infinity','-Infinity')or price::text in('NaN','Infinity','-Infinity')or quantity<=0 or price<0 or
     length(trim(coalesce(item->>'description','')))=0 or length(item->>'description')>500 or coalesce(item->>'kind','service')not in('labor','materials','service')then raise exception 'Invalid quotation line';end if;
    v_subtotal:=v_subtotal+quantity*price;
   end loop;
   v_tax:=coalesce((p_data->>'tax')::numeric,0);v_discount:=coalesce((p_data->>'discount')::numeric,0);duration:=(p_data->>'estimated_duration_minutes')::integer;
   if v_subtotal<=0 or v_subtotal>1000000000000 or v_tax::text in('NaN','Infinity','-Infinity')or v_discount::text in('NaN','Infinity','-Infinity')or v_tax<0 or v_discount<0 or v_discount>v_subtotal+v_tax or
    (duration is not null and(duration<1 or duration>525600))then raise exception 'Invalid quotation totals or duration';end if;
   if (p_data->>'valid_until')::timestamptz<=now()then raise exception 'Choose a future quotation expiry';end if;
   if p_data->>'attachment_path' is not null then
    if p_data->>'attachment_path' not like 'storage://job-evidence/%' then raise exception 'Use an owned quotation document';end if;
    perform marketplace_support.check_photos(p_actor,array[substr(p_data->>'attachment_path',24)]);
   end if;
   update public.quotations set title=coalesce(nullif(trim(p_data->>'title'),''),title),description=coalesce(nullif(trim(p_data->>'description'),''),description),attachment_url=p_data->>'attachment_path',is_uploaded_document=(p_data->>'attachment_path' is not null),items=p_data->'items',subtotal=v_subtotal,tax=v_tax,discount=v_discount,total_amount=v_subtotal+v_tax-v_discount,
    estimated_duration_minutes=duration,notes=left(coalesce(p_data->>'notes',''),5000),valid_until=(p_data->>'valid_until')::timestamptz,status='sent',updated_at=now()where id=q.id returning * into q;
  else
   state:=p_data->>'status';if q.client_id<>p_actor::text or state is null or state not in('accepted','rejected')then raise exception 'Customer decision required' using errcode='42501';end if;
   no_change:=q.status=state;
   if q.status<>state then
    if q.status<>'sent' or (q.valid_until is not null and q.valid_until<=now())then raise exception 'This quotation is no longer available for acceptance';end if;
    if state='accepted'and q.job_id is not null then
     perform 1 from public.jobs where id=q.job_id for update;
     select accepted_quotation_id into accepted_id from marketplace_support.work_details where job_id=q.job_id for update;
     if accepted_id is not null and accepted_id<>q.id then raise exception 'Another quotation is already accepted for this job';end if;
     if exists(select 1 from public.jobs where id=q.job_id and status in('cancelled','declined','rejected'))then raise exception 'The service request was cancelled';end if;
     update marketplace_support.work_details set accepted_quotation_id=q.id where job_id=q.job_id;
     update public.jobs set status=case when status in('requested','pending','assigned')then 'accepted'else status end,estimated_price=q.total_amount,updated_at=now()where id=q.job_id;
     update public.job_assignments set status='accepted'where job_id=q.job_id and status in('requested','pending','assigned');
    end if;
    update public.quotations set status=state,updated_at=now()where id=q.id returning * into q;
   end if;
  end if;
 end if;
 if not no_change then
 insert into public.notifications(user_id,title,body,type,data,created_at) values(
  case when p_op='quote_request' then q.provider_id::uuid when p_op='quote_send' then q.client_id::uuid else q.provider_id::uuid end,
  case when p_op='quote_request' then 'New quotation request' when p_op='quote_send' then 'Quotation ready' else 'Quotation decision' end,
  'Open the quotation to view its current status.','quotation',jsonb_build_object('quotation_id',q.id,'i18n_key','quotation_update'),now());
 end if;
 result:=to_jsonb(q);
 insert into marketplace_support.commands(actor_id,command_id,operation,payload,result)values(p_actor,p_command,p_op,p_data,result);
 return result;
end $$;
revoke all on function public.marketplace_quote(uuid,uuid,text,jsonb)from public,anon,authenticated;
grant execute on function public.marketplace_quote(uuid,uuid,text,jsonb)to service_role;

revoke all on all functions in schema marketplace_support from public,anon,authenticated;
-- Minimal public provider projection; contact details and Firebase subjects stay private.
create or replace function marketplace_support.area_key(value text) returns text language sql immutable set search_path=pg_catalog as $$
 select regexp_replace(regexp_replace(lower(trim(coalesce(value,''))),'(^|[[:space:]])(district|region|county|city|town|municipality|province|state)([[:space:]]|$)',' ','g'),'[^[:alnum:]]','','g')
$$;
drop function if exists public.marketplace_discovery(text,uuid,integer,double precision,double precision,text,text,text,text,text);
drop function if exists public.marketplace_discovery(text,text,integer,double precision,double precision,text,text,text,text,text,boolean);
create or replace function public.marketplace_discovery(p_country text default '',p_after text default null,p_limit integer default 30,
 p_lat double precision default null,p_lng double precision default null,p_city text default null,p_region text default null,p_district text default null,p_category text default null,p_neighborhood text default null,p_all_countries boolean default false)returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare
 enabled boolean;
 message text;
 result jsonb;
 req_country text := nullif(upper(trim(coalesce(p_country,''))),'');
 include_all boolean := coalesce(p_all_countries,false) or req_country is null;
 after_raw text := nullif(trim(coalesce(p_after,'')),'');
 has_keyset boolean := after_raw is not null and position('|' in after_raw) > 0;
 cursor_kind text := case when has_keyset then split_part(after_raw,'|',1) else '' end;
 cursor_dist double precision := case
   when not has_keyset then null
   when cursor_kind = 'inf' then 'Infinity'::double precision
   when cursor_kind = 'r' then null
   else cursor_kind::double precision
 end;
 cursor_rating numeric := case
   when has_keyset and cursor_kind = 'r' then split_part(after_raw,'|',2)::numeric
   else null
 end;
 cursor_id uuid := case
   when after_raw is null then null
   when has_keyset and cursor_kind = 'r' then split_part(after_raw,'|',3)::uuid
   when has_keyset then split_part(after_raw,'|',2)::uuid
   else after_raw::uuid
 end;
begin
 if p_limit<1 or p_limit>100 or p_limit is null or (p_lat is null)<>(p_lng is null) or p_lat not between -90 and 90 or p_lng not between -180 and 180 then raise exception 'Invalid discovery page';end if;
 if req_country is not null then
  select discovery_enabled,support_message into enabled,message from marketplace_support.countries where code=req_country;
  if not include_all and (not found or not enabled) then
   return jsonb_build_object('providers','[]'::jsonb,'next_cursor',null,'discovery_enabled',false,'message',coalesce(message,''));
  end if;
  if include_all and found and not enabled then
   return jsonb_build_object('providers','[]'::jsonb,'next_cursor',null,'discovery_enabled',false,'message',coalesce(message,''));
  end if;
 end if;
 with dedup as(
  select distinct on(p.id) p.id,p.role,coalesce(nullif(v.full_name,''),p.full_name)as full_name,coalesce(v.avatar_url,p.avatar_url)as avatar_url,
   v.category,v.location,v.about,v.bio,v.skills,v.images,coalesce(v.rating,0)as rating,v.review_count,
   case when v.latitude between -90 and 90 and v.longitude between -180 and 180 and not(v.latitude=0 and v.longitude=0) then v.latitude end as latitude,
   case when v.latitude between -90 and 90 and v.longitude between -180 and 180 and not(v.latitude=0 and v.longitude=0) then v.longitude end as longitude,
   v.service_radius_km,v.service_cities,v.service_regions,
   nullif(upper(coalesce(nullif(trim(v.service_country),''),nullif(trim(v.country_code),''), '')),'')as country,
   case when latest.status='approved'and nullif(trim(latest.id_front_url),'')is not null then 'approved' else coalesce(latest.status,'unverified')end as verification_status
  from public.profiles p join public.providers v on(v.user_id=p.id or v.id=p.id)
  left join lateral(select r.status,r.id_front_url from public.verification_requests r where r.provider_id=p.id order by r.created_at desc,r.id desc limit 1)latest on true
  where p.role in('provider','technician')and not coalesce(p.is_blocked,false)and not coalesce(v.is_blocked,false)and coalesce(v.available,true)
   and coalesce(p.is_approved,true)and coalesce(v.is_approved,true)
   and(p_category is null or regexp_replace(lower(coalesce(v.category,'')),'[^a-z0-9]','','g')like '%'||regexp_replace(lower(p_category),'[^a-z0-9]','','g')||'%')
  order by p.id,v.id
 ),
 eligible as(
  select *,
   case
    when p_lat is not null and latitude is not null and longitude is not null then
     6371*2*asin(sqrt(least(1.0,greatest(0.0,power(sin(radians(latitude-p_lat)/2),2)+cos(radians(p_lat))*cos(radians(latitude))*power(sin(radians(longitude-p_lng)/2),2)))))
    else null
   end as dist_km
  from dedup
  where (
   (not include_all and country=req_country)
   or (include_all and (country is null or exists(select 1 from marketplace_support.countries c where c.code=country and c.discovery_enabled)))
  )
 ),
 ordered as(
  select *,
   coalesce(dist_km,'Infinity'::double precision)as sort_dist,
   case
    when p_lat is not null then (case when dist_km is null then 'inf' else dist_km::text end)||'|'||id::text
    else 'r|'||rating::text||'|'||id::text
   end as cursor_token
  from eligible
 ),
 page as(
  select * from ordered
  where (
   after_raw is null
   or (not has_keyset and id>cursor_id)
   or (p_lat is not null and has_keyset and cursor_dist is not null and (sort_dist>cursor_dist or (sort_dist=cursor_dist and id>cursor_id)))
   or (p_lat is null and has_keyset and cursor_rating is not null and (rating<cursor_rating or (rating=cursor_rating and id>cursor_id)))
  )
  order by
   case when p_lat is not null then sort_dist else 0::double precision end asc,
   case when p_lat is null then rating else 0::numeric end desc,
   id asc
  limit p_limit+1
 ),
 visible as(
  select * from page
  order by
   case when p_lat is not null then sort_dist else 0::double precision end asc,
   case when p_lat is null then rating else 0::numeric end desc,
   id asc
  limit p_limit
 )
 select jsonb_build_object('providers',coalesce((select jsonb_agg(jsonb_build_object(
  'id',id,'uid',id,'role',role,'full_name',full_name,'avatar_url',avatar_url,'category',category,'location',location,'about',about,'bio',bio,'skills',skills,'images',images,
  'rating',rating,'review_count',review_count,'latitude',latitude,'longitude',longitude,'service_radius_km',case when service_radius_km is null then null else least(500,greatest(1,service_radius_km)) end,'service_cities',service_cities,'service_regions',service_regions,
  'country_code',country,'service_country',country,'available',true,'verification_status',verification_status)
  order by case when p_lat is not null then sort_dist else 0::double precision end asc,
   case when p_lat is null then rating else 0::numeric end desc,
   id asc)from visible),'[]'),
  'next_cursor',case when(select count(*)from page)>p_limit then(select cursor_token from visible order by case when p_lat is not null then sort_dist else 0::double precision end desc, case when p_lat is null then rating else 0::numeric end asc, id desc limit 1)else null end,'discovery_enabled',true)into result;
 return result;
end $$;
revoke all on function public.marketplace_discovery(text,text,integer,double precision,double precision,text,text,text,text,text,boolean)from public;
grant execute on function public.marketplace_discovery(text,text,integer,double precision,double precision,text,text,text,text,text,boolean)to anon,authenticated,service_role;

-- New bucket only. Stop on an incompatible pre-existing bucket rather than
-- silently changing its privacy or upload limits.
do $$begin
 if exists(select 1 from storage.buckets where id='job-evidence' and
   (public or file_size_limit is null or file_size_limit>2097152 or allowed_mime_types is null or not allowed_mime_types<@array['image/jpeg','image/png']))then
  raise exception 'Review the existing job-evidence bucket before this release';end if;
end $$;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('job-evidence','job-evidence',false,2097152,array['image/jpeg','image/png'])on conflict(id)do nothing;
-- Deny direct app-role access to this bucket even alongside permissive legacy
-- storage rules. Existing buckets retain their current behavior.
drop policy if exists findipro_job_evidence_objects on storage.objects;
create policy findipro_job_evidence_objects on storage.objects as restrictive for all to anon,authenticated
 using(bucket_id<>'job-evidence')with check(bucket_id<>'job-evidence');
drop policy if exists findipro_job_evidence_bucket on storage.buckets;
create policy findipro_job_evidence_bucket on storage.buckets as restrictive for all to anon,authenticated
 using(id<>'job-evidence')with check(id<>'job-evidence');
commit;
