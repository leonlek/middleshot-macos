# MiddleShot

macOS menu-bar utility that adds two missing features to Magic Mouse and MacBook trackpads:

1. **Middle click** — bound to a finger-count gesture
2. **Area screenshot** (equivalent of `Cmd+Shift+4`) — bound to a different gesture

Plus a **Dashboard** window (menu → Open Dashboard…) for disk usage and CPU / memory, and **Menu Bar Stats** (CPU, memory, network as a live status item) — see their sections below.

## Status

Personal-use project. **Not destined for the Mac App Store** — depends on the private `MultitouchSupport` framework. Build, sign with Developer ID, notarize, sideload.

## Tech Stack

- **Language:** Swift 5.9+
- **UI:** AppKit (no SwiftUI — needs low-level `CGEvent` + private framework access)
- **Min OS:** macOS 13 (Ventura)
- **Build:** Xcode 15+, **zero external dependencies**
- **Status bar app:** `LSUIElement = YES`, no dock icon

## Feature Spec

### Gesture Map (final — decided)

| Action          | Magic Mouse              | MacBook Trackpad      |
| --------------- | ------------------------ | --------------------- |
| Middle click    | 3-finger **click**       | 4-finger **tap**      |
| Area screenshot | 3-finger **double tap**  | 4-finger **double tap** |
| Copy (⌘C)       | 3-finger **tap**         | —                     |
| Paste (⌘V)      | 4-finger **tap**         | —                     |
| Click / right click | 1-finger **tap**, left / right half (opt-in) | — (macOS has it) |

