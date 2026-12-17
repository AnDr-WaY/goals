# «Цели» (Goals) — to-do list & desktop widget for macOS

**English** · [Русский](README.ru.md)

A minimal personal macOS app and a real system WidgetKit widget: a short list of goals
("what I need to do"), each with an optional due date. The list is visible on the desktop,
edited in a small editor window, and rows can be ticked off right in the widget.

Why built this way: WidgetKit does not support text input in widgets — a widget only
renders precomputed timeline snapshots. So text and dates are entered in the editor
window; the widget shows a snapshot and toggles rows through an AppIntent. This is a
system gallery widget, not a picture or a web wrapper.

Normative docs: [UX specification](docs/research/goals-ux-spec.md) (binding) and
[WidgetKit tech notes](docs/research/widgetkit-macos-tech.md) (Q1–Q8, incl. the Q3
troubleshooting ladder and Q4 log predicates).

![Goals launch film — animated GIF](docs/assets/goals-launch.en.gif)

## Features (v1)

- Widgets in 4 sizes (kind `GoalsWidget`): systemSmall, systemMedium, systemLarge,
  systemExtraLarge. Order is defined by GoalsCore: overdue first, then by due date
  ascending, then undated (newer first); completed goals form a separate muted block.
  Header «Цели» plus an active-count chip; when anything is overdue the chip shows the
  overdue count instead. Red is used only for overdue dates and the chip. The
  "No goals yet" and "All done" states are calm and centred.
- Editor (520×480, minimum 420×320): text field plus a compact calendar-only
  DatePicker. With no date there is a "No date" button instead of the picker (SwiftUI
  has no optional-date DatePicker on macOS): tapping it sets today, after which the real
  picker appears; a × button clears the date. An empty row is removed silently on focus
  loss. Completed goals live in a collapsed "Completed · N" section (struck through in
  the editor, not in the widget). Autosave within 300 ms plus a widget reload; autosave
  never rewrites the text of the row being edited (edge spaces are kept locally while
  typing and trimmed only in storage). Closing the window does not quit the app
  (single `Window` scene + `applicationShouldTerminateAfterLastWindowClosed = false`).
  Reloads: immediate after every save, plus one trailing reload ~2 s after the last
  edit (previous trailing reload cancelled by new edits) because chronod throttles
  burst reloads in the foreground; one more reload on resign-active after a fresh save.
- If `goals.json` cannot be read (corrupt file), the editor shows a non-modal banner,
  the list starts empty, editing still works, and an error is logged. Before the first
  overwrite the core saves a copy of the damaged file next to it
  (`goals.json.corrupt-<timestamp>`).

| Size | Shows | Row toggle | Tap |
|---|---|---|---|
| systemSmall | up to 3 active | no | whole widget → `goals://editor` |
| systemMedium | up to 3 active | yes | header / "Open" → editor |
| systemLarge | up to 6 active + up to 2 completed (always when any completed exist) | yes, incl. completed | header → editor |
| systemExtraLarge | two columns: dated up to 8; undated up to 4 and completed up to 3 | yes | header → editor |

Editor keyboard (UX spec §4.4): ⌘N new row at the top of active with focus; Enter new
row below current with focus; Esc removes an empty row, otherwise returns focus to the
list; Backspace in an empty undated row deletes it; Tab/⇧Tab is the standard macOS
focus loop. Returns/Esc/Backspace are handled via `.onKeyPress` on the text field;
⌘N via the toolbar button's `keyboardShortcut` (the "New Window" menu item is removed).
The full keyboard flow has **not** been agent-verified (synthetic input is forbidden by
project rules) — see "Verification status".

## Requirements

- macOS 14.0+ (deployment target in project.yml and packages).
- Xcode 26+/27; verified on the development machine: Xcode 27.3, macOS 27.2.1.
- XcodeGen: `brew install xcodegen` (verified 2.49.0).

## Quick start

```bash
scripts/build.sh     # xcodegen generate + build app and widget
scripts/install.sh   # copy to ~/Applications/Goals.app, lsregister, poll pluginkit up to 15 s
scripts/open.sh      # open the installed app + goals://editor
```

build.sh: `CONFIG=Release` and `DERIVED_DATA_PATH=...` are supported (defaults: Debug and
`build/DerivedData`); the log always goes to `build/logs/`. install.sh uses no sudo/killall.
Always pass the built `.app` path explicitly for delivery — `install.sh` with no argument
installs the Debug build from `build/DerivedData`.

Actual release path used by the integrator on 2026-12-16:

```bash
CONFIG=Release DERIVED_DATA_PATH=build/DerivedData-sandbox-fix scripts/build.sh
scripts/install.sh build/DerivedData-sandbox-fix/Build/Products/Release/Goals.app
scripts/open.sh
```

