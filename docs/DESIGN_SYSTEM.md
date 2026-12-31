# Ascent design system — the current look

This page describes how Ascent looks and behaves **today**. It is not law: Arun's current request wins (see [`CLAUDE.md`](../CLAUDE.md)). When he changes the look, update this page to the new state and add a dated line to [`DECISIONS.md`](DECISIONS.md). Where a sentence below says "never" or "always", read it as "this is the current choice". Section numbers are kept from the old constitution so older PRs and comments still point to the right place.

## 3. Visual language: Apple-premium iOS

The look is **iOS system design**: grouped backgrounds, clean white/graphite cards, one blue action color, hairline separators, large titles, generous whitespace, restrained color. **Premium = restraint + precision + motion**, not more gradients.

### 3.1 Color roles: one palette, Calm Blue

Ascent has **one palette, Calm Blue** (Travel is the exception, §3.1c) (`lib/app/theme/calm_blue_palette.dart`), mirrored for light and dark. There are no theme presets. Never add a second palette, a preset picker or per-screen colour overrides (`Theme(data: …)` wrappers that swap colours). Widgets only ever use roles. **One approved exception (the user's call, Dec 2026): Buddy.** Its pages wear `BuddyLook` (`lib/features/buddy/buddy_look.dart`), which swaps the same roles for the sky `BuddyPalette` (`lib/app/theme/buddy_palette.dart`: a muted, matte sky → mint → peach wash by day and deep navy by night, with no shine, gloss or glow; see-through cards, a friendly blue for actions, and a clear 1 px border on every card, chip, pill and reply so nothing looks loose; no purple) so Buddy feels like its own place; meaning colours (success, warning, danger) stay Calm Blue's. No other screen gets a look of its own. When a palette, preset or theme variant is retired, delete its files, enum values, providers, pickers, tests and docs in the same change.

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

### 3.1c Travel matches Ascent's unified Calm Blue theme on pure Apple White (28 Dec 2026)

Travel uses Ascent's Calm Blue roles on a **pure Apple-white canvas (`#FFFFFF`, `t.surface`) in light mode** (never greyish `#F1F5FB`) and charcoal (`#0A0F17`, `t.canvas`) in dark mode, with explicit `AnnotatedRegion<SystemUiOverlayStyle>` so status bar icons are crisp dark ink by day and light ink by night. Cards use crisp `1 px` `separator` hairlines and delicate lift; featured trip cards and boarding passes use the Harbor Navy gradient (`CalmBluePalette.summaryTop` → `summaryBottom`) with custom-painted dashed route arcs and tabular figures. `PlaceInfoScreen` is offline-only (no external Wikipedia fetch).

**Live map** (`live/trail_map.dart`): a drawn map with soft contour lines, the path in leaf, places as honey numbers and you in clay. No map tiles, so it works with no signal.

**Bills on paper** (`money/settle_screens.dart`): a friend's bill is white paper with a honey head in both light and dark, and payment codes are always dark on white (`codeInk`, `codePaper`) so any phone can scan them.

**Photos** (`plan/plan_look.dart`): `PhotoPage` puts white words over a full photo with `PhotoShade`; `PhotoStep` curves a page over one. `PlacePhoto` shows a place's own photo, kept on the phone, or drawn hills. `InvitePhoto` (the arch) belongs only behind "Where to next?". Round tiles, the road and the paper ticket are Travel's own shapes.

### 3.1a Page background (Dec 2026)

In light mode every screen but Buddy wears the white shade picked in *Make it yours › Background* (`PageShade` in `lib/app/theme/page_shades.dart`, handed down by `PageShadeScope`): Pearl (default), Linen, Mist, Dawn or Cloud, each a soft top-to-bottom gradient with no colour clouds. Cards on it keep a clear 1 px `#D3DCE6` edge. Dark mode keeps its charcoal canvas.

### 3.1b Card recipe and Design Lab (Dec 2026)

Every Home card and the top card are drawn by one `LookRecipe` (`lib/app/theme/look_recipe.dart`, handed down by `LookScope`): corner radius, border strength, lift (a two-layer soft shadow, light mode only) and the top card's colour (Steel, Midnight, Sea, Forest or Graphite, all with text at 4.5:1 or better). *Make it yours › Design Lab* changes it live and saves the try-out. The look Arun picked is `LookRecipe.standard`: radius 22, border 40%, lift 80%, Steel. The lab is left out of release builds; when a new standard is frozen, rename `lookPreferenceKey` so old try-outs don't hide it.

### 3.2 Typography

- Families, bundled in `assets/fonts` so they work offline: **Inter** for all UI, to-dos, numbers and, by default, thoughts (`AscentTextStyles.thought`); a person can switch thoughts to the book serif (**Source Serif 4**) in *Make it yours*, otherwise Source Serif 4 appears only inside the book reader; JetBrains Mono only for timers/code. Newsreader is not bundled. DM Sans, Plus Jakarta Sans, Bricolage Grotesque and Merriweather are retired. Numbers in timers/stats use tabular figures.
- New code uses the Home v7 roles in `AscentTextStyles` (Inter Tight for headings and numbers, Inter for text): `hello` 17/500, `greeting` 26/600, `section` 19/600, `nowTitle` 21/600, `bigNumber` 26/600, `value` 19/600, `row` 16/400, `thought` 15/400 (1.4), `label` 15/600, `meta` 13/400, `eyebrow` 11.5/700, `button` 14/600 (32 pt small buttons). Older styles move to these roles screen by screen.
- iOS scale (size/weight, letter-spacing): Large Title 34/700 (-0.4) · Title 1 28/700 · Title 2 22/700 · Title 3 20/600 · Headline 17/600 · Body 17/400 · Callout 16/400 · Subhead 15/400 · Footnote 13/400 · Caption 12/500.
- Home section headings all use one token (`AscentTextStyles.homeTitle`, Title 3). Never invent sizes.

### 3.3 Shape, space and depth

- Continuous (squircle) corners: cards 20, grouped list 12, controls/inputs 12, panels 24, floating composer 24, chips/pills 999, icon tiles 8 (30 px) / 12 (44 px).
- Spacing scale: 4 · 8 · 12 · 16 · 20 · 24 · 32 · 40. Screen gutter 16 (20 on ≥ 400 px). Section gap 28.
- Depth: light cards use a soft shadow (`y 2, blur 12, black @ 5%`) and no border; dark cards use no shadow, a fill only, and an optional 1 px `separator`. **Home is the exception (the user's call, Dec 2026): calm white.** The page is near-white with a faint cool wash (`BackdropTone.homeWhite`, `homePage`). Every section (`HomeRegion`, `homeCardDecoration`) is a white card that shades softly to `cardShade` at its foot (graphite `darkCardTop` → `darkCardBottom` at night), with a clear 1 px edge (`homeCardEdge`, `LookRecipe.edge` .7) and a soft shadow. **There is no blue card (Arun, 20 Dec 2026).** The top card (`HomeNowPanel`, `homeLeadCardDecoration` / `LookRecipe.leadCard`) is the same calm card, a shade deeper (`leadCardShade`) with a cooler edge (`leadCardEdge`, `darkLeadCard*` at night) and slightly rounder; it starts at the top and holds the date row, the hello and your name, Now and the numbers, split only by thin lines. `heroCard` and its tones remain for Design Lab only. **The header is alive:** under the date, your name stays large while the quiet line above it turns every 4 s (`LiveRotator`, pure `mastheadLines`): the greeting, a line for the time of day, time left today, and the streak, never the top card's own numbers. **Minimal text on Home (the user's call, Dec 2026):** section headers are a quiet outline icon (`HomeOutlineIcon`: dark glyph, thin grey edge, no colour) and a title, with no counts or sub-lines; empty states show an outline icon, a title and one button (the why is read to screen readers only); the Now card shows no kind label ("Task"). At night every card is graphite with a border.
- Inset grouped lists: rounded group, hairline separators inset 16 from leading (after the icon tile), chevron trailing, 30 px rounded-square tinted icon tile.
- **A lot of data** uses `CalmSummary` (at most three numbers, or one sentence instead, and one action) over `CalmGroups` (`lib/shared/widgets/calm_groups.dart`): foldable headers, five rows a group, then "+12 more". It is a lazy sliver, tested with 0, 1, 10 and 500 items.

### 3.4 Materials (glass)

- `GlassSurface` (blur 24, tinted fill, 1 px white @ 10% rim) is **only** for persistent chrome: tab bar, collapsing nav bar, floating composer, live session bar. It falls back to solid when reduce-transparency is on.
- Overlays (sheets, dialogs, menus, pickers, tooltips, snackbars) are **opaque** `surfaceElevated` via `OpaqueOverlaySurface`, with shadow and a black @ 40% scrim. Never glass.

### 3.5 Motion and haptics

- Springs over curves: default `SpringDescription(mass: 1, stiffness: 300, damping: 30)`; fallback `Curves.easeOutCubic` 250–350 ms. Exits 200 ms.
- Press: scale 0.97 with spring back (`AscentPressFeedback`). Lists: staggered fade+rise 8 px, 30 ms apart, first 6 items only.
- **Home's scroll (Dec 2026, `HomeScrollMotion`):** over the first 120 px the greeting fades and lags a little while the top card settles to 0.96; the frosted compact bar (the only blur on Home) fades in once the top card has mostly gone, so it never covers the card's buttons; a pull stretches the top card up to 1.03. Sections fade and rise 12 px over 280 ms the first time each is seen, first six, once per session (`HomeFeedEntrance`). Transform and opacity only; reduce motion keeps the fades and drops the movement. Only the header follows the scroll: section positions are measured when the list changes size, never per frame. Numbers from the phone: [`perf/home_scroll.md`](perf/home_scroll.md).
- Card → detail uses a shared-element (`Hero`) transition. Panels fade and scale in (0.96 → 1); full-screen pages slide in.
- **Hold and throw** (`AscentThrowable`, the one shared widget): holding a thing or a Home thought lifts it off the page as a small floating card while up to five actions float up around it. Drag it onto one or flick it that way and it flies there (pure `throwHit`); let go without moving for the old long press (select on Home, menu in Things); let go elsewhere and it springs back. Throws run the same actions as the menu (`runActivityAction`), with the same Undo. Mind's board lifts its own card and can be flicked at its dock (To-do, Archive, spaces). Matte, no glow; nothing animates unless an item is held.
- Completion moments: the one done mark is `AscentTick` (a matte tinted disc with a thin stroke; never a solid, shiny badge, and no tick icons on worded buttons); its check draws itself (250 ms) + `AscentHaptics.lightImpact`; streak milestones get one tasteful celebration (no confetti storms).
- Haptics: `selectionClick` for toggles/chips/segments, `lightImpact` for send/complete, `mediumImpact` for destructive confirm. Always call `AscentHaptics`, never `HapticFeedback` directly, so the person's *Touch feel* choice (Full / Subtle / Off) applies everywhere.
- Personal choices live in *Make it yours* (`appearanceProvider`): light/dark, text size, Home room (density), thought typeface, motion (Auto / Lively / Still), touch feel and start screen. They change size, room, motion and touch only, never colours (§3.1).
- Reduce-motion: replace movement with fades; stop ambient loops.

### 3.6 Controls

Use the shared widgets: `AscentSwitch` / `AscentSwitchRow` (iOS-style, `success` track), `AscentSegmentedControl`, `AscentStepper` (the one − | + control: a small 32 px pill with a hairline between the halves, each half a 44 px tap; never big round − and + buttons), `AscentDialog` (iOS alert layout), `AscentSheet`, `AscentPopupMenu` / `AscentActionMenu`, `AscentSnackBar` / `showUndoSnackbar`, `AscentPinnedFooter` (for sticky primary CTAs), iOS activity indicator for loading, skeleton shimmer for content loading.

**Scroll & Viewport Rules (23 Dec 2026):**
1. **Eliminate scroll first:** Tool/action screens (Hydration, popups, forms) fit one viewport (≥ 640 dp) using smart inputs, options menus, and sheets rather than long vertical dumps or chip grids.
2. **Always signal hidden items:** Dashboard previews cap rows and show an explicit `View more / View less` control.
3. **When scroll is unavoidable, show it:** `AscentScrollBehavior` renders `BouncingScrollPhysics` with a subtle 3 px auto-fading side scrollbar on vertical scroll views (horizontal chip rows stay bar-free), paired with reactive `ScrollEdgeFade` (clears automatically at the bottom). Primary CTAs and critical instructions never sit after a scroll fold — use `AscentPinnedFooter` or top-bar actions.

Input labels sit above the field (`FieldLabel`, built into `AppTextField`), never on its border; the theme sets `FloatingLabelBehavior.never`. Never use raw Material `Switch`, `AlertDialog`, `DropdownButton`, `showModalBottomSheet`, `SnackBar`, `FilledButton`, `ElevatedButton` or `CircularProgressIndicator` in feature code.

**Dark-Mode Button Rule (23 Dec 2026):** In dark mode, `AscentButton` and `AscentSmallButton` render **transparent-inner bordered buttons** (primary `#5D86BA` border / `#DCE7F5` text, secondary `#394960` border / `#B8C7DB` text, destructive `#7A4342` border / `#EC9087` text; zero shadows in `AscentDepth`). Never pass `g.clay` as a filled background or selection color.

**Home Obsidian Header (23 Dec 2026):** Home's header (`HomeNowPanel`, `LookRecipe.headerSurface`) paints edge-to-edge behind the status bar with 28 px rounded bottom corners (`#141D2B → #1E2B3E` light / `#141922 → #1B2330` dark) on a scoped dark theme, holding greeting, Now focus, compact Travel summary when active/upcoming, and headline numbers. `HomeAppRow` sits below with live numeric count badges.

**Home Glass Header Live Updates Feed (27 Dec 2026):** `HomeGlassHeader` (`lib/features/home/v7/home_glass_header.dart`) replaces the mashed single-line summary with categorized per-feature liquid-glass cards driven by pure `buildHomeHeaderFeed` (`lib/features/home/v7/home_header_feed.dart`): **`NEEDS ATTENTION`**, **`IN PROGRESS`**, **`MONEY`** (recent transactions + action needed, never monthly totals), **`TASKS`**, **`CARE`**, **`MINDSPACE`**, **`PROMISES`** (code word only), plus **`TRIP`** and **`BACK TO IT`**, paired with a horizontal category filter strip. Consecutive cards render **50/50 side-by-side** (`_PairedSectionCard`) with a `1 px` vertical separator and compact rows (`_CompactHalfRow`) to save vertical height (full width for odd cards, `<340 px`, text scale `>1.35×`, or focused tabs). Every row is swipe-dismissible and every section header has a 1-tap `×` clear button persisted per day; once everything is cleared, a compact parallel **`_EmptyStatsWindow`** (`Tasks · Water · Focus · Today`) replaces it with a `Show updates` restore link. Uses `CalmBluePalette.glassStatus*` tokens with zero raw color literals in feature code.

**No Rotating Tickers & Medical Cross (23 Dec 2026):** `LiveRotator` is retired; use static 1–2 line briefings. Medicine uses minimal medical cross (`AppIcons.medication` → `firstAidKit` `0xe570`, `AscentGlyph.medicine` rounded cross SVG).

**Settings Hub & Bank-Style Money (23 Dec 2026):** Settings uses a 1-screen Hub (Profile row + Search + 7 drill-down categories, all permissions unified in `PhoneAccessScreen`, explicit `Save` for names, `WhatsNewSheet`). Money uses a compact on-card summary, hidden timeline dropdown, unified `All | Sorted | Unsorted` ledger, and dedicated `MoneyChartsScreen`.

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

### 6.1a Briefings (static — `LiveRotator` retired 23 Dec 2026)

Cards and headers no longer auto-rotate text or run ticking hours-left clocks. Show concise, static 1–2 line summaries prioritized by actionability (`HomeMasthead`, `BuddyTicker`, `BuddyScreen._RecordStrip`).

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
| `ghost` | Transparent pill, 1 px `action` edge at 45%, `action` label (pressed: `actionTint`) | Every word that does something: Later, Show all, Remind me |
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

## Conventions in code

- **Tokens only.** No `Color(0x…)`, `Colors.*`, raw `TextStyle(fontSize: …)`, magic padding or ad-hoc radii in feature code. Everything resolves through the theme (`AscentColors` / `AppColors` / `context.glass`, `AscentTextStyles`, `AppSpace`, `AppGeometry`). Literals live **only** in `lib/app/theme/` and `lib/core/theme/`.
- **One pattern = one component.** Each pattern has exactly one shared widget (§6). Never build a per-screen button, input, empty state, sheet, dialog, switch, segmented control, chip or snackbar.
- **One input = one container.** A text input is a single enclosure (`AppTextField` / `AppComposer`). Never a bordered/filled field inside another bordered/filled box. Inner `TextField`s set `border`, `enabledBorder` and `focusedBorder` to `InputBorder.none`; focus is shown only by the container's border turning action-colored. `OutlineInputBorder` is not allowed in feature code.
- **Light and dark are a token swap.** One widget tree. Dark mode never gets a separate layout.
- **Assistant identity is configurable, never hardcoded.** UI, routes and prompts read the configured name (`settings` → defaulting to `AppConstants.assistantName`). The string literals "Riya", "Aria" or "Jarvis" never appear outside `AppConstants` and the settings presets list.
- **Copy quality.** Correct plurals ("1 thought" / "2 thoughts"); title-case names; time-based greetings (morning 5–12, afternoon 12–17, evening 17–21, night 21–5); empty numbers show "–", never "0 ml" or "0 min"; sentence case for buttons and titles.
- **Classification integrity.** A plain to-do has no timer/play control. Timed activities have countdown/stopwatch and focus sessions.

## Where each part lives in code

| Part | Code |
|---|---|
| §3.1 Color roles | `lib/app/theme/color_tokens.dart` (`AscentColors`, `context.*` getters), `lib/core/theme/app_colors.dart` (`AppColors` ThemeExtension), the one palette in `calm_blue_palette.dart`, applied by `glass_theme.dart`; Buddy only: `buddy_palette.dart` through `BuddyLook` |
| §3.1 Shared control colors | `lib/app/theme/shared_control_tokens.dart` |
| §3.2 Typography | `lib/app/theme/text_styles.dart` (`AscentTextStyles`, `AppTypeRoles`) |
| §3.3 Shape and space | `lib/app/theme/dimension_tokens.dart`, `surface_tokens.dart` (`AppSpace`, `AppGeometry`, `AppBorderScale`) |
| §3.4 Materials | `shared/widgets/glass_surface.dart` (chrome), `shared/widgets/opaque_overlay_surface.dart` (overlays) |
| §3.5 Motion | `shared/widgets/ascent_press_feedback.dart`, `features/home/widgets/home_feed_entrance.dart`, `features/home/widgets/home_scroll_motion.dart` |
| §5.1 Home header scenes | `features/home/widgets/home_header.dart`, `home_header_scene.dart`, `home_header_landscape.dart` |
| §6.1 Empty states | `shared/widgets/empty_state.dart` (`EmptyState`, `EmptyState.inline`, `EmptyStarter`) |
| §6.3 Buttons | `shared/widgets/ascent_button.dart` |
| §6.4 Cards | `shared/widgets/ascent_card.dart`, `app_surfaces.dart` |
| §6.5 Inputs | `shared/widgets/app_text_field.dart`, `app_composer.dart` |
| §6.6 Sheets/dialogs | `shared/widgets/ascent_sheet.dart`, `ascent_dialog.dart`, `ascent_popup_menu.dart`, `undo_snackbar.dart` |

## Migration status (November 2026 audit)

The rules changed to the Apple-premium personal-OS language on 20 November 2026. The code is being migrated in batches; known gaps:

- ~440 inline `Color(0x…)` and ~210 `Colors.*` uses in feature code (largest: onboarding, assistant screen, vault card art, plan creator, Home header).
- 128 `OutlineInputBorder` uses that must move to `AppTextField`.
- Raw Material overlays (`showModalBottomSheet`, `AlertDialog`, `SnackBar`, `PopupMenuButton`, `DropdownButton`) that must move to the shared wrappers.
- Fonts: since 28 November 2026 every interface style renders in Inter (thoughts too, or the bundled Source Serif 4 when a person picks it in Make it yours), all bundled offline. Older `AscentTextStyles` names still exist and move to the 14 Day Page roles screen by screen.
- Colours: new code reads `context.tokens` (`AscentTokens`). Home has no raw colours; other features migrate as they are touched.
- Hardcoded assistant names in about 10 files to move to the configured name.

When you touch a file, bring it to the rules. Don't add new violations.
