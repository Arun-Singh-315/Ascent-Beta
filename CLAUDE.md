# Ascent — Product & Design Constitution

**This file is the single source of truth.** `AGENTS.md`, `GEMINI.md`, and everything in `docs/` must agree with it. If any other document or old handoff conflicts with this file, this file wins. Update the other file to match; never "pick one" silently.

---

## 0. What Ascent is

**Ascent is a premium personal operating system.** It is not a job-prep app. It is one calm, iPhone-quality place where a person plans their day, captures thoughts, takes care of themselves, and grows. It works fully offline. When it's online it adds features but never depends on them.

### Product pillars (this order is also the navigation and priority order)

| Pillar | Hero surface | Contains |
|---|---|---|
| **Today** | **Home** | Header, Now card, today's timeline, user-chosen widgets |
| **Plan** | **Things Hub** (hero product) | To-dos, timed activities, routines, plans, reminders, calendar |
| **Think** | **Thought Wall / Mind Space** (hero product) | Thoughts, spaces, boards, checklists, conversions to Things |
| **Live** | Life shelf | Hydration, medicine, walk, money, breaks (Chai), focus |
| **Grow** | Growth hub | Learning/courses, momentum challenges, analytics, optional career tools (pipeline, DSA, interview prep, resume) |
| **Glue** | **Buddy** (the assistant, under its configured name) | Planning together, quick commands and briefings across all pillars |

Modules in *Live* and *Grow* can be switched on or off by the user. Career tools are **off by default** and are just another optional module.

---

## 1. North star: USER EASE ("never later")

The user must never think *"I'll fill this in later."* Every rule below serves this one.

