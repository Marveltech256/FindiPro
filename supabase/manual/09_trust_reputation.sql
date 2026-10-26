-- FINDIPRO TRUST PHASE. Additive schema + public aggregate evidence only.
-- No existing RLS policies, authentication settings or bucket visibility change.
-- Run in hosted SQL Editor after reviewing/saving schema. Not executed by Codex.
-- Existing open policies still need the separately paused security rollout:
-- this file does not make caller identity or document storage tamper-proof.
begin;
set local lock_timeout='3s';
set local statement_timeout='60s';
create schema if not exists trust_support;
revoke all on schema trust_support from public,anon,authenticated;
alter default privileges in schema trust_support revoke execute on functions from public;

alter table public.reviews add column if not exists hire_request_id uuid references public.hire_requests(id);
alter table public.reports add column if not exists report_kind text not null default 'abuse';
alter table public.reports add column if not exists job_id uuid references public.jobs(id);
alter table public.reports add column if not exists hire_request_id uuid references public.hire_requests(id);
alter table public.verification_requests add column if not exists country_code text;
alter table public.verification_requests add column if not exists business_reviewed boolean not null default false;
alter table public.verification_requests add column if not exists reviewed_at timestamptz;

create or replace function trust_support.review_eligible(c uuid,p uuid,j uuid,b uuid,h uuid)
returns boolean language sql stable security definer set search_path=pg_catalog as $$
  select c is not null and p is not null and c<>p and (j is not null or b is not null or h is not null)
    and (j is null or exists(select 1 from public.jobs x where x.id=j and x.customer_id=c and x.status='completed'
      and exists(select 1 from public.job_assignments a where a.job_id=x.id and (a.provider_id=p or a.technician_id=p))))
    and (b is null or exists(select 1 from public.bookings x where x.id=b and x.status='completed'
      and coalesce(x.customer_id,x.client_id)=c and (x.client_id is null or x.client_id=c)
      and (x.provider_id=p or (x.provider_id is null and exists(select 1 from public.businesses z where z.id=x.business_id and z.owner_id=p)))))
    and (h is null or exists(select 1 from public.hire_requests x where x.id=h and x.client_id=c and x.provider_id=p and x.status='completed'))
$$;

-- Mirrored legacy rows often share the same request UUID. Collapse them only
-- when the canonical job has matching customer and assigned provider evidence.
create or replace function trust_support.canonical_job(source text,work_id uuid,c uuid,p uuid)
returns uuid language sql stable security definer set search_path=pg_catalog as $$
  select j.id from public.jobs j where j.customer_id=c
    and j.id::text=case source when 'job' then work_id::text
      when 'booking' then (select coalesce(to_jsonb(b)->>'job_id',b.id::text) from public.bookings b where b.id=work_id)
      when 'hire' then (select coalesce(to_jsonb(h)->>'job_id',h.id::text) from public.hire_requests h where h.id=work_id) end
    and exists(select 1 from public.job_assignments a where a.job_id=j.id and (a.provider_id=p or a.technician_id=p))
$$;

-- A unique claim serializes duplicate submissions even under concurrent clients.
-- Legacy duplicates remain stored; one deterministic existing review owns a claim.
create table if not exists trust_support.review_claims(
  customer_id uuid not null, source text not null, work_id uuid not null,
  review_id uuid not null references public.reviews(id) on delete cascade deferrable initially deferred,
  primary key(customer_id,source,work_id)
);
insert into trust_support.review_claims(customer_id,source,work_id,review_id)
select distinct on(r.customer_id,a.source,a.work_id) r.customer_id,a.source,a.work_id,r.id
from public.reviews r cross join lateral (values('job',r.job_id),('booking',r.booking_id),('hire',r.hire_request_id),
  ('job',trust_support.canonical_job('booking',r.booking_id,r.customer_id,r.provider_id)),
  ('job',trust_support.canonical_job('hire',r.hire_request_id,r.customer_id,r.provider_id))) a(source,work_id)
where a.work_id is not null and trust_support.review_eligible(r.customer_id,r.provider_id,r.job_id,r.booking_id,r.hire_request_id)
order by r.customer_id,a.source,a.work_id,r.created_at,r.id on conflict do nothing;

