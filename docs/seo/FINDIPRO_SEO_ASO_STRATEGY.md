# FindiPro — SEO, ASO & Digital Discovery Strategy

Prepared 8 December 2026 · App version audited: 1.0.10+28 · Scope: Uganda first, East Africa next, international later.

Companion files in this folder:
- [google-play-listing.md](google-play-listing.md) — paste-ready Play / App Store copy (character counts verified)
- [keywords.csv](keywords.csv) — keyword map by market, cluster, intent and destination
- [content-calendar.csv](content-calendar.csv) — 12-week content plan

> [!NOTE]
> No keyword tool (Google Keyword Planner, Ahrefs, AppTweak etc.) or Search Console / Play Console access was available during this audit. Competition levels in `keywords.csv` are **qualitative estimates** from live search results and must be validated with Keyword Planner and Play Console search-term data in week 1. No rankings are promised.

---

## 1. Audit — what actually exists today (evidence)

| Asset | What was found (8 Dec 2026) | Evidence |
|---|---|---|
| Google Play listing `com.findipro.com` | Title **"FindiPro"** (no descriptive keyword). Short description **"Find local service providers instantly."** (39 of 80 chars). Full description ≈170 characters (of 4,000). Category **Business**. **10+ downloads**, no visible rating. Updated 26 Nov 2026. | Live fetch of `play.google.com/store/apps/details?id=com.findipro.com&gl=UG` |
| Developer website on Play | **`findipro.apk.com`** — a third-party APK-site subdomain, title "FindiPro \| Discover FindiPro here to impress your day", meta "Download FindiPro today for your mobile phone. . Try it now!". Shows a "user review" written by the developer (Atalyeba Marvin). | Live fetch |
| Privacy policy on Play | `findipro.apk.com/privacy-policy` renders raw Markdown (`#`, `**`), and lists an email address as the "Business Address". | Live fetch |
| Brand domain | `findipro.com`, `www.findipro.com`, `findipro.ug` **do not resolve**. Yet the app's Settings text tells users to email **legal@findipro.com** — mail to it cannot be delivered. | DNS lookup; `lib/screens/settings_screen.dart` L266 |
| Web app | `findipro-7fe13.web.app` (Firebase Hosting). Flutter canvas SPA: no crawlable text, `<title>FindiPro</title>`, generic description, loading text shows a broken character ("Loading FindiPro?"). | `web/index.html` |
| Sitemap / robots | `sitemap.xml` is a **0-byte file** (served with HTTP 200 — Search Console reports it as invalid). `robots.txt` has no sitemap reference. | Live fetch + repo |
| Structured data / social cards | None (no JSON-LD, no Open Graph, no Twitter card). | `web/index.html` |
| Deep links / App Links | None. No public provider-profile URLs, no `assetlinks.json`, no `intent-filter` for https links. Shared links cannot open the app. | `AndroidManifest.xml` |
| Analytics | Custom Supabase event logging: `screen_view`, `search_performed`, `provider_profile_viewed`, `hire_request_initiated`, `chat_message_sent`. **No sign-up, location-permission, quotation or provider-onboarding events.** No Google Analytics / Search Console found. | `lib/services/analytics_service.dart` |
| Real features (safe to promote) | Category + keyword search; global nearest-first ordering with km; profiles, ratings & reviews; identity-verification badge; in-app chat (incl. images); hire requests; quotation request/compare; saved providers; report content; account deletion; languages en / sw / fr / pt; countries UG, KE, TZ, RW, NG, GH, ZA, GB, US; Android + web. | Codebase |
| Not live by default | Managed work workflows (`FINDIPRO_WORKFLOWS` off). In-app payments for customers, escrow, background checks — **do not advertise.** | `marketplace_capabilities.dart` |

### Competitive landscape (from live search; some sites blocked automated fetch)

| Competitor | Market | Model / positioning | Observed strengths | FindiPro opportunity |
|---|---|---|---|---|
| Fundi UG (fundiug.com) | Uganda | Web directory of fundis; filter by trade, city, division, parish | Strong local "fundi" keyword fit, parish-level pages | Mobile app + chat + quotations; nearest-first across the country |
| My Fundi, Fundi Mkononi, Mafundi, Pigia Fundi | East Africa (Play) | Location-matched technician apps | Use "fundi" in app titles → rank for it in Play | Add "fundi" to UG/EA custom listing title; full description |
| Balozy | Kenya | Hyper-local vetted providers incl. cleaning ("Mama Fua") | Brand, trust messaging | Defer Kenya until supply exists |
| Fundi Link | Kenya (Nairobi) | Background-checked tradespeople | Trust/vetting | Promote only verification FindiPro really has |
| Jiji (classifieds) | UG / KE / NG / GH | Services section in a general classifieds marketplace | Huge domain authority | Specialised, reviews + quotations, never-empty discovery |
| WhatsApp / Facebook groups | Everywhere | Informal referrals | Zero friction, trust via friends | Make sharing a provider profile easy (needs deep links, §4 T4) |
| TaskRabbit, Thumbtack, Angi, Bark, Checkatrade | US / UK | Mature lead-gen marketplaces | Massive authority & reviews | **Do not compete head-on** in US/UK for 12+ months |

