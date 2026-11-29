# Feature script: Travel, Promises, Things & Thoughts actions, Buttons

Temporary plan (CLAUDE.md §9): delete this file when the work ships.

---

## 0. One rule for the whole app: if you can tap it, it looks like a button

**Problem.** Many tappable things are plain words ("Show all", "Undo", "See every day and edit", "All", "Bring all", "+2 more"). Users look for a button, don't see one and get stuck. Multi-step forms don't always show where Back and Next are.

**Rule.**
1. Every tappable control is a real button with a visible shape: a filled, tonal or outlined pill, or an icon button with a tinted circle. There is never tappable text with no shape.
2. The `ghost` style (text only) is retired. Its places get the new **soft** style: a light action-tint pill with the action-coloured label.
3. Every multi-step flow has one fixed bottom bar: **← Back** (outlined) on the left and **Next →** (filled) on the right. The last step's button says what it does ("Save trip", "Make promise").
4. Rows that open something show a trailing **›** chevron in a small circle, so they read as tappable.
5. Destructive actions (Delete trip, Delete promise) never sit on the main screen. They live in the **⋯ More** menu, with confirmation and Undo.

**How to check.** Scan for `GestureDetector`, `InkWell` and `onTap` around a bare `Text`, and for `.ghost(`. Then go through every screen at 320 px, light and dark.

---

## 1. Travel: a trip companion, not a list of records

### Problems to solve
| # | Problem | Cause today |
|---|---|---|
| T1 | I saved something and it doesn't show right away | Every change reloads all trips with 4 queries per trip, and screens flash a loading state on each reload |
| T2 | Opening a place shows a form, not the place | The visit sheet is an edit form with sections |
| T3 | The split is too simple | Only an equal split. It doesn't know who was there, who eats veg or non-veg, or who drinks |
| T4 | While adding things I don't know what to do next | No guide and no next step on the trip |
| T5 | Delete trip is always in my face | The delete button sits on the trip header |

### Who it's for
- **Group trip** (friends, 3–8 people): the money has to be fair, and settling up is the pain point.
- **Family trip**: one person pays most of it and wants a memory book.
- **Solo**: places, notes and photos; money is only for their own spending.

### Flow A: Start a trip (full screen, 4 steps, Back/Next bar)
1. **Where and when.** Trip name ("Goa with college gang") and dates. Dates are optional; the default is today plus 3 days.
2. **Who's coming.** "You" is added automatically. Add people by name in one field: type, Enter, next name. Each person gets two one-tap chips:
   - Food: **Veg** / **Non-veg** / **Jain** / **Vegan**. The default is non-veg; "You" uses your saved choice.
   - **Drinks**: yes or no (default no).
3. **Budget** (optional). Total, or a daily amount, which shows as a pace bar later.
4. **Ready.** A summary card and the **Start trip** button.

What's derived from this: who each bill is split between by default, the diet split, the drinks split and the per-person budget.

### Flow B: On the trip, "I'm here"
- Home's Travel card and the trip page both have an **I'm here** button. The place appears at once with "Naming…" while location loads, so nothing waits on the network.
- The place's **story opens immediately** (Flow C) with a "What's next?" row of buttons: **Add bill**, **Add note**, **Add photos**, **Who's here**.
- The people at a place default to everyone, and can be changed with one row of name chips.

### Flow C: The place story (full screen, opened from any place row)
Each place opens like a story: segment bars at the top, **‹ Back** and **Next ›** buttons at the bottom, and swipe also works. The cards:
1. **Hero.** A large icon for the kind of place (food, stay, sight, shop, transit, nature), the place name, time, area and weather. Buttons: **Rename**, **Change kind**.
2. **Note.** Your note in large, readable text with formatting (like thoughts). If there's none: an **Add note** button.
3. **Photos.** A grid; tapping one opens it full screen. If there are none: an **Add photos** button.
4. **Money here.** Each bill for this place shows its category icon, amount and who paid, with "₹420 each · Asha ₹380 (veg)". Buttons: **Add bill**, **Settle this place**.
5. **Who was here.** Name chips. Shows how many places each person has been to on this trip.

