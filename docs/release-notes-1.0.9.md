# FindiPro 1.0.9 (27)

Google Play release notes:

```text
All eligible service providers are now visible regardless of distance.
Providers are automatically ordered from nearest to farthest using your location.
Distance in km is shown on provider listings whenever coordinates are available.
Denied GPS permission falls back to your saved location or default ordering.
Category filters, search, pagination, and account eligibility rules are preserved.
```

Backend & Discovery:
- Removed geographical radius, neighborhood, and cross-country hard exclusions from
  `DiscoveryPolicy.includes()`, retaining account approval, block, and availability checks.
- Updated `LocationService.sortProvidersByDistance()` and `ProviderDiscoveryController`
  to sort globally from nearest to farthest, fall back to saved client coordinates
  (`public.locations`) when live GPS is unavailable, and place providers without valid
  coordinates after located providers.
- Updated `public.discover_providers` (`supabase/migrations/202610140003_discovery.sql`)
  and `public.marketplace_discovery` (`supabase/manual/10_work_management.sql`) to support
  global distance-ordered keyset pagination (`p_all_countries`) without duplicates.
- Ensured `202610140003_discovery.sql` creates `schema private` if absent so the
  discovery migration can be applied standalone without `ERROR: 3F000`.
- No unrelated authentication, booking, payment, profile, or UI layout flows were changed.

Validation:
- `dart analyze --suppress-analytics` on all modified Dart files: no issues found.
- `flutter test test/location_engine_test.dart test/website_layout_test.dart --no-pub`: 45/45 passed (after final UI update).
- `flutter test test/account_isolation_test.dart test/security_regression_test.dart test/work_management_test.dart test/supabase_integration_test.dart --no-pub`: passed (run prior to removing `"Location unavailable"` label).
- `node supabase/tests/discovery.test.mjs` and `node supabase/tests/work_management.test.mjs`: passed.
- `flutter build appbundle --release`: built `build/app/outputs/bundle/release/app-release.aab` (65.6MB).