**Positioning FindiPro can own:** *"Find a fundi anywhere in Uganda — nearest first, never an empty list."* Combined with chat and quotation comparison in English and Swahili, no listed Ugandan competitor clearly offers all of these together.

---

## 2. Prioritised problems

| # | Problem | Priority | Status |
|---|---|---|---|
| C1 | Play listing has almost no indexable text (brand-only title, 39-char short desc, ~170-char full desc) | **Critical** | Copy ready — paste in Play Console |
| C2 | No owned domain; website & privacy policy hosted on a third-party APK site with broken formatting; `legal@findipro.com` undeliverable | **Critical** | Owner action |
| C3 | Website not crawlable; empty sitemap; no metadata/schema | **Critical** | **Fixed in repo** (deploy needed) |
| C4 | Self-written review displayed as a user review on findipro.apk.com | **Critical** (trust / misleading-testimonial risk) | Owner action: remove it |
| H1 | No Search Console / Bing Webmaster / Play acquisition tracking → no baseline | High | Owner action (30 min) |
| H2 | No ratings on Play (10+ installs) | High | Code change proposed (§4 T5) |
| H3 | No shareable provider URLs / App Links | High | Code change proposed (§4 T4) |
| H4 | Funnel events missing (sign-up, location, quotation, provider onboarding) | High | Code change proposed (§4 T6) |
| M1 | Play category "Business" rather than "House & Home" | Medium | Owner action |
| M2 | No screenshots/feature graphic optimised for the message | Medium | Brief in listing file |
| M3 | Social/OG image is a square icon | Medium | Design 1200×630 image |
| L1 | Android `namespace` is `com.example.findipro` | Low | No SEO impact; leave |

---

## 3. Changes implemented in this repository

All are static web-hosting files. **No app code, database, authentication, payment or booking logic was changed.** They take effect when the web build is deployed (`flutter build web --release` then `firebase deploy --only hosting --config firebase.web.json --project findipro-7fe13`).

| File | Change | Why |
|---|---|---|
| `web/index.html` | Descriptive `<title>` and meta description; canonical; robots; Open Graph + Twitter cards; JSON-LD (`Organization`, `WebSite`, `MobileApplication` — **no fabricated ratings**); visible H1 + one-line description on the loading screen; fixed "Loading FindiPro?" → "Loading FindiPro…"; `<noscript>` content linking to landing pages and Play. | Gives Google/Bing/AI assistants real text and entities to understand the brand |
| `web/robots.txt` | Added `Sitemap:` line | Discovery of sitemap |
| `web/sitemap.xml` | Was 0 bytes → valid sitemap with 3 URLs | Search Console was receiving an invalid sitemap |
| `web/manifest.json` | Richer description + `categories` | PWA/install surfaces |
| `web/find-service-providers-uganda/index.html` | **New** crawlable static landing page for customers (categories, how it works, hiring tips, FAQ + FAQPage schema), Play CTA with UTM referrer | Targets "find plumber / electrician / mechanic in Uganda / Kampala" |
| `web/for-service-providers/index.html` | **New** static landing page for providers, Play CTA with UTM referrer | Targets provider acquisition queries |

Static folders are served by Firebase Hosting before the `** → /index.html` rewrite, and the Flutter app has no named routes with these paths, so the app is unaffected.

---

## 4. Recommendations (what · why · where · how · priority · measure)

### Store (ASO)

**A1 — Rewrite Play metadata** · Critical
- *What/how:* paste the copy in [google-play-listing.md](google-play-listing.md) §1.
- *Why:* Play ranks on title > short description > full description; today only "FindiPro" is indexed.
- *Where:* Play Console → Store presence → Main store listing.
- *Measure:* Play Console → Statistics → Store listing acquisitions (search), and the "Search terms" report; compare 28 days before/after.

**A2 — Custom store listing for UG / KE / TZ / RW using "fundi"** · Critical
- Copy in §2 of the listing file. *Where:* Play Console → Custom store listings → target by country. *Measure:* acquisitions per country.

