# Manual provider creation

Administrators see **Add Service Provider** at the top of the admin dashboard,
in its app bar, on the Providers screen, in their Profile, and under
**Settings → Admin Settings**. These links require installing the updated build
**1.0.8+26**; existing installed releases and the previously published website
do not update merely because local code changes.
It creates Firebase email/password credentials and both marketplace records,
without signing out the administrator. Providers start basic and unverified;
existing registration, verification, subscription and customer flows are unchanged.
Email verification remains false. Email is required for sign-in; phone is an optional
business contact number. The prepared admin welcome template includes a personalized welcome,
the free-listing message, secure password setup, the Play Store link, profile
completion steps and support at `findiprosupport@gmail.com`. HTML and plain-text
versions are generated from the same server template. Gmail delivery authenticates
as that mailbox over TLS; it requires the server-only
`FINDIPRO_GMAIL_APP_PASSWORD` secret. Until Gmail is configured, the existing
Resend transport or Firebase's standard setup email remains available. The
initial password is never sent in the message.
The confirmation screen reports account creation separately from each invitation.

**Current delivery status (26 October 2026):** Gmail sender setup is postponed at
the owner's request. Neither Gmail nor Resend delivery credentials are configured,
so provider invitations currently use Firebase's existing password-setup email
and Firebase sender. The full business welcome is ready in the previews below,
but is not the message currently delivered by Firebase. The owner chose to keep
the full welcome ready for separate provider-only delivery later. The shared
Firebase password-reset template remains unchanged; it also serves customer
resets.

## Backend setup

1. Run `supabase/manual/11_admin_provider_creation.sql` in the hosted SQL Editor.
   This additive script works with the existing profiles/providers tables and
   does not require activating the other staged security migrations.
2. Run `supabase/manual/12_provider_invitations.sql` to install the private
   invitation journal and service-only delivery authorization function.
3. Find the reviewed administrator's **profiles.id** UUID:

   ```sql
   select id, full_name, email, firebase_uid, is_blocked
   from public.profiles
   where role = 'admin'
   order by full_name;
   ```

   Enroll only the intended administrator using the UUID returned above:

   ```sql
   insert into provider_admin.administrators(profile_id)
   values ('faf6ea73-c98d-5402-9c75-caf8f84876c0') on conflict do nothing;
   ```

   The corresponding profile must have role `admin`, a unique Firebase UID and
   `is_blocked = false`. Editable profile role flags alone never authorize creation.
4. Configure the existing server-only `FIREBASE_SERVICE_ACCOUNT` secret with a
   Firebase service account allowed to manage Authentication users, and set
   `FIREBASE_PROJECT_ID=findipro-7fe13`. Supabase supplies `SUPABASE_URL` and
   `SUPABASE_SERVICE_ROLE_KEY` to Edge Functions. Never add these secrets to Flutter.
