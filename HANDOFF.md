# EyeBreak — handoff

A minimal macOS menu-bar app that reminds the user to rest their eyes using the **20-20-20 rule**: every 20 minutes, look at something ~6 m (20 ft) away for at least 20 seconds.

## Files
- `EyeBreak.swift` — the whole app (single file, AppKit + UserNotifications + ServiceManagement).
- `build.sh` — compiles a universal (arm64 + x86_64), macOS 13+ binary with `swiftc`, writes `Info.plist`, ad-hoc signs, produces `EyeBreak.app`.
- `icon/AppIcon.icns` — app icon (teal tile with an eye), copied in by `build.sh`; drawn by `icon/make-icon.swift` (see its header to regenerate).
- `make-dmg.sh` — runs `build.sh`, then builds `EyeBreak.dmg` (app + Applications shortcut + Read Me from `installer/dmg-readme.txt`).
- `make-installer.sh` + `installer/` — runs `build.sh`, then builds `EyeBreak-Installer.pkg` (welcome/finish pages, non-relocatable, preinstall quits a running copy, always installs to /Applications; needs admin). Not notarized: recipients use System Settings → Privacy & Security → Open Anyway the first time.

## Requirements (from the user)
1. Remind every 20 minutes by default; interval is user-configurable.
2. Use the native macOS notification system so it grabs attention over any window.
3. Respect Do Not Disturb / Focus — never interrupt during it.
4. Keep it simple.

## Design decisions
- **Native app, not a web Artifact**: browser tabs throttle timers and need to stay open; notifications there are unreliable.
- **Menu-bar only** (`LSUIElement`, `.accessory` activation policy) — no Dock icon.
- **DND/Focus**: plain `UNUserNotificationCenter` notifications with `interruptionLevel = .active` (never `.timeSensitive`), so macOS suppresses them during Focus automatically.
- **No pile-up**: `removeAllDeliveredNotifications()` before each new reminder.
- **Only counts while you're at the screen**: the countdown runs only while the display is awake, the screen is unlocked, the screen saver is off and the session is active. Any of those ending stops it; it restarts from the full interval only once all are back (e.g. display wake at the lock screen does not restart it, unlock does). State changes are logged: `log show --info --predicate 'subsystem == "local.eyebreak"'`.
- **Settings**: interval stored in `UserDefaults` (`intervalMinutes`, default 20, custom range 1–240).
- **Open at Login**: `SMAppService.mainApp` (macOS 13+). Works best once the app is in /Applications.
- For persistent on-screen reminders, the user sets the notification style to **Alerts** in System Settings → Notifications → EyeBreak.

## Menu
Status line (time to next break) · Remind Me Now · Restart Countdown · Pause/Resume · Interval submenu (10/15/20/30/45/60, Custom…) · Open at Login · Notification Settings… · Quit

## Flow
```mermaid
flowchart TD
    A[Launch] --> B[Request notification permission]
    B --> C[Start timer: interval minutes]
    C -->|interval elapses| D[Clear old reminder]
    D --> E[Post 20-20-20 notification]
    E --> F{Focus / DND on?}
    F -->|Yes| G[macOS holds it silently]
    F -->|No| H[Banner/Alert + sound]
    G --> C
    H --> C
    C -->|display sleep / lock / screen saver| I[Stop timer]
    I -->|awake, unlocked, saver off| C
    C -->|Pause| J[Paused]
    J -->|Resume| C
```

## Build
```bash
xcode-select --install   # once, if Command Line Tools are missing
bash build.sh
# then move EyeBreak.app to /Applications and open it
```
Requires macOS 13 (Ventura) or newer.

## Status / next ideas
- Builds cleanly on macOS 27.2 (Dec 2026); arm64 build launched and working.
- Possible addition: clicking the notification opens a small 20-second countdown window.
