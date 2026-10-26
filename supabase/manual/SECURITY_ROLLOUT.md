# Four-part security rollout: hosted Supabase

Status: **prepared SQL, not deployed or runtime-tested**. No local application,
database or test runner was started for this package. These files have not been
executed against the hosted project. They are separate from the older staged
files in `../migrations/`; do not mix the two approaches.

SQL can enforce record/file authorization and provide distributed counters.
It cannot configure Firebase token trust at the gateway, attach tokens to Flutter
requests, deploy Edge handlers, set provider secrets, or configure Supabase Auth
email rate limits. Successful SQL execution does not prove all four are complete.

## What can run now

`06_security_support.sql` installs isolated identity/ownership helpers, a private
reviewed-admin allowlist, a minimal request-context diagnostic, and a service-only
rate-limit RPC compatible with the prepared push handler. It does not activate
new policies or make any bucket private. It does not grant an existing account
admin authority automatically. The final permission checks should both be false.

The diagnostic returns booleans only, never tokens or profile identifiers.
In an actual signed-in marketplace request, both `firebase_claims_present` and
`unique_unblocked_profile` must be true. An unsigned request must return false.
Running this diagnostic in the SQL Editor does not test app identity.

## Prerequisites before activating record/file restrictions

1. Export/save the existing policies, grants, trigger definitions and relevant
   function definitions using files 00 and 05, and confirm a usable hosted backup.
   The function definitions have not yet been supplied for review. In particular,
   review the legacy profile upsert, admin helpers and review-stat triggers; do not
   assume their names imply safe authorization. Inventory 00 contains no bodies.
2. Enable the Firebase third-party identity integration in Supabase for
   `findipro-7fe13`. Set the fixed `role: authenticated` custom claim through a
   trusted Firebase administration path for existing and new Firebase accounts,
   then refresh their tokens. Do not expose a general custom-claim mutation API.
3. Send the Firebase ID token on marketplace database/storage/realtime requests.
   The current source only does this when `FINDIPRO_SECURE_BACKEND` is enabled.
   That flag also selects other staged APIs; turning it on alone is NOT a complete
   migration and is NOT an instruction to release the current build. Verify all
   selected RPCs and payloads against the hosted schema first. Keep email OTP's
   Supabase Auth session separate; never map Firebase ownership merely by email.
4. Inspect your actual admin account privately and insert its reviewed profile
   UUID into `findipro_security.administrators` using the example at the end of 06.
   The old `role=admin` / `is_admin=false` mismatch is not automatically changed.
5. Replace public-URL readers for documents/chat/quotations with authorized
   downloads or expiring signed URLs. Store durable references rather than
   expiring links. Upload new files under `<firebase UID>/<...>` or
   `<canonical profile UUID>/<...>`. The legacy quotation upload path lacks that
   ownership prefix and needs adaptation. Existing objects are not moved/deleted.
   Previously disclosed files cannot be made undisclosed; signed URLs/cached
   copies may also remain accessible until expiry/cache invalidation.
6. Provide reviewed server endpoints for quotation creation/financial updates,
   eligible reviews, cross-user notification insertion, and account deletion.
   The lockdown deliberately denies their untrusted client write paths; applying
   it before those replacements breaks those features. Profile/provider client
   writes must also stop submitting server-controlled trust or paid-plan fields.
   Preserve launch promotion through the entitlement rule, not client assertions
   of payment or verification. No real payment integration is included.
7. Replace direct public provider/profile browsing with a reviewed public
   projection endpoint. File 07 makes full account rows owner/admin readable;
   the old `get_marketplace_providers` and other unreviewed SECURITY DEFINER RPCs
   lose client execution. Public discovery needs its replacement deployed and
   tested first. Public service/business listing fields remain readable according
   to the active-state policies; confirm those field sets are intended to be public.

## Activation SQL: 07_activate_access_lockdown.sql

**Not ready to run against the current release.** The default `no` gate causes an
exception and rollback. Only change it to `yes` after the prerequisites are
verified against the coordinated replacement client/backend. This gate is an
operator acknowledgement, not automatic proof of identity or compatibility.

