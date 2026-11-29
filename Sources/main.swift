import Cocoa
import ServiceManagement

let args = CommandLine.arguments
if args.contains("--version") {
    print(App.version)
    exit(0)
}
if args.contains("--unregister-login-item") {
    try? SMAppService.mainApp.unregister()
    exit(0)
}

// One instance only.
let others = NSRunningApplication.runningApplications(withBundleIdentifier: App.bundleID)
    .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
if !others.isEmpty { exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
