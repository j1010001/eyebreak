// EyeBreak — a tiny macOS menu-bar app that reminds you to rest your eyes.
// Build with ./build.sh (needs Xcode Command Line Tools: `xcode-select --install`).

import AppKit
import UserNotifications
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var nextFire: Date?
    private var paused = false
    private let defaults = UserDefaults.standard
    private let presets = [10, 15, 20, 30, 45, 60]

    private var intervalMinutes: Int {
        get { let v = defaults.integer(forKey: "intervalMinutes"); return v > 0 ? v : 20 }
        set { defaults.set(newValue, forKey: "intervalMinutes") }
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "eye", accessibilityDescription: "Eye Break")
            image?.isTemplate = true
            button.image = image
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        // Stop counting while the screen is asleep or locked; start fresh when you're back.
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(handleAway), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleAway), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleBack), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(handleBack), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(handleAway), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        dnc.addObserver(self, selector: #selector(handleBack), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)

        startTimer()
    }

    // MARK: - Timer

    private func startTimer() {
        timer?.invalidate()
        timer = nil
        nextFire = nil
        guard !paused else { return }
        let seconds = TimeInterval(intervalMinutes * 60)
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

    @objc private func handleAway() { stopTimer() }
    @objc private func handleBack() { startTimer() }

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
        let request = UNNotificationRequest(identifier: "eyebreak", content: content, trigger: nil)
        center.add(request, withCompletionHandler: nil)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let statusText: String
        if paused {
            statusText = "Paused"
        } else if let next = nextFire {
            let mins = max(0, Int(ceil(next.timeIntervalSinceNow / 60)))
            statusText = mins <= 1 ? "Next break in under a minute" : "Next break in \(mins) min"
        } else {
            statusText = "Waiting for screen to wake"
        }
        let statusLine = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())

        menu.addItem(item("Remind Me Now", #selector(remindNow)))
        menu.addItem(item("Restart Countdown", #selector(restartCountdown)))
        menu.addItem(item(paused ? "Resume" : "Pause", #selector(togglePause)))

        let intervalItem = NSMenuItem(title: "Every \(intervalMinutes) min", action: nil, keyEquivalent: "")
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

    @objc private func togglePause() {
        paused.toggle()
        if paused { stopTimer() } else { startTimer() }
        statusItem.button?.appearsDisabled = paused
    }

    @objc private func setPreset(_ sender: NSMenuItem) {
        intervalMinutes = sender.tag
        startTimer()
    }

    @objc private func setCustom() {
        NSApp.activate(ignoringOtherApps: true)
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
            NSApp.activate(ignoringOtherApps: true)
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
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
app.run()
