# Ascent product — how it works today

What Ascent is, the ease principles it is built on, its navigation and how each main surface behaves **today**. It is not law: Arun's current request wins (see [`CLAUDE.md`](../CLAUDE.md)). When a feature changes, update this page to the new state and, for a call Arun makes, add a dated line to [`DECISIONS.md`](DECISIONS.md). The look itself is in [`DESIGN_SYSTEM.md`](DESIGN_SYSTEM.md). Section numbers are kept from the old constitution so older PRs and comments still point to the right place.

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

The user must never think *"I'll fill this in later."* Everything below serves this one.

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
- **Keep reminding until taken** (on by default, a switch on the Medicines tab): a dose moment not marked taken reminds once more 20 minutes later ("Still not taken: …"); marking it taken takes the follow-ups back.
- **The Medicines tab is summary, groups, detail (V2 spec, 15 Dec 2026).** A card with three numbers (taking, doses left today, running low) and at most one action ("Take 9:00 am doses"); filters All, Today, This week and Low stock; then rows by care plan, five at first with "+12 more", each group folding from its header and **Ended** folded. A row opens that medicine's own page (`MedicineDetailScreen`): every fact, stock, past doses by month, and Edit, Archive and Delete in plain sight.
- **Adding is one field and one tap (V2 spec, 15 Dec 2026).** `MedicineFormScreen` adds and edits on one screen; there are no tabs. The line can be typed whole, spoken, picked from suggestions, repeated from **Taken before**, pasted as a list (one medicine a line, untick what you don't want, **Add all**) or read from a photo of a prescription or strip (on the phone; a photo taken here is deleted once read). The pure engine `lib/core/entry/smart_draft.dart` fills the rest: what the line says wins, then how he had that medicine last time, then the catalog. Every value is a chip on the card (how often, times, dose, days, food) that opens its choices in place.
- **Times follow his routine:** Morning, Afternoon and Night chips use the time most of his medicines have, else 8:30 am, 2:00 pm and 9:30 pm; **Other** picks an exact minute. A weekly medicine (Vitamin D3 60000 IU) stays weekly until the line says daily. One nobody knows starts at once a day for 7 days and claims nothing about food.
- **More details**, closed until wanted: who it's for, care plan, kind, form, notes, what it helps with, stock, start date.

### 5.1c Long lists (V2 spec, 15 Dec 2026)

All payments, Water history and History open on three numbers, then groups by time (pure `groupByTime`: Today, Yesterday, Last 7 days, then a month each), five rows a group with "+12 more". In payments and History, older months start folded unless searched. Tapping a payment opens its page (`MoneyPaymentScreen`: facts, Edit, Change category, Delete, and the others with the same shop); tapping a day of water opens that day, where each drink can be deleted.

### 5.1b Money — the answer first (17 Dec 2026)

`money_screen.dart`, top to bottom, for a week, month or year:

- **What went out, then what it means** (pure `moneyVerdict`): "That's ₹2,400 less than the same days in November. Shopping went up the most, food came down." Only when there is something to compare with. Income shows as "₹40,000 came in, ₹38,750 of it is still yours."
- **What's left:** the budget less what is spent and the bills still to come, and what that makes a day. No budget: one button to set one.
- **What only you can answer:** payments found in messages to check, and payments that need a category.
- **Must pay, Every day, Extras** (`MoneyGroup`): each with its real total, then its categories with more or less than last time. Tap a category to open its payments there. What still needs a category is counted only in the line that asks, so everything adds up to what was spent.
- **Sorting** (`MoneySortScreen`): one shop at a time, "What was this?" and a tap. All its payments move together, the shop is remembered, and Undo asks again. "Other" you picked yourself is never asked about again.
- **Latest payments** (three, then See all), **Worth knowing** (pure `moneyTips`, at most three), **Trips**. At the very top, above the period switch, **Leaving soon** (`money_leaving.dart`, pure `leavingSoon`): everything leaving your account in the next 30 days and its total. It joins what repeats in your own payments (`detectRecurring`, last 400 days) with what bank messages said is coming (autopay and pre-debit notices, card statements, EMIs, bills, failed payments, read on the phone by `parseRadar` from the messages Money keeps). One line per payee; the bank's date and amount win, and a higher amount says "up from". Failed payments come first. Something already paid is left out. Tap a line for **Paid**, **Skip this time**, **Remind me** (the day before, repeating with it) and **Stop it** (says where to cancel: the app, the UPI app's Autopay or Mandates, or the investing app; then stops counting it until it's paid again), each with Undo. SIPs a month show under the total.
- **Charts are hidden** until Show charts is tapped: the running line and each category's share.
- Budgets, Bills, Accounts and Automatic are at the end.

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

### 5.3 Travel — where it opens (17 Dec 2026)

Screens `travel_screen.dart` and `trip_screen.dart`, both built from `lib/features/travel/journey/`: `tripJourney` reads a trip's plan, tickets, lists and choices into seven steps and the one thing to do next; `trip_overview.dart` draws them.

- **Travel opens on a trip:** the one on now, else the nearest, with a chip for each other one. A trip that ended in the last two weeks and was never closed stays here until it is.
- **What's next** is one card. Tickets out, tickets home and the room each offer: it's booked, I need to book, no ticket (or room) needed, or decide later. "Later" sets a reminder for 9 pm (9 am when it's late), moves on, and comes back once everything else is done. Booking it removes the reminder. These choices are rows in `trip_checks` with the phase `leg`.
- **Your trip, start to end:** where and when, getting there and back, sleep, places, get ready, on the trip, report card. Each shows what is known and opens its own page. Only the pencil edits.
- **Your days** are cards to read: weather, tickets and places with times. On the road today comes first.
- **One question at a time** (`trip_guide.dart`): after a trip is kept, each step asks one thing, says what was saved and shows what comes next ("Step 2 of 5"). The last page is the whole trip: steps, days, checklist, money and "I'll remind you", where reminders are switched off or added in your own words. All done, or Back, opens "You're ready" with what is done and what is still open.
- **Every ending says so** (`trip_done.dart`): finishing the plan, the last check, settling up or closing the report card opens one page: a tick, "You're done here", the next thing for that trip, and all your trips (ahead, then finished), with Plan another and Go to Home. It has no Back arrow; the phone's Back goes Home. Travel's own Back goes Home when nothing is behind it.
- **Reminders set themselves** once per trip from its weather, medicines and dates, as reminders in Things. They move with the dates and go with the trip (`trip_checks`, phase `remind`).
- **Trips side by side.** Two on the same days, or within two days of each other, say so and offer **Make them one trip** (`trip_join.dart`): tickets, rooms, places, bills, people and lists come together, with Undo.
- **On Home and in Buddy:** the trip on now or next shows its photo, when it is and what it needs next (`TripAtHand`), and opens Travel. "Show my trip to Goa" is answered in words from the same steps (`tripBrief`), without a key.
- **With no trip** it asks "Where to next?" and shows the same seven steps as how a trip goes.
- Other trips, the passport and places you've been are below; places show three, then all.

### 5.3a Travel — tickets and bookings (design v5, 16 Dec 2026)

Screens in `lib/features/travel/booking/`, data in `BookingService` (`lib/core/travel/`). Planning is §5.3b; getting ready, the live trip, money and story are built on top.

- **Hand over, don't type.** A ticket comes in as a photo, a PDF (a locked one asks for its password on Android 15 and later), an SMS copied or shared, a share from any app, one typed line or a form. It is read on the phone by `TicketReader` and `TicketParser`; nothing is uploaded.
- **Ticket messages, only when asked.** One question on Travel (and a switch on the hand-over page) lets Ascent look for booking SMS. `TravelSms.kt` passes on only messages from lettered senders with a booking number and travel words; personal messages, sign-in codes and cancellations never leave it. A new ticket asks "Add this to your Goa trip?" on Travel and Home; Yes opens "Is this right?" at once and says "Added to your trip", No covers that ticket's later messages, with Undo. No message text is stored. Money's own bank SMS switch is separate.
- **Check once.** "Is this right?" shows what was read. It asks only when it must: which of two amounts is right, and **Which one is you?** when no name on the ticket is known (remembered after that, so bills are never split with yourself twice). The same PNR from any file updates the booking and never adds its bill again.
- **The right trip.** A ticket joins the trip it goes to or leaves from (places, stations, and where the trip's own tickets arrive), else one whose days hold it. A trip you planned keeps the name you gave it; only one a ticket made takes the town you stay in, and "Calangute, Goa" stays "Goa".
- **The trip builds itself.** Bookings join the trip on their dates or start one. A trip named after a station takes the town of the stay once a room is added; a name the user chose is kept. Gaps show between the bookings: a ride from the station, a night without a room, the way home.
- **One booking, one page.** Coach and seats large, PNR with copy, the original ticket, the ID in Vault, a reminder, Maps and call. Opens with no signal. Delete takes the bill and reminder too, with Undo.
- **Reminders are honest.** 2 hours before a train or bus. If notifications are off, the booking says it can't ring and one tap asks again. Tapping the alert opens the ticket.
- **What's nearby** uses Wikipedia and Wikidata (no key, no account), saved for offline use. Food, medicine and ATMs open Maps.
- **Home.** Travel comes first from a day before a booking leaves until the trip ends; a hidden Travel card stays hidden. Bookings also show in Your days, and Buddy knows them (never the PNR or phone number).
- **Sharing in** goes through `ShareActivity` and `SharedFiles` (Android): files are copied while the other app allows it, and a share that arrives while Ascent is starting waits for it.

### 5.3b Travel — planning a trip (design v5, 16 Dec 2026)

Screens in `lib/features/travel/plan/`, logic in `lib/core/travel/` (`trip_ask`, `trip_scout`, `trip_facts`, `day_planner`, `trip_plan_service`, `trip_talk`, `booking_apps`, `trip_share`). One row in `trip_plans` per trip; its places are `trip_stops`.

- **Search** takes any place, or a whole line ("Goa with Neha next Friday for 4 days"). What was understood shows above the box. This weekend and Near me are one tap.
- **The cover** finds the place's story, photo, weather, roads, nearest station and airport, and sights, each shown as it arrives. Whatever is still missing fills in after the trip is kept.
- **One tap, whole plan.** "Show me the trip" opens the days already filled in. Getting there, Staying and Seeing are three rows under them; each opens its page and Done comes back.
- **The way there** ranks train, drive, bus and flight for that journey, shows station to station, and opens one booking app with the others behind "More apps". Ascent never shows a train time of its own. Road times in India assume about 50 km an hour.
- **Places** lie along one winding road: tap a photo to keep or leave it. Famous sights, beaches filed under their village, and rural waterfalls with no English name all count; kinds are mixed, so it isn't five forts.
- **Days** plans each day around the journey, sunset, lunch and the pace. Hold and drag reorders; only the days touched change. Adding or changing a ticket re-fits the times and keeps the arrangement, and plans again only when something no longer fits.
- **Chat** changes the plan in plain words on the phone. Only a sentence it can't read goes to Claude, when the person has added a key, and never with people's names.
- **Sharing** sends the plan as a message or a PDF (`PdfWriter.kt`), without PNR, phone or price.
- **No signal:** a kept trip, its photos and its days all work. New places need a connection once.
- **Where facts come from:** Wikipedia and Wikivoyage (CC BY-SA, credited on the pages), Wikidata (CC0, also the bundled stations and airports), Open-Meteo, OSRM. Wikimedia allows 10 questions a minute per phone without contact details; `WikiBudget` keeps to 9, so planning a second place right away can take a minute.

**Kept true by testing:** what the person leaves out is remembered (a soft-deleted stop), what the planner drops is deleted. A planned trip's nights count as a gap until a room is booked, unless you have your own place.

### 5.3c Travel — getting ready

Screens in `lib/features/travel/ready/`, logic in `trip_ready.dart` (what a trip calls for, when to leave) and `trip_checks.dart` (`TripCheckService`). One row in `trip_checks` per line.

- **One next step.** Get ready shows the single thing to book next, then tickets, stay, people, bags, home and the night before, folded with "2 of 5".
- **Lists are ready made** from the weather, the places, the length, the way there and whether medicines are set in Ascent (a count, never names). When the plan changes, suggestions change; anything ticked, given to someone, added or left out stays. Evening medicine and charging open again each day.
- **Before, during, going home** are three tabs. Tap to tick, tap the face to pass it round, swipe to leave out (Undo), share with names.
- **Bags in Things.** In the three days before a trip leaves, today's Things shows "Pack for Goa" with the next three bags (`trip_packing.dart`). It is the same list, so a tick counts in both.
- **Last check** asks only what is still open, one question on a photo at a time.
- **Did it go through?** waits when you come back from a booking app: add the ticket, see other ways, or be asked at 9 pm (9 am when it's already late).
- **Leave by** takes the road to your station or airport and time to spare off the ticket. A ticket from a station the plan doesn't know gets a 45 minute allowance, and says so.
- **The evening before** is one reminder at 8:30 pm, off until asked for; it moves with the trip and goes when the trip is deleted.

### 5.3d Travel — on the trip

The trip page (`trip_screen.dart`) with `lib/features/travel/live/`. Logic in `trip_trail.dart` (stays, train progress, what's happening now) and `trip_follow.dart` (`TrailService`, `TripFollow`). Readings live in `trip_points`.

- **Now and next.** The top of a live trip says one thing: leave by, on the train, landed, at a place, or what's next, with one main button: Directions on the way, Been there once you stand at it, the day's story in the evening. Under it, three small ones: I'm here, Add bill and More (papers and emergency, lists, add a place, share). People and who owes what are in their tabs. Before and after the trip it shows the place's photo.
- **GPS sleeps between dots:** one reading every 5 minutes out and about, 10 on a journey or at night, and off again after 25 seconds at most, found or not. The wake-up is Ascent's own alarm (`TripTicks.kt`), because Android's slow location updates answered with an old spot or not at all. The path is those dots joined, not a route. Readings come straight from the phone, so no Google pop-up is needed, and a saved position older than 10 minutes is never used.
- **Follow my trip** starts only with one tap and shows Android's own ongoing notification. Ascent never sends or syncs the readings; they sit in its database, which Android's own Google backup includes when it is on. It uses "while using the app" location, stops when the trip ends or Ascent is swiped away, and picks up on the next open. The menu can stop it or delete the path.
- **Places seen add themselves.** 10 minutes at a planned place ticks it off with Undo. An unplanned stop of 20 minutes is asked about once; a halted train or a night's sleep is not.
- **Late train.** The arrival comes from how far along the way you are against the ticket's times (speed only when the ticket has none). "See what moves" shows old and new times before anything changes. The wake-up is set off the ticket, says when it rings, and moves when the train runs late, always to the earliest it could still arrive.
- **Plans keep to the clock.** A plan made on the day leaves room for the road first, and planning again mid-trip uses only the hours left.
- **Papers**: tickets, the hotel address in large letters, ID in the Vault, 112, hospital and medicine shop on Maps, and Send where I am (one reading, one link).
- **Share hub**: plan, checklist, where I am, bills, each on its own.
- **Delete** brings the whole trip back with Undo, reminders included. A deleted path is cleared for good a day later.

### 5.3e Travel — money, and after the trip (design v5, 16 Dec 2026)

- **A bill is one page** (`bill_sheet.dart`): amount, what for, who paid, how to split, each person's part live. Tap a saved bill to change it.
- **Ways to split:** by food (everyone shares the veg part, only those who ate it share the rest, only those who drank share the drinks), equally, by dish (tax follows what each person had), only me, and under More nights or own amounts. Veg, non-veg and drinks start from each person's profile and can be changed for one bill.
- **Money tab** (`money/money_tab.dart`): your own cost first, which is your share and not what you paid out, then what you paid and what is owed. Payments Ascent saw in Money on the trip's days are offered once; saying no is remembered.
- **Counted in Money, once.** A bill you paid is added to Money as it is saved (`TravelService._toMoney`) and follows edits, delete and Undo. If Money already has that payment, picked on the bill or the same amount within a day, it is linked instead of added. Edits made in Money, and payments a bank message confirmed, are never overwritten or removed. What friends paid, and paying each other back, is not spending. Bills from before 16 Dec 2026 stay out of Money's totals. Money's home lists trips with bills in the period: your own cost and what is owed, opening the trip's Money tab.
- **Settle up** (`money/settle_screens.dart`): the fewest payments that make everyone even. Pay opens a UPI app with the amount filled in. Ascent never counts it as paid until "I paid" is tapped. Paying can always be done by copying the ID.
- **Each person's bill:** what to pay, then why, with a payment code once you add your UPI ID. Sent as a message, picture or PDF. Costs that were only yours never appear in anything shared.
- **Evening page, report card, passport** (`story/story_screens.dart`): each day is written from what was saved, never guessed, with room for one thing to remember. The report card opens with the trip in a sentence (`tripVerdict`: places seen, under or over budget, medicines), then photos, what it cost by kind, who owes whom, what was missed or left unticked, medicines taken, and each day. It can be kept as a PDF. The passport holds every finished trip.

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

## 7. Offline and online

- **Always offline:** everything in Today, Plan, Think and Live, the local assistant commands, Buddy's on-phone planner, notifications, the Vault, backup/restore.
- **Online adds:** weather, the online assistant model, cloud sync/multi-device, calendar/health/email integrations. These are opt-in and show an "Offline · changes saved on this device" state when there is no connection.
- A data feed that only one screen watches is `autoDispose` (it closes with the screen); hot lookups (by day, by time) have an index.
- New tables must be sync-ready: a `uuid` text key, `createdAt`, `updatedAt`, a nullable `deletedAt` (soft delete), and writes recorded through a single DAO path (so an outbox can be added).
- Vault data is only ever synced as ciphertext. API keys never ship in the app.
- **Notifications (V2 spec, 15 Dec 2026).** Four stacks: **Care** (medicine, water), **Plan** (reminders, plan steps, check-ins, promises), **Money** (bills) and **Ascent** (silent notes), each one card when several wait ("Care · 2 due"). Channels are in `notification_channels.dart`; Android fixes loudness per channel, so water and plan steps have softer channels of their own. Every word is written by the pure `notificationCopyFor`: the thing in at most 40 characters, then a line of facts or one line per item, no emoji, no "Tap to". At most two buttons; **Later** opens one small choice over Home (`/remind-later`: 10 min or 1 hour, or Skip for a check-in). **Done** on a reminder finishes it and its to-do, also with Ascent closed. Design Lab shows every kind.
- **At most 8 a day** (`NotifyBudget`), not counting medicine, alarms, promises and reminders you set. The brief goes first, then plan steps, follow-ups, and water takes what is left, spread over the day; what already came stays counted.
- **Quiet hours** (`QuietHours`, 10:30 pm to 7:00 am, Settings › Notifications): only medicine and alarms ring. Anything else with its own time arrives silently; water waits for the morning.
- **Two silent notes** (`day_brief.dart`, Settings › Check-ins): the brief at 8:00 am (things and the first time, medicine times, reminders, bills in the next days, what is still open from before) and the wrap at 8:30 pm (what is still open, with **Review the day**; none when nothing is).
- **Water alerts work with Ascent closed** (`WaterAlertSync`, pure `waterSlots`): on by default, every 1, 1½ or 2 hours (Water screen, **Remind me to drink**), only inside your waking hours, the next one one interval after your last drink or alert, at least ten minutes away from a medicine or reminder, none once the day's goal is met. **+250 ml / +500 ml** log water even with Ascent closed.
- **One alert per moment (the user's call, Dec 2026).** Things due within 10 minutes of each other come as one (`byMoment`): doses ("3 medicines now", each dose listed, **All taken** / **Later** acting on all of them, "Still open: Zinc 9:00 am" for earlier ones), plan steps of different plans, and follow-ups. A medicine still not taken rings once more at 20 minutes and takes the first card's place. Reminders you set keep a card each, stacked under Plan.

---