### Add the widget to the desktop (manual only)

There is no API to install a widget programmatically:

1. Right-click the desktop → "Edit Widgets". Alternative: click the date/time in the
   menu bar → "Edit Widgets" at the bottom. For a render check, the Notification Center
   is enough — the widget must draw there too.
2. Find «Цели», pick a size, press "+" or drag it onto the desktop.
3. Resize: right-click the widget. Remove: right-click → "Remove Widget".
4. Small opens entirely on tap; in other sizes the «Цели» header opens the editor.
   The circle at a row only toggles completion.

## Verification

```bash
scripts/verify.sh
swift test --package-path Packages/GoalsCore
swift test --package-path Packages/WidgetViews
scripts/logs.sh
```

Side effect of every build: `xcodebuild` registers the built copy (and its appex) with
LaunchServices/PlugInKit, so copies under `build/` appear in
`pluginkit -m -D -p com.apple.widgetkit-extension -v` and PlugInKit resolves by
registration time. Therefore the last build action is always
`scripts/install.sh <built Goals.app>` (~/Applications becomes the freshest
registration); stale copies are removed manually with `pluginkit -r <Path>`
(install.sh and verify.sh step 5 list them and the command; they remove nothing).
Launching the app is unaffected: LaunchServices prefers ~/Applications/Goals.app for
the bundle id and the `goals://` scheme (verified via `NSWorkspace`, 2026-12-16).

verify.sh steps: (1) `swift test` for GoalsCore and WidgetViews plus hosted GoalsTests
(editor model); (2) build via scripts/build.sh, requires the appex inside Goals.app;
(3) S1 entitlements — FAIL if the appex lacks `app-sandbox`, if the app carries it, or
if a Release build carries get-task-allow; (4) `Metadata.appintents` present in the
appex; (5) pluginkit registration (WARN if not installed, WARN per build-copy);
(6) informational logs for 10 minutes (never FAIL). The script installs and launches
nothing; non-zero exit only on FAIL.

Widget snapshots live in `build/snapshots/widget/` (56 PNGs: 4 sizes × 7 states ×
light/dark), generated by ImageRenderer tests at the calibrated macOS frames
(small 164×164, medium 344×164, large 344×344, extraLarge 704×344 pt, corner radius
27.88 — measured from chronod cache file names on macOS 27.2.1, 2026-12-16). At the true
frames the full stacks (XL 8 dated + caption + footer; large 6 upcoming + 2 completed +
footer) had zero slack against the 12 pt inset, so the "+ N more" footer is hidden for
exactly those full stacks (the header chip still shows the active count). Tests do not
prove gallery visibility — that is a manual install step.

Note: the "Editor loaded N goals" log line is Info level; `log show` needs `--info`
(or `--debug`) to see it.

## Data

- Path: `~/Library/Containers/com.andrway.goals.widget/Data/Library/Application Support/Goals/goals.json`
  (plus `goals.json.lock`). The store lives in the sandboxed widget extension's
  container (design S1 below); the non-sandboxed app addresses the same physical path
  by convention (`StoreLocation.shared`: App Group container only when the entitlement
  is actually present in the process (SecTask check — a bare containerURL is not
  availability), else the process's own Application Support when it carries app-sandbox
  (the widget), else the widget container). The old `~/Library/Application Support/Goals`
  path is no longer used. The directory is created by code on access.
- Format: pretty JSON, sorted keys, ISO-8601 dates (to the second). Schema v1:
  `{schemaVersion: 1, updatedAt, goals: [...]}`; per goal: `id` (UUID), `text` (trimmed),
  `dueDate` (date or null, stored as start of day), `isDone`, `createdAt`, `updatedAt`.
  Writes are atomic (temp + rename) under an in-process lock and a cross-process
  `.lock` file. A corrupt/missing file never crashes reads: an empty list is returned
  and the reason is remembered in the core.
- Reset: quit the app and delete `goals.json` (and `.lock` if desired).
  Backup is a plain file copy.
- Writes go through the `GoalStoring` protocol: `mutate` defaults to load → body → save;
  `GoalFileStore` overrides it with the full read-modify-write under both locks.
  `EditorModel` and `ToggleGoalDoneIntent` only use `GoalStoring.mutate`.
- Seed (2026-12-16): the store did not exist; the integrator created it via GoalsCore
  with 5 example goals ("Это пример — удали меня и добавь свои" −2 days, "Купить билеты
  в театр" today, "Позвонить маме" tomorrow, "Записаться к стоматологу" +5 days,
  "Идея: сделать рамку для фотографий" undated). They are ordinary rows, deleted in the
  editor like any others.

## If the widget does not appear or is empty

Full Q3 ladder: `docs/research/widgetkit-macos-tech.md` Q3. Short version, top to bottom:

