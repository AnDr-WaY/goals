# WidgetKit on macOS — technical brief for «Цели» (Goals)

Machine verified 2026-12-16: macOS 27.2.1 arm64, Xcode 27.3 (27C47), Swift 6.4.4, XcodeGen 2.49.0 (/opt/homebrew/bin/xcodegen) [verified locally]. Deployment target macOS 14.0, app com.andrway.goals, widget com.andrway.goals.widget, kind GoalsWidget [verified locally: project.yml].
Confidence tags: [verified locally] = ran here; [Apple docs]; [community]; [unverified]. Every section ends with Sources.

## Q1. Widget sizes on macOS 14–27

Apple does not publish point sizes. WidgetFamily docs say sizes vary across devices and content should avoid fixed values [Apple docs]. HIG gives only proportions (medium = small height, ~2x width; large = medium width, a little over 2x small height; extra-large ~2x large width, slightly shorter) [Apple docs], and a context table: systemExtraLarge is supported on Mac (Desktop + Notification Center), systemExtraLargePortrait is listed as Not supported on Mac [Apple docs, HIG]. systemExtraLargePortrait DocC (macOS 27.0+) contradicts HIG and says it can appear on the macOS Desktop [Apple docs] — conflicting sources; availability macOS 27 also exceeds our 14.0 target. Verdict: exclude systemExtraLargePortrait from supportedFamilies; confidence medium (conflict flagged).
Margins: system applies default content margins on all platforms; exact macOS-vs-iOS margin values are not published [unverified]. Do not depend on them: disable via configuration contentMarginsDisabled() (present in macOS 27.3 SDK interface) [verified locally] or set explicit padding, and keep layout flexible (family switch + GeometryReader-free stacks).

### Calibration 2026-12-16 (measured macOS frames, macOS 27.2.1)

CALIBRATED on this Mac (macOS 27.2.1, build 26B131): when the owner placed the widget on the desktop, chronod itself recorded the real frames in its cache file names under `~/Library/Containers/com.andrway.goals.widget/Data/SystemData/com.apple.chrono/{timelines,snapshots,placeholders}/GoalsWidget/` — e.g. `systemExtraLargeLandscape704.00w-344.00h-27.88r-….chrono-timeline`. These file names are the ground truth (system-measured, not screenshot-estimated). Verified by the integrator 2026-12-16 with `ls` on that directory.

| Family | Measured macOS frame (pt) | Snapshot constant (pt) | @2x px | Corner radius in file name |
|---|---|---|---|---|
| systemSmall | 164x164 | 164x164 | 328x328 | 27.88 |
| systemMedium | 344x164 | 344x164 | 688x328 | 27.88 |
| systemLarge | 344x344 | 344x344 | 688x688 | 27.88 |
| systemExtraLarge (Landscape on Mac) | 704x344 | 704x344 | 1408x688 | 27.88 |

The snapshot harness (`MacOSSnapshotFrame` in WidgetSnapshotTests.swift) now renders at exactly these sizes; the previous iOS/iPad stand-ins (170x170, 364x170, 364x382, 795x379 — SimonBS GeometryReader measurements [community]) survive only as a comment in that file and must not drive macOS layout decisions. Caveat: these frames are measured on macOS 27.2.1 on this Mac; Apple still publishes no point sizes, so other macOS versions/displays may differ — keep production views frame-free (the constants live only in the snapshot harness) so a different frame only skews PNGs, not layout. Note the real heights are shorter than the iOS stand-ins (large 344 vs 382, extraLarge 344 vs 379): at the true frames the fullest stacks (XL 8 dated + caption + footer; large 6 upcoming + 2 completed + footer) left zero slack against the 12 pt padding, so the "+ N more" footer is now dropped for exactly those full stacks (GoalsLayout.largeFooterVisible / extraLargeFooterVisible, unit-tested; header chip still shows the active count). Row caps otherwise unchanged, so the provider snapshot limit stays 12 (XL maximum 8 dated + 4 undated).

