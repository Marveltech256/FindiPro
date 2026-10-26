-- FINDIPRO: hosted SQL Editor; run after saving 00_security_inventory.sql output.
-- Only changes defaults for FUTURE inserts that omit these fields.
-- Does not change any existing user's badge, approval, subscription or data.
-- This does NOT prevent a client explicitly sending verified=true; RLS and
-- protected-field enforcement still need the live inventory and identity check.
begin;
set local lock_timeout = '3s';
set local statement_timeout = '30s';

do $hardening$
declare r record; existing_type text;
begin
  -- Validate all present columns before altering any default.
  for r in select * from (values
    ('profiles','verified','boolean','false'),
    ('profiles','is_verified','boolean','false'),
    ('profiles','is_admin','boolean','false'),
    ('providers','verified','boolean','false'),
    ('providers','is_verified','boolean','false'),
    ('providers','is_admin','boolean','false'),
    ('businesses','is_verified','boolean','false')
  ) as wanted(table_name,column_name,expected_type,default_sql) loop
    select data_type into existing_type from information_schema.columns
      where table_schema='public' and table_name=r.table_name and column_name=r.column_name;
    if existing_type is null then
      raise notice 'Skipped missing %.%',r.table_name,r.column_name;
    elsif existing_type<>r.expected_type then
      raise exception 'Unexpected type on %.%: %. No defaults changed.',r.table_name,r.column_name,existing_type;
    else
      execute format('alter table public.%I alter column %I set default %s',
        r.table_name,r.column_name,r.default_sql);
      raise notice 'Default %.% = %',r.table_name,r.column_name,r.default_sql;
    end if;
  end loop;
end
$hardening$;

commit;

-- Verification: only boolean defaults listed above should have changed.
select table_name,column_name,column_default from information_schema.columns
where table_schema='public' and table_name in ('profiles','providers','businesses')
  and column_name in ('verified','is_verified','is_admin')
order by table_name,column_name;

-- Rollback, if needed: use the exact original column_default values from 00.
-- Example syntax only (replace with the saved value):
-- ALTER TABLE public.profiles ALTER COLUMN verified SET DEFAULT <saved_default>;
-- If column_default was NULL, use ALTER COLUMN verified DROP DEFAULT instead.