**A3 — Swahili and French translations** · High — §3–4 of the listing file; native-speaker review required. *Measure:* installs from sw/fr locales.

**A4 — Screenshots, feature graphic, then a Store Listing Experiment** · High
- Produce the 6 captioned screenshots (§5). After 2 weeks, run a Play *Store listing experiment* on screenshot set A vs B (50/50, 90% confidence). *Measure:* store listing conversion rate.

**A5 — Category to House & Home** · Medium — record 28-day baseline first.

**A6 — Honest ratings strategy** · High
- Ask only after a positive moment (provider replied / job completed), using Google's official In-App Review API (T5). Never incentivise, gate, or write reviews yourself. Reply to every Play review within 48 h (Play Console → Ratings and reviews → Reply).
- *Measure:* rating count and average; % reviews replied.

### Website & technical

**T1 — Own the brand domain** · Critical
- Register `findipro.com` if available (DNS does not resolve — check WHOIS; it may be parked) or `findipro.app` / `findipro.co.ug`. Connect it to Firebase Hosting as a custom domain, add it to Firebase Auth *Authorized domains*, then update canonical/OG/sitemap URLs (search-replace `findipro-7fe13.web.app`).
- Set up email (`support@`, `legal@`) — the DSA notice email in Settings currently bounces.
- Move the privacy policy and account-deletion page (`docs/account_deletion.html` already exists) to the domain; update the Play Console *Website*, *Privacy policy* and *Data deletion* URLs.

**T2 — Search Console & Bing Webmaster** · High
- Verify `https://findipro-7fe13.web.app/` (HTML-tag method — send me the tag and I will add it to `web/index.html`), submit `sitemap.xml`, request indexing of the 3 URLs. Import the property into Bing Webmaster Tools (also feeds Copilot/ChatGPT search).
- *Measure:* indexed pages, impressions, clicks, average position.

**T3 — Static content section (blog + city pages)** · High
- The Flutter canvas cannot be indexed as content. Publish articles as static HTML under `web/blog/…` (same pattern as the new landing pages) or a small static-site generator writing into `web/`.
- City/category pages (`/uganda/kampala/plumbers/`) **only when ≥5 real providers exist** there — thin pages harm the whole site.

**T4 — Shareable provider profile URLs + Android App Links** · High (code change, not done)
- Add a web route `/p/<providerId>` that renders the existing provider detail screen, plus `web/.well-known/assetlinks.json` with the **Play app-signing SHA-256** (Play Console → App integrity), and an `autoVerify` https `intent-filter` in `AndroidManifest.xml`. Add a "Share profile" action. Profiles become shareable on WhatsApp, which is how most Ugandan referrals happen.
- *Measure:* shares, opens via link, installs from `utm_source=share`.

**T5 — In-App Review prompt** · High (code change, not done)
- Package `in_app_review`; call `InAppReview.instance.requestReview()` once, after a customer leaves a 4–5★ in-app review or a provider receives their first completed job. Google controls display frequency.

**T6 — Funnel analytics events** · High (code change, not done)
- Add to `AnalyticsService`: `sign_up_completed{role}`, `location_permission{granted|denied|saved_fallback}`, `quotation_requested`, `provider_profile_completed`, `verification_submitted`, `install_referrer{utm_*}` (via `play_install_referrer`). Without these, conversion cannot be measured.

**T7 — Social share image** · Medium — 1200×630 PNG at `web/og-image.png`; update `og:image`.

### Off-site, local & authority

**P1 — Consistent brand profile (NAP)** · High
Use the identical name, one-sentence description, Play link and website on: Facebook Page, Instagram, X, LinkedIn company page, TikTok, YouTube (for the preview video). Suggested description:
> FindiPro is a service-provider marketplace app that helps people in Uganda and beyond find, compare and contact plumbers, electricians, mechanics, cleaners and other local professionals — nearest first.

**P2 — Google Business Profile** · Medium
Eligible **only** if FindiPro has a real address where customers are served or a genuine service-area business with staff. An online-only app is not eligible; do not create a virtual-office listing.

**P3 — Directories (legitimate)** · Medium
Startup/tech: Crunchbase, F6S, StartupList Africa, Tracxn, Product Hunt (launch day), AlternativeTo, Uganda startup ecosystem lists (e.g. Outbox, Innovation Village, StartHub Africa communities). Local: Yellow Pages Uganda, Uganda Business Directory listings that accept app/online businesses.

