# FindiPro hosted database hardening

Run these files in the Supabase SQL Editor for project `jfrwwjwowjuxxvxlgaib`.
No local Supabase instance, database or app server is needed. These scripts have
not been executed against the hosted database or tested locally in this change.

For the requested four-part security package, see `SECURITY_ROLLOUT.md`.
`06_security_support.sql` prepares isolated helpers and backend rate counters.
`07_activate_access_lockdown.sql` is a guarded coordinated-release script, **not
ready for the current app release**; it changes access and requires compatible
identity/file/server flows. `08_verify_lockdown.sql` checks deployed metadata.
SQL alone cannot deploy Firebase integration or email/push handlers.

## Run order

1. Run `00_security_inventory.sql` and save the result. It reads metadata only:
   tables, columns/defaults, policies, client grants, function permissions,
   triggers, constraints, indexes and bucket visibility. It excludes user rows,
   tokens and function bodies. Share this result for a schema-specific policy fix;
   review any custom defaults/policy literals for sensitive values before sharing.
2. Run `01_safer_verification_defaults.sql` to stop omitted badge/admin values
   from defaulting to true. Existing rows, paid plans and launch promotions remain
   unchanged. Explicit client values still require protected-field enforcement.
   If a lock/type error occurs the transaction rolls back; do not bypass it.
3. Run `02_generate_performance_indexes.sql`. This only returns proposed SQL.
   Review the active query paths, then execute chosen `create_sql` statements
   individually in separate queries. Save their `rollback_sql`. Concurrent builds
   consume database resources; do not start every index build together.
4. Optionally run `03_retire_custom_email_otp_table.sql` after confirming older
   app versions no longer depend on custom OTP records. Native Supabase Auth email
   OTP is unaffected. This closes direct client access, not indirect RPC/view access.
5. Rerun `00` and compare the result. SQL Editor runs with privileged access;
   seeing data there does not prove app-user isolation.

## Security work that needs the inventory first

### Follow-up to the inventory supplied on 2026-10-15

The supplied snapshot contains 122 policies, including unconditional access to
private tables, plus client `TRUNCATE`, `REFERENCES` and `TRIGGER` grants on 29
public tables (58 grants per privilege across the two app roles). RLS does not
restrict TRUNCATE. `documents`, `chat_attachments` and `quotations` are public
buckets; the inventory is not evidence that their contents are private.

Run `04_remove_excess_database_privileges.sql` next. It removes unnecessary
bulk/DDL privileges without changing ordinary CRUD grants, table policies or
storage visibility. Its final queries should show zero excess table privileges
and false for both schema CREATE checks.

Then run `05_review_privileged_functions.sql`. The inventory identifies 18
functions but omits their bodies, including the security-definer
`upsert_profile_safe` callable by both app roles. Review/redact embedded secrets
before sharing this follow-up output. Stored admin markers are reported only as
counts; they are not automatically trusted. No account rows are returned.
The updated file returns definitions and identity counts together in a single
`privileged_function_review` result. Run the whole file and export/copy that
result; there is no need to select a query manually.

The earlier inventory predates the reported defaults/OTP changes. The supplied
follow-up confirms seven boolean defaults are false and both roles lack direct
SELECT on `email_otps`. Index-generator output lists proposals only; it does not
prove any indexes have been created.

Owner-only RLS still requires a coordinated identity rollout. The current source
attaches Firebase tokens only when `FINDIPRO_SECURE_BACKEND` is enabled; default
builds leave it disabled. Simply replacing open policies now can stop existing
marketplace requests. SQL alone cannot fix missing identity tokens in requests.
Function bodies must also be reviewed so an old privileged RPC cannot bypass
new policies. Changing bucket visibility alone is insufficient while broad
storage SELECT policies remain, and old public document previews must move to
authorized downloads or signed URLs before that coordinated change.

References: [PostgreSQL RLS and TRUNCATE](https://www.postgresql.org/docs/17/ddl-rowsecurity.html),
[Supabase public/private buckets](https://supabase.com/docs/guides/storage/buckets/fundamentals).

The existing app uses Firebase for marketplace sign-in and Supabase Auth for
email OTP. A Supabase connection or successful email verification does not by
itself establish the Firebase user's identity on database requests. Confirm the
configured third-party identity provider and the token actually attached to the
app's requests before installing owner-only policies. Otherwise legitimate users
may lose access.

The inventory is needed to replace broad permissive RLS policies, prevent clients
from granting themselves verification/admin/subscription privileges, restrict
private file access, and protect bookings/quotation transitions. Identity must be
derived from a verified token, never a caller-supplied UID or email. Existing admin
accounts must also be reviewed before trusting stored admin flags.

The staged scripts in `../migrations/` are a separate, unfinished coordinated
backend/app rollout. **Do not run them as this manual package.** They depend on
new RPCs, functions and client activation. Likewise, do not rerun the old root
`findipro_master_production_schema.sql`, `supabase_security_rls.sql`, or
`supabase_fix_privilege_escalation_and_permissions.sql` as hardening: they contain
broad grants, permissive policies or unsafe trust defaults that can undo protections.

This package does not deploy functions, change UI, implement payments, delete
account data, move files between buckets, or claim the live project is secure.
Email/push abuse limits, Firebase configuration and full account deletion also
require backend configuration/function changes beyond SQL.

## Rollback

Defaults: restore the exact original default expressions saved by `00`; use
`DROP DEFAULT` if the original default was null. Indexes: execute only the saved
rollback statements for indexes actually created by this package. Legacy OTP:
restore its original grants and RLS state from the inventory if a supported
client still depends on it; avoid blanket `GRANT ALL` as a rollback shortcut.

References: [Supabase Firebase integration](https://supabase.com/docs/guides/auth/third-party/firebase-auth),
[Supabase RLS](https://supabase.com/docs/guides/database/postgres/row-level-security),
[PostgreSQL concurrent indexes](https://www.postgresql.org/docs/current/sql-createindex.html).

## Optional managed-work release

`10_work_management.sql` is a separate additive feature release, not part of
the earlier security inventory package. Read
[the rollout guide](../../docs/work-management-rollout.md) before applying it.
It requires the authenticated `marketplace-workflow` function and a coordinated
client release. Its client flag defaults off. It does not activate script 07,
repair legacy permissive policies or change payments.
