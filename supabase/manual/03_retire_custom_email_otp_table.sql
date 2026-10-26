-- OPTIONAL: only run after confirming every supported app version uses native
-- Supabase Auth email OTP. Current source does; older clients may not.
-- Does not touch auth.users, Supabase Auth email settings, passwords or sessions.
-- Revokes client access to the legacy public.email_otps table. No rows deleted.
-- Keep the grants/policies from 00 if rollback is needed.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';
do $retire$
begin
  if to_regclass('public.email_otps') is null then
    raise notice 'No public.email_otps table; nothing to retire.';
    return;
  end if;
  alter table public.email_otps enable row level security;
  revoke all privileges on table public.email_otps from public,anon,authenticated;
  grant select,insert,update,delete on table public.email_otps to service_role;
  raise notice 'Legacy email_otps client access revoked; native Supabase Auth unchanged.';
end
$retire$;
commit;

-- Must return false for both direct table-access checks.
select case when to_regclass('public.email_otps') is not null then
  has_table_privilege('anon','public.email_otps','select') end as anon_can_read,
  case when to_regclass('public.email_otps') is not null then
  has_table_privilege('authenticated','public.email_otps','select') end as authenticated_can_read;
-- False here does not audit security-definer functions or exposed views that
-- could provide indirect access. Those entry points require inventory review.
