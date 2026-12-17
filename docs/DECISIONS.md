# Arun's decisions

Arun's calls about how Ascent should look and work, newest first. A newer call replaces an older one on the same subject; when that happens, update the older line to say what replaced it. These are preferences to follow, not laws: if Arun asks for something different, do it and add a new line here.

Details of each call live in [`PRODUCT.md`](PRODUCT.md) or [`DESIGN_SYSTEM.md`](DESIGN_SYSTEM.md); this page is the short history.

## December 2026

- **17 Dec — Always clear which step, what's done and what's next.** Arun: "major thing goal user should understand k what he is doing what step whats alll done check list and at least summary show all things and ask what all needs to remind ... then a good complete popup before coming out". Travel asks one question at a time, sums up after each, ends on the whole trip and a "You're ready" pop-up. Two trips can become one.
- **17 Dec — Money says it, charts wait.** Arun: "see money thing charts and all can be show when asked so hide it". The page leads with a sentence and real totals in Must pay, Every day and Extras. Replaces the summary card with the chart always shown, the Categories and Activity card, and the Categories page; every payment is under Latest payments > See all.
- **17 Dec — Travel opens on your trip.** Arun: "when i tap travel and screen open should be redesigned i didnt lie the old style where nothing is there just few useless things". It now shows the trip's photo, the one thing to do next, the days, and seven steps from the first idea to the report, each with its real details. Replaces the 16 Dec page that led with "Where to next?" even with a trip ahead; that question stays for when there is none.
- **17 Dec — A ticket or room is booked, to book, or not needed.** Arun asked for a way through each case, so the same three answers are offered for going, coming home and the room, with "Decide later" setting a reminder.
- **16 Dec — Trips show up where you already look.** What you pay on a trip counts in Money, once, and the bags to pack show in Things. Arun: "start rest also". Bills added before this are not moved into Money, so past totals don't change.
- **16 Dec — One tap plans the trip.** Arun: "Yes, build them". The way, the stay and the places are chosen for you and changed only if wanted, instead of three pages to pass through.
- **16 Dec — A live trip shows now, next and one main button.** Two rows of buttons became three small ones. Papers, lists, adding a place and sharing moved under More; nothing was removed.
- **16 Dec — Ascent may spot ticket messages, with permission.** Off until asked for. Read on the phone, filtered before the app sees anything, never stored, and nothing is added without a tap.
- **16 Dec — GPS wakes now and then, never stays on.** Arun: "gps cant be left onn all time"; don't focus on mapping the route, joining the dots is enough. While following a trip, Ascent takes one reading every five minutes out and about, every ten on a journey or at night. GPS is switched off after 25 seconds even if nothing was found, and sleeps in between. Opening Ascent takes a fresh one. This replaces a reading every 20 seconds.
- **16 Dec — A wake-up errs early.** Lateness is judged against the ticket's own times, and the alarm uses the earliest the train could still arrive. Waking early is a nuisance; waking late is the wrong station.
- **16 Dec — What real use of Travel changed.** A ticket joins the trip it goes to, by place and not only by dates. A place left out stays out when the plan is made again. One message can hold several wishes. "This weekend" offers places out of town from where trips usually start. Buddy answers about tickets and trips without a key.
- **16 Dec — Fair bills, by what each person ate and drank.** From design v5. Splitting follows veg, non-veg and drinks, or the dish, and each friend gets their own bill. What was only yours is never shared. Opening a UPI app is not paying: a payment counts only when you say so. The story page replaces the trip summary sheet.
- **16 Dec — Your path is yours.** Following a trip starts only with a tap, shows a notification the whole time, asks for location "while using the app" only, and Ascent never sends it anywhere. It is part of the app's database, so Android's own Google backup covers it like everything else. The menu deletes it. The cost: it stops when Ascent is swiped away and resumes on the next open.
- **16 Dec — Checklists write themselves.** From design v5: a trip starts with its bags, home and goodbye lists filled in from its own weather and places, for before, during and going home. Nothing is asked first.
- **16 Dec — Trains: the nearest station and the live booking app, no timetable.** Arun: "Live booking app". The only free timetable is from 2016 and not licensed for this, so Ascent never shows a train time it made up. ConfirmTkt comes first because its link opens on the journey and date with live seats; IRCTC, whose page starts empty, is under More apps.
- **16 Dec — Travel opens on one question, "Where to next?" (only with no trip ahead since 17 Dec).** It replaces the old list page. Everything that page did stays: I'm here, add a ticket, name a trip, the next booking, places and past trips. A trip without a photo of its own gets drawn hills, never a photo of somewhere else.
- **16 Dec — Travel design v5 is approved, and all of it gets built.** Arun: "Yes, build it", then "test it properly qa end to end". Balanced green, honey, sky and clay on white with real photos; no purple, not too blue, not one colour only. It must work for any place, not just the example town. Tickets and bookings came first. The old Travel pages keep their look until their stage is rebuilt.
- **16 Dec — Places come from Wikidata's ordinary API and Wikipedia.** OpenStreetMap's shared servers timed out and Wikidata's query service was limited to one request a minute when tried for real.
- **16 Dec — Alerts are checked with Ascent closed.** `scripts/test_closed_app_alerts.py` (emulator only, QA package) proves water and dose alerts and their buttons work closed, after a restart and after an update. A tapped button goes to the running app only if it answers; otherwise it is done in the background.
- **15 Dec — Long lists are summary, groups, detail, from the V2 spec.** `CalmSummary` and `CalmGroups`: at most three numbers and one action, then five rows a group with "+12 more". Medicine first; each medicine has its own page.
- **15 Dec — Adding a medicine is one screen, from the V2 spec.** It replaces the quick-add sheet and the three-tab editor. One change from the spec: "vitamin d3 … for 30 days" stays once a week, because the catalog's Vitamin D3 is a 60000 IU weekly dose; saying "daily" changes it.
- **15 Dec — Notifications V2, from the spec.** Four stacks, at most 8 a day, quiet hours 10:30 pm to 7:00 am, one silent brief at 8:00 am and one silent wrap at 8:30 pm. They replace the 8:30 am plan and the 11:30 am and 6:30 pm check-ins, which used to ring. One change from the spec: six channels rather than four, because Android sets loudness per channel and water should not ring like a medicine.
- **15 Dec — Home's scroll follows the V2 spec, with three changes.** The compact bar waits until the top card has mostly gone (the spec's 120–200 px put it over the card's buttons). The greeting lags less, so it never slips behind the card. Built sections stay built, because dropping them brought back the jump near Promises.
- **15 Dec — The look is “V2 plan”.** Arun picked it in Design Lab on his phone: radius 22, a light border (40%), a soft two-layer lift and the steel-blue top card. It is now `LookRecipe.standard`. Design Lab stays in test builds for trying later changes; release builds leave it out.
- **15 Dec — Calmer notifications.** Short facts, no emoji or pep talk, several items as a list, and one medicine follow-up at 20 minutes instead of two (#189).

- **15 Dec — Arun's request wins over old rules.** The 48 KB constitution was split: `CLAUDE.md` keeps only guardrails, engineering basics and workflow; the look moved to `DESIGN_SYSTEM.md`, product behaviour to `PRODUCT.md`, and his calls to this page. No design change is refused because an older note says "never".
- **15 Dec — Keep the data for V2 (replaces the fresh-install idea).** Arun first asked for an uninstall and a fresh install, then chose to keep his data. V2 installs over the old app with `adb install -r` after a private backup, as guardrail 1 says. Nothing is uninstalled.
- **15 Dec — CI builds the APK.** Every push runs analyze and tests on GitHub Actions; every push to `main` builds the release APK and publishes it as the `latest` pre-release.
- **15 Dec — Background chosen by hand.** The page background is a soft top-to-bottom white gradient that Arun picks in Make it yours › Background: Pearl `#FBFCFE → #EAF0F7` (default), Linen `#FFFDF9 → #F2ECE3`, Mist `#F9FCFB → #E6EFEC`, Dawn `#FFF8F2 → #E9F0F8`, Cloud `#FBFBFC → #ECEDF0`. Every area sits in a white card with a visible 1 px `#D3DCE6` border. Replaces "one palette, no pickers" (DESIGN_SYSTEM §3.1) for the background only. Built: `lib/app/theme/page_shades.dart`, picker in Make it yours (#187).
- **15 Dec — Anything tappable looks like a button.** Every word that does something (Later, Take, Show all, Remind me, Undo) is an outline button: transparent fill, 1 px action-coloured border, pill shape. Amber or red for urgent states. Plain text is never tappable on its own. Built for `AscentButton.ghost` and `AscentSmallButton.ghost`, and Home medicine's Later (#187).
- **15 Dec — Coming back after missed days stays folded.** After 2+ days away, missed items fold into one "Welcome back" card with counts and four choices (Plan a catch-up, Move all to today, Let them go, Go one by one). Overdue bills and medicine never disappear silently. Built: `WelcomeBackCard` (#188).
- **15 Dec — Bills and dues from SMS and Gmail (Life Radar).** Ascent finds mandates, pre-debit notices, card statements, bills, EMIs, renewals and failed payments in the messages it already reads, and shows them before they are due. Ascent is a personal, side-loaded app, so reading SMS and Gmail fully is fine. Built: `lib/core/radar/` turns each find into one repeating reminder the morning before (#190). A Radar screen and Home section are still to come.
- **13 Dec — Home is calm white with a steel-blue top card** (#185). Replaced ice mint, ice blue, ocean and minimal variants from #173–#184.
- **13 Dec — Life shelf in labelled boxes** with a toggle, and a "Back to it" card for what was playing.
- **12 Dec — Minimal text on Home.** Section headers are an outline icon and a title, no counts or sub-lines.
- **12 Dec — Home has no separate capture bar.** Capture goes through Buddy's "Ask or add anything" field.
- **12 Dec — Sunrise peak logo.** Bright dawn tile, never black or navy.
- **Dec — One alert per moment.** Doses or plan steps due within 10 minutes ring as one notification.
- **Dec — Medicine is a list of moments**, one line per time, with one tick for everything due then.
- **Dec — Plans live on the plan pad**, not in Buddy's chat. Plans of many days are stored once, without copies. No rings, bars or progress cards on plans for now.
- **Dec — A tap moves you forward.** Tapping an item opens the screen it lives on, scrolled to it and lit for a moment.
- **Dec — Delete is never hidden.** Every detail and edit panel shows a Delete button in plain sight, with Undo.
- **Dec — Buddy has its own sky look**, the only screen with a look of its own.
- **Dec — Each finished piece ships on its own** (format, analyze, test, PR, merge, then the next piece).

## Standing preferences

- **No half-height bottom sheets.** Use a full-screen page or a centred panel.
- **No purple anywhere.**
- **Name and birthday are required in onboarding**; everything else has a default.
- **No swipe-to-delete on Thought Wall cards** (triggers by accident).
