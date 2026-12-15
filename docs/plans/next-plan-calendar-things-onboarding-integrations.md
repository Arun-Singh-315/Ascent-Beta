# Plan: calendar shortcut, Things view, new logo, onboarding, then Gmail + WhatsApp

Temporary plan (CLAUDE.md (workflow)): delete when shipped.

---

## 1. Calendar: a shortcut at the top, a full-screen summary on tap

**Now:** the week card sits at the very bottom of Home, so you have to scroll to the end to see your week.

**New:**
- **Shortcut at the top of Home.** The date line under the greeting ("Monday, 30 November") becomes a tappable chip with a calendar icon and today's count ("Mon 30 Nov · 6 things"). The bottom week card is removed (one entry point, not two).
- **Tap → full-screen "Your days".** One page with:
  - a **week strip** you swipe left and right (each day shows a dot per kind) and a **Month** toggle;
  - for the picked day, a **summary**: N things (done / left), reminders, medicine taken, water, money spent, focus minutes, the promise check-in, travel places, thoughts written;
  - below that, **everything on that day** grouped by kind (Things, Reminders, Thoughts, Places), with each row opening its item;
  - **+ Add to this day** (a thing or a reminder), pre-filled with the date.
- The old Reminders calendar stays reachable, as **Calendar** inside Reminders.

## 2. Things: a better data view

What feels missing today: no "what's next", no sense of time through the day, and every row looks the same.

**New Today layout (top to bottom):**
1. **A day strip** (yesterday · today · next 5 days) to jump days without leaving Today.
2. **Up next:** one hero row for the current or next thing, with its time, length and the **Start** or **Done** button.
3. **A timeline view toggle (List / Timeline).** Timeline shows an hour rail with a **Now** line, timed things placed at their hour, and the length drawn as a bar. List keeps today's grouped rows.
4. **Rows with a colour dot per category** (Work, Health, Home…). The meta line shows time · length · steps.
5. **Filter chips:** Overdue · Timed · Starred · Has reminder.
6. **Medicine** folds into one row (done). **Anytime** sits in its own folded pile at the end, and **Done** folds at the bottom.
7. **Week glance** in Upcoming: each day as a mini bar of how full it is.

## 3. Logo

I'll draw **4 new logo concepts** as clean vector marks: crisp at 48 px, no glossy 3D, still calm. I'll render each one as a phone icon and on a launcher grid, you pick one, and then I generate the launcher icons (`flutter_launcher_icons` is already set up) and the splash mark. Directions:
- **A. Rising steps:** three rounded bars climbing, one continuous stroke.
- **B. Sunrise A:** an "A" whose crossbar is the horizon with a half sun.
- **C. Path peak:** a soft mountain made of a single checkmark line (do → ascend).
- **D. Orbit dot:** a circle with a small dot climbing its arc (day, progress).

## 4. Onboarding: a full redesign (5 swipeable screens)

Professional, animated, with graphics. You swipe between screens and also have buttons. **Name and birthday are required** (you can't swipe past them until they're filled). Everything else has a default.

1. **Welcome.** An animated logo reveal over a slow aurora gradient, the line "One calm place for your day", and **Get started**. Swipe hint dots below.
2. **Your name (required).** One big field, with a live preview card: "Good evening, Arun" fades in as you type. Swiping forward is blocked until a name is entered, with a gentle shake.
3. **Your birthday (required).** An iOS-style date wheel, with a fun line that animates in, such as "♏ Scorpio · 28 years · birthday in 214 days". It uses the zodiac font already in the app.
4. **Make it yours.**
   - **Look:** Auto / Light / Dark, shown as a live phone mockup that switches as you tap.
   - **Starting features:** picked from illustrated cards (Things, Thoughts, Promises, Travel, Library, Care, Money). Each card flips on tap.
5. **You're set.** A summary with ticks animating in (name, birthday, look, features), an optional **Turn on reminders** button that asks for notification permission only now, and **Enter Ascent**.

**Motion:**
- Page transitions use parallax: graphics move at half speed.
- Elements stagger in.
- Haptics on each step.
- Reduce-motion switches everything to plain fades.

**Graphics:** drawn in code (vector), so there are no large image files and they work in light and dark.

**Rule change:** docs/PRODUCT.md §1.2 currently says "asks only for a first name (optional)… never block entry". I'll update it to "name and birthday are required at onboarding; everything else optional", so the rules match what you asked for.

## 5. Then: Gmail and WhatsApp (scoped, done after 1–4)

### Gmail (read-only, on your phone, opt-in)
- **Connect:** Google sign-in with read-only Gmail access, asked only when you turn on "Email" in You → Integrations. The token is stored in the phone's secure storage; there's no Ascent server.
- **What it does:**
  - **Emails → Things:** mail you star, or label "Ascent", shows up as a to-do with a link back to the email.
  - **Bills and receipts → Money:** detects amounts and the merchant in receipts and suggests a spend. You confirm each one; nothing is added silently.
  - **Bookings → Travel:** flight, train and hotel confirmations become a trip with dates and places.
  - **Morning brief:** Riya mentions important unread mail.
- **Offline:** what's fetched is stored on the phone; without internet the cards say "Offline" and nothing breaks.
- **Note:** read-only Gmail access is a "restricted" Google scope. It works for you as a test user right away, but publishing it to everyone later needs Google's verification and a security review.

### WhatsApp
WhatsApp has **no official way for an app to read your personal chats**. So, in order:
1. **Share into Ascent:** in WhatsApp, long-press a message → Share → Ascent. It becomes a thought, a to-do, a reminder or a bill (the app already receives shares; this adds the smart routing).
2. **Send from Ascent:** one-tap messages that open WhatsApp with the text ready: the trip summary and who pays whom, settle-up nudges to each person, the promise progress for an accountability partner, a shopping list. These use standard `wa.me` links, with no login.
3. **Later, opt-in only:** read incoming WhatsApp notifications (Android's notification access) to catch things like "call me at 6" and suggest a reminder. This is privacy-heavy, so it would be off by default with a clear explanation.
4. **Not planned:** "Riya on WhatsApp" as a chat bot. It needs the WhatsApp Business API, a business number and a server, which goes against offline-first.

## Order
1. Calendar shortcut + Your days screen
2. Things data view
3. Logo concepts → you pick → icons and splash
4. Onboarding redesign (+ CLAUDE.md rule update)
5. Gmail, then WhatsApp share-in / send-out (each its own step, after you OK the scopes)