**P4 — Digital PR & partnerships** · High
- Pitch a founder story to Ugandan tech press (Techjaja, Techpoint Africa, TechCabal, Daily Monitor tech, New Vision ICT) — angle: "Ugandan-built app ends empty searches for fundis".
- Partner with trade associations (e.g. Plumbing Technicians Association of Uganda), vocational institutes (Nakawa VTI, UTC) and hardware stores for provider onboarding drives; partner pages linking to FindiPro are high-quality, relevant backlinks.
- **Never** buy links, use PBNs or automated link exchanges.

**P5 — Provider supply drive** · Critical for conversion
Search visibility is wasted if a Kampala user finds no plumber. Run in-person onboarding days in 3 Kampala divisions; target 20 complete profiles per core category before scaling paid or PR pushes.

---

## 5. Website structure (target)

```
/                                   Flutter web app (marketplace)
/find-service-providers-uganda/     Customer landing (done)
/for-service-providers/             Provider landing (done)
/uganda/kampala/{category}/         City-category pages (when supply ≥5)
/uganda/{town}/                     Town pages: Entebbe, Mukono, Wakiso, Jinja, Mbarara, Gulu (when supply exists)
/blog/{slug}/                       Articles (calendar)
/stories/{slug}/                    Consented customer/provider stories
/about/  /contact/  /privacy/  /account-deletion/   Trust pages (after domain move)
/p/{providerId}                     Shareable provider profiles (T4)
```

---

## 6. 90-day roadmap

| Weeks | Actions | Owner | Success signal |
|---|---|---|---|
| 0 (now) | Capture baseline: Play installs, store visitors, conversion, search terms; site impressions = 0 | Owner | Baseline sheet filled |
| 1 | A1, A2 paste; remove self-review (C4); deploy web build; Search Console + Bing (T2); social profiles (P1) | Owner + dev | Listing live; sitemap "Success" |
| 2 | Screenshots & feature graphic (A4); domain + email (T1); first 2 articles | Owner / designer | Domain live; 2 URLs indexed |
| 3–4 | Funnel events (T6) + In-App Review (T5) in next release; A3 translations; directories (P3) | Dev | Events flowing; first organic ratings |
| 5–6 | Store listing experiment; provider onboarding days (P5); PR pitch (P4) | Owner | ≥1 article/press mention; +providers |
| 7–8 | Kampala plumber/electrician/mechanic pages (if supply); category change test (A5) | Owner + dev | Pages indexed, impressions on city queries |
| 9–10 | Shareable profiles + App Links (T4) | Dev | Shares tracked |
| 11–12 | Refresh top content from Search Console; review KPIs; plan Kenya listing | Owner | Quarterly report vs baseline |

---

## 7. Measurement dashboard specification

**Tool:** Looker Studio (free). **Sources:** Google Search Console connector; Play Console reports exported to Cloud Storage → BigQuery (Play Console → Download reports → *Copy Cloud Storage URI*); Supabase `analytics_events` table via PostgreSQL connector (read-only role).

| KPI | Definition | Source | Cadence |
|---|---|---|---|
| Search impressions / clicks / CTR / avg. position | Web, by page & query, country = UG | Search Console | Weekly |
| Store listing visitors | Unique visitors to Play listing, by source (search / explore / external) | Play Console | Weekly |
| Store listing conversion rate | Acquisitions ÷ visitors | Play Console | Weekly |
| Organic installs | Acquisitions from Play search + explore | Play Console | Weekly |
| Installs by UTM campaign | `uganda_customers`, `provider_signup`, `noscript`, future `share` | Play Console (acquisition → tracked channels) | Weekly |
| Customer sign-ups | `sign_up_completed` role=client | Supabase (after T6) | Weekly |
| Provider sign-ups / completed profiles / verifications | `sign_up_completed` role=provider, `provider_profile_completed`, `verification_submitted` | Supabase | Weekly |
| Location grant rate | granted ÷ prompts | Supabase (after T6) | Monthly |
| Search → profile view → contact | `search_performed` → `provider_profile_viewed` → `chat_message_sent` / `hire_request_initiated` / `quotation_requested` | Supabase | Weekly |
| Retention D1 / D7 / D30 | Play Console user acquisition retained installers | Play Console | Monthly |
| Rating count & average | | Play Console | Weekly |
| CPI (only if ads run) | Spend ÷ attributed installs | Google Ads | Weekly |

Report improvements only as change vs the week-0 baseline.

---

## 8. Things deliberately **not** done

- No fake reviews, testimonials, user numbers or office addresses were created.
- No claims about payments, escrow, background checks or managed workflows (not live).
- No competitor trademarks in metadata.
- No changes to the Android app, Supabase schema, auth, booking or payment code.