-- Validate relationships and serialize duplicate checks. No existing reviews
-- are deleted or rewritten. Different completed jobs may each be reviewed.
create or replace function trust_support.validate_review() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
declare k text; claim record;
begin
  if tg_op='INSERT' then new.created_at:=now(); end if;
  if tg_op='UPDATE' and (new.customer_id,new.provider_id,new.job_id,new.booking_id,new.hire_request_id)
    is distinct from (old.customer_id,old.provider_id,old.job_id,old.booking_id,old.hire_request_id) then
    raise exception 'Review ownership and work links cannot be reassigned'; end if;
  if not trust_support.review_eligible(new.customer_id,new.provider_id,new.job_id,new.booking_id,new.hire_request_id) then
    raise exception 'A review requires your completed service with this provider'; end if;
  -- One stable lock order for mixed anchors avoids concurrent duplicate inserts.
  for k in select v from unnest(array['job:'||new.job_id,'booking:'||new.booking_id,'hire:'||new.hire_request_id]) v
    where v is not null order by v loop
    perform pg_advisory_xact_lock(hashtextextended(new.customer_id::text||':'||k,0));
  end loop;
  if exists(select 1 from public.reviews r where r.customer_id=new.customer_id and r.id<>new.id
      and trust_support.review_eligible(r.customer_id,r.provider_id,r.job_id,r.booking_id,r.hire_request_id) and
      ((new.job_id is not null and r.job_id=new.job_id) or
       (new.booking_id is not null and r.booking_id=new.booking_id) or
       (new.hire_request_id is not null and r.hire_request_id=new.hire_request_id))) then
    raise exception 'You have already reviewed this service' using errcode='23505'; end if;
  for claim in select * from (values('job',new.job_id),('booking',new.booking_id),('hire',new.hire_request_id),
      ('job',trust_support.canonical_job('booking',new.booking_id,new.customer_id,new.provider_id)),
      ('job',trust_support.canonical_job('hire',new.hire_request_id,new.customer_id,new.provider_id))) a(source,work_id)
      where work_id is not null order by source,work_id loop
    insert into trust_support.review_claims(customer_id,source,work_id,review_id)
      values(new.customer_id,claim.source,claim.work_id,new.id) on conflict do nothing;
    if not exists(select 1 from trust_support.review_claims c where c.customer_id=new.customer_id
        and c.source=claim.source and c.work_id=claim.work_id and c.review_id=new.id) then
      raise exception 'You have already reviewed this service' using errcode='23505'; end if;
  end loop;
  if length(coalesce(new.comment,''))>3000 then raise exception 'Review is too long'; end if;
  return new;
end $$;
drop trigger if exists findipro_validate_completed_review on public.reviews;
create trigger findipro_validate_completed_review before insert or update of customer_id,provider_id,job_id,booking_id,hire_request_id
  on public.reviews for each row execute function trust_support.validate_review();

-- Private moderation leads; never proof of wrongdoing and never auto-ban.
create table if not exists trust_support.review_signals(
  review_id uuid primary key references public.reviews(id) on delete cascade,
  reasons text[] not null,created_at timestamptz not null default now()
);
create table if not exists trust_support.account_signals(
  profile_id uuid primary key references public.profiles(id) on delete cascade,
  reasons text[] not null,created_at timestamptz not null default now()
);
revoke all on all tables in schema trust_support from public,anon,authenticated;
grant usage on schema trust_support to service_role;
grant select,insert,update,delete on all tables in schema trust_support to service_role;

