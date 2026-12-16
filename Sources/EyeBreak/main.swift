// EyeBreak — a tiny macOS menu-bar app that reminds you to rest your eyes (20-20-20 rule).
// Build the app with scripts/build.sh; see README.md.

import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
app.run()
