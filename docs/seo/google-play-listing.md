# FindiPro — Google Play & App Store listing copy

Status: **ready to paste** into Play Console → Grow → Store presence → Main store listing (and Custom store listings).
All copy describes features that exist in the current build (1.0.10+28). Character counts were measured.

> [!IMPORTANT]
> Do not add "#1", "best", "free", "top", emojis in the title, or competitor names. They violate Google Play's metadata policy.

---

## 1. Default listing (English, all countries)

**App name (29/30)**
```
FindiPro: Find Local Services
```

**Short description (80/80)**
```
Find plumbers, electricians, mechanics & cleaners near you. Chat and get quotes.
```

**Full description (2,415/4,000)** — leaves room to add verified proof points (e.g. provider counts per city) once you have real numbers.
<!-- FULL_DESCRIPTION_START -->
```
FindiPro helps you find, compare and contact local service providers – plumbers, electricians, mechanics, cleaners, carpenters, painters, gardeners and many more – in one app.

Need a plumber for a leaking pipe, an electrician for a faulty socket or a mechanic for your car? Open FindiPro, choose a category or search for the service, and see providers listed from nearest to farthest, with the distance in km.

FIND PROVIDERS NEAR YOU – AND BEYOND
• Providers in your neighbourhood appear first, followed by providers elsewhere in your town, in other districts and further away.
• You are never limited to a small radius, so you can still find help when nobody is close by.
• Location access is optional. If you decline it, FindiPro uses your saved location, or simply lists providers without distances.

COMPARE BEFORE YOU HIRE
• View provider profiles with the services they offer.
• Read ratings and reviews from other customers.
• See when a provider has completed identity verification.
• Save providers you like for later.

CONTACT PROVIDERS EASILY
• Chat with providers in the app to explain the job.
• Send a hire request with the details of what you need.
• Request quotations and compare them before you decide.
• Get notifications when providers reply.

POPULAR CATEGORIES
Plumbing, electrical work, mechanics and vehicle repair, cleaning, carpentry, painting, gardening, moving, construction, roofing, welding, tiling, AC repair, IT support, beauty and more. Available providers depend on who has registered in each area.

FOR SERVICE PROVIDERS
Are you a plumber, electrician, mechanic, cleaner, carpenter, painter or other professional? Register as a provider to:
• Create a profile that customers can find by category, search and distance.
• Receive hire requests and quotation requests.
• Chat with customers and send quotations.
• Build your reputation with customer reviews.
• Complete identity verification to show customers you are genuine.

LANGUAGES AND COUNTRIES
FindiPro is available in English, Swahili, French and Portuguese. It started in Uganda and also supports Kenya, Tanzania, Rwanda, Nigeria, Ghana, South Africa, the United Kingdom and the United States.

SAFETY AND PRIVACY
You can report suspicious profiles or content from within the app, and you can delete your account and personal data at any time from Settings.

Download FindiPro and find the right professional for the job.
```
<!-- FULL_DESCRIPTION_END -->

**Category:** currently *Business*. Recommended: switch to **House & Home** (where Ugandan/Kenyan fundi apps and global home-service apps compete, and where users browse for this need). Record Play Console store-listing visitors and conversion for 28 days before the switch so the impact can be measured.
**Tags (Play Console → Store settings):** Home services, Local services, Handyman, Business tools (pick the closest available).
**Contact details:** use a branded support email once the domain is live (see strategy, Critical issue C2).

---

## 2. Custom store listing — Uganda, Kenya, Tanzania, Rwanda (English)

East African users search "fundi". Create a custom store listing targeted to these countries.

**App name (30/30)**
```
FindiPro: Find Fundis Near You
```

**Short description (80/80)**
```
Find fundis near you: plumbers, electricians, mechanics, cleaners. Chat & quote.
```

**Full description:** same as default, with the first line replaced by:
```
FindiPro helps you find, compare and contact fundis and local service providers – plumbers, electricians, mechanics, cleaners, carpenters, painters, gardeners and many more – in Kampala, across Uganda and East Africa.
```

---

## 3. Swahili translation (sw)

**App name (29/30)**
```
FindiPro: Tafuta Fundi Karibu
```

**Short description (77/80)**
```
Tafuta mafundi karibu: bomba, umeme, magari, usafi na zaidi. Ongea, pata bei.
```
Have a native Swahili speaker review the full description before publishing; do not machine-translate without review.

## 4. French translation (fr)

**App name (30/30)**
```
FindiPro: Artisans et Services
```

**Short description (75/80)**
```
Trouvez plombiers, électriciens, mécaniciens et artisans près de chez vous.
```

---

## 5. Graphics (to produce — not in repo)

| Asset | Spec | Content |
|---|---|---|
| Feature graphic | 1024×500 PNG/JPG | Logo + "Find trusted service providers near you" + phone mock-up of the Explore list showing km badges |
| Screenshot 1 | 1080×1920 (9:16) | Explore list, nearest first, caption: "Nearest providers first" |
| Screenshot 2 | | Category grid, caption: "Plumbers, electricians, mechanics & more" |
| Screenshot 3 | | Provider profile with reviews + verified badge, caption: "Check reviews before you hire" |
| Screenshot 4 | | Chat screen, caption: "Chat and agree on the job" |
| Screenshot 5 | | Quotation compare, caption: "Request and compare quotations" |
| Screenshot 6 | | Provider registration, caption: "Are you a pro? Get found by customers" |
| Preview video (optional) | 30 s YouTube, landscape or portrait | Search → list → profile → chat → quote |

Use real app screens with test/demo data you own; never show real users' personal data without consent.

---

## 6. Release notes template (269/500 characters)

```
• Providers are now shown from nearest to farthest, with distance in km.
• You can find providers in other towns and districts when none are nearby.
• Location access is optional – your saved location is used when GPS is off.
• Performance and reliability improvements.
```

---

## 7. Apple App Store (when an iOS build ships)

| Field | Limit | Copy |
|---|---|---|
| Name | 30 | `FindiPro: Find Local Services` |
| Subtitle | 30 | `Plumbers, Electricians & More` (29) |
| Keywords | 100, comma-separated, no spaces, no words already in name/subtitle | `fundi,handyman,mechanic,cleaner,carpenter,painter,repair,technician,hire,quote,home,Kampala,Uganda` (98) |
| Promotional text | 170 | `Find plumbers, electricians, mechanics and cleaners near you – nearest first, with distance in km. Chat with providers and request quotations.` (142) |
| Category | — | Primary: Lifestyle; Secondary: Business |

Keep the keyword field to ≤100 bytes (verify in App Store Connect) and do not include competitor trademarks.
