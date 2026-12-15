# Ascent documentation

**Start here:** [CLAUDE.md](../CLAUDE.md) holds the guardrails and workflow, and one principle above them: Arun's current request wins. [PRODUCT.md](PRODUCT.md) says how Ascent works today, [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md) how it looks today, and [DECISIONS.md](DECISIONS.md) lists Arun's calls, newest first. Every other document below is reference or history.

Current planning and contributor references. Monochrome Home/Calendar handoff added on 9 November 2026:

- [Monochrome Home and Calendar handoff](IOS_MONOCHROME_HOME_CALENDAR_HANDOFF.md): current user-requested iOS-inspired visual specification, exact date states, typography, screen-by-screen edits, implementation order and acceptance checks. Implementation in progress; includes the completed/remaining batch checkpoint. Supersedes conflicting older visual recommendations within its scope.
- [Mind Space implementation](MIND_SPACE_IMPLEMENTATION.md): current behavior, capability boundaries and verification evidence.
- [Application architecture](APP_ARCHITECTURE.md): current storage, state, services and navigation boundaries.
- [Product](PRODUCT.md): what Ascent is, navigation and how each surface works today.
- [Design system](DESIGN_SYSTEM.md): the current look, components, where each lives in code, and migration gaps.
- [Decisions](DECISIONS.md): Arun's calls, dated, newest first.
- [Component catalog](COMPONENT_CATALOG.md): reusable widgets present in the active app.
- [Feature inventory](FEATURE_INVENTORY.md): active screens and entry points.
- [Android releases](../releases/README.md): package/version metadata and retained artifacts.

## Historical release evidence

The documents under `renovation/` record earlier source observations and release checks. They are historical reports, not a current task list or proof that today's checkout has passed those checks.

- [Initial audit](renovation/AUDIT.md) and [renovation results](renovation/RESULTS.md).
- [Quality and recovery upgrade](renovation/QUALITY_UPGRADE.md).
- [Learning and notification results](renovation/LEARNING_ALERTS_RESULTS.md).
- [Glass polish results](renovation/GLASS_POLISH_RESULTS.md), covering the released 1.0.9 baseline.

Their referenced QA logs and screenshots remain alongside them. Superseded pre-release refactor/audit drafts, the generated pre-renovation source inventory, the old learning design draft and the completed feedback checklist were removed during cleanup. Git history retains tracked earlier versions.
