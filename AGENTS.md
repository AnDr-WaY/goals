# AGENTS.md — working in the Goals («Цели») repo

Personal macOS app + WidgetKit widget (one user, ru-first). Normative docs:
docs/research/goals-ux-spec.md (UX — binding) and
docs/research/widgetkit-macos-tech.md (WidgetKit rules; Q2 risk, Q3
troubleshooting ladder, Q4 log predicates, Q8 verification matrix).

## Repo map

| Path | Owner / role |
|---|---|
| project.yml | source of truth for the Xcode project (XcodeGen 2.49.0) |
| Config/*.plist, Goals.xcodeproj/ | generated — never hand-edit (see Rules) |
| App/ | macOS app «Цели»: editor window, deep links goals://editor / goals://add |
| GoalsWidget/ | @main WidgetBundle, TimelineProvider (now + next 7 midnights, policy .atEnd, snapshot limit 12), family switch |
| Packages/GoalsCore | model, JSON store, queries, date labels, deep links, WidgetReloader.kind = "GoalsWidget" |
| Packages/WidgetViews | pure SwiftUI widget views for 4 families, ToggleGoalDoneIntent, samples, ru/en catalogs, PNG snapshot tests |
| scripts/ | build.sh, install.sh, open.sh, logs.sh, make-icon.swift, verify.sh |
| docs/research/ | the two research docs above; new decisions belong here |

State at docs freeze: App/, GoalsWidget/, WidgetViews were still stub
placeholders and scripts/verify.sh did not exist yet — the map above is the
target v1 layout; trust the files, and flag any drift to the integrator.
Integrator pass 2026-12-16 landed every zone (editor, timeline provider,
widget views + PNG snapshots, verify.sh) and amended the UX spec with
addendum §9 (large rows + today-date weight).

Bundle ids: app com.andrway.goals, extension com.andrway.goals.widget.
Data: ~/Library/Application Support/Goals/goals.json (schemaVersion 1,
atomic rename + cross-process lock file goals.json.lock). StoreLocation
switches to App Group container group.com.andrway.goals automatically only
when the entitlement is actually present in the process (SecTask check on
macOS — a bare containerURL is not availability).

## Commands (always use private paths)

Parallel agents must not collide on DerivedData or SwiftPM build dirs:

```bash
# build: private DerivedData per agent/task, e.g.
DERIVED_DATA_PATH=build/DerivedData-<your-name> scripts/build.sh
CONFIG=Release DERIVED_DATA_PATH=build/DerivedData-<your-name> scripts/build.sh
# package tests: private scratch path per agent/task, e.g.
swift test --package-path Packages/GoalsCore --scratch-path build/scratch-core-<your-name>
swift test --package-path Packages/WidgetViews --scratch-path build/scratch-widgetviews-<your-name>
scripts/verify.sh        # tests -> build -> entitlements -> AppIntents -> pluginkit -> logs
scripts/logs.sh          # streaming logs (chronod + app/widget processes)
xcodegen generate        # after ANY project.yml change
```

build.sh logs to build/logs/build-<timestamp>.log and prints error:/warning:
lines plus the .app path. install.sh copies to ~/Applications/Goals.app,
runs lsregister, polls pluginkit up to 15 s. open.sh opens the installed
app + goals://editor.

## Ownership / zones

The integrator assigns exclusive zones per wave (e.g. one worker owns App/,
another Packages/WidgetViews). Work only in your zone; if a fix truly needs
another zone, stop and report instead of editing across the seam. Shared
contracts live in GoalsCore public API — changing a signature means
notifying every consumer zone. README.md / AGENTS.md are docs-zone files in
the current wave; do not edit them from a code zone.

## Code conventions

- Swift 5 language mode everywhere (project SWIFT_VERSION 5.0; packages
  swift-tools 5.9, swiftLanguageVersions [.v5]); strict concurrency minimal.
  Do not raise language modes casually — targets were frozen for this wave.
- Doc comments on all public API (GoalsCore style): state invariants, not
  just restating the name. Keep comments concise and factual.
- No hard-coded user-facing strings. All copy via String Catalogs (ru
  default + en, plural variations per UX spec §5 — never concatenate
  "N" + noun). Dates are never hand-formatted in UI: use
  GoalViewItem.dateLabel / DateText from GoalsCore (Foundation, locale-aware).
- Widget views render ONLY from timeline entry snapshots: no store reads,
  no Date() ("now"), no network, no timers/@State inside a view. The
  provider builds entries (now + next 7 midnights, each its own snapshot,
  policy .atEnd, snapshot limit 12 via GoalsTimelineProvider.snapshotLimit);
  sorting/status come precomputed from GoalQueries.snapshot. Interactive
  families are decided once by GoalsWidgetEntryView.interactiveFamilies
  (.systemMedium/.systemLarge/.systemExtraLarge; small is whole-widget-tap).
- Semantic SwiftUI fonts and system colors only in widgets (no fixed pt,
  no custom backgrounds/shadows/gradients — UX spec §2). widgetAccentable()
  where tinted rendering matters; meaning must survive accented mode
  (overdue = word + chip, not red alone).
- Widget content closure always sets .containerBackground(for: .widget).
  Exactly one widgetURL per hierarchy; Link only on the header, Button(intent:)
  only on row toggles — never nest Link around Button. Small family: no
  toggle; the whole-widget tap is widgetURL goals://editor, not a Link.
- ToggleGoalDoneIntent lives in WidgetViews, linked into the appex; perform()
  must be fast: GoalStoring.mutate (GoalFileStore's locked override),
  reloadTimelines, return. EditorModel persists through the same protocol
  mutate — no "as? GoalFileStore" casts in consumers.

## Rules (hard)

- NEVER hand-edit Goals.xcodeproj/project.pbxproj or Config/*.plist.
  Change project.yml, run xcodegen generate. Targets use synced folders,
  so new .swift files under App/ or GoalsWidget/ need no regeneration.
- NEVER launch or install the app from build/DerivedData. Install only via
  scripts/install.sh to ~/Applications/Goals.app — registrations pointing
  at DerivedData hashes go stale on clean builds.
- NEVER killall, sudo, or daemon restarts from agent scripts. killall
  chronod exists only as a manual human step in the Q3 ladder (README).
  install.sh deliberately avoids sudo/killall; keep it that way.
- Ad-hoc signing assumptions: CODE_SIGN_IDENTITY "-", DEVELOPMENT_TEAM "",
  ENABLE_APP_SANDBOX NO, no entitlements (project.yml sets
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS NO, so Release carries neither
  app-sandbox nor get-task-allow), no hardened runtime. Codesign
  output showing an app-sandbox entitlement is a Q2 event — report it,
  do not "fix" it ad hoc.
- Git: the integrator initialised this repo (branch main, first commit
  2026-12-16) and is the only committer — other workers do not commit.
  There is no remote; never push.

## Known risks (do not paper over them)

- Non-sandboxed app<->appex file sharing is UNPROVEN on macOS 14-27 (Q2;
  every installed appex on the reference machine is sandboxed + App Group).
  Fallback A: sandbox appex only + team-prefixed App Group + team signing
  (ad-hoc cannot satisfy a team prefix). First-placement test decides.
- Ad-hoc-signed widget appearing in the gallery is likewise unverified (Q3);
  check pluginkit election (+ = used) before debugging views.
- macOS widget point sizes are unpublished by Apple (Q1): snapshot constants
  in tests are provisional (iOS-measured stand-ins). Calibrate from the real
  desktop frame after first placement; keep frames out of production views.
- Honesty rule for docs: never claim desktop-verified anything that has not
  been placed on the desktop. Update README "Статус проверки" only with
  evidence (test/build/pluginkit/log output); mark anything without
  evidence explicitly as "не проверено" (integrator filled the section
  2026-12-16 from real runs).