create or replace function trust_support.flag_review() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
declare reasons text[]:='{}'; body text:=regexp_replace(lower(coalesce(new.comment,'')),'[[:space:]]+',' ','g');
begin
  if length(body)>=30 and exists(select 1 from public.reviews r where r.id<>new.id
      and r.created_at>=new.created_at-interval '7 days'
      and regexp_replace(lower(coalesce(r.comment,'')),'[[:space:]]+',' ','g')=body) then
    reasons:=array_append(reasons,'repeated_text_requires_review'); end if;
  if (select count(*) from public.reviews r where r.customer_id=new.customer_id
      and r.created_at between new.created_at-interval '1 day' and new.created_at)>=5 then
    reasons:=array_append(reasons,'unusual_review_volume'); end if;
  if cardinality(reasons)>0 then
    insert into trust_support.review_signals(review_id,reasons) values(new.id,reasons)
      on conflict(review_id) do update set reasons=excluded.reasons;
  end if;
  return new;
end $$;
drop trigger if exists findipro_review_signals on public.reviews;
create trigger findipro_review_signals after insert on public.reviews for each row execute function trust_support.flag_review();

create or replace function trust_support.flag_account() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
declare reasons text[]:='{}'; contact text:=regexp_replace(coalesce(new.phone,''),'[^0-9]','','g');
begin
  if length(contact)>=8 and exists(select 1 from public.profiles p where p.id<>new.id
      and regexp_replace(coalesce(p.phone,''),'[^0-9]','','g')=contact) then
    reasons:=array_append(reasons,'shared_contact_requires_review'); end if;
  if new.firebase_uid is not null and exists(select 1 from public.profiles p
      where p.id<>new.id and p.firebase_uid=new.firebase_uid) then
    reasons:=array_append(reasons,'duplicate_identity_link'); end if;
  if cardinality(reasons)>0 then
    insert into trust_support.account_signals(profile_id,reasons) values(new.id,reasons)
      on conflict(profile_id) do update set reasons=excluded.reasons;
  else delete from trust_support.account_signals where profile_id=new.id; end if;
  return new;
end $$;
drop trigger if exists findipro_account_signals on public.profiles;
create trigger findipro_account_signals after insert or update of phone,firebase_uid on public.profiles
  for each row execute function trust_support.flag_account();

-- Keep the request decision and both profile representations consistent in the
-- same transaction. Existing caller authorization policies remain unchanged.
create or replace function trust_support.sync_verification() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
begin
  if tg_op='INSERT' and new.status<>'pending' then raise exception 'New verification requests must start pending'; end if;
  if tg_op='UPDATE' then
    if new.provider_id is distinct from old.provider_id then raise exception 'Verification ownership is immutable'; end if;
    if new.status is distinct from old.status and not(old.status='pending' and new.status in ('approved','rejected')) then
      raise exception 'Review only a pending request'; end if;
    if old.status<>'pending' and (new.id_front_url,new.id_back_url,new.business_doc_url,new.national_id_number,new.country_code,new.business_reviewed)
      is distinct from (old.id_front_url,old.id_back_url,old.business_doc_url,old.national_id_number,old.country_code,old.business_reviewed) then
      raise exception 'Reviewed evidence is immutable; submit a new request'; end if;
  end if;
  if new.status='approved' and nullif(trim(new.id_front_url),'') is null then raise exception 'Identity evidence is required'; end if;
  if new.status<>'approved' then new.business_reviewed:=false; end if;
  if new.business_reviewed and nullif(trim(new.business_doc_url),'') is null then raise exception 'Business evidence is required'; end if;
  if tg_op='INSERT' then new.reviewed_at:=null;
  elsif new.status is distinct from old.status then new.reviewed_at:=now(); end if;
  -- Serialize requests for a provider and reject stale moderator decisions.
  perform 1 from public.profiles where id=new.provider_id for update;
  if exists(select 1 from public.verification_requests v where v.provider_id=new.provider_id and v.id<>new.id
      and (v.created_at,v.id)>(new.created_at,new.id)) then
    raise exception 'Review the latest verification request'; end if;
  if not exists(select 1 from public.verification_requests v where v.provider_id=new.provider_id and v.id<>new.id
      and (v.created_at,v.id)>(new.created_at,new.id)) then
    update public.profiles set verification_status=new.status,verified=(new.status='approved'),is_verified=(new.status='approved') where id=new.provider_id;
    if not found then raise exception 'Provider profile is missing'; end if;
    update public.providers set verification_status=new.status,verified=(new.status='approved'),is_verified=(new.status='approved')
      where id=new.provider_id or user_id=new.provider_id;
  end if;
  return new;