Reload coalescing note (same calibration pass): chronod throttles burst reloads while the app is foreground (`externalRequestTimelineReloadFilter … Throttling additional refresh request`, observed 2026-12-16 while the owner checked off 4 goals in the editor). EditorModel therefore keeps the immediate reload after every save and adds ONE trailing reload ~2 s after the last edit/save (previous trailing task cancelled on new edits), plus one trailing-window reload when the app resigns active after a recent save (handleResignActive, wired in GoalsApp).

Sources: https://developer.apple.com/documentation/widgetkit/widgetfamily ; https://developer.apple.com/design/human-interface-guidelines/widgets.md (context table + proportions); https://raw.githubusercontent.com/simonbs/ios-widget-sizes/main/README.md ; SDK grep, macosx27.3 WidgetKit.swiftinterface (WidgetFamily cases, contentMarginsDisabled) run locally.

## Q2. Data sharing without sandbox / App Group — HIGHEST RISK

Verdict: unproven on macOS 14–27, treat as the first thing to verify, not as a given.
What is solid: App Sandbox is entitlement-driven — libSystem sandboxes a process when com.apple.security.app-sandbox is present [community: bdash.net.nz sandboxing-on-macos; Apple docs: App Sandbox limits access requested through entitlements]. No entitlement should mean no sandbox, hence both processes (same user) could read/write ~/Library/Application Support/Goals/goals.json directly [unverified for WidgetKit appex specifically].
Counter-evidence [verified locally]: all 32 appexes under /Applications/*/Contents/PlugIns/*.appex on this Mac carry app-sandbox=true — including Stats, whose host app is non-sandboxed (host: only application-groups + location; its widget: app-sandbox + group RP2S87B72W.eu.exelban.Stats.widgets). TodoistWidgets likewise: sandbox + group S3DD273774.com.todoist.mac.Todoist.extensions. Every installed widget follows the sandbox+AppGroup pattern; no local counterexample exists.
Also [community]: CodexBar on macOS 26.5 — widget registered+elected in pluginkit yet chronod kept it in extensionsPendingDescriptorRefetch and out of the gallery even after reboot/daemon restarts; authors suspect host/extension sandbox mismatch (GitHub steipete/CodexBar#1173). And a log line seen there: Extension is not entitled to run in the App Sandbox.

App Groups outside MAS [Apple docs]: regular group IDs (group.xxx) must be registered on the developer site (max 1000/account) and included in a provisioning profile (automatic signing fetches it). macOS-only alternative: team-prefixed groups (TEAMID.group.name) need no profile/registration, but macOS checks the signing team matches the prefix — ad-hoc signing (identity -, empty team) cannot satisfy this. iOS/iPadOS later: App Group is mandatory for app-extension sharing (separate containers anyway) and team-prefixed IDs are unsupported there.

Decision tree for integrator (in order):
1. Build as designed (both non-sandboxed, no entitlements). Verify: codesign -d --entitlements - GoalsWidget.appex shows NO app-sandbox key; widget renders a seeded goal (Q8).
2. If widget blank/placeholder: check sandbox denies (below). A deny(1) file-read-data on goals.json = extension is sandboxed by platform/template despite missing entitlement.
3. Fallback A (preferred): sandbox the appex only + team-prefixed App Group + sign app+appex with team BK3HJ95P86 (DEVELOPMENT_TEAM set, automatic signing) + store file in containerURL(forSecurityApplicationGroupIdentifier:). Ad-hoc fallbacks do not work here.
4. Fallback B: sandbox both targets + same group (Stats still works with non-sandboxed host, so A should suffice).

Verification recipe — process names: chronod (pid 702 observed) [verified locally]; extension process = appex executable name, i.e. GoalsWidget [verified locally by pattern: ps shows e.g. RemindersWidgetExtension, CalendarWidgetExtension from appex paths]. Commands:
- log show --last 10m --predicate 'process == "GoalsWidget"' --style compact
- log show --last 10m --predicate 'subsystem == "com.apple.sandbox" AND eventMessage CONTAINS "goals"' --style compact
- log show --last 10m --predicate 'eventMessage CONTAINS "deny(1)" AND eventMessage CONTAINS "goals.json"' --style compact
- log show --last 10m --predicate 'process == "sandboxd" AND eventMessage CONTAINS "GoalsWidget"' --style compact
Locally sandboxd exists (subsystem com.apple.sandbox, TCC sandcastle lines seen); a 20m deny-filtered query returned zero lines while idle [verified locally]. Functional proof beats logs: seed goals.json, reload, widget shows it with app quit.

Sources: https://developer.apple.com/documentation/security/app-sandbox ; https://developer.apple.com/documentation/xcode/configuring-app-groups ; https://developer.apple.com/documentation/xcode/accessing-app-group-containers ; local codesign -d --entitlements - on Stats/Todoist/Developer appexes + /Applications appex scan (32/32 sandbox=true) run 2026-12-16; https://github.com/steipete/CodexBar/issues/1173

### Resolution 2026-12-16 (design S1) — pkd evidence

The v1 design (non-sandboxed appex, shared file under ~/Library/Application Support) is DISPROVEN on this machine (macOS 27.2.1, Xcode 27.3). Hard evidence from the unified log after installing v1:

`pkd[79218] [com.apple.PlugInKit:discovery] rejecting; Ignoring mis-configured plugin at [/Users/andrway/Applications/Goals.app/Contents/PlugIns/GoalsWidget.appex]: plug-ins must be sandboxed`

PlugInKit refuses to register ANY plug-in without the app-sandbox entitlement, so no non-sandboxed-appex design can reach chronod. Implemented instead (fix-wave 2b, S1): the widget extension is sandboxed (its entitlements carry ONLY com.apple.security.app-sandbox=true; generated Config/GoalsWidget.entitlements from project.yml), the host app stays non-sandboxed, ad-hoc signing and empty team unchanged, no App Group. The shared store moved into the widget extension sandbox container (~/Library/Containers/com.andrway.goals.widget/Data/Library/Application Support/Goals/goals.json): inside the sandboxed widget that path is its own Library/Application Support; the non-sandboxed host app writes the same physical path by convention. StoreLocation.shared order: (1) App Group if actually entitled (SecTask check; retained for a future team-signed iOS/App Store variant), (2) own Application Support if this process carries app-sandbox (the widget), (3) widget container by convention (the host app).

Verified 2026-12-16 on this machine (Release build, build/DerivedData-sandbox-fix): codesign shows appex = app-sandbox only, app = no entitlements (no get-task-allow either); pluginkit -mAvvv lists exactly one plug-in at ~/Applications/Goals.app/...; no pkd sandbox rejection after install (last one 11:40:47, the old installed copy); chronod launched the GoalsWidget process by itself and the provider logged timeline requests with active=5 storeFailure=none reading the migrated container store, timeline/snapshot requests ending success; no extensionsPendingDescriptorRefetch or not-entitled lines and no sandbox deny on goals.json in the observation window. The system container on this machine (present since 11:25 that day, before the 2b run) adopted the app-created Goals/ directory in place (metadata plist updated in place, no containermanagerd error lines; a direct run of the appex binary prints An XPC Service cannot be run directly. and does not itself initialise a container); adoption of a purely app-precreated directory where no system container exists yet remains UNTESTED.

Still unverified (owner manual steps): gallery visibility, first desktop placement, live toggle from a placed widget, editor visual/keyboard pass. Fallback A (team-signed App Group) is no longer needed for macOS unless a later placement failure proves otherwise.

## Q3. Ad-hoc signing and getting into the gallery

Does chronod load ad-hoc (Sign to Run Locally, identity -) widgets? No Apple statement found [unverified]; CodexBar#1095's failure was a hand-wrapped SwiftPM executable appex (no Xcode extension target), not ad-hoc signing [community, verified by reading issue]. All local appexes are team-signed, so ad-hoc gallery loading on macOS 14–27 remains unproven — test with the first real build (Q8), fallback is team signing (BK3HJ95P86).
Known pitfall confirmed locally: pluginkit -mAvvv -i com.andrway.goals.widget currently returns (no matches) before any Goals build exists [verified locally].

Troubleshooting ladder, least destructive first:
1. Launch the app once (open Goals.app) — PlugInKit discovers embedded appexes on app launch/install [community].
2. Wait ~30s, reopen the gallery (Q4 manual steps), search «Цели».
3. Check election: pluginkit -m -p com.apple.widgetkit-extension -v | grep -i goals — line should start with + (use), not -/?; inspect all versions/duplicates with pluginkit -mAvvv -i com.andrway.goals.widget (man pluginkit documents + - ! = ? states) [verified locally: man pluginkit].
4. pluginkit -e use -i com.andrway.goals.widget  (elections: use/ignore/default, per man) [verified locally: man pluginkit].
5. Quit and relaunch the app; toggle a goal so app calls WidgetCenter reload.
6. Use a stable install path: copy the built .app to ~/Applications/Goals.app — registrations pointing at old DerivedData hashes go stale on clean builds; then pluginkit -mAvvv -i ... to spot duplicates (use -D for all physical copies).
7. Remove a stale registration: pluginkit -r /path/to/OldApp.app/Contents/PlugIns/GoalsWidget.appex ; re-add: pluginkit -a /path/to/Goals.app/Contents/PlugIns/GoalsWidget.appex (man: -a adds even if ineligible for auto-discovery, cleanup may drop it) [verified locally: man pluginkit]. LaunchServices cleanup: /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u /path/to/OldApp.app (read-only? no — this mutates registration DB; only on integrator instruction).
8. killall chronod (launchd respawns it; community reports this revives stuck widgets) [community]. Optional: killall NotificationCenter.
9. Check chronod's pending list: defaults read com.apple.chronod | grep -i -A3 -B3 pending — CodexBar#1173 stayed in extensionsPendingDescriptorRefetch through reboot, so presence there after step 8 = packaging/signing problem, go to team-signing fallback (Q2 tree step 3), do not delete the plist as a first resort [community].
10. Log out/in (last resort).

Sources: man pluginkit (local: elections, -a/-r, +/-/! tags); https://github.com/steipete/CodexBar/issues/1095 ; https://github.com/steipete/CodexBar/issues/1173 ; local pluginkit -m -p com.apple.widgetkit-extension -v listing format, 2026-12-16.

## Q4. Adding a widget to the desktop; log verification

Programmatic: no supported CLI/AppleScript API exists to place a widget on the desktop/Notification Center [unverified — no documented API found; AppleScript dictionary for System Events has no widget-placement command]. UI-scripting via System Events clicks is theoretically possible but fragile (coordinates, gallery sheet owned by WindowManager/Chrono UI, needs Accessibility permission for the controlling app, breaks on layout/locale changes) — do not build on it; manual step only.
Exact manual steps (Russian macOS): правый клик по рабочему столу → «Изменить виджеты»; либо клик по дате/времени в меню-баре → внизу «Изменить виджеты». В галерее найти «Цели» (поиск по названию), выбрать размер (S/M/L/XL), нажать «+» или перетащить на рабочий стол. Правый клик по виджету меняет размер/удаляет («Убрать виджет»). Для проверки виджета достаточно Notification Center — он и там должен отрисоваться.

Local log formats [verified locally 2026-12-16]:
- log show --last 10m --predicate 'process == "chronod"' --style compact | tail -20 → at idle only RunningBoardServices lines and [com.apple.chrono:widgetPowerlog] flushes (example: chronod[702:19d9] [com.apple.chrono:widgetPowerlog] No powerlog update entries to flush.).
- timeout 6 log stream --predicate 'subsystem CONTAINS "WidgetKit"' --style compact → header Filtering the log data using "subsystem CONTAINS WidgetKit" and no events while idle.
- Session lines look like: chronod[702:585e90] [com.apple.chrono:session] [apple.AccessibilitySettingsWidgetExtension-HASH] Session operation: getControlTemplates(1) finished. [verified locally]

Crafted predicates for Goals verification:
(a) Timeline requested: log show --last 10m --predicate 'process == "chronod" AND eventMessage CONTAINS "com.andrway.goals"' --style compact (also try eventMessage CONTAINS "GoalsWidget").
(b) Extension crash/launch failure: log show --last 10m --predicate 'process == "GoalsWidget" OR (process == "chronod" AND eventMessage CONTAINS[c] "error")' --style compact; look for NSCocoaErrorDomain Code=4099 invalidated-connection lines (seen in CodexBar#1095 [community]) and check ~/Library/Logs/DiagnosticReports/ for GoalsWidget*.ips.
(c) Timeline/memory trouble: log show --last 10m --predicate 'process == "chronod" AND (eventMessage CONTAINS[c] "timeline" OR eventMessage CONTAINS[c] "jetsam" OR eventMessage CONTAINS[c] "memory")' --style compact.

Sources: local log show/log stream runs above (2026-12-16); https://github.com/steipete/CodexBar/issues/1095 (4099 session error format); Apple Support: How to add widgets to the Mac desktop (manual flow) via search result 2026-12-16.

## Q5. WidgetKit API rules checklist (macOS 14+)

| Rule | Detail for Goals | Conf. |
|---|---|---|
| containerBackground | Every widget content closure needs .containerBackground(for: .widget) { Color... } (macOS 14.0+) [Apple docs]; without it your background is not reliably rendered/gallery look breaks — always add it | Apple docs |
| contentMargins | Customise via .contentMargins(_:_:for:) (macOS 14.0+, placement incl. widget) or configuration .contentMarginsDisabled(); verify placement enum in SDK before use | Apple docs + verified locally (SDK interface) |
| tap handling | One .widgetURL allowed in hierarchy (more = undefined behaviour) [Apple docs]; Link gives per-area taps; Button(intent:) handles its own frame and wins over widgetURL there. Use widgetURL goals://editor for whole-widget tap, Link goals://add only on the + row if needed | Apple docs |
| Button(intent:)/Toggle(intent:) | AppIntent in WidgetViews package, linked into appex [Apple docs: add intent to app/extension target]; system discovers via AppIntents metadata (Q7); perform() must be quick — mutate store, then WidgetCenter.shared.reloadTimelines(ofKind: "GoalsWidget"), return; no UI/network waits | Apple docs |
| Interactive sizes | Apple lists buttons/toggles for large/XL on iOS/iPad [Apple docs]; macOS desktop interaction since Sonoma [community] — put toggle-done in Large/XL first, empirically test Small/Medium | mixed |
| TimelineProvider contract | placeholder/snapshot/getTimeline(in:completion:); snapshot must answer fast (gallery preview, isPreview) — use sample data if store read might block [Apple docs]. Entries are value snapshots; view renders archived representation in separate process, code/bindings do not run at display time [Apple docs] | Apple docs |
| Reload policy/budget | Default .atEnd; use .after(nextChangeDate) when state changes at known time (midnight due-date flip); entries ~5 min apart minimum guidance, system coalesces [Apple docs]. Each widget gets limited daily refreshes (not enforced in Xcode debug) [Apple docs] — prefer explicit reload from app/intent over frequent timelines; entries at goal due dates + now | Apple docs |
| entry.date-driven UI | Render relative labels (сегодня/завтра/просрочено) from entry.date passed by system, never Date() inside view — view is a static snapshot per entry [Apple docs] | Apple docs |
| Rendering modes | .widgetRenderingMode env: fullColor / accented / vibrant (all listed from macOS 13.0 in DocC) [Apple docs]; macOS desktop also gets tinted/clear treatments by user customization [Apple docs HIG]; use .widgetAccentable() to group elements that should take accent tint in accented mode. Never encode done-state by colour alone (checkmark + strikethrough survive desaturation) | Apple docs |
| Does NOT work | Timers, live @StateObject/observation updates, scrolling List (static snapshot, clipped — use fixed VStack + frame), network in provider (slow, budgeted), Date() globals | Apple docs (archived-view model) + community |
| Memory | Widget extensions have tight jetsam budgets, ~30 MB reported for iOS widgets [community] — keep entries tiny (strings/bools/dates), no image loading in provider, watch DiagnosticReports | community |

Sources: https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities ; https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date ; https://developer.apple.com/documentation/widgetkit/timelineprovider ; https://developer.apple.com/documentation/swiftui/view/widgeturl(_:) ; https://developer.apple.com/documentation/widgetkit/widgetrenderingmode ; https://developer.apple.com/documentation/widgetkit/preparing-widgets-for-additional-contexts-and-appearances ; SDK macosx27.3 interfaces (local grep).

## Q6. ImageRenderer snapshot testing — experiment results [verified locally]

Scratch package (macOS 14, swift-tools 5.9) at research-tech/ImageRendererExp; command: swift test. All renders OK, no nil, no crash:
- SimpleView 170x170pt -> 340x340px, 5535 bytes
- NamedColorView Color("AccentTemp", bundle: .module) -> 340x340px, 5704 bytes
- SystemColorView Color.accentColor -> 340x340px, 6094 bytes
- ButtonIntentView (Button(intent: ToggleDoneIntent()), trivial AppIntent) 338x158pt -> 676x316px, 10206 bytes — renders statically, label visible; perform() invocation during render: not instrumented [unverified]
- proposedSize without fixed frame: Text with ProposedViewSize(200x80) rendered intrinsic 116x32px — proposedSize does not force size.
Final run (fixed colorset): Executed 1 test, 0 failures; RENDER_OK lines for all five cases.

Working recipe (adapt names/sizes for WidgetViews):
~~~swift
@MainActor func render<V: View>(_ v: V, _ name: String) throws {
  let r = ImageRenderer(content: v)
  r.scale = 2
  guard let img = r.nsImage, let tiff = img.tiffRepresentation,
        let rep = NSBitmapImageRep(data: tiff),
        let png = rep.representation(using: .png, properties: [:]) else {
    XCTFail("render nil: " + name); return
  }
  let out = NSTemporaryDirectory() + "snap-" + name + ".png"
  try png.write(to: URL(fileURLWithPath: out))
  print(name, rep.pixelsWide, "x", rep.pixelsHigh, png.count)
}
~~~

Pitfalls found:
1. @MainActor required on the test/helper — first attempt failed to compile: call to main actor-isolated initializer init(content:) / scale / nsImage [verified locally, Swift 6.4]. Mark test funcs @MainActor.
2. Set scale before reading nsImage; read nsImage after content has a definite size (explicit .frame(width:height:) on root view, or rely on proposedSize + flexible view (Color/Gradient fills proposed size; Text does not)).
3. PNG path on macOS: nsImage -> tiffRepresentation -> NSBitmapImageRep(data:) -> representation(using:.png) [verified locally]. pixelsWide/pixelsHigh = points x scale.
4. Named colors in a package: asset catalog under Sources/<Target>/Resources/Media.xcassets processed via resources:[.process("Resources")]; access Color("AccentTemp", bundle: .module). Canonical colorset JSON: one universal entry {idiom:universal, color:{color-space:srgb, components:{...}}} — misplaced appearance key produced actool warnings (unassigned child) though render still succeeded; fixed format = zero warnings [verified locally].
5. Button(intent:) snapshot: renders label only; snapshot tests cannot verify tap behaviour — cover perform() with direct unit test calling intent.perform().

Sources: local experiment run outputs above (swift test, sips -g pixelWidth/pixelHeight), 2026-12-16; https://developer.apple.com/documentation/swiftui/imagerenderer

## Q7. Toolchain gotchas (Xcode 27.3 / XcodeGen 2.49 / synced folders)

- xcodegen Version: 2.49.0 at /opt/homebrew/bin/xcodegen [verified locally]. project.yml already uses type: syncedFolder for App and GoalsWidget [verified locally: read project.yml], with ENABLE_APP_SANDBOX NO, CODE_SIGN_IDENTITY -, DEVELOPMENT_TEAM empty — i.e. both targets built non-sandboxed/ad-hoc as designed.
- appintentsmetadataprocessor exists: xcrun --find appintentsmetadataprocessor -> /Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/appintentsmetadataprocessor; --help lists required args (--output, --module-name, --platform-family, --deployment-target, --source-file-list, --metadata-file-list...) [verified locally]. Xcode build system runs it per appex/app target build (metadata extraction phase); dependency metadata passes via -mfl/-smfl, which is how an AppIntent living in the WidgetViews SwiftPM package (linked into the appex target) gets discovered [community/Apple build behaviour — verify by inspecting build log for the processor invocation on first build].
- Expect warnings: (a) running swift build/test on WidgetViews alone does not produce appex metadata — intent discovery only happens in the Xcode appex build; (b) actool colours warnings if colorset JSON malformed (Q6); (c) Xcode 27-seeded projects may warn about synchronized groups if generated with older XcodeGen — regenerate with xcodegen generate after any project.yml change, do not hand-edit pbxproj.
- Synced folders: new .swift files under App/ or GoalsWidget/ are picked up automatically (Xcode 16+ PBXFileSystemSynchronizedRootGroup) [verified locally: project.yml type]; non-code files (Info.plist, entitlements, assetcatalogs) inside synced folders can be double-included — keep Config/*.plist outside synced roots (as project.yml does via info.path) or add exceptions; check generated pbxproj for Synchronized groups on first generate (none present before generation — Goals.xcodeproj absent at check time [verified locally]).
- pluginkit -h is invalid (prints usage to stderr); use man pluginkit [verified locally]. xcodebuild -help showed no appintents-specific flags [verified locally].

Sources: local runs: xcodegen --version, xcrun --find appintentsmetadataprocessor, appintentsmetadataprocessor --help, man pluginkit, cat project.yml — 2026-12-16.

## Q8. Integrator verification matrix (ordered)

| # | Step / command | Expected | If not |
|---|---|---|---|
| 1 | xcodegen generate (in repo root) | Goals.xcodeproj regenerated, Synchronized groups present | fix project.yml, regen; never hand-edit pbxproj |
| 2 | xcodebuild -project Goals.xcodeproj -scheme Goals -configuration Debug build | appex embedded in Goals.app/Contents/PlugIns/GoalsWidget.appex; build log shows appintentsmetadataprocessor run for appex target | intent in package not linked — check appex dependencies (Q7) |
| 3 | codesign -d --entitlements - <appex path> and codesign -dv <appex> | S1 (2026-12-16, supersedes v1): appex carries ONLY com.apple.security.app-sandbox=true, Identifier=com.andrway.goals.widget; app carries no entitlements | appex lacking sandbox = pkd rejection (Q2 resolution); app carrying sandbox = S1 violation |
| 4 | cp -R <DerivedData>/Build/Products/Debug/Goals.app ~/Applications/Goals.app && open ~/Applications/Goals.app | app launches (editor window), goals.json created | fix launch/signing first |
| 5 | pluginkit -mAvvv -i com.andrway.goals.widget | one match, + election, Path under ~/Applications | Q3 ladder steps 3–8 |
| 6 | Seed a known goal in goals.json via app UI; quit app | S1: file committed at ~/Library/Containers/com.andrway.goals.widget/Data/Library/Application Support/Goals/goals.json | store bug, not widget |
| 7 | Baseline logs: log show --last 5m --predicate 'process == "chronod"' --style compact | tail -20 | running, no Goals errors yet | note pid/format for later diff |
| 8 | Manual: «Изменить виджеты» → add «Цели» Medium (Q4 RU steps) | widget on desktop/NC shows seeded goal | Q3 ladder; then Q2 deny check |
| 9 | log show --last 10m --predicate 'process == "chronod" AND eventMessage CONTAINS "com.andrway.goals"' --style compact; same with process == "GoalsWidget"; sandbox deny predicates (Q2) | timeline/session lines for Goals; zero deny(1) file-read-data goals.json | blank widget + deny = Fallback A (Q2) |
| 10 | Toggle-done in widget (Large/XL) | goal flips in store, widget reloads updated view without opening app | intent perform()/metadata (Q5/Q7); check process == "GoalsWidget" logs |
| 11 | Edit goals in app, quit app | widget still renders last timeline (cached entries) | entries not self-contained (Q5) |
| 12 | Rebuild, reinstall to same ~/Applications path, relaunch | pluginkit still single + match (no stale duplicates) | Q3 step 6/7 cleanup |
| 13 | swift test in Packages/WidgetViews | ImageRenderer PNGs per Q6 recipe, expected pixel sizes | fix constants/helpers (Q6 pitfalls) |

Sources: commands verified locally where marked in Q2–Q7; step order follows Q3 ladder + Q4 predicates.

## Bottom line for builders
Ship the fixed architecture but verify Q2/Q3 on the first build before writing gallery-dependent polish: entitlements empty + pluginkit +/elected + deny-free + seeded goal visible = design works. Any failure path leads to one place — team-signed sandbox appex + App Group (Q2 Fallback A) — which needs DEVELOPMENT_TEAM= BK3HJ95P86, not ad-hoc.
