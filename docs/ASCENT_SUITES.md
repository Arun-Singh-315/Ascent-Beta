# Ascent Suites — Unified Brand Architecture & `Ascent Nourish` Blueprint

**Status:** Implemented (28 Dec 2026)  
**Principle:** Group Ascent into calm, flagship **`Ascent <Suite>`** pillars instead of scattered individual tools. Every medical item stays cleanly inside **`Ascent Care`**; daily food, fruits, juice, and hydration live cleanly inside **`Ascent Nourish`**. **Zero existing routes, tables, or features are removed.**

---

## 1. The 8 Flagship `Ascent <Suite>` Pillars

| Suite | Subtitle (1 line) | Owns (existing + new) | Existing Routes (kept intact) |
|---|---|---|---|
| **Ascent Day** | Plan, execute & keep promises | Things Hub, Timed Activities, Routines, Plans, Reminders, Calendar, **Promises**, **Tidy up** | `/things`, `/your-plans`, `/plans`, `/reminders`, `/calendar`, `/promises`, `/tidy` |
| **Ascent Mind** | Capture, think & learn | Thought Wall / Mindspace, Spaces, Boards, Checklists, **Library** | `/thought-wall`, `/library` |
| **Ascent Care** *(strictly medical)* | Medicines, care plans & clinical records | **Care Plan** (`+` mark): Today doses (Due / Next / Missed / Done), Plans, Records vault, Doctor visits, Refills & Stock, **Health** (steps/sleep clinical link) | `/medicine`, `/health` |
| **Ascent Nourish** *(new wellness suite)* | Hydration, fruits, juice & daily fuel | **Water** (`/hydration`) + **Nourish** (`/nourish`: Fruits, Fresh Juice, Soaked Nuts, Healthy Meals, Herbal Drinks, Weekly balance, Grocery push to Things) | `/nourish`, `/hydration` |
| **Ascent Focus** | Deep work, streaks & weekly review | Focus Sessions, Timer, **Your week**, **History** | `/focus`, `/week`, `/history` |
| **Ascent Money** | Spend, bills, budgets & alerts | Money ledger, Leaving soon, Budgets, Bills & SIPs, Verification & Fraud recovery, Charts | `/money` |
| **Ascent Travel** | Trips, bookings, live mode & splits | Travel Hub v2, Bookings/Tickets/PDFs, International Prep, Days & Places, Checklists, Bill Splits | `/travel` |
| **Ascent Vault** | Private IDs, cards & encrypted notes | Biometric/PIN Vault, Travel doc bridge | `/vault` |

*(**Buddy** stays the cross-suite assistant under its configured name on the center tab `/buddy`, reading across all suites.)*

### Key separation rule (why this feels premium)
- **`Ascent Care`** = **Medical only** (prescriptions, homeopathy/ayurveda/supplements, doctor visits, lab PDFs, reports, health vitals). Mark: minimal medical cross **`+`** (`AscentGlyph.medicine`).
- **`Ascent Nourish`** = **Everyday wellness fuel only** (water, fruits, fresh juice, soaked almonds/nuts, salads, home-cooked meals, herbal tea). Mark: clean drop/leaf badge.
- Zero medical clutter in Nourish, zero fruit/juice clutter in Care. When a meal or juice sits close to a medicine time (e.g. *Citrus juice ↔ Iron* or *Food ↔ Homeopathy*), Nourish shows only a whisper-quiet timing hint.

---

## 2. Where `"Ascent <Suite>"` Reflects Everywhere

| Surface | Today (scattered) | After (unified Suites) |
|---|---|---|
| **You tab** (`you_screen.dart`) | 3 vague groups (`Your day`, `Plan and grow`, `Insights and vault`) with 14 flat tools | Clean **`Ascent <Suite>`** cards — each suite opens its hub or lists its 2–3 sub-tools cleanly (e.g. **Ascent Care** → *Care Plan (`+`) · Health*, **Ascent Nourish** → *Nourish · Water*). *Settings* stays anchored below. |
| **Screen headers** | Raw single names (`Medicines`, `Hydration`, `Money`, `Travel`, `Things`) | Subtle suite eyebrow above title (e.g. **`ASCENT CARE`** over *Care Plan*, **`ASCENT NOURISH`** over *Nourish* / *Water*, **`ASCENT MONEY`** over *Money*, **`ASCENT TRAVEL`** over *Travel*, **`ASCENT DAY`** over *Things* / *Promises*). |
| **Home app row** (`home_airy.dart`) | Individual icons (`Care Plan`, `Water`, `Focus`, `Money`, `Things`, `Travel`, `Vault`) | Clean flagship suite icons: **`Day` · `Mind` · `Care` · `Nourish` · `Money` · `Focus` · `Travel` · `Vault`** (each tapping straight into its suite or most actionable sub-view!). |
| **Home Life shelf** (`home_life_v7.dart`) | `Water | Care Plan` mashed together in one toggle | **`Ascent Care`** (due/next/missed dose moments) and **`Ascent Nourish`** (`Water | Nourish` quick-log card!). |
| **Home glass header feed** (`home_header_feed.dart`) | Mixed tags (`CARE`, `Care Plan`, `Water`) | Consistent suite tags: **`CARE`** (only medical doses/visits), **`NOURISH`** (water/fruit/juice nudges), **`MONEY`**, **`DAY`**, **`MIND`**, **`PROMISES`**, **`TRAVEL`**, **`FOCUS`**. |
| **Feature Registry** (`feature_registry.dart`) | `AscentFeature` (`things`, `mind`, `care`, `money`, `focus`, `vault`, `travel`) | Add `AscentFeature.nourish` owning `{'/nourish', '/hydration'}`; `AscentFeature.care` strictly owns `{'/medicine', '/health'}`. Existing users keep everything unlocked automatically. |
| **Onboarding & Unlock Next** | Generic feature pitches | Clean `"Ascent <Suite>"` cards (`Ascent Care`, `Ascent Nourish`, `Ascent Money`, …). |

