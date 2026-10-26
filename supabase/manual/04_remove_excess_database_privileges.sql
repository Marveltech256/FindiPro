-- FINDIPRO: based on the metadata supplied 2026-10-15 (PostgreSQL 17.6).
-- Run in the hosted Supabase SQL Editor after saving inventory 00.
-- Removes DDL/bulk privileges that ordinary app requests do not need.
-- Does NOT change SELECT/INSERT/UPDATE/DELETE grants, RLS, files, or user data.
-- This is limited hardening, NOT a fix for the existing open row policies.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do $privileges$
declare t record; r text;
begin
  for t in select c.relname from pg_class c
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('r','p')
  loop
    execute format('revoke truncate, references, trigger on table public.%I from public, anon, authenticated',t.relname);
    foreach r in array array['anon','authenticated'] loop
      if has_table_privilege(r,format('public.%I',t.relname),'TRUNCATE')
        or has_table_privilege(r,format('public.%I',t.relname),'REFERENCES')
        or has_table_privilege(r,format('public.%I',t.relname),'TRIGGER') then
        raise exception 'Role % still inherits excess privileges on %. Transaction rolled back; inspect role memberships.',r,t.relname;
      end if;
    end loop;
  end loop;
end
$privileges$;

-- App clients need schema USAGE, not CREATE. Existing functions/triggers remain.
revoke create on schema public from public,anon,authenticated;

-- Scope: future public tables made by the role executing this script only.
-- Existing table grants are handled above. Other creator roles require review.
alter default privileges in schema public
  revoke truncate,references,trigger on tables from public,anon,authenticated;

commit;

-- Expected: ZERO rows. Checks effective privileges, including inheritance.
select c.relname as table_name,r.role_name,
  has_table_privilege(r.role_name,c.oid,'TRUNCATE') as can_truncate,
  has_table_privilege(r.role_name,c.oid,'REFERENCES') as can_reference,
  has_table_privilege(r.role_name,c.oid,'TRIGGER') as can_create_trigger
from pg_class c join pg_namespace n on n.oid=c.relnamespace
cross join (values ('anon'),('authenticated')) r(role_name)
where n.nspname='public' and c.relkind in ('r','p') and (
  has_table_privilege(r.role_name,c.oid,'TRUNCATE')
  or has_table_privilege(r.role_name,c.oid,'REFERENCES')
  or has_table_privilege(r.role_name,c.oid,'TRIGGER'))
order by c.relname,r.role_name;

-- Expected: both false.
select has_schema_privilege('anon','public','CREATE') as anon_can_create,
  has_schema_privilege('authenticated','public','CREATE') as authenticated_can_create;

-- No blanket rollback grant is supplied: regranting these privileges to app
-- roles recreates the risk. If a trusted migration tool needs DDL privileges,
-- use its dedicated backend role rather than anon/authenticated.
