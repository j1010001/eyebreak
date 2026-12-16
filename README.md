# EyeBreak

A small macOS menu-bar app that reminds you to rest your eyes with the **20-20-20 rule**: every 20 minutes, look at something about 6 m (20 ft) away for at least 20 seconds.

- Native macOS notifications, so a reminder appears above any app you're using.
- Silent during **Focus / Do Not Disturb**. Reminders are held, never forced through.
- Counts only while you're **at the screen**, so you won't get a reminder right after time away.
- Menu bar only, with no Dock icon. No network access, no background services.

Requires macOS 13 (Ventura) or newer, on Apple silicon or Intel.

## What it looks like

A reminder:

<img src="docs/images/notification.png" alt="EyeBreak notification: Eye break 20-20-20. Look at something about 6 m (20 ft) away for at least 20 seconds." width="393">

The menu, from the eye icon in the menu bar:

<img src="docs/images/menu.png" alt="EyeBreak menu: next break countdown, Remind Me Now, Restart Countdown, Pause, interval, Open at Login, Notification Settings, version and Quit." width="337">

## Installing

### From the latest release (recommended)

1. Download one of these from the [latest release](https://github.com/j1010001/eyebreak/releases/latest):
   - **[EyeBreak-Installer.pkg](https://github.com/j1010001/eyebreak/releases/latest/download/EyeBreak-Installer.pkg)** (recommended): a guided install into /Applications, with pages explaining the app. It quits a running copy first, and it needs an administrator password.
   - **[EyeBreak.dmg](https://github.com/j1010001/eyebreak/releases/latest/download/EyeBreak.dmg)**: drag EyeBreak onto the Applications shortcut. No admin needed.
2. Open the file you downloaded. EyeBreak isn't signed with an Apple Developer ID, so macOS blocks it the first time. Go to System Settings → Privacy & Security, scroll down and click **Open Anyway** next to EyeBreak. On macOS 14 or older, you can instead right-click the file and choose Open. You only need to do this once.
3. Open EyeBreak from Applications and click **Allow** when macOS asks about notifications. An eye icon appears in the menu bar.

To check that a download is the real one, compare its SHA-256 checksum with the one in the release notes: `shasum -a 256 ~/Downloads/EyeBreak-Installer.pkg`.

### From a local build

You need Xcode or the Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/j1010001/eyebreak.git
cd eyebreak
scripts/make-installer.sh && open build/EyeBreak-Installer.pkg
```

Or, to drag-install without an admin password, build and open the disk image instead:

```bash
scripts/make-dmg.sh && open build/EyeBreak.dmg
```

Then follow steps 2 and 3 above. Files you build yourself aren't marked as downloaded, so macOS usually doesn't show the Open Anyway warning. See [Building](#building) for more on the scripts.

### Upgrading and uninstalling

**Upgrading:** install the new version over the old one; your settings are kept. Coming from 1.0, the app ID changed from `local.eyebreak` to `io.github.j1010001.eyebreak`. So macOS asks again to allow notifications, and you need to turn Open at Login on again if you used it. Your interval setting is carried over. An old "EyeBreak" entry may remain in Notification Settings; it's harmless.

**Uninstall:** in the eye menu, turn off Open at Login and choose Quit EyeBreak. Then move EyeBreak from Applications to the Trash.

## Using it

Click the eye icon in the menu bar:

| Menu item | What it does |
| --- | --- |
| Next break in … | Time left in the current countdown |
| ⚠︎ Notifications are off | Only shown when macOS blocks EyeBreak's notifications; opens the settings to turn them on |
| Remind Me Now | Show a reminder immediately |
| Restart Countdown | Start the countdown again from the full interval |
| Pause ▸ | Pause reminders for 15 min, 30 min, 1 hour, 2 hours, the rest of the day, or until you resume. While paused, the menu shows when the pause ends and the menu-bar icon becomes a crossed-out eye. A pause survives quitting and restarting. |
| Resume | Shown while paused: end the pause now and start a fresh countdown |
| Notify every N min | Choose 10, 15, 20, 30, 45 or 60 minutes, or a custom 1–240 |
| Open at Login | Start EyeBreak when you log in |
| Notification Settings… | Open EyeBreak's notification settings in System Settings |
| Version … | The installed version (from the git tag it was built from) |

To keep a reminder on screen until you dismiss it, set EyeBreak's notification style to **Alerts** in System Settings → Notifications → EyeBreak.

### When the countdown runs

The countdown runs only while the display is awake, the screen is unlocked, the screen saver is off and your user session is active. If any of these stops being true, the countdown stops. It starts again from the full interval once all of them are true again. For example, waking the display at the lock screen doesn't restart it, but unlocking does. Changing the interval or choosing **Restart Countdown** also restarts it.

```mermaid
flowchart TD
    A[Launch] --> B[Ask for notification permission]
    B --> C[Countdown: interval minutes]
    C -->|interval elapses| D[Replace previous reminder]
    D --> E{Focus / DND on?}
    E -->|Yes| F[macOS holds it silently]
    E -->|No| G[Banner or alert + sound]
    F --> C
    G --> C
    C -->|display sleep / lock / screen saver| H[Countdown stopped]
    H -->|awake, unlocked, saver off| C
    C -->|Pause| I[Paused]
    I -->|Resume| C
```

## Building

You need Xcode or the Command Line Tools (`xcode-select --install`).

```bash
scripts/build.sh            # build/EyeBreak.app
scripts/make-installer.sh   # build/EyeBreak-Installer.pkg
scripts/make-dmg.sh         # build/EyeBreak.dmg
```

Each script builds a universal (arm64 + x86_64), macOS 13+ app and signs it ad hoc. Everything goes into `build/`, which git ignores.

### Versions and releases

The version comes from git tags; nothing else needs editing. `scripts/build.sh` runs `git describe` and writes the result into the app. The menu, the installer and the disk image all show it:

| Built from | Version shown |
| --- | --- |
| Tag `v1.2.0` | `1.2.0` |
| 3 commits after `v1.2.0` | `1.2.0-3-gabc1234` |
| Uncommitted changes | `1.2.0-dirty` |
| No tag yet | `0.0.0-dev+abc1234` |

To release, tag the commit, build, push the commit and the tag, and attach the files to a GitHub release:

```bash
git tag v1.2.0
scripts/make-installer.sh && scripts/make-dmg.sh
git push origin main v1.2.0
gh release create v1.2.0 build/EyeBreak-Installer.pkg build/EyeBreak.dmg --title "EyeBreak 1.2.0" \
  --notes "SHA-256 checksums:
$(cd build && shasum -a 256 EyeBreak-Installer.pkg EyeBreak.dmg)"
```

To work on the code in Xcode, open `Package.swift`. Run the app with `scripts/build.sh` and `open build/EyeBreak.app`, not `swift run`. Notifications need the app bundle, so a bare executable can't post them.

## Project layout

```
LICENSE                       MIT license
Package.swift                 Swift package: the EyeBreak executable
Sources/EyeBreak/
  main.swift                  App entry point (menu-bar-only app)
  AppDelegate.swift           Menu, countdown, presence tracking, notifications
Resources/
  Info.plist                  Bundle metadata (id io.github.j1010001.eyebreak, LSUIElement)
  AppIcon.icns                App icon
scripts/
  build.sh                    Builds build/EyeBreak.app
  make-installer.sh           Builds the .pkg installer
  make-dmg.sh                 Builds the .dmg
  make-icon.swift             Draws AppIcon.icns (see its header to regenerate)
docs/images/                  Screenshots used in this README
packaging/
  installer/                  Installer welcome and finish pages
  dmg-readme.txt              Read Me shown in the disk image
```

## Design notes

- **Focus / DND:** reminders use `interruptionLevel = .active`, never `.timeSensitive`, so macOS holds them during Focus. Each new reminder replaces the previous one, so they don't pile up.
- **Presence:** the app combines display sleep, system sleep, screen lock (checked again on display wake with `CGSessionCopyCurrentDictionary`), screen saver and fast-user-switching notifications. It treats the user as away while any of them is active.
- **Settings** are stored in `UserDefaults`: `intervalMinutes` (default 20) and `pausedUntil` (when the current pause ends). A pause that runs out while the Mac is asleep ends as soon as it wakes.
- **Open at Login** uses `SMAppService.mainApp` and works most reliably from /Applications.
- **One copy at a time,** so reminders never arrive twice. If a copy is already running, the one that started first stays, unless the new one was installed after it started (an update): then the old copy quits.
- **Installer:** the preinstall script runs as root and quits only the installing user's EyeBreak. The build rejects tags that don't give a plain version (`v1.2`, `v1.2.3`).

Countdown changes and each reminder are logged. To see them:

```bash
log show --last 1h --predicate 'subsystem == "io.github.j1010001.eyebreak"'
```

## License

MIT. See [LICENSE](LICENSE). Use it, change it, share it.