Each place opens on the first card that has content. Empty cards collapse to a single "Add …" button card, so there are no blank screens.

### Flow D: Add a bill with a smart split (full screen, 3 steps)
1. **What and how much.** Amount, a category chip (**Food**, **Drinks**, **Stay**, **Transport**, **Tickets**, **Shopping**, **Other**) and who paid (default: You).
2. **How to split.** The default comes from the category, and the result shows live per person before saving:

   | Category | Default split |
   |---|---|
   | Food | **By diet** if the group has mixed diets: enter the veg part and the non-veg part (or "Not sure", which splits equally). Veg people share the veg part; non-veg people share both parts. |
   | Drinks | Only people marked "Drinks". |
   | Stay | Equal, or **by nights** (each person's nights, defaulting to the trip length). |
   | Transport / Tickets | Equal among the people at this place. |
   | Any | **Custom**: tap a person to type their exact amount. The rest is spread over the others. |
3. **Check.** Per-person amounts, then **Save bill**.

### Flow E: Trip page (one view, no page scroll)
- **Header:** trip name, "Day 2 of 4", and a budget pace bar if a budget is set. Edit, End trip, Share summary and Delete trip are in the **⋯ More** menu.
- **Next step card:** one suggestion with a button, such as "Add the bill for Café Mambo", "3 places have no note", "Settle up ₹2,400 across 3 people" or "End the trip".
- **Tabs:**
  - **Timeline:** days, with place rows (icon, name, time, ₹). Tapping a row opens its story.
  - **Money:** totals, a by-category bar, "who owes whom" as the fewest possible transfers, and a **Mark paid** button on each. **Share as text** produces a WhatsApp-ready summary.
  - **People:** each person's diet, drinks, what they paid, what they owe, and their places.
- **End trip:** a summary story with the number of places, days, total spent, the most visited kind of place, a photo collage and the settle-up status.

### Data changes (migration, sync-ready per §7)
- `trip_person`: `diet` (veg, nonveg, jain, vegan), `drinks` (bool), `nights` (int, nullable).
- `trip`: `budget` (real, nullable), `budgetDaily` (bool), `endedAt`.
- `trip_expense`: `category`, `splitMode` (equal, diet, drinks, nights, custom), `vegPart` (nullable). Shares already store exact amounts per person, so any split mode writes plain share rows.
- New `visit_person` table (visitId, personId) for "who was here".

### Speed (fixes T1)
- Use one Drift `watch()` per screen with joined reads, not a reload of every trip on every change.
- Keep the previous value while reloading, so the skeleton shows only on the first load.
- Writes return the new row id, and the screen inserts it at once.
- **Target:** what you save is visible on the next frame, and a trip with 100 places and 300 bills opens in under 100 ms.

---

## 2. Promises: a journey, not two CRUD screens

### Problems
- Home shows at most 3 plain rows. Ten promises feel cramped and flat.
- Every promise is the same "do X daily". Real promises differ.

### Kinds of promise (chosen in step 1 of "Make a promise")
| Kind | Example | Today's question | Progress |
|---|---|---|---|
| **Do daily** | Walk 20 min | Did you do it? | Days kept |
| **Avoid** | No sugar after 8 pm | Did you stay clean? | Clean-day streak |
| **X times a week** | Gym 3× a week | **+1** button | 2/3 this week |
| **By a time** | Sleep by 11 pm | On time? | On-time days |

### Make a promise (full screen, Back/Next)
1. **Kind.** Four big cards.
2. **What.** Title plus an optional **Why** line ("for my health"). The Why is shown on hard days.
3. **How long.** 7, 21, 30, 66 days, or no end. Grace days: 0, 1 or 2 per week.
4. **Nudge.** A reminder time (off by default; permission is asked only when it's turned on).
5. **Ready.** Then **Make promise**.

**Packs:** "Start with a pack" adds several at once, such as Health (water, walk, sleep), Mind (journal, no phone at night), Money (no impulse buys) or Study (1 hour daily). Multi-select, then **Add 3 promises**.

### Home: promise cards (horizontal journey row)
- Header: "Promises · 2 of 5 answered today", with an **All ›** button.
- A horizontal row of cards, one per active promise (no limit). Each card shows:
  - a ring for overall progress and the day number,
  - the title, the streak flame and today's buttons (**Kept** / **Missed**, or **+1** for weekly).
  - Answered cards turn calm and move to the end.
- The last card is **+ New promise**.
- In the evening, a **Check in all** button opens one screen to answer every promise in a row.

### Promise page (detail)
- Hero ring, the Why line, streak, best streak, kept, and grace left.
- A calendar heatmap for the whole run.
- **On a miss:** a one-tap reason chip (Tired, Busy, Forgot, Social, Other). After two weeks it shows "You miss most on Saturdays · mostly Busy".
- **Milestones:** 3, 7, 14, 21 and 30 days, each with a quiet badge and one celebration.
- In **⋯ More**: Edit, Pause (holiday), Renew, Share progress, Delete.

### Data changes
- `promise`: `kind` (daily, avoid, weekly, byTime), `target` (times per week), `graceWeekly`, `paused` (bool), `pack` (nullable).
- `promise_check_in`: `reason` (nullable) and `count` (for weekly +1).

---

## 3. Things & Thoughts: every sensible move, in one place

Long-press (or the **⋯** button) opens one grouped action sheet. Every row is a button with an icon. Selecting several items shows a bottom bar of buttons.

### Things (to-dos and timed activities)
| Group | Actions |
|---|---|
| **Do** | Done · Start timer (timed only) · Snooze 1 h |
| **When** | Today · Tomorrow · This weekend · Pick date · Anytime (no date) |
| **Change** | Edit · Star · Change category · To-do ↔ Timed · Add steps (a checklist inside) |
| **Organise** | Duplicate · **Combine** with others (several become one with steps) · Split steps into separate things · Add to a plan |
| **Turn into** | Reminder · Thought (send to Mind) · Promise (do it daily) |
| **Danger** | Delete (Undo) |

**Several selected:** Done · Move · Combine · Delete.

### Thoughts
| Group | Actions |
|---|---|
| **Keep** | Pin · Edit · Colour · Done · Archive |
| **Organise** | Move to space · **Combine** selected · **Split** (each bullet becomes its own thought) · Duplicate · Link to another thought |
| **Turn into** | To-do · Reminder · Plan step · Promise · Each checklist item becomes a to-do |
| **Share** | Copy · Share · Copy as checklist |
| **Danger** | Delete (Undo) |

On the board, dragging one card onto another offers **Combine**. Dragging a card onto a space chip moves it there.

---

## 4. Build order (each step is its own commit, with tests and a phone check)

1. **Buttons foundation:** retire `ghost` for the soft pill, add a shared `StepBar` (Back/Next) and a chevron-circle row affordance, then sweep every screen. *Small, and touches everything, so it goes first.*
2. **Travel speed:** watched queries, no flashing, instant insert.
3. **Travel people:** diet, drinks and nights, and the new "Who's coming" step.
4. **Travel smart split:** bill categories, the split modes and a live preview.
5. **Place story:** the full-screen cards.
6. **Trip page:** next step card, tabs, ⋯ menu, end-trip summary, share as text.
7. **Promise kinds and packs:** the new make flow.
8. **Promise journey:** cards on Home, Check in all, miss reasons, insights, milestones.
9. **Things action sheet:** grouped actions, combine, split, multi-select bar.
10. **Thoughts action sheet:** combine, split, drag to combine, turn into promise.

Steps 7–8 (Promise) and 9–10 (Things and Thoughts) don't share files with Travel, so after step 1 they can run in their own sessions alongside Travel.

## 5. Defaults chosen (change any before building)
- Diet options: Veg, Non-veg, Jain, Vegan. Drinks is a separate yes/no.
- Food bills by diet: the veg part is shared by everyone; the non-veg part only by non-veg eaters.
- Promise lengths: 7, 21, 30 and 66 days, or no end. Default 21.
- Miss reasons: Tired, Busy, Forgot, Social, Other.