5. To send the requested welcome from **The FindiPro Team
   <findiprosupport@gmail.com>**, configure **Supabase → Edge Functions → Secrets**:
   - `FINDIPRO_GMAIL_APP_PASSWORD`: an app password generated while signed in to
     `findiprosupport@gmail.com`. Add it directly to Supabase; never paste it into
     chat or put it in Flutter/source control. Spaces in Google's displayed app
     password are removed before SMTP authentication. Gmail is the first-choice
     transport whenever this secret is present.
   - Google requires two-step verification to create an app password. See
     [Google's app-password instructions](https://support.google.com/mail/answer/185833?hl=en).
   - SMTP uses `smtp.gmail.com:465` with TLS and certificate verification. Ports
     25 and 587 are blocked on Supabase Edge Functions; neither is used here.
   - Both From and Reply-To are fixed to the requested Gmail address. An SMTP
     authentication failure or uncertain send never silently falls back to a
     different sender or generates another invitation.

   The existing optional Resend transport is retained for installations using it:
   - `RESEND_API_KEY` and `FINDIPRO_INVITE_FROM` (a verified sender, such as
     `FindiPro <invitations@YOUR_VERIFIED_DOMAIN>`).
   These are backend secrets; do not put them in Flutter or commit their values.
   Without Gmail or both Resend secrets, Firebase sends its standard setup email. Its
   email quotas, authorized domains and Authentication email template apply.
6. Deploy the updated handler: `supabase functions deploy admin-create-provider`.
   Its config disables
   the Supabase JWT precheck because the handler verifies Firebase's signed token,
   issuer, audience and expiry itself, then checks the private admin allowlist.

New accounts remain disabled until the two marketplace inserts commit together.
A stable form request ID resumes interrupted creation instead of creating a second
account. Reopened forms also recover the original identity when the same enrolled
administrator submits the same details and password fingerprint for that email.
Changed details cannot overwrite another request. Older forms' fingerprints remain
recoverable without adding the newer coverage fields to their original payload.
The private creation journal stores normalized profile details and a
request fingerprint; it does not store the initial password. Successful requests
are audited with their administrator and timestamps. Each administrator may start
up to 30 new requests per hour. Keep the form open and retry unchanged details if
the server response is uncertain. If the app is closed mid-creation, an operator
can inspect `provider_admin.creations`; do not delete an uncertain Firebase account
or reservation without first checking both marketplace records.

Invitation delivery does not roll back a successfully created account. Email
acceptance is shown as **submitted for delivery**, not proof
that a recipient received/read the message. Rejected requests and unavailable
delivery are shown explicitly and can be retried on the confirmation screen. Successful
channels are skipped on retry. An atomic per-channel claim prevents concurrent
duplicate messages. A timeout or lost provider response is marked **unknown**;
uncertain sends are not automatically repeated. Inspect the provider dashboard
before arranging another message. Each channel permits five attempts per hour.
Password setup links are generated server-side and neither returned to the admin
client nor stored in the creation/invitation journal. No live messages are sent
by the automated tests.

Email transport: [Resend Send Email](https://resend.com/docs/api-reference/emails/send-email).
Gmail transport: [Nodemailer SMTP](https://nodemailer.com/smtp),
[Supabase platform restrictions](https://supabase.com/docs/guides/functions/limits).
Password links: [Firebase sendOobCode](https://docs.cloud.google.com/identity-platform/docs/reference/rest/v1/accounts/sendOobCode).

Preview the requested welcome in `docs/previews/provider-welcome-email.html`
or its plain-text sibling. These use an example recipient and an invalid preview
setup link. Production setup links remain private and are only generated after
the authorized invitation journal grants a send claim. Existing submitted or
uncertain invitations are not resent merely because the template changes.

Validate after deployment: ordinary users receive 403 and create no Firebase user;
an enrolled admin can create a provider, remains signed in, sees the provider in
Providers & Businesses, and the provider can sign in with their initial credentials.

## Submission and client visibility fix (23 October 2026)

The hosted endpoint returned HTTP 404 because `admin-create-provider` had not
been deployed. The endpoint and SQL 11/12 have now been deployed to
`jfrwwjwowjuxxvxlgaib`; the administrator listed above is enrolled. No unrelated
migrations or access policies were applied. Live smoke checks verify HTTP 405
for GET and HTTP 401 for an unauthenticated POST, without creating test accounts.

Enter the street/business address under Location and the operating town/district
under **Service city / district** (for example, Bukoto Ntinda Road and Kampala).
The form attempts to geocode this entered business base, never the admin's device
location. The country must match before coordinates are saved. If geocoding is
unavailable, the declared town/district supports local discovery. Country,
availability, blocking and distance filters still apply; providers are visible
to eligible clients in their service area, rather than globally.

Successful submission creates both records atomically with the same UUID as
the Firebase account, marks the provider approved and available, and leaves
identity verification false. Existing Message Provider and hire actions use
that identity. The open discovery screen refreshes after local creation;
other clients receive profiles/providers realtime updates. RPC discovery refreshes
every 30 seconds while observed. Returning to the admin dashboard reloads counts.

Production follow-up identified an invalid JSON value in the Firebase
service-account secret, leaving two requests reserved without marketplace rows.
On **26 October 2026**, the user explicitly authorized configuring the downloaded
credential in the FindiPro Supabase project. Its project and Firebase
Authentication access were validated, and the corrected server secret was set
without including the key in chat, source code or app builds.

The updated provider-only SQL and handler are deployed. The database pooler
connection was unavailable, so the SQL deployment used the official Supabase
HTTPS Management API with the existing authorized CLI login. No unrelated
migrations or marketplace access policies were applied.

Both original requests were recovered using their reserved identities. Their
Firebase accounts are enabled; both profile/provider pairs are saved, approved,
available and unblocked. Their service city is Kampala based on the two supplied
business addresses, with no invented coordinates. Actual public app API queries
returned both listings and confirmed matching Firebase/profile/provider IDs for
existing Message Provider and hire flows.

The final Authentication lookup also exposed an API-field mismatch: account
creation accepts `disabled`, but the REST update endpoint requires `disableUser`.
The helper now translates that option correctly, and provisioning re-reads the
Firebase account to confirm its identity and enabled state before activating
the creation journal. Both recovered Firebase accounts were explicitly checked
after correction and are enabled with the expected authenticated role claim.
See [Firebase's update request fields](https://docs.cloud.google.com/identity-platform/docs/reference/rest/v1/projects.accounts/update).

Both Firebase setup emails were accepted for delivery. Recovered accounts use
secure generated initial passwords that were neither logged nor retained;
providers must choose their own passwords through those email links. Inbox
delivery is not proven by API acceptance. Refresh the admin dashboard to see the
two existing providers; creating them again is unnecessary.

Install **1.0.8+26** for the service-city field, retry recovery and clearer error
messages. Validation: 41 Flutter creation/discovery tests, SQL and endpoint tests,
email transport tests, TypeScript checks, Flutter analysis, signed APK verification
and release APK/AAB builds.

Coverage references: [KCCA's Bukoto–Ntinda road assessment](https://webhost.kcca.go.ug/media/docs/ESIA%20REPORT%20VOL%20I.pdf)
and the [Uganda Gazette's King Fahad Plaza address](https://uppc.go.ug/sites/default/files/2025-11/TRADEMARKS06811102024.pdf).

## Android release warnings

Release builds enable R8 minification/optimization and resource shrinking using
`proguard-android-optimize.txt`. Flutter/plugin consumer rules remain active; the
app adds a narrow keep rule for persisted notification models. Dart obfuscation
is separate and is not a substitute for DEX optimization.

Android startup explicitly requests Flutter's `SystemUiMode.edgeToEdge`, with
bottom/side safe insets around routes. AppBars and existing screen SafeAreas
handle the status bar. No Android 15 opt-out is added.

Build with `flutter build appbundle --release` (current pubspec: 1.0.8+26).
For immediate installation on an existing Android phone, use a signed release APK
from `flutter build apk --release`; an AAB must be distributed through Google Play.
Archive `build/app/outputs/mapping/release/mapping.txt` with the release.
Test this optimized release on Android 14, 15 and 16, both gesture and three-button
navigation, portrait/landscape, light/dark mode and with the keyboard open. Include
login, Google sign-in, provider creation, image picking, maps/location, push
notifications and scheduled notifications. Upload the new AAB to an internal
Play track and check Play's new DEX metrics and edge-to-edge findings. Existing
warnings refer to version 21; their clearance and the percentage cannot be
confirmed until Google processes a new release.

References: [Android R8 setup](https://developer.android.com/topic/performance/app-optimization/enable-app-optimization),
[Flutter edge-to-edge migration](https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge).

## Local checks

`node supabase/tests/admin_provider_creation.test.mjs` uses the existing
`.dart_tool/security-tools` dependencies (`@electric-sql/pglite`, `jose`) to test
the SQL and endpoint with isolated database/Firebase I/O. Flutter service and form
checks are in `test/admin_provider_creation_test.dart`.
`node supabase/tests/provider_invitation.test.mjs` verifies email delivery and rejection of unsupported channels
with fake recipients and mocked provider responses.
