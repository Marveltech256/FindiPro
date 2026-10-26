# Trust, identity and reputation phase

## Scope and current deployment status

This phase extends the existing provider profile and menus, verification form,
review flow and admin dialogs. It preserves the subscription product IDs, prices,
launch promotion and payment behavior. The only new customer-facing section is
the approved compact trust card; report/block/dispute actions use the existing menu.

Source changes and isolated tests are complete. Nothing in hosted Supabase,
Firebase, storage buckets or database policies was deployed or activated.
`supabase/manual/09_trust_reputation.sql` is a separate, additive hosted change.
It is **not** a replacement for authorization. Existing permissive RLS and
unverified request identity mean a modified client can still impersonate other
participants, alter work evidence or approve verification. Full tamper resistance
requires the separately paused identity/admin/RLS work. Do not activate script 07
as part of this phase.

## Evidence displayed

- Approved, pending, unverified, rejected, suspended and unavailable are distinct.
  Explicit pending/rejected states override stale verified booleans. A paid plan
  cannot grant identity approval through the plan editor.
- The public trust card reads `get_provider_trust`; it does not fetch another
  customer's jobs. RPC failure means unknown, never an invented zero or badge.
- Identity approval requires an approved latest request with identity evidence.
  Business credentials have a separate explicit reviewer confirmation and require
  an uploaded document. Identity review does not certify professional licensing.
- Completed-job counts include recorded completed services. Matching job,
  booking and hire mirrors share one count only where customer and assignment
  evidence establish a canonical job. Cancellation on a mirror excludes that
  request from the response denominator. Counts reflect database records, not
  independently confirmed real-world completion.
- Response rate is a **recorded decision rate**, not chat response speed. Accepted,
  confirmed, declined, rejected, in-progress and completed requests count as
  answered. New unanswered requests receive 24 hours before entering the
  denominator. Cancelled requests are excluded. The card shows the sample size;
  zero or inconsistent denominators show insufficient evidence.
- Completed-job rating/count excludes unlinked legacy reviews and duplicate
  claims. Legacy reviews remain visible and are explicitly labelled when their
  job link is unconfirmed. The existing all-review headline remains separate.

## Reviews, contact and moderation

New reviews require the signed-in customer, a persisted completed job/booking/hire
request, the correct provider or business owner and a valid 1-5 rating. Self
reviews and changing review ownership/work links are rejected. Different completed
services may each receive a review. SQL unique claims also cover duplicate mirror
submissions; existing reviews are retained, not rewritten or deleted. New review
creation time comes from the database after script 09 is applied.

Blocking uses the existing unique user pair. Either direction prevents messaging
and profile contact actions, and blocked providers are removed from discovery.
Lookup failure cannot silently allow contact. Blocking does not erase history or
prevent reporting an issue. Removing your block does not remove the other party's
block. Server message rejection is part of script 09; the existing paused access
policies must eventually allow a minimal reverse-block check without publishing
other users' block lists.

Disputes must name one shared persisted service record and include a description.
Abuse reports remain available without a service record. Failed submissions keep
the sheet open for retry. Existing admin reports can be investigated, resolved or
dismissed with notes. Compare-and-update checks prevent stale decisions from
silently overwriting a changed report. Moderation actions are human decisions.

The SQL records repeated review text, unusual review volume, shared contact
numbers and duplicate Firebase links in a private `trust_support` schema.
These are **review leads, not proof of fake accounts or misconduct**. No automatic
ban, public accusation or rating penalty is applied. Signals are currently reviewed
by trusted SQL/service administrators, not exposed to mobile clients. Existing
records are not retrospectively scanned for every signal, and shared family or
business contact numbers can be legitimate. This is basic rule-based screening,
not external identity verification or a fraud detection service.

## Country policy and document handling

`VerificationRequirements` uses the saved provider service country, independent of
travel/IP location. Uganda and Kenya have country-labelled identity guidance;
other countries use a generic government identity/passport policy. Business or
professional credentials are reviewed separately where appropriate. These are
configurable FindiPro product rules, **not researched country-specific legal or
licensing requirements**. Other countries and regulated categories need reviewed
requirements before launch.

The old unverified claim that documents are privately encrypted was removed.
Bucket visibility and document-reader migration remain paused; this phase does
not make existing identity documents private. Do not treat the trust UI as
confirmation of storage security.

## Hosted activation and remaining acceptance checks

1. Review script 09 against the current hosted inventory and existing trigger
   bodies. Save the schema and recovery point before applying a hosted change.
   The script was tested on representative fixture schemas, not your live project.
2. Script 09 adds hire-request review links, dispute metadata and verification
   metadata; private claims/moderation tables; relationship/duplicate checks;
   verification-state synchronization; blocked-message rejection; and two public
   evidence RPCs. It retains existing RLS and auth/storage settings. If a schema
   assumption or lock timeout fails, the transaction rolls back. It is rerunnable.
3. Before script 09: summary evidence stays unavailable; legacy reviews remain
   unconfirmed. Existing job/booking-linked review paths continue with client
   validation; hire-linked reviews and new dispute metadata require the script.
   Existing verification submission can fall back only for a genuinely missing
   country column. Business approval metadata requires the updated schema.
4. After applying the script, check real customer/provider/admin sessions: complete
   a service, submit one review, reject self/duplicate/unrelated reviews, view trust
   totals, block both directions, retry a failed report, submit a linked dispute,
   and approve/reject the latest verification request. Check provider/business
   ownership and multiple assignments. Check narrow screens and large text.
5. Complete trusted identity, admin authorization, table policies and private-file
   access as a separately coordinated release when that work is resumed. Until
   then, live adversarial access tests cannot be reported as passed.

## Verification performed

- Flutter transport tests use mocked HTTP and do not start a backend or contact
  Supabase. They cover evidence parsing, eligibility, duplicate failure handling,
  hire links, identity state precedence, blocking, disputes and admin decisions.
- `supabase/tests/trust_reputation.test.mjs` runs the exact SQL in a disposable,
  embedded PostgreSQL engine using the existing ignored PGlite test dependency.
  It covers representative UUID schemas, legacy mirrors/duplicates, linked review
  validation, aggregate evidence, verification consistency, blocks, disputes,
  private moderation permissions and rerunning the script.
- No physical-device acceptance, hosted deployment, external credential check or
  live database authorization test is implied by these isolated checks.

Validation result (2026-10-15): 145 Flutter tests passed, including 33 new trust/regression tests. Targeted static analysis reported no issues. The embedded PostgreSQL trust checks passed. No hosted or physical-device tests were run.
