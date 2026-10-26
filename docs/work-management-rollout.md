# Jobs, quotations and country operations

## Status

Source implementation and automated validation are complete for this release package. No hosted SQL was applied, no function deployed and no app/server started. Payments, subscriptions processing, wallet and escrow are unchanged. The earlier global authorization/storage lockdown remains paused.

The client defaults to `FINDIPRO_WORKFLOWS=false`. New managed jobs, private evidence, bilateral scheduling, cases, working hours, country operations and public paginated discovery require the coordinated release below. They are not active in the currently deployed app merely because these files exist.

## Improvements available without the new backend

- Saved English, French, Portuguese and Swahili selection, Flutter locale delegates, navigation/category/workflow copy and localized notification templates. Remaining older screens fall back to English; this is not a claim that every screen is translated. Native-speaker review remains necessary.
- Country-aware phone syntax normalization, address hints and date/currency display. These do not verify phone ownership, provide a complete telecom numbering registry or convert currencies.
- Account/provider-scoped request drafts with stable request IDs, retained photo copies and explicit unconfirmed retries. Drafts expire after seven days. No background mutation queue sends requests automatically.
- Legacy stable-ID booking retries preserve the original row and reject changed content. Legacy multi-table creation remains non-atomic; atomic creation requires the new API.
- Quotation validation, ownership checks, cents-preserving prices, explicit same-currency comparison and refreshable lists.
- Recent-search caching, debounced search analytics, fewer repeated review reads and provider estimates grouped by currency. Estimated job budgets are not receipts or income.

## Hosted release package

1. Review and back up the deployed schema and grants. Test this additive script against a hosted staging project matching the real schema first: `supabase/manual/10_work_management.sql`. It adds a private support schema, service-only RPCs, managed-row guards and a new private `job-evidence` bucket. An incompatible existing bucket with that name stops the transaction. Existing storage buckets and legacy table policies are not replaced.
2. Explicitly enroll each reviewed operator by their canonical profile UUID, through the SQL Editor:

   ```sql
   -- Replace only after independently reviewing this account.
   insert into marketplace_support.administrators(profile_id)
   values ('REVIEWED-PROFILE-UUID'::uuid)
   on conflict do nothing;
   ```

   Stored `role` and `is_admin` values do not auto-enroll administrators.
3. Deploy `supabase/functions/marketplace-workflow` to the existing hosted Supabase project. Confirm server-side `FIREBASE_PROJECT_ID`, `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY`. Never put service credentials in Flutter. The function verifies the Firebase signature, issuer, audience and expiry and binds the canonical profile to its Firebase subject. Its `verify_jwt=false` config permits Firebase tokens to reach this explicit verification; it does not make requests anonymous.
4. Test customer, provider and allowlisted admin accounts before building with `--dart-define=FINDIPRO_WORKFLOWS=true`. Do not enable the separate old `FINDIPRO_SECURE_BACKEND` rollout. Coordinate customer/provider releases: old clients cannot manage new jobs through their legacy status controls.
5. Complete the device and cross-account acceptance checks below before production rollout. Source tests do not establish that hosted legacy grants, policies or privileged functions are safe.

## Behavior and boundaries

Managed requests create the job, assignment, metadata and in-app notification in one transaction. A command UUID and exact payload make retries return the original result. Ambiguous network failures retain the original command; rejected validation permits correction. Customer preferred time and notes are retained as preferences, not an agreed schedule.

Providers prepare labor/material/service lines, duration and terms. The server recomputes totals and enforces decisions by the customer. Accepting a standalone quotation does not silently book work: the customer explicitly books its agreed scope once. There is no payment, invoice settlement, refund execution or new push-delivery pipeline; existing quotation/invoice presentation is retained.

Both parties must agree a schedule before work starts. The server checks provider appointment overlaps, records proposals and decisions, and prevents terminal jobs from restarting. Working hours are stored in the provider's editable IANA timezone; schedule displays use the device timezone. Saved hours are planning information, not a complete calendar recurrence/holiday engine. Spanning-midnight shifts require separate day entries. Country defaults must be reviewed for countries with multiple timezones.

Participants can submit service/fraud cases with private evidence and track case status. Reviewed operators can investigate and resolve with notes. Repeated reported accounts and rule-based trust signals are review leads, not proof of fraud or automatic penalties. Case management does not implement a legal refund policy.

Country controls cover the new API and discovery, with country/city activity from managed jobs over the last 90 days, latest case/quotation queues and the existing verification workflow. They do not gate old direct-writing clients. Existing legacy permissive policies and unreviewed SECURITY DEFINER functions remain a separate security dependency. New managed-row guards do not replace that review. Payment reconciliation, revenue reports and payment support are deferred.

New discovery returns a bounded public projection with country, radius and normalized named-area filtering. Customer coordinates are not persisted in its cache. Public provider snapshots retain at most 100 results; recent work snapshots retain 50. Cache age is at most 24 hours and cached work is read-only. Block-list lookup failures fail closed. Explicit country pauses do not fall back to old cached results.

Drafts and snapshots use application-private local storage, without additional encryption. They are scoped to the account, retained across sign-out for later draft recovery, and cleared for that account during deletion. Retained gallery copies are separate from originals. Account-session checks protect the new workflows; this is not a blanket audit of every older screen/dialog. Evidence uses short-lived signed reads; refresh after expiry. Large histories and older quotation/case queues need further pagination beyond the bounded views in this release.

Deletion first removes owned new-bucket files, then purges the actor's new workflow contributions and proceeds through the existing account-deletion flow. Recent reauthentication is required. Deletion is retryable; it cannot atomically span storage, Firebase and Postgres. Other participants' contributions remain. Verify the entire hosted deletion path before promising full erasure.

## Validation and acceptance

Automated checks cover drafts, photo retention, locale choice, formatting, quotation validation and ownership, deterministic legacy retries, public discovery, SQL atomicity/idempotency, transitions, schedule agreement/overlaps, private cases, admin allowlists, managed-row/storage guards, verified JWTs and deletion freshness. Embedded PostgreSQL fixtures are representative schemas; they are not the deployed database.

Before launch, test on devices and hosted staging:

- Create with photos, deny gallery access, lose connectivity before/after submission, retry the same request and confirm one job and one notification.
- Switch accounts with a draft, open quotation, work page and modal dialog; confirm private content and pending actions do not cross accounts.
- Move countries, use named neighborhoods/rural areas, pause a country and confirm discovery does not show another country's providers.
- Send/revise/compare quotations; reject forged totals, expired decisions and another user's actions; book an accepted standalone quote once.
- Agree/reschedule across timezones, reject overlapping appointments, cancel before work and open/resolve a service case after work starts.
- Check four languages, large text, screen readers, offline indicators, photo signing expiry and real low-data devices.
- Reauthenticate and delete an account with drafts/evidence/cases; verify retries and cleanup across all hosted systems.

References: [Flutter localization](https://docs.flutter.dev/ui/internationalization), [Supabase signed uploads](https://supabase.com/docs/reference/javascript/file-buckets-uploadtosignedurl).
