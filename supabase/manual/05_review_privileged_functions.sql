-- READ ONLY: run in hosted Supabase SQL Editor, no local database needed.
-- The first inventory lists names/grants, but not function logic. RLS can be
-- bypassed by SECURITY DEFINER functions, so their bodies must be reviewed.
-- Inspect results before sharing: custom function bodies can contain embedded
-- secrets. Redact literal passwords/tokens/keys, not the authorization logic.
-- Run this WHOLE file. It returns ONE combined result so the SQL Editor does
-- not hide the function definitions behind a later profile-count result.
begin transaction read only;
set local statement_timeout = '30s';

select jsonb_pretty(jsonb_build_object(
  'functions', (select coalesce(jsonb_agg(to_jsonb(f)), '[]') from (
    select n.nspname as schema_name,p.proname as function_name,
      pg_get_function_identity_arguments(p.oid) as arguments,
      pg_get_functiondef(p.oid) as definition
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.prokind='f'
      and p.proname=any(array[
        'findipro_current_profile_id','upsert_profile_safe','get_marketplace_providers',
        'is_admin','is_business_owner','is_job_customer','is_job_technician_or_provider',
        'can_review_job','prevent_profile_privilege_escalation',
        'prevent_provider_privilege_escalation','protect_provider_sensitive_fields',
        'protect_provider_subscription_fields','update_provider_review_stats',
        'refresh_provider_review_stats','refresh_provider_review_stats_trigger',
        'update_updated_at'])
    order by p.proname,p.oid
  ) f),
  'public_views', (select coalesce(jsonb_agg(to_jsonb(v)), '[]') from (
    select c.relname as view_name,c.relkind,c.reloptions,
      pg_get_viewdef(c.oid,true) as definition
    from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('v','m') order by c.relname
  ) v),
  'role_memberships', (select coalesce(jsonb_agg(to_jsonb(m)), '[]') from (
    select member_role.rolname as member_role,parent_role.rolname as granted_role
    from pg_auth_members m join pg_roles member_role on member_role.oid=m.member
    join pg_roles parent_role on parent_role.oid=m.roleid
    where member_role.rolname in ('anon','authenticated','authenticator')
    order by member_role.rolname,parent_role.rolname
  ) m),
  'default_grants', (select coalesce(jsonb_agg(to_jsonb(d)), '[]') from (
    select owner_role.rolname as creator_role,coalesce(n.nspname,'all schemas') as schema_name,
      a.defaclobjtype as object_type,
      case when x.grantee=0 then 'PUBLIC' else pg_get_userbyid(x.grantee) end as grantee,
      x.privilege_type
    from pg_default_acl a join pg_roles owner_role on owner_role.oid=a.defaclrole
    left join pg_namespace n on n.oid=a.defaclnamespace
    cross join lateral aclexplode(a.defaclacl) x
    where (n.nspname='public' or a.defaclnamespace=0)
      and (x.grantee=0 or pg_get_userbyid(x.grantee) in ('anon','authenticated'))
    order by owner_role.rolname,a.defaclobjtype,x.grantee,x.privilege_type
  ) d),
  -- Only aggregate counts; no identifiers, emails, tokens or account rows.
  'identity_summary', (select to_jsonb(s) from (
    select count(*) as profile_count,
      count(*) filter(where firebase_uid is null or btrim(firebase_uid)='') as missing_firebase_link,
      (select count(*) from (
        select firebase_uid from public.profiles
        where firebase_uid is not null and btrim(firebase_uid)<>''
        group by firebase_uid having count(*)>1
      ) duplicates) as duplicate_firebase_identity_groups,
      count(*) filter(where role='admin') as stored_admin_role_count,
      count(*) filter(where coalesce(is_admin,false)) as stored_admin_flag_count,
      count(*) filter(where coalesce(is_admin,false) is distinct from (role='admin')) as inconsistent_admin_markers
    from public.profiles
  ) s)
)) as privileged_function_review;

commit;
