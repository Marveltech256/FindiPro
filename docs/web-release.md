# FindiPro web release

The web app builds from the same `lib/main.dart`, screens, repositories and
theme as Android. The shared version is now **1.0.4+22**. Increase the patch
version and build number for subsequent releases containing app changes.

Published on **15 October 2026** to
[findipro-7fe13.web.app](https://findipro-7fe13.web.app/), on the existing
Firebase project. Hosting release: `01b28ab3c9c3ef17`. The deployment command
selected only Hosting; it did not deploy database rules, storage rules or
functions.

Post-deployment checks confirmed HTTP 200 for the home page and route rewrite,
the expected manifest and version 1.0.4/build 22, and an exact SHA-256 match
between the hosted JavaScript bundle and the local release. The public Firebase
Auth configuration authorizes both `findipro-7fe13.web.app` and
`findipro-7fe13.firebaseapp.com`. Browser automation was unavailable, so actual
browser login, upload and transaction acceptance checks remain outstanding.

## Shared services

- Supabase: existing project `jfrwwjwowjuxxvxlgaib`, with the same tables,
  storage and Edge Functions. Only the existing public client key is bundled.
- Firebase: existing project `findipro-7fe13`, using the public web registration
  supplied for this project. Existing Firebase users are reused; this release
  does not migrate authentication to another system.
- Google login uses Firebase's browser popup flow. Android retains its existing
  Google sign-in implementation.
- Payment logic, schema, RLS and hosted configuration were not changed.
- `FINDIPRO_WORKFLOWS` and the separate security rollout still default off.
  See [the managed-work guide](work-management-rollout.md).

## Browser compatibility

Image selection, preview, compression and upload use browser bytes/blob URLs.
Native builds retain `dart:io` files and their previous compression logic through
conditional imports. Camera capture depends on the browser/device file picker.

Browser request photos are retained separately in bounded browser storage:
512 KiB per compressed photo and approximately 2.8 million encoded characters
across photos. Expiry is seven days. Storage/quota failures prevent a false
saved-draft claim. Clearing site data removes local drafts. These limits apply
only to browser drafts; native retention limits remain unchanged.

The existing realtime inbox works in an open browser, with in-app banners.
Background browser push and closed-browser scheduled reminders are not enabled;
they require a separate web-push/service-worker release. Android push remains
on its existing path. No additional analytics collection was enabled merely
because the supplied Firebase configuration includes a measurement ID.

Browser GPS requires HTTPS and permission. The existing country detection
fallbacks remain available. The native reverse-geocoding plugin has no web
implementation, so GPS-to-country/locality resolution needs hosted browser
acceptance testing; IP/location fallback and manual correction remain important.
This is not a new browser geocoding service.

The manifest and loading shell use the existing branding. Web discovery has a
website-specific marketplace home with prominent search, country/area filters,
desktop category navigation and responsive provider cards, using Jiji as the
user-supplied layout reference. It uses FindiPro branding and real provider
records. The native app retains its existing screens and bottom navigation.
Other account/transaction screens reuse the existing flows. This release does
not promise complete offline startup or background request submission.

## Build and hosting

```powershell
flutter build web --release --no-pub
```

Deploy the **contents of `build/web`** to HTTPS static hosting, with unknown
paths rewritten to `/index.html`. Opening `index.html` directly from disk does
not run a Flutter web app correctly. A release ZIP is also produced under
`build/` for upload; it contains only the web output, not signing keys or source
configuration files.

An optional, separate Firebase Hosting config is provided in
`firebase.web.json`. It does not change the existing Firestore/storage config.
Before publishing, select/review the intended existing hosting site and check
whether it already serves another website. With the intended default site
confirmed, a release can use:

```powershell
firebase deploy --only hosting --config firebase.web.json --project findipro-7fe13
```

For any additional hostname, add its exact HTTPS hostname under Firebase
Authentication's **Authorized domains**, and ensure any browser restrictions on
the supplied public Firebase API key allow that origin.
Keep existing authentication providers enabled. If Edge Function CORS has been
restricted, allow the chosen origin there; do not loosen database policies.

If CLI sign-in is required, run `npx firebase-tools login` in your own terminal
and complete Google's sign-in. Enter any one-time completion code only in that
terminal. Authorization codes can expire and are not the short session ID.
Do not paste passwords, access tokens or refresh tokens into chat.

For a subdirectory rather than a hostname root, rebuild with the correct
`--base-href /your-path/` and adjust hosting rewrites accordingly.

## Validation and remaining acceptance

The release compiler checks all reachable web code. Regression tests cover
shared functionality plus native file compatibility, browser draft byte storage,
ownership cleanup, expiry and quotas using mocked preferences. These storage
tests do not simulate every browser's quota/privacy mode.

The current source passed 180 Flutter tests, including web navigation and
marketplace layouts at phone/tablet/desktop widths, and analysis of the changed
files. A compiled website is not a hosted browser acceptance test. Public
listing pages, search-engine indexing of individual providers and richer
shareable URLs would require a separate routing/SEO phase; the initial site
shares the existing application's account and transaction navigation.

No local server was started. On the hosted website with designated test accounts, test
desktop and mobile browsers: email login/signup/reset, Google popup and popup
blocking, profile/verification/quotation uploads, chat, permission-denied
location, travel/country correction, logout/account switching, draft recovery
after refresh, private browsing/storage denial and the existing payment flow.
Confirm production backend rules separately; browser support does not complete
the previously paused security rollout.

References: [Flutter web initialization](https://docs.flutter.dev/platform-integration/web/initialization),
[Firebase web registration](https://firebase.google.com/docs/web/setup).
