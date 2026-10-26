-- Run after 11_admin_provider_creation.sql. No existing user or policy changes.
begin;
set local lock_timeout='3s';
create table if not exists provider_admin.invitations (
  command_id uuid not null references provider_admin.creations(command_id),
  -- Historical channel values are retained; the RPC authorizes email only.
  channel text not null check(channel in ('email','sms')),
  status text not null check(status in ('pending','submitted','failed','not_configured','unknown')),
  attempt_id uuid,
  attempts integer not null default 0,
  window_start timestamptz not null default now(),
  claimed_at timestamptz,
  updated_at timestamptz not null default now(),
  provider_message_id text,
  primary key(command_id,channel)
);
revoke all on provider_admin.invitations from public,anon,authenticated;

create or replace function public.admin_provider_invitation(
  p_subject text,p_command uuid,p_channel text,p_action text,
  p_attempt uuid default null,p_status text default null,p_message_id text default null
) returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid; creation provider_admin.creations; invitation provider_admin.invitations;
begin
  if coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb->>'role'
    is distinct from 'service_role' then
    raise exception 'Service role required' using errcode='42501'; end if;
  select p.id into actor from public.profiles p
    join provider_admin.administrators a on a.profile_id=p.id
    where p.firebase_uid=p_subject and p.role='admin' and not coalesce(p.is_blocked,false)
      and (select count(*) from public.profiles u where u.firebase_uid=p_subject)=1;
  if actor is null then raise exception 'Administrator access required' using errcode='42501'; end if;
  if p_channel is distinct from 'email' or p_action is null or p_action not in ('claim','finish') then
    raise exception 'Invalid invitation action' using errcode='22023'; end if;
  select * into creation from provider_admin.creations where command_id=p_command;
  if not found or creation.administrator_id<>actor or creation.status<>'active' then
    raise exception 'Active creation owned by administrator required' using errcode='42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('provider-invite:'||p_command::text||':'||p_channel,0));
  select * into invitation from provider_admin.invitations
    where command_id=p_command and channel=p_channel for update;
  if p_action='finish' then
    if not found or p_attempt is distinct from invitation.attempt_id or p_status is null
      or p_status not in ('submitted','failed','not_configured','unknown') then
      raise exception 'Invalid invitation completion' using errcode='22023'; end if;
    if invitation.status='pending' then
      update provider_admin.invitations set status=p_status,
        provider_message_id=left(p_message_id,200),updated_at=now()
        where command_id=p_command and channel=p_channel returning * into invitation;
    end if;
    return jsonb_build_object('status',invitation.status);
  end if;
  if found and invitation.status='pending' and invitation.claimed_at<now()-interval '5 minutes' then
    -- A worker might have sent a message before losing its response. Never
    -- automatically duplicate an uncertain delivery.
    update provider_admin.invitations set status='unknown',updated_at=now()
      where command_id=p_command and channel=p_channel returning * into invitation;
  end if;
  if invitation.status in ('pending','submitted','unknown') then
    return jsonb_build_object('send',false,'status',invitation.status);
  end if;
  if invitation.window_start>now()-interval '1 hour' and invitation.attempts>=5 then
    return jsonb_build_object('send',false,'status','rate_limited'); end if;
  insert into provider_admin.invitations(command_id,channel,status,attempt_id,attempts,claimed_at)
    values(p_command,p_channel,'pending',gen_random_uuid(),1,now())
    on conflict(command_id,channel) do update set
      status='pending',attempt_id=gen_random_uuid(),claimed_at=now(),updated_at=now(),
      attempts=case when provider_admin.invitations.window_start<now()-interval '1 hour'
        then 1 else provider_admin.invitations.attempts+1 end,
      window_start=case when provider_admin.invitations.window_start<now()-interval '1 hour'
        then now() else provider_admin.invitations.window_start end,
      provider_message_id=null
    returning * into invitation;
  return jsonb_build_object('send',true,'status','pending','attempt',invitation.attempt_id,
    'name',creation.data->>'name','email',creation.data->>'email');
end $$;
revoke all on function public.admin_provider_invitation(text,uuid,text,text,uuid,text,text)
  from public,anon,authenticated;
grant execute on function public.admin_provider_invitation(text,uuid,text,text,uuid,text,text) to service_role;
commit;
