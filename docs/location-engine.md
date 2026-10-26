# Country and service-area discovery

This phase extends the existing Flutter discovery/profile flows. It does not
activate the paused security migrations, change authentication, or deploy a
backend. The supplied live schema already contains the coverage columns used
below; no new SQL is required for this phase on that schema.

Country resolution uses current GPS plus reverse geocoding first, then IP,
recent cached evidence and supported device locale. Unknown discovery country
stays unknown; billing/display defaults do not silently select Uganda providers.
Concurrent callers await the same detection. Exact customer coordinates are not
persisted. City, neighborhood, district and broader region are retained separately
so a missing city does not discard rural coverage.

GPS fixes must be no more than five minutes old, within coordinate bounds, and
have reported accuracy within five kilometers. Permission is checked before
using even a cached fix. Denial/service disablement clears usable coordinates;
failed current fixes may use only a recent valid last-known fix. Automatic
refresh does not repeatedly prompt after denial. Foreground discovery refreshes
every five minutes and on resume/pull-to-refresh; there is no background tracking.

An IP result is approximate country/locality context, never a radius coordinate.
It cannot override conflicting GPS-country evidence less than six hours old.
When available, approximate locality improves ordering without excluding providers
solely because the IP city is wrong. Saved location signals expire after 24 hours;
failed refreshes do not renew their timestamps. With GPS denied and no reliable
previous signal, VPN/IP/locale inference can still be wrong: the existing location
line labels that state as approximate/unconfirmed. Automatic detection cannot
guarantee a physical country without trustworthy location evidence.

Providers edit operating radius (1–500 km, default 25 km) and comma-separated
areas in the existing registration/profile forms. Country/base coordinates come
from the entered service address, or a captured GPS base whose district/locality
matches that address. Provider travel never automatically rewrites the saved
business base. Unresolved new/changed bases produce a recoverable message before
account creation/profile writes instead of being silently attributed to Uganda.
An unchanged saved base remains editable without re-geocoding it.

Coverage persists through existing `providers.country_code`, `service_country`,
`service_radius_km` and `service_cities` columns; `service_regions` is also read.
The user model treats non-empty service-country metadata as authoritative, then
falls back to the stored country code. Areas may identify cities, towns,
neighborhoods or rural districts. Common administrative suffixes normalize for
matching; this is name-based coverage, not administrative-boundary polygons.
Ambiguous place names should be entered with their nearby district/town/country.

Discovery excludes unavailable, unapproved, blocked and other-country providers.
With usable customer GPS, provider distance must fit the saved radius (25 km if
missing). Declared areas further restrict known GPS locality. A provider without
base coordinates can qualify through an explicitly matching declared locality;
an unclassified address cannot establish geographic reach. Without customer GPS,
results are country-only, ordered using approximate locality when available;
radius coverage is unconfirmed. Missing provider country is not guessed, so old
unclassified providers need their service base saved before appearing locally.

Explore and category discovery share current country/coordinates. A country
change clears previous listings immediately and discards stale asynchronous
results. Both profile and provider metadata changes refresh discovery, so radius
and availability updates do not depend on an unrelated profile update. Existing
search also matches areas served. Saved-provider lists are retained across travel.

Verification uses deterministic tests with mocked location, geocoding and HTTP
transports; no local Supabase or application server is needed. Real Android
permission dialogs, coarse GPS, geocoder availability and hosted saving still
need device acceptance checks. Check Kampala then Nairobi, a rural district,
location denied/revoked, location service off, VPN/conflicting IP and return from
travel. Confirm the provider's saved base stays unchanged while travelling.
