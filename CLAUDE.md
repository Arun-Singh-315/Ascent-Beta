# Ascent — working rules

**Arun's current request wins.** Design and UX follow what Arun asks for now. Everything in `docs/` describes how Ascent works and looks *today*; it is not law. When a request conflicts with a note there, do what Arun asks, update that doc to match, and add a dated line to [`docs/DECISIONS.md`](docs/DECISIONS.md). Never refuse a design change, or quietly work around it, because an older note says "never".

Ascent is a premium, offline-first personal operating system: one calm place to plan the day, capture thoughts, take care of yourself and grow. Built with Flutter, Drift, Riverpod and go_router.

## Where things are

| File | Holds | Changes |
|---|---|---|
| `CLAUDE.md` (this file) | Guardrails, engineering basics, workflow | Rarely |
| [`docs/PRODUCT.md`](docs/PRODUCT.md) | What Ascent is, the ease principles, navigation, how each hero surface works today | As features change |
| [`docs/DESIGN_SYSTEM.md`](docs/DESIGN_SYSTEM.md) | The current look: colours, type, shape, motion, components, and where each lives in code | Whenever Arun redesigns something |
| [`docs/DECISIONS.md`](docs/DECISIONS.md) | Arun's calls, dated, newest first. A newer call replaces an older one | With each new call |

Read the doc for the area you touch before changing it, and reuse its components where they fit. Change or replace a component when it blocks what Arun asked for.

## Guardrails (the only fixed rules)

1. **Never risk Arun's data on his phone.** Android updates replace the installed app and keep its data: match the package and signing certificate, back up app data privately, install with `adb install -r`. Never uninstall, clear data, change the application ID or install a second variant on his phone. Never modify his personal records for testing; use the QA package (`com.arun.ascent.qa`) and in-memory data.
2. **No silent loss of features.** If a change removes or hides a working feature or entry point, the PR says so plainly.
3. **Green before merge.** `flutter analyze` clean and the PR's tests plus related suites green. Tests change with the code: update or delete tests in the same change, never leave one red, never keep a test of removed behaviour.
4. **Tokens for colours and sizes.** Feature code reads colours, type, spacing and radii from the theme (`context.tokens`, `AscentTextStyles`, `AppSpace`, `AppGeometry`); literals live only in `lib/app/theme/` and `lib/core/theme/`. This keeps the look changeable in one place.
5. **No dead code.** When something is removed or replaced, remove its screens, routes, providers, DAOs, assets, tests and docs in the same change. Keep Drift tables and migrations that hold user data or backups.

## Engineering basics

- **Offline first.** The local Drift database is the source of truth and the UI reads from it. Network features (weather, sync, online assistant, Gmail) are additive and fail quietly.
- **New tables are sync-ready:** a `uuid` text key, `createdAt`, `updatedAt`, a nullable `deletedAt`, and writes through one DAO path.
- **Deletes cascade:** reminders, scheduled notifications, timers and links go with the item, with Undo where possible.
- **Assistant name is configurable.** Read it from settings (default `AppConstants.assistantName`); never hardcode a name.
- **Performance and access:** no work in the scroll path, no animation or GPS loops off screen, 44 px tap targets, no overflow at 320 px and text scale 2.0, readable contrast in light and dark.
- **Secrets:** API keys never ship in the app; Vault data syncs only as ciphertext.

## Workflow

- Work on `feature/<name>` branches from `main`. Each finished piece ships on its own: format, analyze, test, commit, push, PR with a summary, merge into `main`, then branch the next piece from the new `main`.
- Temporary implementation plans are deleted when the work is done.
- When Arun makes a new call, record it in `docs/DECISIONS.md` and update the doc it touches.