end $$;
drop trigger if exists findipro_sync_verification on public.verification_requests;
create trigger findipro_sync_verification before insert or update on public.verification_requests
  for each row execute function trust_support.sync_verification();

create or replace function trust_support.guard_blocked_contact() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
begin
  if exists(select 1 from public.blocked_users b where
      (b.user_id=new.sender_id and b.blocked_user_id=new.receiver_id) or
      (b.user_id=new.receiver_id and b.blocked_user_id=new.sender_id)) then
    raise exception 'Messaging is unavailable between these accounts' using errcode='42501'; end if;
  return new;
end $$;
drop trigger if exists findipro_blocked_contact on public.messages;
create trigger findipro_blocked_contact before insert on public.messages for each row execute function trust_support.guard_blocked_contact();

create or replace function trust_support.validate_dispute() returns trigger
language plpgsql security definer set search_path=pg_catalog as $$
begin
  if new.report_kind='dispute' then
    if new.reporter_id is null or new.reported_user_id is null or new.reporter_id=new.reported_user_id or
        length(trim(coalesce(new.details,'')))<10 then raise exception 'A dispute requires participants and details'; end if;
    if num_nonnulls(new.job_id,new.booking_id,new.hire_request_id)<>1 then raise exception 'Select one shared service record'; end if;
    if not (
      exists(select 1 from public.jobs j join public.job_assignments a on a.job_id=j.id where j.id=new.job_id and
        ((j.customer_id=new.reporter_id and (a.provider_id=new.reported_user_id or a.technician_id=new.reported_user_id)) or
         (j.customer_id=new.reported_user_id and (a.provider_id=new.reporter_id or a.technician_id=new.reporter_id)))) or
      exists(select 1 from public.bookings b left join public.businesses z on z.id=b.business_id where b.id=new.booking_id and
        ((b.customer_id=new.reporter_id and coalesce(b.provider_id,z.owner_id)=new.reported_user_id) or
         (b.customer_id=new.reported_user_id and coalesce(b.provider_id,z.owner_id)=new.reporter_id))) or
      exists(select 1 from public.hire_requests h where h.id=new.hire_request_id and
        ((h.client_id=new.reporter_id and h.provider_id=new.reported_user_id) or
         (h.client_id=new.reported_user_id and h.provider_id=new.reporter_id)))
    ) then raise exception 'Disputes require a shared service record'; end if;
  end if;
  return new;
end $$;
drop trigger if exists findipro_validate_dispute on public.reports;
create trigger findipro_validate_dispute before insert or update of reporter_id,reported_user_id,report_kind,job_id,booking_id,hire_request_id
  on public.reports for each row execute function trust_support.validate_dispute();