**Tap to click** (user request 2026-11-20; "Tap to Click (Magic Mouse)", `Settings.mouseTapToClick`, **off by default**): `OneFingerTapRecognizer` — one finger only from landing to lift, ≤ 0.25 s, drift ≤ 0.08, pointer moved ≤ 3 pt, and no touch ended in the 0.08 s before (loosened from 0.18 s / 0.03 / 0.15 s after the first cut rejected as many taps as it accepted) (a hand settling) unless it's the second tap of a double click; centroid x < 0.7 = left click, else right click (not 0.5: index-finger taps landed at 0.55–0.68 and came out as right clicks); taps within 0.06 of either edge (a thumb or ring finger brushing) or shorter than 0.035 s are ignored; "Left Click Only" (`Settings.mouseTapRightClick` = false; off by default, user request 2026-11-21 — named for what ticking it does, after an inverted "Right Side Right-Clicks" checkbox confused) makes every tap a left click; repeat taps on the same side within `NSEvent.doubleClickInterval` post click state 2/3. Fingers *rest* on a Magic Mouse, so the thresholds are strict on purpose and every rejection is logged (`[tap-to-click] …`) for tuning. Any physical press (left or right, `MouseClickTap.onPhysicalClick`) cancels the tap in progress, or each real click would add a second; our own posted clicks carry `eventSourceUserData = ActionHandler.syntheticMarker` so the tap ignores them. **Tap to drag:** a left tap, then a touch within 0.4 s held past 0.25 s posts `leftMouseDown` (click state forced to 1, so it never reads as a double click); while held, `MouseClickTap` rewrites `mouseMoved` into `leftMouseDragged` (macOS doesn't know a synthetic button is down, so nothing would drag otherwise); lifting every finger posts `leftMouseUp`. A physical click, or switching the feature off, still ends the drag. A watchdog lets go after 0.6 s without any finger reading (stale MT stream: sleep, disconnect) — a stuck button is the one failure that must never happen. **Smart Zoom** (macOS's one-finger double tap) would fire alongside a double-tap double click; MiddleShot only *reads* it (`MouseOneFingerDoubleTapGesture`) and links to System Settings › Mouse — a `defaults write` to the driver domain doesn't apply until the next login, and the setting is the user's.

**Copy & paste** (user decision 2026-09-26, after trying a 4-finger click/double-tap pair and a "guess copy or paste" single gesture — both judged too hard): a 3-finger tap copies, a 4-finger tap pastes; "Magic Mouse Copy & Paste" in the menu (`Settings.mouseCopyPaste`, on by default). The 3-finger copy waits `interTapGap` (0.22 s) to rule out the screenshot's second tap, so that second tap must now land within 0.22 s rather than 0.35 s. The 4-finger paste has no double tap to wait for and fires on release. A physical click resets both mouse tap recognizers (`GestureDetector.clickConsumed`), or every 3-finger middle click would also copy. ⌘C/⌘V are synthesized key events (key codes 8/9 + `.maskCommand`) — app key equivalents accept them, unlike WindowServer's symbolic hotkeys. `CursorHUD` shows "Copied" / "Nothing to copy" (judged by `NSPasteboard.changeCount`, not assumed) / "Pasted" beside the pointer; the user runs with the Mac muted, so the badge is the only confirmation.

**Clipboard history** (user request 2026-12-05; "Clipboard History" in the menu, `Settings.clipboardHistory`, **off by default**): `ClipboardHistory.swift` keeps the last 20 copies of **text, images and Finder files** (files since 2026-12-05 — at first they were skipped, which also silently dropped MiddleShot's own screenshots, whose clipboard copy carries a `fileURL` beside the image; a file entry keeps only its location, so a file moved or deleted since shows "File no longer there" instead of pasting), **in memory only** (switching off forgets; capped at 60 MB an entry, 300 MB in all). `NSPasteboard.changeCount` polled every 0.5 s (no change notification exists); every type of every item is stored so a paste is exact; duplicates move to the top; anything marked by nspasteboard.org's Concealed / Transient / AutoGenerated types (password managers) is never kept. Opened by **⌥⌘V** (Carbon `RegisterEventHotKey`, no extra permission, swallows the key — so Finder's ⌥⌘V "move here" is unavailable while on; user chose it over ⌘⇧V, which clashes with Paste and Match Style) or by **holding 4 fingers on the Magic Mouse for 0.6 s** (`FingerHoldRecognizer`; above `maxTapDuration` 0.5 so the 4-finger paste never also fires). The picker is an `NSMenu` popped up at the pointer with the newest entry under it — keyboard (arrows, Return, 1–9, Escape) comes free and it doesn't take focus from the front app; with the hold, moving the mouse highlights and **lifting the fingers pastes** the highlighted entry (`menu(_:willHighlight:)` + `cancelTracking`). Choosing writes the entry back to the pasteboard (its own change is not re-recorded) and posts ⌘V after the menu closes.

**Paste queue** (user request 2026-12-05; "Paste Queue" in the menu, `Settings.pasteQueue`, **on by default** — the setting only makes it available; a queue runs once started): **⌃⌥⌘C** (or "Start Paste Queue") starts one; each copy is appended (text and images can mix — each slot is a whole pasteboard snapshot) and the pasteboard is immediately set back to the **first** unpasted item, so pastes come out in copy order. After each ⌘V the next item is swapped in 0.3 s later (`pasteSettle`, time for the app to read it). Typed ⌘V / ⇧⌘V / ⌥⇧⌘V are seen with a **listen-only** `NSEvent` global key monitor installed only while a queue runs (the keystroke is never consumed); our own synthesized ⌘V carries `syntheticMarker` and reports through `ActionHandler.onPaste` instead (4-finger tap), while the history picker's paste uses `paste(notify: false)` and doesn't advance. MiddleShot can't know whether the app accepted the paste (an image into a text-only field), so the queue advances regardless — the HUD names the next item and its kind ("Pasted 1/3 · next: 🖼 Image 1200 × 800") for that reason. Ends when everything is pasted, on ⌃⌥⌘C again, or after 5 idle minutes; the menu bar icon shows how many are left while it runs. Tested 2026-12-05 with three copies + three ⌘V: Q-one → Q-two → Q-three → done.

**Rationale (do not relitigate without strong reason):**

- **Middle click uses a physical click on Magic Mouse** so the system can distinguish a deliberate trigger from accidentally resting 3 fingers on the surface. On trackpad, 4-finger tap is chosen because 4-finger *swipes* are reserved by macOS for Mission Control / Launchpad, but 4-finger *tap* is free.
- **Screenshot uses double-tap (static, no motion).** This is the critical constraint: macOS routes Magic Mouse finger movement to scroll input in parallel with the MultitouchSupport stream we observe. We can *see* finger frames but cannot *consume* them at the MT layer. Any swipe gesture on Magic Mouse would fire our screenshot **and** scroll the underlying window simultaneously. Static gestures (tap, double-tap, hold) are the only safe options on Magic Mouse. Same gesture used on trackpad for consistency.

### Screenshot Mode

Area selection saved to the system screenshot location (Desktop by default). Two menu bar toggles, persisted in `UserDefaults` via `Settings.swift`, and the first of them picks between two genuinely different `screencapture` invocations:

| `Show Screenshot Thumbnail` | Command | Clipboard |
| --- | --- | --- |
| **off (default)** | `screencapture -i <path>` | copied by us, if `Copy Screenshot to Clipboard` is on (**default on**) |
| on | `screencapture -i -u -p` | not available — drag the thumbnail instead |

Silent mode is the default because waiting out the thumbnail is pure latency when the file is going to the screenshot folder regardless. Thumbnail mode is exactly Cmd+Shift+4.

**A path is what suppresses the thumbnail — that is the whole mechanism, in both directions.**

- `-i` alone (and `-i -u`) refuses to start with `no file specified`; it needs *either* a path *or* `-p`.
- `-p` means "use the default settings for capture", and **those settings include the Screenshot app's own `show-thumbnail` preference**. So `-i -p` presents the thumbnail whenever the user has it enabled, *with no `-u` anywhere*. Measured 2026-09-05 on macOS 15 with `show-thumbnail = 1`: `screencapture -R 0,0,200,200 -p` spawned `screencaptureui` and the file did not appear on disk until the thumbnail expired ~7s later. An earlier note here claimed `-i -p` "saves silently — verified"; it does not, and that wrong line is what made the first cut of the toggle a no-op.
- `-u` therefore cannot be the toggle. It only *adds* the UI on top of a capture that would already have shown it; it can never take it away.

**Thumbnail mode: never pass a file path.** The man page's promise that `-u` makes files "passed to the command line be ignored" only holds while the post-capture UI handoff succeeds. When it loses, `screencapture` silently falls back to writing the capture to that path itself, with no thumbnail — and spawned from this app that fallback is what nearly always happened (the "screenshot taken but no thumbnail" bug). The tell was the filename: our own path stamped a Gregorian year (`Screenshot 2026-…`) while the system UI names files in the user's locale (Buddhist era, `Screenshot 2569-…`). With `-p` there is no path to fall back to.

**Silent mode: always pass a file path**, and drop `-p` — a path means nothing is left to consult `show-thumbnail`. Dropping `-p` also drops the system defaults it was applying for us, so `ScreenshotFile.swift` reads the three that matter back out of the same `com.apple.screencapture` domain (`location`, `name`, `type`) and rebuilds the filename with `Locale.autoupdatingCurrent` — which is what reproduces the Buddhist-era stamp instead of the Gregorian one that gave the old bug away. Cross-domain `UserDefaults(suiteName:)` reads work because the app is not sandboxed.

The clipboard copy is ours, not screencapture's: on a clean exit `ActionHandler` reads the file it named and puts one `NSPasteboardItem` carrying both the image data and its `fileURL`, so editors paste the picture and Finder pastes the file (macOS derives TIFF/JPEG/etc. from the PNG automatically). This is only possible in silent mode — thumbnail mode never learns the path.

**Save folder** ("Save Screenshots To" submenu: Same as ⌘⇧4 (default) / Desktop / Documents / Downloads / the chosen custom folder, Other Location…, Show in Finder) is MiddleShot's own `Settings.screenshotFolder` — **it must never write `com.apple.screencapture location`** (user decision, 2026-09-23: changing it here must not move ⌘⇧4's captures). The consequence, accepted: it applies to **silent mode only**. Thumbnail mode's `-p` reads nothing but the system location, and passing a path instead is what loses the thumbnail, so there it follows ⌘⇧4 — the submenu says so while the thumbnail is on. A chosen folder that has since disappeared falls back to the system location.

**Rejected alternatives (don't relitigate without strong reason):**

- `-i -c` (clipboard-only) as the way to get a clipboard copy: no thumbnail appears *and no file is saved*, so it can serve neither mode. We save a file and copy it ourselves instead.
- Synthesizing Cmd+Shift+Ctrl+4 via `CGEvent` to get clipboard + thumbnail in one shot: WindowServer's symbolic-hotkey handler ignores synthesized modifier+key events on recent macOS. Tested, never fired.
- Flipping the user's `com.apple.screencapture show-thumbnail` off around each capture so `-p` could stay: races with the Screenshot app, and mutates a system setting the user owns. Naming the file is the honest way to opt out.

Remaining knobs (drift threshold, timing windows) are still compile-time constants; a real Settings window can come later if the menu outgrows itself.

## App icon

`Assets/AppIcon.svg` is the source (concept C "Middle Lane", chosen 2026-11-20: a silver Magic Mouse whose middle lane lights up). `scripts/make-icon.sh` renders it with AppKit + `iconutil` into `MiddleShot/AppIcon.icns` (checked in, so `build.sh` only copies it; `CFBundleIconFile = AppIcon`). macOS 26 applies its own squircle mask on top. The Dashboard no longer draws a Dock icon of its own — the bundle icon is used.

## Architecture

```
MiddleShot/
├── AppDelegate.swift          # bootstrap, wire components, request permissions
├── StatusBarController.swift  # menu bar icon + Quit/About menu
├── ActionHandler.swift        # CGEvent middle-click synthesis, ⌘C/⌘V, screencapture shell-out
├── ClipboardHistory.swift     # clipboard history (memory only), ⌥⌘V, picker menu
├── Updater.swift              # newer builds from Dropbox › Apps, verified + swapped in place
├── CursorHUD.swift            # "Copied" / "Pasted" badge beside the pointer
├── MagicMouseListener.swift   # MultitouchSupport bridge — enumerates Magic Mouse + trackpad
├── GestureDetector.swift      # state machines: N-finger click / tap / double-tap
├── PermissionHelper.swift     # prompts + status checks for Accessibility / Input / Screen
├── SMC.swift                 # AppleSMC reader + Sensors (temperatures, fans) on a background queue
├── ScreenshotFile.swift       # names the silent capture's destination from com.apple.screencapture
├── Settings.swift             # UserDefaults-backed prefs (thumbnail, clipboard, dashboard)
├── DashboardWindowController.swift  # Dashboard window, toolbar, Dock/menu-bar policy switch
├── DashboardViews.swift       # shared dashboard views (bars, chips, placeholder, toast)
├── DiskUsageViewController.swift    # Disk tab — top 10 items, Move to Trash + Undo
├── DiskScanner.swift          # parallel folder walk, "largest items" rule, safety labels
├── ProcessesViewController.swift    # CPU & Memory tab — top 10 apps/processes, Force Quit
├── ProcessSampler.swift       # libproc/mach sampling, app grouping, force quit
├── CleanupFinder.swift        # Safe to Clean groups (caches, simulators, build output) + simctl
├── CleanupListController.swift      # Safe to Clean outline view
├── SystemStats.swift          # whole-machine CPU ticks, memory, network + disk counters, disk space
├── MenuBarStatsController.swift     # stats status item: module order/visibility, timer, dropdown, submenu
├── MenuBarModule.swift        # MenuBarModule protocol + dropdown building blocks + history chart
├── MenuBarModules.swift       # CPU, Memory, Network, Disk, Temperature & Fans modules
├── MenuBarDrawing.swift       # shared menu bar geometry, formatting, drawing primitives
├── MenuBarStatsSettingsWindowController.swift  # drag-to-reorder / show-hide window
├── Info.plist
└── MiddleShot-Bridging-Header.h
```

## Dashboard

Two tabs — **Disk** and **CPU & Memory** — each showing a top-10 list with a destructive action per row. Decisions (from the user, 2026-09-13 — don't relitigate):

- **Never refreshes on its own** — except CPU & Memory (below). No scan runs until Refresh (⌘R) or the empty state's button is pressed — not even on first open. While working, Refresh becomes **Stop** (⌘.); stopping keeps the previous results. Only the "Updated 14:32 · 3 min ago" text ticks (turns orange at 10 min).
- **Dock / ⌘-Tab while open.** Opening switches `NSApp` to `.regular` (drawn Dock icon + a minimal main menu); closing returns to `.accessory` and stops any running scan. The controller lives for the app's lifetime, so results survive closing the window.
- **Disk scope is selectable:** Home Folder (default) or Entire Disk, each keeping its own last result. Skipped (no-access) folders are counted, with a link to Full Disk Access — the app never requires it.
- **CPU & Memory auto-refreshes every 5 s** (user decision 2026-09-25, Activity Monitor's default; "Auto-refresh every 5 s" checkbox, `Settings.processesAutoRefresh`, on by default) — only while that tab is on screen and the window visible, and it skips a round while a confirmation sheet is up so rows never move under it. Automatic rounds are quiet (separate `quietSampler`): Refresh doesn't turn into Stop and the list isn't dimmed. Disk never auto-refreshes (a scan is a minute of I/O).
- **CPU & Memory:** Apps (default — helpers folded into their app by bundle path or parent chain) or All Processes. In Apps mode an app row expands: **VS Code-family editors split into one row per window and per Claude Code session**, each with its own Force Quit (a window's = its extension host subtree + terminal programs working inside its folder; the window itself stays open). A window has no id on its extension host (`… Helper (Plugin)` child of the main process), so it is named after the most common working folder (`PROC_PIDVNODEPATHINFO`) of its processes. Main process / renderers / GPU form a "Shared" group that is never force quit piecemeal. Group Force Quit re-checks every PID's start time and kills children first. Root-owned processes can't be measured without privileges (`proc_pid_rusage` fails), so they are left out and counted in the status line rather than shown as zeros.
- **Every row says where it came from** (user request 2026-09-25): helpers "Part of Code · doospend-ios"; stray processes "Gradle daemon 9.3.1 · from Code · doospend" (role from argv for interpreters via `KERN_PROCARGS2`, app from the private `responsibility_get_pid_responsible_for_pid` — looked up with `dlsym`, it survives a daemon detaching to launchd — and never used to fold the row into that app, so Force Quit still ends only the daemon); Simulator processes "iOS Simulator · <device> · iOS 26.5" (device from the nearest `launchd_sim`'s args → `device.plist`). The folder is the process's own cwd, else its nearest parent's, else (detached, cwd `/`, e.g. ibtoold) its open files, shown as the enclosing git repo's name. A process whose path can't be read (root daemons like diagnosticd) is `.system`: no Force Quit.
- **Removal is Move to Trash** (`FileManager.trashItem`) with an Undo toast by default. **Delete Immediately** (user request 2026-10-22) is a third button in the same confirmation — never a row button of its own — that skips the Trash (`FileManager.removeItem`, off main), with no Undo; it passes the same `refusalReason` re-check, and since it can't be all-or-nothing, an entry that fails part way stays listed with the error. Not offered where deletion is already permanent (simulators, runtimes). **Empty Trash** sits on the volume card: Finder does it (`osascript … empty trash`, `NSAppleEventsUsageDescription`, -1743 = Automation denied → point to Privacy & Security › Automation) because ~/.Trash is unreadable without Full Disk Access; the button shows the Trash's size only when it is readable, and "freed" is measured from the disk's free space. Force Quit uses `NSRunningApplication.forceTerminate()` for apps, `SIGKILL` otherwise.
- **Always confirm.** Sheets use `hasDestructiveAction`; macOS then assigns no default button, so **Return does nothing and Escape cancels**. Don't bind Return to Cancel by hand — a button holds one key equivalent, and Escape stops working (tested).
- **Protected rows get no button:** macOS paths, standard home folders (Desktop, Library, …), Homebrew (`/opt/homebrew`, `/usr/local`), MiddleShot's bundle, `CoreSimulator/Devices` as a whole, synced-folder roots (Dropbox, CloudStorage, Mobile Documents), anything the user can't delete, `/System`-path processes that aren't apps, and MiddleShot and its child processes.
- **Removal safety (audited 2026-09-13):** nothing is removed without a click + confirmation. `classify` runs protection rules first, then app/tool data, and only then "Rebuildable" — `node_modules`/`Pods`/`.build` are rebuildable only with their marker file beside them; `*/lib/node_modules` and `~/.gradle` are "Review first". **Every path is re-checked at the moment of trashing** (`DiskScanner.refusalReason`: gone, now a symlink, a parent now a link, now protected, or a running app). An entry with several files (emulator `.avd` + `.ini`) moves all-or-nothing. **Force Quit re-verifies the PID's start time** so a reused PID is never signalled. Permanent groups (simulators, runtimes) never get "Clean All" — only "Clean Recommended" or per-row Delete. Unknown simulator folders are never recommended.

- **Leftovers the tools never removed** (user request 2026-10-22): (1) *Leftover app copies · <simulator>* in Xcode & Simulator Caches — `Devices/<udid>/data/Library/Caches/com.apple.containermanagerd/Dead/temp.*`, the old bundle each reinstall (`xcodebuild test`) leaves behind; one test simulator held 266 copies, 28.7 GB, and showed as a 37 GB simulator. Blocked while that simulator is booted. (2) *Old Editor Extensions* — for `~/.vscode`, `~/.vscode-insiders`, `~/.cursor`, `~/.windsurf`: folders the editor listed in `extensions/.obsolete` that `extensions.json` no longer lists as installed (70 versions / 11.3 GB here, mostly the ChatGPT extension at ~0.8 GB a release). Nothing is offered if `extensions.json` can't be read; blocked while the editor runs (a window opened before an update may still load the old version), re-checked in `refusalReason`; the editor also deletes them itself on its next launch. Simulator rows no longer say "never opened" for a device `xcodebuild` booted: `lastBootedAt` is only set by Simulator.app, so a booted one reads "running now" and others fall back to their data folder's modification date.
- **Needs Xcode or Terminal** (user request 2026-10-22): Safe to Clean also lists things that are safe to remove but MiddleShot *can't* — a `.manual` action: a "How to Remove…" button with steps (Thai) and, only when one works, a Copy Command. Never a delete button, never in Clean Recommended, and left out of the Safe to Clean total (`removableSize`). Today: orphaned Simulator runtimes — MobileAsset downloads in `/System/Library/AssetsV2/com_apple_MobileAsset_*SimulatorRuntime/*.asset` whose Build `simctl runtime list` no longer reports (`NeverCollected`, so macOS never purges them; `restricted`/SIP, so even `sudo rm` gets "Operation not permitted" — tested; steps point to Xcode › Settings › Components) — and disk images in `/Library/Developer/CoreSimulator/Images` simctl doesn't list (root-owned, not SIP: `sudo rm` works). `simctl runtime add` to re-register an orphan and delete it through simctl was tried and fails on a full disk (it copies the 9 GB image). Plus a normal **macOS Installers** group (`/Applications/Install macOS *.app`, Move to Trash).
- **Safe to Clean** is a second view of the same scan (`CleanupFinder`): only locations a tool recreates on its own, grouped and expandable, with a "Recommended" reason per item. Simulators and runtimes go through `xcrun simctl delete` / `simctl runtime delete` — **permanent**, and the sheet says so; everything else is Move to Trash with Undo. A project folder (node_modules, Pods, build, …) only counts when its marker file (package.json, Podfile, build.gradle, …) sits next to it, and never under ~/Library or a dot-folder (a node_modules in ~/.vscode belongs to an installed tool).

Disk scan notes (`DiskScanner.swift`):

- "Largest items" = for a threshold S, the deepest items still ≥ S (none of their children is), with S lowered by binary search until 10 qualify — non-overlapping by construction. *Atomic* folders (DerivedData, node_modules, Caches, packages, …) count as one item; *container* folders (Library, Application Support, /Applications, …) never qualify themselves.
- The walk is I/O-bound (`du -sk ~` is as slow as one FileManager enumerator: ~160 s for 2M files here), so the top two levels are listed serially and everything below is walked with `concurrentPerform` → ~25–40 s.
- **Never download from iCloud.** Listing a *dataless* folder (an evicted `.epub` in Books, a package in iCloud Drive, anything under iCloud Desktop & Documents) makes the kernel block in `getattrlistbulk` until the whole thing downloads — a scan hung there indefinitely (2026-09-18), and Stop can't interrupt a thread stuck in a syscall. Every scanning thread runs under `setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, …_OFF)` (restored afterwards, since GCD reuses the thread), so those calls fail at once with `EDEADLK` and count as skipped. Don't measure iCloud folders with `find`/`du` from a shell either — they have no such policy and trigger downloads.
- **Photos and iCloud Drive are opt-in** (checkboxes beside the scope popup, both off by default, `Settings.diskScanInclusions`): `*.photoslibrary` and `~/Library/Mobile Documents` + `~/Library/CloudStorage` are skipped otherwise. Neither is cleaned from here, and Photos alone is hundreds of thousands of files. The status line names whatever was left out ("Photos Library and iCloud Drive not included") so the totals aren't mysteriously short. A change takes effect on the next Refresh.
- **Hard links count once** (like `du`): pnpm hard-links one copy of each package file into every place that uses it, and summing every path read an 11 GB node_modules as 23 GB. Files with `linkCount > 1` are `lstat`ed and their (dev, inode) claimed in a shared set; only the first path met counts.
- **Each Safe to Clean group has an ⓘ** (`CleanupGroup.guide`) opening a popover: what it is / what deleting costs / when to delete — **in Thai** (user request 2026-09-25); the rest of the UI stays English.
- Entire Disk must skip `/System/Volumes`, `/Volumes`, and the root mirrors `/.nofollow`, `/.resolve`, `/.vol`, plus anything on another volume — otherwise the Data volume is counted two or three times. **FileManager reports `/.nofollow` as `"/.nofollow/"` (trailing slash)**, so compare normalized paths.

## Menu Bar Stats

One status item (left of MiddleShot's own) built from **modules** — Network, Memory, CPU, Disk today; more coming (e.g. Magic Mouse battery). Decisions from the user, 2026-09-13:

- **One combined item**, not one per metric. Modules can be **reordered (drag) and shown/hidden (checkbox)** in "Reorder & Customize…"; order is left→right in the bar and top→bottom in the dropdown. Hiding all removes the item.
- **Adding a stat = one class conforming to `MenuBarModule`** (id, title, symbol, `sample`, `part(style:color:)`, `menuSection`, …) plus one line in `MenuBarStatsController.modules`. Order/visibility live in `Settings.menuBarModuleOrder` / `menuBarModulesEnabled` keyed by module `id` — never rename an id. Only shown modules sample.
- **Temperature & Fans** (`SensorsModule`, `SMC.swift`): one slot — CPU average °C over the fastest fan's speed ("✇ 3.9k"; a fan glyph instead of "rpm" to keep it narrow), gauge tinted orange ≥ 85 °C, red ≥ 95 °C; the dropdown has the CPU/GPU graph, CPU (avg + hottest), GPU, SSD, battery and every fan. Read from the SMC through the `AppleSMC` user client — **no root needed**. Keys are discovered once by listing all ~2,000 (`#KEY` + read-by-index; Apple Silicon `Tp`/`Te` = CPU, `Tg` GPU, `TH0` SSD, `TB?T` battery, `F<n>Ac/Mn/Mx` fans; Intel falls back to `TC…`/`TG…`) instead of per-chip tables. Each SMC call is ~0.7 ms of mostly kernel wait, so reads run on a serial background queue: a tick reads an even spread of 8 CPU + GPU sensors + fan speeds (min/max cached at discovery); every sensor only while the dropdown is open. Measured 2026-09-25: 60 ticks cost 30 ms CPU (~0.05 % of a core). **`SMCKeyData_t` needs 3 padding bytes after `dataAttributes`** — without them every read returns empty.
- **Disk** shows free space on the startup disk (number over its unit — "10.4" / "GB" — to keep the slot narrow; bar turns orange < 10 % free, red < 5 %; re-read every 30 s and on menu open). External drives appear **only in the dropdown**, along with read/write rates (IOBlockStorageDriver statistics, disk images excluded) and the Dashboard's last Safe to Clean total.
- **All three styles selectable** — Graphs & Numbers (iStat-like), Numbers Only, Icons Only (the same full-size icons without the MEM/CPU labels; network keeps its rates, the user wants to see how much is used) — plus Color Graphs on/off (off = template image, tinted by macOS).
- **Refreshes itself every 1 s by default** (2 / 5 s selectable) — the one deliberate exception to the Dashboard's manual refresh. Each tick is only `host_statistics`, `host_statistics64`, and one `NET_RT_IFLIST2` sysctl; the per-process sample behind "Using the most CPU/memory" runs only while the dropdown is open.
- **Network counts `en*` only** — no VPN (`utun*`), since tunnelled traffic already crosses a physical port. Use `NET_RT_IFLIST2` (`if_msghdr2` / 64-bit `if_data64`); `getifaddrs`' `if_data` is 32-bit and wraps at 4 GB.
- **Every part of the image has a fixed width** measured against its widest value, so changing numbers never shift other menu bar icons.
- **CPU alert** (user-approved design, 2026-09-13): a bubble (`NSPopover`, stays until ✕) under the CPU graph when an app stays over the threshold — **100 % of one core by default (80/150/200 selectable) for a sustained minute**, checked every 5 s from per-process CPU-time deltas (`CPUAlertMonitor`, no 1 s sampling pause). The CPU bars turn orange with a dot (the dot is what shows in monochrome). Only processes inside an app's bundle count toward that app; a stray process (a node server under Terminal) is its own entry, so Force Quit never takes a terminal down with it. ✕ silences that streak until the app calms down; "Ignore <app>" persists (`Settings.cpuAlertIgnored`, clearable in the settings window); "Force Quit…" still confirms and re-verifies the PID's start time. System-path processes and MiddleShot are never flagged.
- **Rendering cost:** measured on this Mac (M-series, release build): stats off 0.2 % of one core / 15 MB; on at 1 s ≈ 2.4 % / 21 MB; at 2 s ≈ 1.6 %. Most of it is macOS re-compositing the status item (vImage blur, CA commit) on every image change, not our readings. The image is drawn once into a bitmap and skipped entirely when every part's `key` is unchanged. **Don't force a redraw from the button's `effectiveAppearance` KVO** — setting the image fires it, and a forced redraw there looped at 56 % CPU.
- **Everything shares one vertical band** (`bandBottom`…`bandTop` in the renderer): icon tops and cap tops meet the top, icon bottoms and the lowest baselines meet the bottom. Text is placed by baseline (`draw(at:)` origin = baseline + descender), never by eyeballed y offsets.
- **Hover bubbles:** resting the pointer on a part for 0.4 s shows that module's dropdown section in an `NSPopover` (the section view is borrowed while the menu is closed and handed back on close/click); it stays while the pointer is inside it and closes 0.3 s after leaving; a click still opens the full menu, and no bubble reappears until the pointer has left the item. **A tracking area on the status button never fires on macOS 26** — status items are hosted by Control Center in another process — so hover uses global + local `mouseMoved` monitors tested against the button's screen frame.
- **Nothing clickable inside the dropdown's custom views** — clicks on views in an `NSMenuItem.view` aren't delivered reliably (tested: a row view never got its click). Actions are real menu items from `MenuBarModule.actionMenuItems()` (e.g. Disk's "Safe to Clean · 84 GB"), inserted above "Open Dashboard…".
- Clicking opens the detail dropdown (60-sample graphs with hover readouts, memory breakdown, top apps, Open Dashboard…, and the same settings submenu as MiddleShot's menu). The timer runs in `.common` mode so it keeps updating while the menu is tracked.

## Private Framework Usage

`/System/Library/PrivateFrameworks/MultitouchSupport.framework`

Linked manually in Xcode (Build Phases → Link Binary With Libraries → Add Other → navigate to that path). Symbols can break on each macOS major release — keep a compatibility note in `MagicMouseListener.swift`.

Key symbols used:

- `MTDeviceCreateList()` → CFArray of active touch devices
- `MTDeviceIsBuiltIn(device)` → 0 = Magic Mouse, 1 = built-in trackpad (use this to differentiate)
- `MTRegisterContactFrameCallback(device, cb)` → register C callback
- `MTDeviceStart(device, runMode)` → begin streaming touch frames
- `MTDeviceStop(device)` → cleanup on shutdown

**The MT callback runs on MultitouchSupport's own thread — always dispatch back to main before posting CGEvents or doing UI work.**

## Gesture Detection Logic

All detection lives in `GestureDetector.swift` as small state machines fed by `MagicMouseListener`.

### Magic Mouse — 3-finger click → middle click
- Maintain `currentFingerCount` from MT frames.
- Install a `CGEventTap` at `.cgSessionEventTap` to observe `leftMouseDown`.
- When `leftMouseDown` arrives AND `currentFingerCount >= 3` → **swallow** the original event (return nil from tap), then post `otherMouseDown` + `otherMouseUp` at the cursor position.

### Trackpad — 4-finger tap → middle click
- Detect finger-count transition `0 → 4 → 0` within ~200ms.
- Require positional stability: max drift < ~15 normalized units (MT coords are 0–1).
- Fire middle click on the `4 → 0` transition.

### Magic Mouse — 3-finger double tap → screenshot
- State machine: `idle → down(3) → up → down(3) → up`, full sequence within ~350ms, fingers roughly stationary throughout (drift < ~15 normalized units, no scroll-like motion).
- Reset on any unexpected count transition, on motion exceeding drift threshold, or on timeout.

### Trackpad — 4-finger double tap → screenshot
- Same state machine with finger count = 4.

Tuning constants live as `static let` at the top of `GestureDetector.swift`. Expect to tune after wearing the gestures for a few days.

## Permissions

Required at runtime, surfaced by `PermissionHelper`:

1. **Accessibility** — to post `CGEvent` clicks and to install a `CGEventTap`.
2. **Input Monitoring** — to receive multitouch frames (macOS 10.15+).
3. **Screen Recording** — required for `screencapture` on macOS 10.15+.

Info.plist usage strings:

- `NSAccessibilityUsageDescription`
- `NSScreenCaptureUsageDescription`

On first launch, open the relevant Settings panes directly:

```swift
NSWorkspace.shared.open(URL(string:
  "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
```

## Updates (other Macs)

**Update from Dropbox** (user request 2026-11-21): `Updater.swift` lists `~/Dropbox/Apps` and `~/Library/CloudStorage/Dropbox*/Apps` (either may be the other Mac's Dropbox) for `MiddleShot-<ver>-b<build>.zip` newer than `CFBundleVersion`: at launch, hourly, on menu open, and on **Check for Updates…**. A newer build shows "Update to … (build N)…" under the menu header and a blue dot on the menu bar icon; nothing installs without a click. Install: `ditto -x -k` to a temp folder, strip quarantine, **refuse unless the new bundle satisfies our own designated requirement** (`SecStaticCodeCheckValidity` against `SecCodeCopyDesignatedRequirement` of self — same id, same "MiddleShot Dev" cert, which is also why every privacy grant carries over), then a shell that outlives us waits for the exit, `mv`s the old bundle aside, moves the new one in, and opens it (restoring the old one if a move fails). Only listing directory entries happens unasked, so a Dropbox placeholder is never downloaded just to be looked at. Tested 2026-11-21: build 38 → 39 from Dropbox, Accessibility still granted. A Mac on a build older than 40 needs one manual install to get the updater.

## Build & Run

No Xcode project — `build.sh` drives `swiftc` directly. There are too few sources to justify a `.xcodeproj`, and a hand-written one is more fragile than a 30-line script.

```bash
./build.sh              # debug build
./build.sh release      # optimized
open build/MiddleShot.app
./install.sh            # build release → /Applications/MiddleShot.app, quit the old copy, relaunch
```

**The installed copy lives in `/Applications`** (user decision 2026-09-26): Launch at Login and System Settings › Login Items pick the app up from there, and a login item pointing into `build/` breaks every rebuild. After changing code, `./install.sh` (not `open build/…`) is how it gets onto this Mac. Only one copy may run: at launch, a second MiddleShot (same bundle id) quits itself so two event taps never answer the same gesture. "Restart MiddleShot" in the menu relaunches the same bundle after the old process has exited.

The script ad-hoc signs the bundle. macOS *will* remember Accessibility / Input Monitoring grants across rebuilds with ad-hoc signing as long as the bundle identifier stays stable.

For distribution, swap the `codesign --sign -` line for:

```bash
codesign --force --deep --sign "Developer ID Application: <YOUR NAME>" \
  build/MiddleShot.app
```

## Code Conventions

- **Naming:** Apple-style; no Hungarian, no prefixes.
- **Concurrency:** all `CGEvent` posting and AppKit calls on main. MT callbacks immediately `DispatchQueue.main.async` for any user-visible effect.
- **Logging:** `os_log` with subsystem `app.middleshot`, categories `mouse`, `action`, `permission`.
- **Error handling:** `Result` for permission checks; `precondition` for programmer errors; no silent catches.
- **No third-party dependencies.** No SPM, no CocoaPods.

## Known Issues / TBD

- [ ] Tune 3-finger / 4-finger double-tap timing window (starting at 350ms total)
- [ ] Multi-display: `screencapture -i` lets user pick; revisit if annoying
- [ ] Handle Magic Mouse disconnect / reconnect — re-enumerate on `IOHID` device notifications
- [ ] Verify MT symbols on next macOS major (Tahoe, etc.) before upgrading
- [ ] Settings UI for customizing thresholds and screenshot mode (later)

## Don'ts (load-bearing — these have been considered and rejected)

- **Don't suggest SwiftUI.** Needs low-level event APIs that AppKit handles cleanly.
- **Don't suggest App Store.** Private framework dependency is a deal-breaker.
- **Don't suggest `NSEvent.addGlobalMonitorForEvents` for finger counting.** It surfaces clicks/scrolls, not raw multitouch frames.
- **Don't suggest swipe gestures on Magic Mouse.** macOS will scroll the underlying window in parallel — we can observe but not consume MT events.
- **Don't make the MT callback `async`.** It is a C function pointer and must remain a synchronous `@convention(c)` closure.
- **Don't store device references with `Unmanaged.passRetained`** if you don't have a clear release path — leaks add up.