---

## 3. End-to-End Blueprint for **`Ascent Nourish`** (`/nourish`)

Designed around **calm, real-life healthy habits** — *never* calorie-counting guilt.  
**Full upfront CRUD everywhere:** every habit, quick-log, and past entry has visible **Add · Edit · Update · Delete (with Undo)**.

### Tabs inside `Ascent Nourish` (`Today | Habits | Insights` + quick link to `Water`)

1. **Today**
   - **Personal Hero Card** (`ASCENT NOURISH` eyebrow): animated progress ring (`4 of 6 nourished today`), warm time-of-day greeting with first name, and category jump pills (**Fruit · Juice · Nuts · Meals · Drinks**).
   - **1-Tap Quick Log strip** (zero typing!): *Seasonal Fruit · Fresh Juice · Coconut Water · Soaked Nuts · Green Salad · Warm Water · Herbal Tea · Home Meal* + quick **1-line custom add** (*"2 boiled eggs"*).
   - **Smart Fluid Link:** Logging **Fresh Juice**, **Coconut Water**, **Warm Water**, or **Herbal Tea** offers/auto-logs its `ml` straight into **Water** (`WaterDao`) with Undo — zero double logging!
   - **Categorized routine slots** (same calm separation as Care Plan):
     - **Ready now / Up next** (`Had it` / `Skip`)
     - **Missed earlier** (soft amber, zero guilt — `Had it` / `Skip`)
     - **Had today** (collapsed serene rows with exact timestamp, tap to Edit / Delete)
   - **Compact Water Card** right at the top or toggle pill linking straight into `/hydration` so Water and Nourish live seamlessly under one roof.

2. **Habits** *(your healthy menu — full upfront CRUD)*
   - Every habit shows: icon, name, category (`Fruit`, `Juice`, `Nuts & Seeds`, `Meal`, `Drink`), time & days (`Daily`, `Weekdays`, custom days), serving note (`"1 bowl"`, `"No sugar"`), **Pause / Resume**, **Edit**, and **Delete** (with Undo).
   - **1-tap India-friendly starter templates:**
     - *Morning warm water + lemon* (`7:00 am`)
     - *Soaked almonds & walnuts* (`7:30 am`)
     - *Seasonal fruit bowl* (`11:00 am`)
     - *Fresh juice (ABC / Orange / Pomegranate)* (`4:30 pm`)
     - *Coconut water / Chaas* (`3:00 pm`)
     - *Green salad with lunch* (`1:30 pm`)
     - *Light early dinner* (`8:00 pm`)

3. **Insights**
   - **7-day rhythm strip** (dot matrix per day, encouraging streak).
   - **Category balance** (*"Fruit: 6/7 days · Juice: 4/7 days · Nuts: 5/7 days · Greens: 3/7 days"*).
   - **Chronological history** grouped by day (`Today`, `Yesterday`, past days) with **upfront Edit & Delete** on every logged item.
   - **Grocery push:** 1-tap **"Add fruits & juice to Things"** creates a real Things checklist item (with Undo).

### Data Model (offline-first, sync-ready, zero risk to existing tables)
Two tiny Drift tables (following `CLAUDE.md` engineering basics: `uuid`, `createdAt`, `updatedAt`, `deletedAt`, single DAO path):
- **`nourish_habits`**: `id`, `uuid`, `title`, `category`, `servingNote`, `timeSlot` (`"HH:mm"`), `daysMask` / `everyDays`, `fluidMl` (nullable — links juice/tea/water to `WaterDao`), `isActive`, `createdAt`, `updatedAt`, `deletedAt`.
- **`nourish_logs`**: `id`, `uuid`, `habitId` (nullable for 1-off quick logs), `title`, `category`, `dateStr`, `loggedAt`, `status` (`done` | `skipped`), `note`, `linkedWaterLogId` (nullable — cascades Delete/Undo cleanly!), `createdAt`, `updatedAt`, `deletedAt`.

*(Backup automatically includes all Drift tables via `.ascentbackup`!)*

---

## 4. Phased Rollout Plan (Safe & Clean)

1. **Phase 1 — Foundation (`Ascent Suites` registry + You + Headers):**
   - Update `feature_registry.dart` (add `AscentFeature.nourish`, keep `AscentFeature.care` strictly medical).
   - Add reusable `suiteEyebrow` support (or clean eyebrow line on `AscentScaffold` headers).
   - Regroup `you_screen.dart` into clean **`Ascent <Suite>`** cards (zero lost entry points).
2. **Phase 2 — Build `Ascent Nourish` end-to-end:**
   - Drift tables + DAO + migration (`nourish_habits`, `nourish_logs`) + `build_runner`.
   - `NourishScreen` (`Today | Habits | Insights`) + `NourishHabitForm` + starter templates + Water cascade link + Grocery push to Things + full upfront CRUD with Undo.
   - Route `/nourish` registered in `router.dart`.
3. **Phase 3 — Reflect across Home, Briefing & Docs:**
   - Home app row, Home Life shelf (`Ascent Care` separate from `Ascent Nourish`), `home_header_feed.dart` suite tags, `briefing_script.dart`, `PRODUCT.md`, `DESIGN_SYSTEM.md`.
   - Unit + widget tests covering Nourish CRUD, Water cascade Delete/Undo, suite grouping, and `320 px @ 2.0×` text scale.