1. Launch the app (`scripts/open.sh`) — PlugInKit then finds the extension.
2. Wait ~30 s, reopen the gallery, look for «Цели».
3. `pluginkit -m -p com.apple.widgetkit-extension -v | grep -i goals` — markers `-`
   (ignore), `=` (superseded), `!` (debugger only) are bad; on this machine the
   installed extension has no marker and chronod still loads it.
4. Not selected: `pluginkit -e use -i com.andrway.goals.widget`.
5. Relaunch the app; change a goal — the app calls reload.
6. Stable path: install only via scripts/install.sh to ~/Applications.
7. Remove duplicates: `pluginkit -r <appex path>`; add back:
   `pluginkit -a ~/Applications/Goals.app/Contents/PlugIns/GoalsWidget.appex`.
8. Manual only: `killall chronod` (the daemon restarts itself). Agent scripts never do this.
9. Still pending in chronod's list after step 8 — packaging/signing; see Q2 below.
10. Log out and back in — last resort.

### Q2 resolved by design S1 (2026-12-16): pkd rejected the non-sandboxed appex

V1 (appex without sandbox) never worked on this machine: pkd rejected the extension
before chronod with "plug-ins must be sandboxed". Any macOS plug-in must carry
`com.apple.security.app-sandbox`, so "both processes non-sandboxed, one file" is not viable.

Design S1: only the extension is sandboxed (its single entitlement is
app-sandbox=true); the app stays non-sandboxed; signing remains ad-hoc without a team.
The shared store moved into the extension's sandbox container (path above). The App
Group branch remains in code for a future team-signed iOS/App Store variant. Verified:
pluginkit registers the extension from ~/Applications; chronod launches the widget
process itself; the provider reads the migrated store and builds timelines
successfully; no sandbox deny on goals.json. Not verified: gallery visibility, first
desktop placement, live toggle from a placed widget (owner steps above).

## Architecture

| Path | Role |
|---|---|
| `project.yml` | source of truth for the Xcode project (XcodeGen 2.49.0): targets, packages, bundle ids, signing |
| `Config/*.plist`, `Config/GoalsWidget.entitlements`, `Goals.xcodeproj/` | generated by XcodeGen — never hand-edit |
| `App/` | the «Цели» app: editor window, `goals://editor` / `goals://add` deep links |
| `AppTests/` | hosted tests of the editor model (GoalsTests target) |
| `GoalsWidget/` | @main WidgetBundle, TimelineProvider (now + next 7 midnights, policy .atEnd, snapshot limit 12), family switch, containerBackground |
| `Packages/GoalsCore` | model, JSON store, queries/sorting/statuses, Foundation date labels, deep links, `WidgetReloader.kind = "GoalsWidget"` |
| `Packages/WidgetViews` | pure SwiftUI views for 4 families, ToggleGoalDoneIntent, samples, ru/en catalogs, PNG snapshot tests |
| `scripts/` | build/install/open/logs/make-icon/verify |
| `docs/research/` | UX specification (normative) + WidgetKit tech review Q1–Q8 |

Data flow: editor → goals.json (atomic, locked; all writes via `GoalStoring.mutate`) →
`reloadTimelines(ofKind: "GoalsWidget")` → provider reads the file and builds the
timeline (entry "now" + next 7 midnights, each with its own snapshot — today/tomorrow/
overdue labels recomputed per entry; policy `.atEnd`; snapshot limit 12). Interactivity
is decided once by `GoalsWidgetEntryView.interactiveFamilies`
(.systemMedium/.systemLarge/.systemExtraLarge); small has no toggle and opens via
`widgetURL goals://editor`. Toggle in the widget → same code flips `isDone` in
goals.json → reloadTimelines; the app need not be open. Views render only from timeline
entries: no store reads, no network, no `Date()` inside views.

Identifiers: app `com.andrway.goals`, extension `com.andrway.goals.widget`, kind
`"GoalsWidget"`, URL scheme `goals`, display name «Цели» everywhere. Visible widget
name/description are catalog keys `widget.displayName` (ru «Цели» / en "Goals") and
`widget.description` (ru "Список ваших целей и сроков" / en "Your goals and due dates").

Why synced folders + XcodeGen: App/ and GoalsWidget/ targets are Xcode synchronized
folders, so new .swift files need no pbxproj edits; plists live outside the synced
folders (Config/). project.yml is the single source of target configuration.

Why no App Group (design S1): pkd requires plug-ins to be sandboxed, but an ad-hoc
Team ID cannot be issued an App Group with a team prefix (macOS compares the prefix
with the team; a team/profile is required), and a plain `group.*` outside the App
Store needs registration. So the store lives in the widget extension's sandbox
container and the app addresses it by path convention.

## Development