-- Only aggregates are public. No IDs of customers, documents, messages, report
-- reasons, contact details or risk signals are returned by this endpoint.
create or replace function public.get_provider_trust(p_provider_id uuid) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog as $$
declare latest public.verification_requests; result jsonb; state text:='unverified';
begin
  if not exists(select 1 from public.profiles p where p.id=p_provider_id and p.role in ('provider','technician')
      and not coalesce(p.is_blocked,false)) then return null; end if;
  select * into latest from public.verification_requests v where v.provider_id=p_provider_id
    order by v.created_at desc,v.id desc limit 1;
  if found then
    state:=case when latest.status='approved' and nullif(trim(latest.id_front_url),'') is not null then 'approved'
      when latest.status in ('pending','rejected','suspended') then latest.status else 'unverified' end;
  end if;
  -- Source prefixes distinguish unrelated legacy records; explicit job links
  -- collapse mirrored records only if a real canonical job exists.
  with requests as (
    select 'job:'||j.id as key,j.status,j.created_at from public.jobs j
      where exists(select 1 from public.job_assignments a where a.job_id=j.id and (a.provider_id=p_provider_id or a.technician_id=p_provider_id))
    union all
    select coalesce('job:'||trust_support.canonical_job('booking',b.id,b.customer_id,p_provider_id),'booking:'||b.id),b.status,b.created_at
      from public.bookings b where b.provider_id=p_provider_id or (b.provider_id is null and exists(
        select 1 from public.businesses z where z.id=b.business_id and z.owner_id=p_provider_id))
    union all
    select coalesce('job:'||trust_support.canonical_job('hire',h.id,h.client_id,p_provider_id),'hire:'||h.id),h.status,h.created_at
      from public.hire_requests h where h.provider_id=p_provider_id
  ), grouped as (
    select key,bool_or(status='completed') and not bool_or(status in ('cancelled','canceled')) as completed,
      bool_or(status in ('accepted','confirmed','declined','rejected','in_progress','completed')) as answered,
      not bool_or(status in ('cancelled','canceled')) and bool_or((status in ('accepted','confirmed','declined','rejected','in_progress','completed') or created_at<=now()-interval '24 hours')) as eligible
      from requests group by key
  ), valid_reviews as (
    select r.rating from public.reviews r where r.provider_id=p_provider_id
      and not exists(select 1 from trust_support.review_claims c where c.customer_id=r.customer_id and
        ((c.source='job' and c.work_id=r.job_id) or (c.source='booking' and c.work_id=r.booking_id) or (c.source='hire' and c.work_id=r.hire_request_id) or (c.source='job' and (c.work_id=trust_support.canonical_job('booking',r.booking_id,r.customer_id,r.provider_id) or c.work_id=trust_support.canonical_job('hire',r.hire_request_id,r.customer_id,r.provider_id)))) and c.review_id<>r.id)
      and trust_support.review_eligible(r.customer_id,r.provider_id,r.job_id,r.booking_id,r.hire_request_id)
  ) select jsonb_build_object('completed_jobs',(select count(*) from grouped where completed),
      'eligible_requests',(select count(*) from grouped where eligible),
      'answered_requests',(select count(*) from grouped where eligible and answered),
      'completed_job_reviews',(select count(*) from valid_reviews),
      'completed_job_rating',(select round(avg(rating),1) from valid_reviews)) into result;
  return result||jsonb_build_object('identity_status',state,
    'business_credentials_reviewed',state='approved' and coalesce(latest.business_reviewed,false) and nullif(trim(latest.business_doc_url),'') is not null,
    'reviewed_at',latest.reviewed_at,'verification_country',latest.country_code);
end $$;
revoke all on function public.get_provider_trust(uuid) from public;
grant execute on function public.get_provider_trust(uuid) to anon,authenticated,service_role;

-- Caller-friendly read projection labels linkage explicitly, without exposing
-- completed-job records or customers' contact details to profile visitors.
create or replace function public.get_provider_review_evidence(p_provider_id uuid) returns setof jsonb
language sql stable security definer set search_path=pg_catalog as $$
  select jsonb_build_object('id',r.id,'customer_id',r.customer_id,'customer_name',p.full_name,
    'customer_photo_url',p.avatar_url,'job_id',r.job_id,'booking_id',r.booking_id,'hire_request_id',r.hire_request_id,
    'rating',r.rating,'comment',r.comment,'created_at',r.created_at,
    'completed_job_verified',trust_support.review_eligible(r.customer_id,r.provider_id,r.job_id,r.booking_id,r.hire_request_id))
  from public.reviews r left join public.profiles p on p.id=r.customer_id
  where r.provider_id=p_provider_id and exists(select 1 from public.profiles x where x.id=p_provider_id and not coalesce(x.is_blocked,false))
  order by r.created_at desc,r.id desc limit 100
$$;
revoke all on function public.get_provider_review_evidence(uuid) from public;
grant execute on function public.get_provider_review_evidence(uuid) to anon,authenticated,service_role;
revoke all on all functions in schema trust_support from public,anon,authenticated;
commit;

-- Returns metadata/counts only. Moderation leads are visible solely to trusted
-- SQL/service administrators; investigate context and allow correction/appeal.
select to_regprocedure('public.get_provider_trust(uuid)') is not null as trust_summary_ready,
  to_regprocedure('public.get_provider_review_evidence(uuid)') is not null as review_evidence_ready;
