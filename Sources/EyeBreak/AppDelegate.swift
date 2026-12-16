// EyeBreak — the menu, the countdown and the reminders.

import AppKit
import UserNotifications
import ServiceManagement
import os

private let log = Logger(subsystem: "io.github.j1010001.eyebreak", category: "timer")

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var nextFire: Date?
    private var pauseTimer: Timer?

    // The countdown only runs while the screen is on and unlocked. Each flag is one way
    // the user can be away; when all are false they're back and the countdown starts fresh.
    private var systemAsleep = false
    private var screensAsleep = false
    private var screenLocked = false
    private var screensaverRunning = false
    private var sessionInactive = false
    private var isAway: Bool { systemAsleep || screensAsleep || screenLocked || screensaverRunning || sessionInactive }

    /// Version set by scripts/build.sh from the git tag, e.g. "1.2.0" or "1.2.0-3-gabc1234".
    private static let version: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        return info["EyeBreakVersion"] as? String ?? info["CFBundleShortVersionString"] as? String ?? "unknown"
    }()
    private let defaults = UserDefaults.standard
    /// Whether macOS lets EyeBreak show reminders. Refreshed at launch and whenever the menu opens.
    private var notificationsAllowed = true
    private weak var notificationsOffItem: NSMenuItem?
    private let presets = [10, 15, 20, 30, 45, 60]

    private var intervalMinutes: Int {
        get { let v = defaults.integer(forKey: "intervalMinutes"); return v > 0 ? v : 20 }
        set { defaults.set(newValue, forKey: "intervalMinutes") }
    }

    /// When the current pause ends, saved so a pause survives quitting or logging out.
    /// nil = not paused; a date far in the future = paused until the user resumes.
    private var pausedUntil: Date? {
        get { defaults.object(forKey: "pausedUntil") as? Date }
        set { defaults.set(newValue, forKey: "pausedUntil") }
    }
    private var paused: Bool { (pausedUntil ?? .distantPast) > Date() }
    private static let indefinitely = Date.distantFuture
    private var pausedIndefinitely: Bool {
        guard let until = pausedUntil else { return false }
        return until.timeIntervalSinceNow > 50 * 365 * 24 * 3600
    }

    /// Versions up to 1.1 used the app ID "local.eyebreak". Carry the interval over once.
    private func migrateSettingsFromOldAppID() {
        guard defaults.object(forKey: "intervalMinutes") == nil,
              let old = UserDefaults(suiteName: "local.eyebreak") else { return }
        let minutes = old.integer(forKey: "intervalMinutes")
        if minutes > 0 {
            intervalMinutes = minutes
            log.notice("carried over interval \(minutes) min from local.eyebreak")
        }
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Only one copy should run, or every reminder would arrive twice.
        if Self.shouldYieldToRunningCopy() {
            log.notice("another copy is already running; quitting this one")
            NSApp.terminate(nil)
            return
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.refreshNotificationPermission() }
        }

        log.notice("EyeBreak \(Self.version, privacy: .public) started")
        migrateSettingsFromOldAppID()
        observePresence()
        screenLocked = Self.screenIsLockedNow()
        if paused {
            log.notice("still paused from before: \(self.pauseStatusText(), privacy: .public)")
            schedulePauseEnd()
        } else {
            pausedUntil = nil
        }
        updateStatusIcon()
        startTimer()
    }

    /// Settles which copy keeps running when another one is already open. A running copy that
    /// started before this app was installed (e.g. updated by dragging from the disk image) is an
    /// older version, so it is quit and this one stays. Otherwise the copy that started first stays.
    private static func shouldYieldToRunningCopy() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        let me = NSRunningApplication.current
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { $0.processIdentifier != me.processIdentifier }
        // When this executable was put on disk (attribute change time: set by installing or copying).
        let installed = (try? Bundle.main.executableURL?
            .resourceValues(forKeys: [.attributeModificationDateKey]))?.attributeModificationDate
        var yield = false
        for other in others {
            if let installed, let launched = other.launchDate, installed > launched {
                log.notice("quitting an older running copy (pid \(other.processIdentifier))")
                other.terminate()
            } else if (other.launchDate ?? .distantPast) <= (me.launchDate ?? .distantFuture) {
                yield = true
            }
        }
        return yield
    }

    // MARK: - Presence (is the user at the unlocked, awake screen?)

    private func observePresence() {
        let ws = NSWorkspace.shared.notificationCenter
        let dnc = DistributedNotificationCenter.default()
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ update: @escaping () -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                update()
                self?.presenceChanged(name.rawValue)
            }
        }
        // Display sleep (idle or manual). Only the display waking clears it: the Mac can wake
        // from sleep with the display still off.
        on(ws, NSWorkspace.screensDidSleepNotification) { [weak self] in self?.screensAsleep = true }
        on(ws, NSWorkspace.screensDidWakeNotification) { [weak self] in
            self?.screensAsleep = false
            // The display may wake to the lock screen, so re-check instead of assuming the user is back.
            self?.screenLocked = Self.screenIsLockedNow()
        }
        // System sleep, tracked separately from the display.
        on(ws, NSWorkspace.willSleepNotification) { [weak self] in self?.systemAsleep = true }
        on(ws, NSWorkspace.didWakeNotification) { [weak self] in
            self?.systemAsleep = false
            self?.screenLocked = Self.screenIsLockedNow()
        }
        // Screen lock.
        on(dnc, Notification.Name("com.apple.screenIsLocked")) { [weak self] in self?.screenLocked = true }
        on(dnc, Notification.Name("com.apple.screenIsUnlocked")) { [weak self] in self?.screenLocked = false }
        // Screen saver: the user has been idle long enough for it to start, so treat it as away.
        on(dnc, Notification.Name("com.apple.screensaver.didstart")) { [weak self] in self?.screensaverRunning = true }
        on(dnc, Notification.Name("com.apple.screensaver.didstop")) { [weak self] in self?.screensaverRunning = false }
        // Fast user switching to another account.
        on(ws, NSWorkspace.sessionDidResignActiveNotification) { [weak self] in self?.sessionInactive = true }
        on(ws, NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] in self?.sessionInactive = false }
    }

    private func presenceChanged(_ event: String) {
        endPauseIfExpired()
        // Timers don't count time while the Mac sleeps, so re-arm the pause end for its real time.
        if paused { schedulePauseEnd() }
        if isAway {
            if timer != nil { log.notice("away (\(event, privacy: .public)): countdown stopped") }
            stopTimer()
        } else if timer == nil {
            log.notice("back (\(event, privacy: .public)): countdown restarted")
            startTimer()
        }
    }

    /// macOS has no public API for this; CGSSessionScreenIsLocked is undocumented but long-standing.
    /// If it ever disappears this returns false, and the lock/unlock notifications still work.
    private static func screenIsLockedNow() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (session["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    // MARK: - Notification permission

    /// Checks whether reminders can be shown and updates the menu's warning line if it's open.
    private func refreshNotificationPermission() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let allowed = settings.authorizationStatus != .denied && settings.alertSetting != .disabled
            DispatchQueue.main.async {
                guard let self else { return }
                if allowed != self.notificationsAllowed {
                    log.notice("notifications \(allowed ? "allowed" : "off", privacy: .public)")
                }
                self.notificationsAllowed = allowed
                self.notificationsOffItem?.isHidden = allowed
            }
        }
    }

    // MARK: - Pause

    private func pause(until: Date) {
        pausedUntil = until
        stopTimer()
        schedulePauseEnd()
        updateStatusIcon()
        log.notice("paused: \(self.pauseStatusText(), privacy: .public)")
    }

    private func endPause() {
        pausedUntil = nil
        pauseTimer?.invalidate()
        pauseTimer = nil
        updateStatusIcon()
        log.notice("pause ended")
        startTimer()
    }

    /// Resumes if the pause has run out. Covers a pause that ended while the Mac was asleep.
    private func endPauseIfExpired() {
        if let until = pausedUntil, until <= Date() { endPause() }
    }

    private func schedulePauseEnd() {
        pauseTimer?.invalidate()
        pauseTimer = nil
        guard let until = pausedUntil, !pausedIndefinitely else { return }
        let t = Timer(fire: until, interval: 0, repeats: false) { [weak self] _ in self?.endPauseIfExpired() }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        pauseTimer = t
    }

    /// "Paused until 3:45 PM", "Paused for the rest of the day", "Paused until you resume".
    private func pauseStatusText() -> String {
        guard let until = pausedUntil else { return "Paused" }
        if pausedIndefinitely { return "Paused until you resume" }
        let calendar = Calendar.current
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())),
           until == tomorrow {
            return "Paused for the rest of the day"
        }
        if calendar.isDateInToday(until) {
            return "Paused until \(until.formatted(date: .omitted, time: .shortened))"
        }
        return "Paused until \(until.formatted(date: .abbreviated, time: .shortened))"
    }

    /// A crossed-out eye while paused, so the state is visible without opening the menu.
    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let image = NSImage(systemSymbolName: paused ? "eye.slash" : "eye",
                            accessibilityDescription: paused ? "EyeBreak, paused" : "EyeBreak")
        image?.isTemplate = true
        button.image = image
        button.toolTip = paused ? "EyeBreak: \(pauseStatusText())" : "EyeBreak"
    }

    // MARK: - Timer

    private func startTimer() {
        timer?.invalidate()
        timer = nil
        nextFire = nil
        guard !paused, !isAway else { return }
        let seconds = TimeInterval(intervalMinutes * 60)
        log.notice("countdown started: \(self.intervalMinutes) min")
        nextFire = Date().addingTimeInterval(seconds)
        let t = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            self?.fire()
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
        nextFire = nil
    }

    private func fire() {
        nextFire = Date().addingTimeInterval(TimeInterval(intervalMinutes * 60))
        postReminder()
    }

    // MARK: - Notification

    private func postReminder() {
        let center = UNUserNotificationCenter.current()
        // Keep only the latest reminder, so they don't pile up while Focus / Do Not Disturb is on.
        center.removeAllDeliveredNotifications()

        let content = UNMutableNotificationContent()
        content.title = "Eye break: 20-20-20"
        content.body = "Look at something about 6 m (20 ft) away for at least 20 seconds."
        content.sound = .default
        if #available(macOS 12.0, *) {
            // "active" = a normal notification, which macOS silences during Focus / Do Not Disturb.
            content.interruptionLevel = .active
        }
        // A fresh identifier every time: reusing one makes macOS treat the reminder as an update to an
        // older one still in Notification Center and change it silently, with no banner or sound.
        let request = UNNotificationRequest(identifier: "eyebreak-\(UUID().uuidString)", content: content, trigger: nil)
        center.add(request) { error in
            if let error { log.error("reminder failed: \(error.localizedDescription, privacy: .public)") }
            else { log.notice("reminder posted") }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        endPauseIfExpired()
        menu.removeAllItems()

        let statusText: String
        if paused {
            statusText = pauseStatusText()
        } else if let next = nextFire {
            let mins = max(0, Int(ceil(next.timeIntervalSinceNow / 60)))
            statusText = mins <= 1 ? "Next break in under a minute" : "Next break in \(mins) min"
        } else {
            statusText = "Away: countdown restarts when you're back"
        }
        let statusLine = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)

        // Shown only when macOS blocks EyeBreak's notifications; hidden or shown live as the check returns.
        let off = item("⚠︎ Notifications are off: Turn On…", #selector(openNotificationSettings))
        off.isHidden = notificationsAllowed
        menu.addItem(off)
        notificationsOffItem = off
        refreshNotificationPermission()
        menu.addItem(.separator())

        menu.addItem(item("Remind Me Now", #selector(remindNow)))
        if !paused {
            // While paused there's no countdown to restart; Resume (below) starts one.
            menu.addItem(item("Restart Countdown", #selector(restartCountdown)))
        }
        if paused {
            menu.addItem(item("Resume", #selector(resume)))
        } else {
            let pauseItem = NSMenuItem(title: "Pause", action: nil, keyEquivalent: "")
            let choices = NSMenu()
            for (title, minutes) in [("15 minutes", 15), ("30 minutes", 30), ("1 hour", 60), ("2 hours", 120)] {
                let choice = item("For \(title)", #selector(pauseForMinutes(_:)))
                choice.tag = minutes
                choices.addItem(choice)
            }
            choices.addItem(.separator())
            choices.addItem(item("For the rest of the day", #selector(pauseForRestOfDay)))
            choices.addItem(item("Until I resume", #selector(pauseIndefinitely)))
            pauseItem.submenu = choices
            menu.addItem(pauseItem)
        }

        let intervalItem = NSMenuItem(title: "Notify every \(intervalMinutes) min", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        var matchedPreset = false
        for m in presets {
            let i = item("\(m) minutes", #selector(setPreset(_:)))
            i.tag = m
            if m == intervalMinutes { i.state = .on; matchedPreset = true }
            sub.addItem(i)
        }
        sub.addItem(.separator())
        let custom = item(matchedPreset ? "Custom…" : "Custom (\(intervalMinutes) min)…", #selector(setCustom))
        if !matchedPreset { custom.state = .on }
        sub.addItem(custom)
        intervalItem.submenu = sub
        menu.addItem(intervalItem)
        menu.addItem(.separator())

        let login = item("Open at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(item("Notification Settings…", #selector(openNotificationSettings)))
        menu.addItem(.separator())
        let versionLine = NSMenuItem(title: "Version \(Self.version)", action: nil, keyEquivalent: "")
        versionLine.isEnabled = false
        menu.addItem(versionLine)
        menu.addItem(item("Quit EyeBreak", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    // MARK: - Actions

    @objc private func remindNow() { postReminder() }

    @objc private func restartCountdown() { startTimer() }

    @objc private func pauseForMinutes(_ sender: NSMenuItem) {
        pause(until: Date().addingTimeInterval(TimeInterval(sender.tag * 60)))
    }

    @objc private func pauseForRestOfDay() {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date()))!
        pause(until: tomorrow)
    }

    @objc private func pauseIndefinitely() { pause(until: Self.indefinitely) }

    @objc private func resume() { endPause() }

    @objc private func setPreset(_ sender: NSMenuItem) {
        intervalMinutes = sender.tag
        startTimer()
    }

    @objc private func setCustom() {
        Self.bringToFront()
        let alert = NSAlert()
        alert.messageText = "Reminder interval"
        alert.informativeText = "Remind me every how many minutes? (1–240)"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        field.stringValue = String(intervalMinutes)
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn,
           let value = Int(field.stringValue.trimmingCharacters(in: .whitespaces)),
           (1...240).contains(value) {
            intervalMinutes = value
            startTimer()
        }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            Self.bringToFront()
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login setting"
            alert.informativeText = "\(error.localizedDescription)\n\nTip: move EyeBreak.app into /Applications first."
            alert.runModal()
        }
    }

    @objc private func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    /// Brings EyeBreak's dialogs in front of other apps.
    private static func bringToFront() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