```bash
scripts/build.sh            # Debug; CONFIG=Release for a release build
DERIVED_DATA_PATH=build/DerivedData-<agent> scripts/build.sh
swift test --package-path Packages/GoalsCore --scratch-path build/scratch-core-<agent>
swift test --package-path Packages/WidgetViews --scratch-path build/scratch-widgetviews-<agent>
xcodebuild test -project Goals.xcodeproj -scheme Goals -destination 'platform=macOS' -derivedDataPath build/DerivedData-<agent>-tests
xcodegen generate           # after ANY project.yml change
```

Rules: Swift 5 language mode everywhere (project SWIFT_VERSION 5.0; packages
swift-tools 5.9, swiftLanguageVersions [.v5]); no hard-coded user-facing strings — all
copy via String Catalogs (ru default + en, plural variations per UX spec §5, never
concatenate "N" + noun); dates are never hand-formatted in UI (use
`GoalViewItem.dateLabel` / `DateText` from GoalsCore); never hand-edit
Config/*.plist or project.pbxproj; never launch or install from build/DerivedData —
install only via scripts/install.sh to ~/Applications/Goals.app; the widget appex is
sandboxed (only app-sandbox entitlement), the app is not, signing is ad-hoc without a
team, and verify.sh step 3 FAILs if this drifts or a Release build carries
get-task-allow. The app icon is redrawn deterministically with CoreGraphics only:
`swift scripts/make-icon.swift`.

To change bundle id/name: edit PRODUCT_BUNDLE_IDENTIFIER and CFBundleDisplayName in
project.yml for both targets (and the goals scheme's CFBundleURLName), then
`xcodegen generate` + full rebuild; a new id creates a second widget registration
(Q3 ladder step 7).

## Roadmap

- iOS: App Group mandatory, team signing; GoalsCore and WidgetViews already declare
  iOS 17 — only an iOS app and WidgetKit target on top of the same packages are needed.
- Beyond v1: menu bar extra / launch at login, iCloud sync, repeating goals,
  reminders/notifications, priorities/tags/categories, search, manual sorting,
  custom themes.

## Verification status

Updated by the integrator, fix wave 2b (2026-12-16), from actual runs on this machine
(Xcode 27.3, XcodeGen 2.49.0). Anything without evidence is marked "not verified".

Verified automatically:

- Tests: GoalsCore 65/65 (incl. GoalTimeline: 8 entries, midnights, 23-hour DST day,
  tomorrow→today shift; lenient decoding), WidgetViews 15/15 (56 PNG snapshots),
  GoalsTests 33/33 (hosted editor-model tests). StoreLocationTests cover all S1
  branches via injected probes; no test writes to the real ~/Library.
- `scripts/verify.sh`: SUMMARY PASS=9 FAIL=0 WARN=2 (both WARNs are stale build-copy
  registrations from verify's own builds, cleaned afterwards); Release build succeeds
  with no warning:/error: lines; `codesign --verify --deep --strict` valid; appex
  carries only app-sandbox=true, the app's entitlements are empty;
  `Metadata.appintents` present with `isDiscoverable: false`.

Verified on the installed copy (~/Applications/Goals.app, S1): exactly 1 pluginkit
plugin under ~/Applications; chronod launched the widget process itself; the provider
in the sandboxed process read the migrated 5-goal store (`storeFailure=none`) and
built timelines successfully (`Request ended … success`); no sandbox deny on
goals.json. The owner then placed the widget, and chronod's own cache file names gave
the true macOS frames (small 164×164, medium 344×164, large 344×344,
extraLargeLandscape 704×344, corner radius 27.88 on macOS 27.2.1); snapshots were
re-rendered at those frames and inspected (no clipping).

Not verified (honest; manual owner steps above):

- Gallery visibility of «Цели» and first desktop/Notification Center placement —
  agent-unverified (no API; keyboard/mouse input is forbidden by project rules).
  chronod builds timelines on request, but gallery visibility is a separate step.
- Live toggle-circle tap from a truly placed widget (Metadata.appintents is present;
  a live tap was not performed by the agent).
- Editor window visually and by keyboard (no window screenshot was taken, to avoid
  triggering the screen-capture permission).
- Adoption of a purely app-precreated container directory where the system never
  created one (this machine's container existed before the S1 run).

Known risks (do not paper over them):

- Ad-hoc-signed widget in the gallery is likewise unverified (Q3); check pluginkit
  election before debugging views.
- macOS widget point sizes are calibrated on macOS 27.2.1 only. Apple publishes no
  point sizes, so other macOS versions/displays may differ — keep frames out of
  production views.
- Deferred v1 risk: `dueDate` is stored as the instant of local midnight, so changing
  time zone can shift a goal by ±1 day. Not fixed in v1 (needs a
  calendar-date-without-time representation).

## License

MIT. See [LICENSE](LICENSE).