The transaction installs owner/participant rules across the 29 supplied tables,
restricts admin/trust/entitlement mutations, limits message updates to recipient
read state, and prevents ownership transfer. Payment/subscription mutation is
restricted to reviewed admin/service paths. Quotation and review writes require
reviewed server paths. Existing rows, primary keys and objects remain intact.
Legacy privileged public RPCs lose client execute permission; functions and
their existing trigger attachments are not deleted.

It makes the three sensitive buckets private and adds restrictive storage guards
so broad legacy permissive policies cannot override ownership. Documents are
owner/reviewed-admin readable. Quote/chat counterparties can read only files
referenced by their actual participant records. Public avatars/portfolio stay
public; other file reads/writes require ownership or reviewed administration.
No storage.objects rows are directly changed. URL encodings/legacy paths need
real hosted compatibility checks before activation.

This is access hardening, not the atomic-booking migration or a completed
quotation/deletion implementation. It does not synchronize linked request tables
or retrofit missing backend endpoints. The preflight also stops on public views
until their security behavior has been reviewed explicitly. Unexpected schema
changes or privilege errors roll back the transaction; do not bypass the checks.

## Email/push protection: configuration and deployment, not SQL alone

The SQL counter only works when a deployed handler calls it after verifying
identity, before dispatch. It is service-only so callers cannot reset counters.

The prepared `supabase/functions/send-push-notification/index.ts` validates
Firebase signatures/project/expiry, derives recipients from persisted events,
reads device tokens server-side and calls this counter. Its legacy request
payload differs from the secure client path, and its current hire-event lookup
uses `bookings`; the live schema also has `hire_requests` and `jobs`. Resolve and
test those compatibility cases before replacing the deployed function. Verify
admin notification authority against the reviewed allowlist, not just a legacy
role string. Do not deploy it as proof that these outstanding checks are finished.

Deploy manual-JWT handlers only with their signature verification intact; a
disabled gateway JWT check is not authorization. Set Firebase service-account
credentials exclusively in Supabase function secrets, never SQL, app source or
client payloads. Direct FCM token routing from callers must remain disabled.

The current email OTP source uses native Supabase Auth. Keep it there. Review its
email-send/verification limits and CAPTCHA settings in Supabase Auth configuration.
The retired custom `send-otp-email` function should be disabled or deployed as a
non-sending response once supported clients no longer call it. The SQL counter
does not change native Auth rate limits and cannot disable a deployed function.

## Hosted verification before release

Run `08_verify_lockdown.sql`. Sensitive buckets should be private, the four
restrictive storage guards should exist, the rate counter must deny app execution,
and unexpected unrestricted policies/privileged RPCs must be investigated.

Use two ordinary accounts and one reviewed administrator against the hosted
backend. Confirm each can read/update its own permitted records but cannot read
another user's private profile, messages, tokens, verification documents or
transactions. Confirm real message/chat/booking/quote flows, recipient read-state,
public discovery, admin verification and signed private-file previews still work.
Verify spoofed UIDs, forged/expired tokens, unrelated file paths, badge/admin/paid
entitlement edits and invalid state changes fail. Attempt direct counter access
and notification routing forgery; exercise handler limits without sending real
bulk email/push. Use controlled test accounts; do not modify real users' records.

Changing access is necessary for security. UI layout can stay unchanged; zero
backend/client behavior changes is incompatible with closing unrestricted access.

## Recovery

Test on a hosted staging project first. If activation fails before COMMIT, the
transaction rolls back. If it commits but app compatibility fails, use a reviewed
forward repair or restore the exact saved policies/grants/visibility/trigger state.
Reopening old public policies restores the original exposure; it is not a safe
generic rollback. Public downloads already made cannot be revoked by SQL.

Sources: [Firebase integration](https://supabase.com/docs/guides/auth/third-party/firebase-auth),
[Edge authentication](https://supabase.com/docs/guides/functions/auth),
[Auth rate limits](https://supabase.com/docs/guides/auth/rate-limits),
[restrictive policies](https://www.postgresql.org/docs/17/sql-createpolicy.html),
[private buckets](https://supabase.com/docs/guides/storage/buckets/fundamentals).
