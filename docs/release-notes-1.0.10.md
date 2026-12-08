# FindiPro Release Notes — v1.0.10 (Build 28)

**Release date:** 2026-11-26
**Build artifact:** `app-release.aab`
**Version code:** 28 · **Version name:** 1.0.10

---

## What's New

### Global Provider Discovery — Ordered by Distance

Clients can now discover **all eligible service providers on the platform**, no matter how far away they are. The previous hard radius limit has been removed.

Providers are automatically ordered **nearest to farthest** based on your current location:

1. Providers in your immediate neighbourhood appear first.
2. Providers in nearby areas follow.
3. Providers in other towns and cities come next.
4. Providers in distant districts and regions appear after.
5. Providers in other parts of the country (or beyond) appear last.

Each provider card shows the distance in kilometres (e.g. **2 km away**, **120 km away**).

---

## Improvements

| Area | Detail |
|---|---|
| Provider visibility | All approved providers are shown — no maximum radius |
| Distance ordering | Nearest-first globally, not just within a local area |
| Distance badge | Distance shown in km on every provider card with known coordinates |
| GPS fallback | If GPS is unavailable, your saved location is used automatically |
| No-location fallback | If no location is available at all, all providers are listed in a sensible default order |
| Category filters | Work alongside distance ordering — unchanged |
| Search | Keyword search works with distance ordering — unchanged |
| Pagination | Globally ordered pages — no duplicates, no reordering per page |
| Eligibility rules | Suspended, rejected and restricted providers remain hidden |

---

## Bug Fixes

- Removed "Location unavailable" label from provider cards (distance badge is shown where possible; nothing shown otherwise, keeping the UI clean).
- Fixed a migration edge case where the `private` schema did not exist in standalone deployments.
- Fixed keyset pagination ordering so that loading more results never reorders earlier pages.

---

## Technical Changes

| File | Change |
|---|---|
| `lib/services/discovery_policy.dart` | `restrictToCountry` opt-in; no radius/area hard-exclusions |
| `lib/services/location_service.dart` | `hasValidCoordinates()`, `distanceToProviderKm()`, updated `sortProvidersByDistance()` |
| `lib/services/provider_discovery_controller.dart` | `DiscoveryContext.current()` with fallback coordinates; `ensureAllLoaded()` |
| `lib/repositories/user_repository.dart` | `getProvidersPage(restrictToCountry)`, `getSavedClientLocation(uid)` |
| `lib/screens/explore/explore_screen.dart` | Saved-location fallback; distance badge (no "Location unavailable") |
| `lib/screens/category_providers_screen.dart` | Same distance logic as Explore screen |
| `lib/web/marketplace_page.dart` | `clientLatitude`/`clientLongitude` params; distance display |
| `supabase/migrations/202610140003_discovery.sql` | `private` schema guard; keyset pagination; `p_all_countries` flag |
| `supabase/manual/10_work_management.sql` | `p_all_countries`; keyset distance pagination in `marketplace_discovery()` |

---

## Tests Verified Passing

| Suite | Tests | Result |
|---|---|---|
| `test/location_engine_test.dart` | 45 | ✅ All passed |
| `test/website_layout_test.dart` | included above | ✅ All passed |
| `test/account_isolation_test.dart` | 98 total across suite | ✅ All passed |
| `test/security_regression_test.dart` | included above | ✅ All passed |
| `test/work_management_test.dart` | included above | ✅ All passed |
| `test/supabase_integration_test.dart` | included above | ✅ All passed |
| `supabase/tests/discovery.test.mjs` | SQL tests | ✅ Passed |
| `supabase/tests/work_management.test.mjs` | SQL tests | ✅ Passed |

---

## Google Play Store Description (copy-paste ready)

```
All eligible service providers are now visible — regardless of distance.
Providers are automatically ordered from nearest to farthest using your location.
Distance in km is shown on each provider listing whenever coordinates are available.
If GPS permission is denied, your saved location is used as a fallback.
Category filters, search, pagination, and all existing eligibility rules are preserved.
```

---

## Upgrade Notes

- No database schema changes are required beyond the previously deployed `202610140003_discovery.sql` migration.
- No new permissions are introduced.
- No authentication changes.
- Fully backwards-compatible with existing client and provider accounts.