1. **Value in 10 seconds.** Every create flow can be finished with **one field** (usually a title) and one tap. Everything else is optional, has a smart default, and is shown progressively ("Add time", "Add reminder", "More options").
2. **Minimal required setup.** Onboarding has 5 short swipeable screens (welcome, name, birthday, look and starting features, done). **Name and birthday are required** (the user's call); everything else has a default. Never block entry behind goals, permissions or data import, and ask for permissions only as an optional button.
3. **Ask at the moment of need.** Request permissions (notifications, location, health, biometrics) only when the user turns on the feature that needs them, with a one-line reason. If they refuse, the feature still works in a reduced form.
4. **Smart defaults everywhere.** Time = next free 30-min slot, date = today, reminder = 10 min before, category = inferred from text, water goal = 2,000 ml, etc. Defaults are visible and editable in place.
5. **Capture from anywhere.** One global capture entry (on Home, Buddy's "Ask or add anything" field; long-press / share sheet / Buddy elsewhere; Home has no separate capture bar, the user's call, Dec 2026) that accepts natural language ("call mom at 6", "idea: …", "spent 250 on lunch") and routes it to the right pillar, with Undo. **One brain for every box (Dec 2026):** the shared router (`parseQuickCapture`) reads every line the same way wherever it's typed. A repeat said in words ("pay SIP every 10th", "call mom every Sunday at 7pm", "remind me daily to stretch"; pure `repeatFromText`) becomes one repeating reminder; a plain "gym daily" stays a routine. The Things box sends a line on when it belongs elsewhere ("spent 250 on lunch", "water 500", "idea: …", "remind me …"), and Mind only when the line says so at the start ("todo: …", "remind me …", "spent …"; `capturedElsewhere`), each with "Added to …" and Undo.
6. **No dead ends.** Every card, tile, badge and preview row has a journey: view → edit → act → delete (with cascade cleanup and Undo). No dummy tiles, no "Coming soon" on visible primary surfaces. **A tap moves you forward (the user's call, Dec 2026):** tapping an item opens the screen it lives on, scrolled to it, with it lit for about a second (`AscentSpotlight`); it never just unfolds in place or lands on a general screen. Link with `context.open('/things?focus=<task>')`, `/reminders?reminder=`, `/thought-wall?thought=` or `planRoute(id, step:)`. **Delete is never hidden (the user's call, Dec 2026):** every detail and edit panel of something a person made (to-do, payment, medicine, note, thought, reminder, plan) shows a **Delete** button in plain sight (`AscentButton.destructive`, with Undo), besides any swipe, hold or ⋯ menu.
7. **Empty never means blank.** Every empty state follows §6.1: it teaches, offers a one-tap start, and gives tappable examples or templates that create real (editable) items right away.
8. **Forgiving.** Destructive actions use Undo snackbars first; confirm dialogs only when the action can't be undone. Missed streak days are forgiven (grace day) and never shamed.
9. **Preview caps.** Home and dashboard previews show at most 4 items with "Show all"; lists handle 0 / 1–10 / 100+ items without layout breakage.

---

## 2. Non-negotiable engineering rules

1. **Tokens only.** No `Color(0x…)`, `Colors.*`, raw `TextStyle(fontSize: …)`, magic padding or ad-hoc radii in feature code. Everything resolves through the theme (`AscentColors` / `AppColors` / `context.glass`, `AscentTextStyles`, `AppSpace`, `AppGeometry`). Literals live **only** in `lib/app/theme/` and `lib/core/theme/`.
2. **One pattern = one component.** Each pattern has exactly one shared widget (§6). Never build a per-screen button, input, empty state, sheet, dialog, switch, segmented control, chip or snackbar.
3. **One input = one container.** A text input is a single enclosure (`AppTextField` / `AppComposer`). Never a bordered/filled field inside another bordered/filled box. Inner `TextField`s set `border`, `enabledBorder` and `focusedBorder` to `InputBorder.none`; focus is shown only by the container's border turning action-colored. `OutlineInputBorder` is not allowed in feature code.
4. **Light and dark are a token swap.** One widget tree. Dark mode never gets a separate layout.
5. **Assistant identity is configurable, never hardcoded.** UI, routes and prompts read the configured name (`settings` → defaulting to `AppConstants.assistantName`). The string literals "Riya", "Aria" or "Jarvis" never appear outside `AppConstants` and the settings presets list.
6. **Copy quality.** Correct plurals ("1 thought" / "2 thoughts"); title-case names; time-based greetings (morning 5–12, afternoon 12–17, evening 17–21, night 21–5); empty numbers show "–", never "0 ml" or "0 min"; sentence case for buttons and titles.
7. **Offline first.** The local Drift database is the source of truth; the UI reads only from it. Network features (weather, sync, online assistant, integrations) are additive, fail quietly and show an "Offline" state instead of errors.
8. **Performance.** Home's first frame is under 100 ms of work after data is ready. No continuous GPS or animation loops while off-screen; animations pause when not visible or when reduce-motion is on.
9. **Accessibility.** Tap targets ≥ 44 pt. Zero overflow at 320 px width and text scale 2.0. Text contrast ≥ 4.5:1 (3:1 for large text and icons). Every icon-only control has a `Semantics` label / tooltip.
10. **CRUD completeness and cascade.** Anything a user creates can be edited and deleted. Deleting cascades: reminders, scheduled notifications, timers and links are removed, with no orphans.
11. **Classification integrity.** A plain to-do has no timer/play control. Timed activities have countdown/stopwatch and focus sessions.
12. **No dead code.** When a feature is removed or replaced, purge its screens, routes, providers, DAOs, seeds, assets and tests in the same change (keep DB tables and migrations if user data or backups depend on them).
13. **Tests.** New behavior ships with widget/unit tests, including empty, 1-item and 100+ item states, light and dark, and text scale 2.0.
14. **Tests follow the code, always.** In the same change that updates or removes a feature, update or delete its tests: no test may assert behavior that no longer exists. Keep the suite small and sharp: one clear test per behavior, no duplicates, no tests of removed UI. A failing test is never left red: fix the code, update the test, or delete it if it checks something obsolete. Before committing, grep the tests for the keys, texts and routes you changed or removed.

---

## 3. Visual language: Apple-premium iOS

The look is **iOS system design**: grouped backgrounds, clean white/graphite cards, one blue action color, hairline separators, large titles, generous whitespace, restrained color. **Premium = restraint + precision + motion**, not more gradients.

### 3.1 Color roles: one palette, Calm Blue

Ascent has **exactly one palette, Calm Blue** (`lib/app/theme/calm_blue_palette.dart`), mirrored for light and dark. There are no theme presets. Never add a second palette, a preset picker or per-screen colour overrides (`Theme(data: …)` wrappers that swap colours). Widgets only ever use roles. **One approved exception (the user's call, Dec 2026): Buddy.** Its pages wear `BuddyLook` (`lib/features/buddy/buddy_look.dart`), which swaps the same roles for the sky `BuddyPalette` (`lib/app/theme/buddy_palette.dart`: a muted, matte sky → mint → peach wash by day and deep navy by night, with no shine, gloss or glow; see-through cards, a friendly blue for actions, and a clear 1 px border on every card, chip, pill and reply so nothing looks loose; no purple) so Buddy feels like its own place; meaning colours (success, warning, danger) stay Calm Blue's. No other screen gets a look of its own. When a palette, preset or theme variant is retired, delete its files, enum values, providers, pickers, tests and docs in the same change.

Widgets read colours from `context.tokens` (`AscentTokens`, `lib/app/theme/ascent_tokens.dart`), which also holds the pillar kinds (think, commit, care, water, money) and the Home zone tints. Dark mode is a neutral charcoal, designed on its own rather than inverted navy.

Calm means easy on the eyes: muted, slightly desaturated blues, deep-navy ink by day and soft off-white ink by night (never pure white on pure black), no glossy gradients, glows, sparkles or neon. Body text ≥ 7:1, secondary and hint text ≥ 4.5:1 on its surface.

| Role | Light | Dark | Use |
|---|---|---|---|
| `canvas` | `#F2F5F9` | `#111317` | Page background (grouped) |
| `surface` | `#FFFFFF` | `#191C22` | Cards, grouped list cells |
| `surfaceElevated` | `#FFFFFF` | `#20242B` | Sheets, dialogs, menus, popovers (opaque) |
| `surfaceRecessed` | `#E8EDF3` | `#20242B` | Segmented tracks, empty-state tiles (inputs have no fill, §6.5) |
| `separator` | `#D6DEE8` | `#2B3038` | 1 px hairlines |
| `label` | `#1A2332` | `#E8EBEF` | Primary text |
| `labelSecondary` | `#4A5668` | `#AAB2BD` | Secondary text |
| `labelTertiary` | `#5B677C` | `#8D96A3` | Hints, placeholders, timestamps |
| `action` | `#2F68C8` | `#8EB1EC` | Links, active icons, focus, selection |
| `actionFill` | `#2F68C8` | `#3A66B8` | Filled primary buttons (white label) |
| `onAction` | `#FFFFFF` | `#FFFFFF` | Text on filled action |
| `actionTint` | `#E6EEF9` | `#1B2A42` | Tonal buttons, selected chips, user chat bubble |
| `success` | `#2E8B57` | `#5DBB84` | Completion, switches on |
| `warning` | `#B7731F` | `#E0A458` | Due soon, streak flame |
| `danger` | `#C0392F` | `#E8776D` | Overdue, destructive |
| `star` | `#D9A514` | `#E6C35A` | Importance star only |

Pillar tints (small icon tiles, charts, header accents only — never full-screen fills):
Plan = `action`, Think `#2F8F8A` teal (no purple anywhere; the user dislikes it), Live/health `#FF2D55`, water `#3A9CC9`, money `#3A9A63`, Grow `#FF9500`, Assistant gradient `#5E5CE6 → #BF5AF2 → #FF6482`.

Rules: one filled `action` button per screen region. Color carries meaning; it is never decoration. No 2 px outlines; all borders are 1 px `separator`.

**Logo: "Sunrise peak" (the user's call, Dec 2026).** A bright dawn tile (sky → mint → peach, never black or navy), a small first step, a bold `action`-blue peak and the sun rising behind the summit. One drawing everywhere: `scripts/draw_logo.py` makes the launcher icons (Android adaptive and iOS, via `flutter_launcher_icons`) and `assets/images/logo.*`; `AscentMarkPainter` paints the same mark in the app. The launch background is the light `#D7EAF6`.

### 3.2 Typography

- Families, bundled in `assets/fonts` so they work offline: **Inter** for all UI, to-dos, numbers and, by default, thoughts (`AscentTextStyles.thought`); a person can switch thoughts to the book serif (**Source Serif 4**) in *Make it yours*, otherwise Source Serif 4 appears only inside the book reader; JetBrains Mono only for timers/code. Newsreader is not bundled. DM Sans, Plus Jakarta Sans, Bricolage Grotesque and Merriweather are retired. Numbers in timers/stats use tabular figures.
- New code uses the Home v7 roles in `AscentTextStyles` (Inter Tight for headings and numbers, Inter for text): `hello` 17/500, `greeting` 26/600, `section` 19/600, `nowTitle` 21/600, `bigNumber` 26/600, `value` 19/600, `row` 16/400, `thought` 15/400 (1.4), `label` 15/600, `meta` 13/400, `eyebrow` 11.5/700, `button` 14/600 (32 pt small buttons). Older styles move to these roles screen by screen.
- iOS scale (size/weight, letter-spacing): Large Title 34/700 (-0.4) · Title 1 28/700 · Title 2 22/700 · Title 3 20/600 · Headline 17/600 · Body 17/400 · Callout 16/400 · Subhead 15/400 · Footnote 13/400 · Caption 12/500.
- Home section headings all use one token (`AscentTextStyles.homeTitle`, Title 3). Never invent sizes.

### 3.3 Shape, space and depth

- Continuous (squircle) corners: cards 20, grouped list 12, controls/inputs 12, panels 24, floating composer 24, chips/pills 999, icon tiles 8 (30 px) / 12 (44 px).
- Spacing scale: 4 · 8 · 12 · 16 · 20 · 24 · 32 · 40. Screen gutter 16 (20 on ≥ 400 px). Section gap 28.
- Depth: light cards use a soft shadow (`y 2, blur 12, black @ 5%`) and no border; dark cards use no shadow, a fill only, and an optional 1 px `separator`. **Home is the exception (the user's call, Dec 2026): calm white.** The page is near-white with a faint cool wash (`BackdropTone.homeWhite`, `homePage`). Every section (`HomeRegion`, `homeCardDecoration`) is a white card with a 1 px hairline edge (`homeCardEdge`) and a soft shadow; the top card (`homeTopCardDecoration`) is the one coloured thing on the page, **steel blue** (`homeTopTop` → `homeTopBottom`, `homeTopEdge`; a deep night blue in dark mode, `homeTopNight*`), with the logo's sunrise peak drawn faintly in its top-right corner (matte, no glow). Its contents use the night colours with blue-tinted whites for secondary text (`onTopLabelSecondary`, `onTopLabelTertiary`, ≥ 4.5:1) and see-through whites (`onTopFill`, `onTopLine`) for anything boxed. **The header is alive:** under the date, your name stays large while the quiet line above it turns every 4 s (`LiveRotator`, pure `mastheadLines`): the greeting, a line for the time of day, time left today, and the streak, never the top card's own numbers. **Minimal text on Home (the user's call, Dec 2026):** section headers are a quiet outline icon (`HomeOutlineIcon`: dark glyph, thin grey edge, no colour) and a title, with no counts or sub-lines; empty states show an outline icon, a title and one button (the why is read to screen readers only); the Now card shows no kind label ("Task"). At night every card is graphite with a border.
- Inset grouped lists: rounded group, hairline separators inset 16 from leading (after the icon tile), chevron trailing, 30 px rounded-square tinted icon tile.

### 3.4 Materials (glass)

- `GlassSurface` (blur 24, tinted fill, 1 px white @ 10% rim) is **only** for persistent chrome: tab bar, collapsing nav bar, floating composer, live session bar. It falls back to solid when reduce-transparency is on.
- Overlays (sheets, dialogs, menus, pickers, tooltips, snackbars) are **opaque** `surfaceElevated` via `OpaqueOverlaySurface`, with shadow and a black @ 40% scrim. Never glass.

### 3.5 Motion and haptics

- Springs over curves: default `SpringDescription(mass: 1, stiffness: 300, damping: 30)`; fallback `Curves.easeOutCubic` 250–350 ms. Exits 200 ms.
- Press: scale 0.97 with spring back (`AscentPressFeedback`). Lists: staggered fade+rise 8 px, 30 ms apart, first 6 items only.
- Card → detail uses a shared-element (`Hero`) transition. Panels fade and scale in (0.96 → 1); full-screen pages slide in.
- **Hold and throw** (`AscentThrowable`, the one shared widget): holding a thing or a Home thought lifts it off the page as a small floating card while up to five actions float up around it. Drag it onto one or flick it that way and it flies there (pure `throwHit`); let go without moving for the old long press (select on Home, menu in Things); let go elsewhere and it springs back. Throws run the same actions as the menu (`runActivityAction`), with the same Undo. Mind's board lifts its own card and can be flicked at its dock (To-do, Archive, spaces). Matte, no glow; nothing animates unless an item is held.
- Completion moments: the one done mark is `AscentTick` (a matte tinted disc with a thin stroke; never a solid, shiny badge, and no tick icons on worded buttons); its check draws itself (250 ms) + `AscentHaptics.lightImpact`; streak milestones get one tasteful celebration (no confetti storms).
- Haptics: `selectionClick` for toggles/chips/segments, `lightImpact` for send/complete, `mediumImpact` for destructive confirm. Always call `AscentHaptics`, never `HapticFeedback` directly, so the person's *Touch feel* choice (Full / Subtle / Off) applies everywhere.
- Personal choices live in *Make it yours* (`appearanceProvider`): light/dark, text size, Home room (density), thought typeface, motion (Auto / Lively / Still), touch feel and start screen. They change size, room, motion and touch only, never colours (§3.1).
- Reduce-motion: replace movement with fades; stop ambient loops.

### 3.6 Controls

Use the shared widgets: `AscentSwitch` / `AscentSwitchRow` (iOS-style, `success` track), `AscentSegmentedControl`, `AscentStepper` (the one − | + control: a small 32 px pill with a hairline between the halves, each half a 44 px tap; never big round − and + buttons), `AscentDialog` (iOS alert layout), `AscentSheet`, `AscentPopupMenu` / `AscentActionMenu`, `AscentSnackBar` / `showUndoSnackbar`, iOS activity indicator for loading, skeleton shimmer for content loading. Scroll physics: `BouncingScrollPhysics` everywhere, set once by `AscentScrollBehavior` on the app (no glow, no stretch, no scrollbar over content). Input labels sit above the field (`FieldLabel`, built into `AppTextField`), never on its border; the theme sets `FloatingLabelBehavior.never`. Never use raw Material `Switch`, `AlertDialog`, `DropdownButton`, `showModalBottomSheet`, `SnackBar` or `CircularProgressIndicator` in feature code.

---

## 4. Navigation

- **Tab bar (glass):** Home · Things · *Buddy (centre, shown with the configured assistant name)* · Mind · You. There is one helper: Buddy chats and answers (AI with a key) and, on the phone, adds quick commands at once ("call mom at 6", "spent 250 on lunch") through the same capture as Home's +, with Undo. The full quick-commands chat (voice, history, reviews; `AiAssistantScreen`) is one tap away at `/quick-commands` (Buddy's bolt button), and `?thought=` links still open it. "You" holds Life & Grow modules, Vault, Analytics, History and Settings as an inset grouped list. Reminders live inside Things (no duplicate tab).
- Large collapsing titles on every root tab; standard back chevron + title on pushed screens.
- Back from a non-Home tab goes to Home; double back on Home exits.
- Global capture is reachable on Home (Buddy's field), Things and Mind.

---

## 5. Hero surfaces

### 5.1 Home — "your day at a glance, alive"

Order (users may reorder/hide everything below the Now card from *Customize Home*):

1. **Living header.** Greeting + title-cased name + date, with a time-of-day scene that changes smoothly (cross-fade over 2 s) across four periods:
   - **Morning (5–12):** soft dawn gradient (peach → light sky), rising sun glow.
   - **Afternoon (12–17):** clear bright sky, light clouds drifting slowly.
   - **Evening (17–21):** golden hour → dusky rose/violet, sun near the horizon.
   - **Night (21–5):** deep indigo/midnight gradient, moon and a gentle aurora ribbon; "Quiet hours" badge when do-not-disturb is on.
   - Dark mode dims every scene by about 35% and keeps text ≥ 4.5:1. Weather (if online and allowed) adds a one-line condition chip; offline shows nothing (no error).
   - The scene compresses into the large-title nav bar on scroll (parallax 0.5).
2. **Top card + Now.** The top row is only the date (tap for Your days), the light/dark switch and the avatar; the weather sits beside the greeting. Under the date row, "Good evening" over your name; then one bordered card (`HomeNowPanel`) with the Now card flat inside it (`HomeNowCard(bare: true)`), any rituals, and a row of three numbers split by hairlines (things left, water, and spent this month while Money is on, else focus; `HomeRingCards`, each opening its screen, the water one still slides to add glasses). Right under the card, your features as plain icons in their feature colours, with no names in one thin-bordered strip that always fits across (`HomeAppRow`; each a 44 px tap with its name as tooltip and spoken label). **Now card** (`HomeNowCard`, logic in the pure `resolveNowFocus`). One card answering "what should I do now?" with one primary action. Priority: running/paused session (live timer, Pause/Resume) → overdue activity → overdue reminder (not already shown as an activity) → due medicine (Taken) → a rest day or a day that has slipped (below) → due activity, earliest scheduled first (Done, or Start for timed) → next scheduled activity ("Up next") → "All done for today" → "Your day is wide open" + **Plan your day**. A quiet "Then: …" line shows the following item. **When the day slips** (pure `daySlip`: nothing done and 2 planned things missed, or 3 missed since you were last active) the plan's later alarms stop, with the app closed too, and one "Everything okay?" asks instead (in the Now card, or as a smaller block right under medicine that is due, so both show): **Replan from now** fits what's left into the rest of the day; **Not today** makes it a rest day (fever, unwell, tired, busy, day off): things move on, the calendar keeps the record (`day_states`), and Ascent wishes you well. Telling Buddy "down with fever" does the same. Medicine, starred things and reminders you set on their own always ring. All of it has Undo.
3. **Quick tools row.** The user's chosen shortcuts (`HomeShortcutPanel`).
4. **Today timeline.** At most 4 rows for Things today, with "Show all". A row whose words name an action gets the same one-tap button as in Things (`ThingActionButton`, read by the pure `thingActionFor`): "Call mom" calls, "Text Rahul" opens his WhatsApp, "Watch Dune trailer" opens YouTube, "Listen to Arijit" plays music, "Go to Phoenix mall" opens directions, "Order on Swiggy" opens Swiggy, a link opens. In the Now card that action is the main button, with Done and More beside it, and a reminder gets it as a notification button.
5. **Mind preview.** The latest 2–3 thoughts plus an inline "What's on your mind?" capture field (one container).
6. **Life shelf.** Small labelled boxes (`HomeGroup`: a rounded outline with the title and its icon written into the top edge, the user's call, Dec 2026), never one long box and never a row that scrolls sideways. **Life** holds Water | Medicine, **Work & wallet** holds Focus | Money: each box shows one card at a time with an `AscentSegmentedControl` toggle on top that swaps it in place (Life opens on Medicine while a dose is due). Each card keeps its one-tap log action. Medicine reads like the Medicine screen: one line per moment ("8:00 am · Heart · 3"), a tick once taken, one **Take** while it is due (amber when late), "Later" otherwise, at most four with "N more", and "done/total" moments in its title. Under it, **Back to it** (`HomeContinueRow`, its own `HomeGroup`) shows what you played within 12 hours (pure `continueItems`, each title once): the newest as a card with title, artist · app, when ("12 min ago") and **Play**, and up to two earlier plays as quiet lines; a tap opens that app and resumes only its own player. What was played is read only from media playback notifications (with the notification access the music companion already uses), kept on the phone (at most 20, `MediaHistory.kt`) and forgotten by holding the card. A `t.me/…` link in a to-do opens that channel in Telegram.
7. **Buddy card** (`HomeBuddySection`, logic in the pure `buddyInvite`). Sits right under the Now block by default. Buddy's mark, the configured assistant name and its question (tap opens Buddy, growing out of the card), and a **Right now** live ticker (`BuddyTicker`, facts from the pure `buddyFacts`) that turns through a plan under way, what slipped, a waiting dose, what's next, free time, water and your plan record (tap opens what the fact is about, swipe turns it); when a plan is being shaped but not yet added it says "Your plan is waiting" with **Continue your plan**. Otherwise chips answer the question ("Plan my evening", "Plan tomorrow"). Nothing unfolds in place. Below sits the "Ask or add anything" field. While typing, one line says what sending will do ("Adds To-do · today 6:00 pm · Things", "Ask Riya", "Opens Riya to plan it together"). Sending adds at once (a clear time with no day means today, or tomorrow once it has passed) and Buddy's reply appears in the card with **Undo** and **Open**; a question about today (what's next, what's left, what slipped, water, medicine, free time; pure `buddyAnswer`) is answered right in the card; a plan request or any other question opens Buddy. A question is never filed away as a thought.

Home is never a wall of cards: at most 7 sections visible by default, 28 px between sections, one heading style.

### 5.1a Medicine — calm with a long list (the user's call, Dec 2026)

- **Today** is one list of moments, not a card per pill: each time is one line ("9:00 am · Heart · 3 · Vitamin D3", pure `momentSummary` folds a care plan's medicines into its name and a count), with how it stands (Late, Now, Later, Done) and **one tick** that takes everything due then (Undo). The top counts *times* ("2 of 6 times done today"), never pills, and has no bar. Tapping a moment opens a panel with each dose, **Take all** and **Later**.
- **Only what needs a hand** shows above it (`MedicineHeadsUp`): a medicine running low within 5 days (pure `runningLow`, from stock and doses a day; not when the course ends first) with **Remind me to buy** (a reminder at 6 pm, or 10 am tomorrow), and a course ending within 3 days (`endingSoon`).
- **Keep reminding until taken** (on by default, a switch on the Medicines tab): a dose moment not marked taken reminds again 15 and 30 minutes later ("Still not taken: …"); marking it taken takes the follow-ups back.
- The Medicines tab groups by care plan ("Heart · 4 medicines").

### 5.1b Money — reasons to use it (Dec 2026)

- The summary shows **Saved** (income − spent, green) or **Over by** instead of a signed "Net".
- **Coming up** (pure `upcomingPayments`): repeating payments due within 10 days, as subscriptions ("Netflix · ₹649, Renews in 3 days"), SIPs and other savings ("SIP · Axis Bluechip", from the Investments category or words like SIP, mutual fund, Groww), and bills, with what SIPs come to a month. **Remind me** adds a reminder that repeats with the payment (monthly on its date, or weekly).
- **Ways to save** (pure `moneyTips`, at most three, biggest first, only when there is one): food out this week and what cooking two of those at home keeps; what repeating payments cost a month and the one to drop; the category up most on the same days last time. Each opens the payments it is about. With tips showing, the whole Money page scrolls.

### 5.2 Things Hub — the planning hero

- **Simple first.** A strip of days (swipe for other weeks) and **one list** for the chosen day: everything with a time (to-dos, timed activities, medicine, reminders) in time order, a red **Now** line on today, "any time" things after it, and a quiet trip line when one is on or coming up. A kind dot marks each row (action = thing, care = medicine, warning = reminder). No tabs, no extra cards.
- Above the list: one progress line ("4 left · 2 done" with a thin bar) and a **Someday** button for undated to-dos. **Plans** has its own button on the header; Routines, Calendar, Reminders and History live in the ⋯ menu.
- Medicine due at the same time folds into one row ("Medicine · 2 doses, 1/2 taken") that opens Medicine; its arrow shows the doses to tick in place.
- **Quick add** at the bottom (floating `AppComposer`): type naturally ("gym 7am tomorrow 45m") → parsed live into chips (date, time, duration, reminder, category) the user can tap to adjust before saving. Enter saves with only a title.
- Rows: checkbox (circle, draws on complete) · title · one meta line (time · duration · category tint dot) · star for importance. Swipe right = complete, swipe left = reschedule / delete (themed action containers, no white gaps). Long-press = hold and throw (§3.5), or the context menu when let go.
- Timed rows show a play control; starting one shows the shared `LiveSessionBar`.
- Done items stay in place, faded and struck through, so the list reads as the day's story; completing offers Undo.
- Overdue items are grouped at the top with a single "Move all to today" action.
- **Reminders can repeat** (`repeatRule` on the reminder, pure `reminder_repeat.dart`): every day, weekdays, weekly on a day, monthly on a date ("Monthly on the 10th" for a SIP; a short month uses its last day), or every 2–3 days. One reminder that moves on, never copies: **Done** moves it to its next time (with Undo), and one missed on an earlier day rolls forward on its own. Rows show how it repeats.

### 5.3 Thought Wall / Mind Space — the thinking hero

- Feels like a calm, tactile board: thoughts are cards with a soft paper feel on the `canvas`, in a masonry layout, grouped into **Spaces** (user-coloured with pillar tints).
- Capture is instant: an inline composer at the top, voice input, paste-to-thought, share-sheet target. A thought needs only text; the space defaults to the last used one.
- Each thought supports: pin, colour, checklist, convert to To-do / Reminder (opens the Things quick-add pre-filled), link to other thoughts, merge, archive, share.
- Board view lets thoughts be dragged and grouped with spring physics; list view for quick scanning; search across all spaces.
- Opening a thought uses a Hero expand into the detail sheet.

### 5.4 Buddy and the quick-commands chat

Buddy (`BuddyScreen`, §3.1 exception for its look) is the centre tab. The rules below describe the quick-commands chat it opens.

- App bar: back, centred assistant name, opaque overflow menu.
- Empty state: sparkle tile + "How can I help?" + 2×2 suggestion grid (`surfaceRecessed`), contextual to the time of day; it disappears after the first message.
- Background: the calm sky backdrop (plain night canvas in dark), no doodle. User messages: right-aligned `actionTint` bubble. Assistant replies: a `surface` card (radius 20, soft light shadow, 1 px `separator` in dark), full-width markdown (`flutter_markdown`, 8 px paragraph spacing), with a small name label at the start of a turn.
- Action row under replies: Copy, Regenerate, Thumbs (icon-only, `labelTertiary`). At most 2 follow-ups, only under the latest reply.
- Floating `AppComposer`: safe-area aware, mic when empty, spring-scaled send when there is text.
- Action results render as live record cards (e.g. a created to-do) with inline edit/undo.
- **Plans are written on the plan pad, not in Buddy's chat (the user's call, Dec 2026).** Any plan request ("plan my evening", "plan tomorrow", Buddy's or Home's plan starters, Home's **Plan your day**) opens the pad (`openPlanPad`; "tomorrow" opens it for tomorrow), and Home's Buddy card says "Your plan is waiting" with **Continue your plan** while a pad draft exists. Before the first message Buddy opens calm, like a fresh chat (`_Hello`): its mark, "Good evening, Arun.", "What should we plan?", a **Write a plan** link, and four starters in a 2×2 grid (the plan that fits the hour first, plus "What's left today?"). The "Right now" card shows only when there is something to nudge about; nothing else sits on the first screen. While planning, a step bar (`BuddyPlanSteps`: Tell me → Shape it → Add it) is pinned above the chat with one line saying what to do now. Once a plan is added, a "What next?" card (`BuddyAfterAdd`) offers See the plan, See it in Things, Plan tomorrow, Start a new plan and Back to Home. The on-phone conversation lives in `buddyPhoneSessionProvider`, not in the screen, so going back, switching tabs or reopening Buddy from Home keeps what was said. Plan rows show length, end time ("until 6:45 pm") and repeats; the plan header shows the count, total time and end.
- **Planning feels serious.** Every plan card opens with a brief (`BuddyPlanBrief`): big numbers for time planned, how full the window is and the window itself, a timeline bar of the blocks with the gaps showing, and **Buddy's checks** (pure `planChecks`: overlaps, more than 2 h with no pause, running into 10 pm wind-down, already late), each problem with a one-tap fix (Line them up, Add a break, Make it lighter, Start from now). Tap answers that change the plan (Start 30 min later, Add a break, Lighter; pure `planTweaked`) change the times on the card itself, with or without a key.
- **Plans** (`/your-plans`, `YourPlansScreen`; a **Plans** button on Things' header) keeps every plan for good: Running, Coming up and Past. Many plans can run at once; each is one plain row of text ("Day 6 of 30 · 2 of 3 today · Next: DSA at 7:00 pm"), and a half-written plan shows on top as **Continue your draft**. **The plan pad (the user's call, Dec 2026):** plans are written and changed on one plain screen like a list on paper (`PlanPadScreen`, pure `plan_pad.dart`; `/your-plans/new`, `/your-plans/edit?id=`): an optional name, the day, then one line per thing ("gym 45m", "call mom at 7" parsed by `parseQuickAdd`). A line with a time keeps it; a line without one follows the line before (its time in grey). Tap a line's time, words or length to change them in place; swipe it away (Undo); hold and drag to reorder (a dragged line follows the one above). Back leaves at once when nothing changed, else asks **Keep as draft / Discard**. **Add** / **Done** is the only moment anything is written, and editing writes only what changed, with one Undo. No cards, rings, bars, versions or step bars while writing; a plan's page has an **Edit** button that opens the same pad. When two plans want the same time, one line says so with **Move after** (pure `planClashes`). A name never goes stale: "Tomorrow" shows as its weekday (`planName`). Each has its own page (`PlanPageScreen`, writes through `PlanBook`), the same while it runs and long after it's done: progress, timeline, every step (tick, start, change, add, remove), the plan's nudges (off, at the start, 5, 10 or 30 min before, or quiet for one step), its reminders, what moved to another day and its routines. Its menu renames, moves the day, uses it again, shares and deletes, with Undo. **Micro steps:** any step can be split into parts ("Gym" → Warm-up · 10 min, Squats · 20 min…). **Break it down** suggests parts that fit the step's length (pure `breakDown`, offline kits for gym, study, DSA, cleaning, cooking, packing and more, else get ready / do it / wrap up); **Edit parts** takes one part per line, and timed parts make the step grow to fit. Parts live in the step's to-do notes as tick lines (`microSteps` / `withMicroSteps`, no new table), so Things counts them too; the current part is lit, ticking the last offers to finish the step, and every change has Undo (`PlanBook.setMicroSteps`). Reached from Home's plan strip, Buddy's header and after adding, Things' ⋯ menu, You, and any plan notification. **Plans of many days, without copies (the user's call, Dec 2026):** a plan can run for days, weeks or months (**Runs for** − / +, or weekdays only). It is stored once as a recipe (`PlanRecipe`, pure `plan_recipe.dart`: steps, which days, start, breaks, days off) inside the plan; only *today's* steps become to-dos (`PlanDays.rollOver`, run at start, on every data change and at midnight), and each past day is kept as a one-line tally for progress. Steps either **flow** (follow the one before) or keep a **fixed time** ("Keep this time"); a step can be **nice to have**. Moving keeps your gaps and only pushes later around fixed steps (pure `reflow`). Changing a step by hand on a plan of many days changes it for the days after (`adoptToday`); parts start unticked each day. **The knobs** (`PlanKnobs`, below the steps, one tap each with Undo): Start now, ◀ 15 min ▶, each step − / +, breaks − / +, runs for − / +, Drop nice-to-haves, Not today. Home's plan strip offers **Start from now** when a plan is running late. **No progress visuals for now (the user's call, Dec 2026):** no rings, bars, strips or "How it's going" cards on plans; counts are plain text ("2 of 3 today").
- **Personal.** `planRecord` learns from the last two weeks of plans: plans kept, a streak of days, the time of day you get most done, and what tends to slip. Buddy shows it as **Your record** and Home's ticker mixes it in.
- **Planning with Buddy is a conversation about one living plan.** Plan first: from the first message Buddy shows its best plan; every message after is a change ("move gym to 7", "drop dsa", "lighter") and a new version appears with a short change note. Replies are one line; the plan card is the answer, never a paragraph. The newest version is the living card (`BuddyPlanCard`): it morphs (new rows slide in, changed rows glow with the old time fading, removed rows fold away), rows can be tapped to change or swiped away, and **Add to my day** adds it (with Undo). Earlier versions are small pills (`BuddyPlanPill`) you can open and go back to. After a plan, tap answers offer quick tweaks (Start later, Add a break, Lighter). Repeating items become routines. **After adding**, the plan is kept (`buddy_plans`, via `BuddyPlans`): Home's Now card shows a strip under it ("Your evening · 1 of 3", a thin bar, "2 missed · Next: DSA at 7:00 pm" from `planNowLine`; "Next" never names a step already missed; tap opens the plan's page), and Things marks the plan's rows with a ring instead of a dot. Ten minutes before each step (or as the plan's page says) a heads-up comes ("Gym in 10 min · then DSA at 7:00 pm") with **Start**, **+15 min** (moves it and the rest) and **Skip** (sends it to tomorrow and pulls the rest up), then one line says what moved; they work with the app closed and respect app lock. Fifteen minutes after a plan ends, a recap says how it went ("Your evening: 2 of 3 done") with **Plan tomorrow** and **Move the rest**; Home's strip shows the same recap until midnight. Buddy learns from the plans you add: the lengths you settle on become its defaults (on the phone and online), and the online model sees how recent plans went. With no key or offline, plan requests open the plan pad and Buddy answers about today on the phone. A Claude key is an optional upgrade, never a wall.

---

## 6. Component contracts

### 6.1 Empty states (`EmptyState`)

Every empty list, section or screen uses `EmptyState`. Anatomy, top to bottom:

1. **Icon tile:** 64 px continuous-corner tile in the pillar tint at 12% with the pillar icon (outlined, 28 px). An optional subtle float animation (2 px, 3 s) that respects reduce-motion.
2. **Title:** Title 3, `label`. It says what will live here, invitingly ("Your day is wide open").
3. **Message:** Subhead, `labelSecondary`, max 2 lines, max width 300. It explains the value, not the mechanics.
4. **Primary action:** one filled button ("Add your first thing"). It opens the fastest create flow with focus in the title field.
5. **Starters (optional, recommended for hero surfaces):** up to 3 tappable example chips ("Drink water at 11", "Read 20 min", "Call mom") or templates. Tapping creates a real item immediately (with Undo), so the user sees value without typing.

Section-level (inline) empty states inside Home cards use the compact variant: a single row with icon tile, one line of text and a text button. Never just "No items". Never a grey box.

### 6.1a Live cards (`LiveRotator` / `LiveFact`)

Cards that show data are never frozen (Home's ring cards turn their label with notes like "2 left" and "0.5 L to go"): when a card has several facts, it shows them one at a time on a small live "screen" that turns by itself every 5 s (rise and fade), with dots. With `onOpen` a tap opens what the fact is about and a swipe turns it; otherwise a tap turns it. One shared widget, `LiveRotator` (`lib/shared/widgets/live_rotator.dart`), with `LiveFact` rows (tinted icon tile, `label` line, `meta` detail). It runs on a quiet timer (no animation loop), never turns while off screen, and never turns by itself with reduce-motion on. Most urgent fact first.

### 6.2 Placeholders and hints

- Input placeholders are examples, not labels: "e.g. Call mom at 6 pm", `labelTertiary`, and they disappear on typing. The field label sits above in Footnote when a label is needed.
- Loading content uses skeleton shimmer shaped like the real content (never a centred spinner for lists). Spinners only for actions under 2 s.
- Missing values display "–". Images and avatars fall back to an initial on a pillar-tint disc.

### 6.3 Buttons (`AscentButton`)

| Variant | Look | Use |
|---|---|---|
| `primary` | Filled `action`, `onAction` label, Headline 17/600, height 50 (compact 36), pill radius | The one main action in a region |
| `tonal` | `actionTint` fill, `action` label | Secondary actions next to a primary |
| `secondary` | `surfaceRecessed` fill, `label` text | Neutral actions (Cancel, Skip) |
| `ghost` / text | No fill, `action` label | Inline actions, "Show all" |
| `destructive` | `danger` label on `surfaceRecessed` (filled `danger` only in confirmations) | Delete, remove |
| `icon` | 44 px hit area, 22 px glyph, `labelSecondary` or `action` | Toolbar and row actions |
| `fab` / capture | 56 px circle, filled `action`, plus glyph, soft shadow | Global capture |

All buttons: press scale 0.97 with spring, haptic, disabled = 40% opacity, a loading state that swaps the label for an activity indicator while keeping the width, minimum 44 px height, labels in sentence case and verb-first ("Add thing", "Start focus"). Labels are soft, never loud: Inter 500 at 13 (compact) / 14.5, and 600 only on the filled `primary`; no 17 pt or bold labels in chips or secondary buttons.

### 6.4 Cards (`AscentCard` / `AppCard`)

`surface` fill, radius 20, padding 16, light-mode soft shadow, no border in light mode. Header row: 30 px tinted icon tile + title (Headline) + optional trailing chevron or text button. A card is a single tap target or contains explicit actions, never both ambiguously.

### 6.5 Inputs

`AppTextField` (single-line and multi-line forms) and `AppComposer` (chat/capture). Input bars on a page (quick add, capture, chat) use the **same `surface` as the cards** with a 1 px `separator` border, so they read as one more card on the screen. Form fields inside a card or sheet have **no fill of their own** and take that surface's colour. Never put an input on a strip or slab of its own colour: docks are transparent, and a list that scrolls under a bar fades out (`ScrollEdgeFade`) instead of ending in a hard cut. Focus is a 1 px `action` border; radius 12 (composer 24). The assistant's field (Buddy on Home and in Buddy) is Gemini-like: `AscentComposer(edge: BuddyPalette.mark)` draws a 1 px matte sky → mint → peach border with no glow, 60 px tall with Buddy's mark leading; a clear button when there is text; an error line in Footnote `danger` below.

### 6.6 Panels and dialogs

**No half-height bottom sheets, ever** (the user has asked for this many times). Create, edit and pick flows open either as a full-screen page or as a centred panel: `showAscentSheet` (one card in the middle of the screen, max width 560, rounded 24, scrolls inside, always above the keyboard). Title row with "Cancel" (left) and the primary action (right). Never call `showModalBottomSheet` in feature code. Dialogs: `AscentDialog`, centred title + message, stacked or side-by-side actions, destructive in `danger`.

---

## 7. Offline and online

- **Always offline:** everything in Today, Plan, Think and Live, the local assistant commands, Buddy's on-phone planner, notifications, the Vault, backup/restore.
- **Online adds:** weather, the online assistant model, cloud sync/multi-device, calendar/health/email integrations. These are opt-in and show an "Offline · changes saved on this device" state when there is no connection.
- A data feed that only one screen watches is `autoDispose` (it closes with the screen); hot lookups (by day, by time) have an index.
- New tables must be sync-ready: a `uuid` text key, `createdAt`, `updatedAt`, a nullable `deletedAt` (soft delete), and writes recorded through a single DAO path (so an outbox can be added).
- Vault data is only ever synced as ciphertext. API keys never ship in the app.
- **Water alerts work with Ascent closed** (`WaterAlertSync`, pure `waterSlots`): on by default, every 1, 1½ or 2 hours (Water screen, **Remind me to drink**), only inside your waking hours, the next one one interval after your last drink, none once the day's goal is met, rebuilt whenever water is logged. The message says how far along you are ("1.3 L of 2.5 L · 5 glasses to go"), and **+250 ml / +500 ml** log water even with Ascent closed.
- **One alert per moment (the user's call, Dec 2026).** Doses due within 10 minutes of each other ring as one notification (`DoseMoment` / `doseMoments` in `dose_alarm_sync.dart`: "3 medicines now", each dose listed, **All taken** / 10 min / 1 hour later acting on all of them), and it names the doses from earlier that day still open ("Still open: Zinc 9:00 am"); it is rebuilt whenever a dose changes, so that line stays true. Plan heads-ups from different plans in the same moment ring as one ("2 plan steps coming up", each step, time and plan; `clubPlanAlerts`). A lone alert keeps its own buttons. Never schedule one notification per item when items share a moment.

---

## 8. Device and data safety

Android updates must replace the existing installed app and keep its data: match the package and signing certificate, back up app data privately, install with `adb install -r`. Never uninstall, clear data, change the application ID or install a second variant on the user's phone. Never modify the user's personal records for testing; use the QA package (`com.arun.ascent.qa`) and in-memory data.

## 9. Workflow

- Work on `feature/<name>` branches from `main`. **Each finished piece ships on its own (the user's rule, Dec 2026):** analyze clean and its tests plus the related suites green → commit → push → PR with a summary → merge into `main` → the next piece branches from the new `main`. Never merge with a red test.
- Before building something, inspect the existing equivalent and reuse its components and conventions.
- Temporary implementation plans are deleted when the work is done; maintained docs and these rules are kept.
- Redesigns must never remove or hide an existing functional entry point.
