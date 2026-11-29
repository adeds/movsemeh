import Cocoa
import IOKit.hid
import ServiceManagement

enum Permissions {
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var inputMonitoring: Bool { IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted }
    static var allGranted: Bool { accessibility && inputMonitoring }

    static func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        openSettings("Privacy_Accessibility")
    }

    static func requestInputMonitoring() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        openSettings("Privacy_ListenEvent")
    }

    private static func openSettings(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    /// Opens at login by default; respects the user turning it off later.
    static func registerOnFirstLaunch() {
        let key = "didRegisterLoginItem"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        try? set(true)
        UserDefaults.standard.set(true, forKey: key)
    }
}

enum App {
    static let bundleID = "com.adeds.movsemeh"
    static let repoURL = URL(string: "https://github.com/adeds/movsemeh")!
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }

    static func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.5; open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }
}

enum Updater {
    struct Result { let output: String; let status: Int32 }

    static func git(_ args: [String], in dir: String) -> Result {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["git", "-C", dir] + args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return Result(output: error.localizedDescription, status: -1) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return Result(output: String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                      status: p.terminationStatus)
    }

    static func check() {
        guard let src = Paths.sourceDir, FileManager.default.fileExists(atPath: src + "/.git") else {
            showAlert("Can't find MovseMeh's source folder",
                  "Run the install command from the README again to update.")
            return
        }
        DispatchQueue.global().async {
            let fetch = git(["fetch", "--quiet"], in: src)
            let count = git(["rev-list", "--count", "HEAD..@{u}"], in: src)
            DispatchQueue.main.async {
                if fetch.status != 0 || count.status != 0 {
                    showAlert("Couldn't check for updates", fetch.status != 0 ? fetch.output : count.output)
                } else if Int(count.output) ?? 0 == 0 {
                    showAlert("You're up to date", "MovseMeh \(App.version) is the latest version.")
                } else {
                    offerUpdate(src: src, commits: Int(count.output) ?? 0)
                }
            }
        }
    }

    private static func offerUpdate(src: String, commits: Int) {
        let a = NSAlert()
        a.messageText = "Update available"
        a.informativeText = """
        \(commits) new change(s). MovseMeh will rebuild itself and restart.

        After the update, macOS asks for Accessibility and Input Monitoring again — that's expected for apps you build yourself.
        """
        a.addButton(withTitle: "Update Now")
        a.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        DispatchQueue.global().async {
            let pull = git(["pull", "--ff-only", "--quiet"], in: src)
            DispatchQueue.main.async {
                guard pull.status == 0 else { showAlert("Update failed", pull.output); return }
                let log = Paths.configDir.appendingPathComponent("update.log").path
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/bash")
                p.arguments = ["-c", "nohup /bin/bash \"$0/install.sh\" --no-pull > \"$1\" 2>&1 &", src, log]
                do { try p.run() } catch { showAlert("Update failed", error.localizedDescription) }
            }
        }
    }
}

func showAlert(_ title: String, _ text: String) {
    let a = NSAlert()
    a.messageText = title
    a.informativeText = text
    NSApp.activate(ignoringOtherApps: true)
    a.runModal()
}
