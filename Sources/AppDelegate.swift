import Cocoa

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, checked: Bool = false, enabled: Bool = true, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = checked ? .on : .off
        isEnabled = enabled
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { handler() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let onboarding = WindowSlot()
    private let detect = WindowSlot()
    private let calibrate = WindowSlot()
    private var detectModel: DetectModel?
    private var calibrateModel: CalibrateModel?
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu

        let store = ConfigStore.shared
        store.ensureExists()
        store.onChange = { [weak self] in self?.updateIcon() }
        store.load()
        store.startWatching()

        let ws = NSWorkspace.shared
        Engine.shared.frontmostBundleID = ws.frontmostApplication?.bundleIdentifier
        ws.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            Engine.shared.frontmostBundleID = app?.bundleIdentifier
        }

        LoginItem.registerOnFirstLaunch()
        startEngine()
        if !Permissions.allGranted { showOnboarding() }
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.startEngine() }
        updateIcon()
    }

    func applicationWillTerminate(_ notification: Notification) {
        calibrateModel?.stop()
        Engine.shared.enabled = false
    }

    private func startEngine() {
        let e = Engine.shared
        if !e.tapRunning && Permissions.accessibility { e.startTap() }
        if !e.hidRunning && Permissions.inputMonitoring { e.startHID() }
        updateIcon()
    }

    private var status: String {
        let e = Engine.shared
        if !Permissions.allGranted { return "Needs permissions" }
        if !(e.tapRunning && e.hidRunning) { return "Restart needed" }
        if ConfigStore.shared.error != nil { return "Config error" }
        if e.detectLog != nil { return "Paused (detecting)" }
        return e.enabled ? "Running" : "Paused"
    }

    private func updateIcon() {
        guard let button = statusItem?.button else { return }
        let problem = !Permissions.allGranted || ConfigStore.shared.error != nil
            || !(Engine.shared.tapRunning && Engine.shared.hidRunning)
        let symbol = problem ? "exclamationmark.triangle" : "computermouse"
        if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "MovseMeh") {
            img.isTemplate = true
            button.image = img
            button.title = ""
        } else {
            button.image = nil
            button.title = "MM"
        }
        button.appearsDisabled = !Engine.shared.enabled
        button.toolTip = "MovseMeh — \(status)"
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let store = ConfigStore.shared
        let e = Engine.shared

        menu.addItem(ClosureMenuItem("MovseMeh \(App.version) — \(status)", enabled: false) {})
        if let err = store.error {
            menu.addItem(ClosureMenuItem("⚠︎ \(err)", enabled: false) {})
        }
        if !store.warnings.isEmpty {
            let sub = NSMenu()
            for w in store.warnings { sub.addItem(ClosureMenuItem(w, enabled: false) {}) }
            let item = NSMenuItem(title: "⚠︎ \(store.warnings.count) config warning(s)", action: nil, keyEquivalent: "")
            item.submenu = sub
            menu.addItem(item)
        }
        if !Permissions.allGranted {
            menu.addItem(ClosureMenuItem("Grant Permissions…") { [weak self] in self?.showOnboarding() })
        }
        menu.addItem(ClosureMenuItem("Enabled", checked: e.enabled) { [weak self] in
            e.enabled.toggle()
            self?.updateIcon()
        })
        menu.addItem(.separator())

        let presetsMenu = NSMenu()
        let presets = store.presets()
        if presets.isEmpty { presetsMenu.addItem(ClosureMenuItem("No presets found", enabled: false) {}) }
        for p in presets {
            presetsMenu.addItem(ClosureMenuItem(p.name, checked: store.config?.preset == p.id) { [weak self] in
                self?.confirmApply(p)
            })
        }
        let presetsItem = NSMenuItem(title: "Presets", action: nil, keyEquivalent: "")
        presetsItem.submenu = presetsMenu
        menu.addItem(presetsItem)
        let current = store.currentPreset()
        menu.addItem(ClosureMenuItem(current.map { "Reset to Preset (\($0.name))" } ?? "Reset to Preset",
                                     enabled: current != nil) { [weak self] in
            if let p = current { self?.confirmApply(p) }
        })
        menu.addItem(ClosureMenuItem("Open Config") { NSWorkspace.shared.open(Paths.config) })
        menu.addItem(ClosureMenuItem("Reload Config") { store.load() })
        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem("Detect Buttons…") { [weak self] in self?.showDetect() })
        let calibrated = (store.config?.countsPerCm ?? 0) > 0
        menu.addItem(ClosureMenuItem(calibrated ? "Calibrate…" : "Calibrate… (not calibrated yet)") { [weak self] in
            self?.showCalibrate()
        })
        menu.addItem(ClosureMenuItem("Permissions…") { [weak self] in self?.showOnboarding() })
        menu.addItem(.separator())

        menu.addItem(ClosureMenuItem("Open at Login", checked: LoginItem.isEnabled) {
            do { try LoginItem.set(!LoginItem.isEnabled) }
            catch { showAlert("Couldn't change Open at Login", error.localizedDescription) }
        })
        menu.addItem(ClosureMenuItem("Check for Updates…") { Updater.check() })
        menu.addItem(ClosureMenuItem("About MovseMeh") { NSWorkspace.shared.open(App.repoURL) })
        menu.addItem(ClosureMenuItem("Quit MovseMeh") { NSApp.terminate(nil) })
    }

    private func confirmApply(_ preset: Preset) {
        let a = NSAlert()
        a.messageText = "Use the \(preset.name) preset?"
        a.informativeText = "This replaces your config. Your current config is saved as config.backup.json, and your calibration is kept."
        a.addButton(withTitle: "Use Preset")
        a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do { try ConfigStore.shared.apply(preset) }
        catch { showAlert("Couldn't apply preset", error.localizedDescription) }
    }

    // MARK: - Windows

    private func showOnboarding() {
        onboarding.show(title: "MovseMeh Permissions", size: NSSize(width: 520, height: 420),
                        view: OnboardingView(close: { [weak self] in self?.onboarding.close() }))
    }

    private func showDetect() {
        let model = detectModel ?? DetectModel()
        detectModel = model
        Engine.shared.detectLog = { [weak model] line in model?.append(line) }
        updateIcon()
        detect.show(title: "Detect Buttons", size: NSSize(width: 680, height: 460), view: DetectView(model: model)) { [weak self] in
            Engine.shared.detectLog = nil
            self?.detectModel = nil
            self?.updateIcon()
        }
    }

    private func showCalibrate() {
        let model = calibrateModel ?? CalibrateModel()
        calibrateModel = model
        calibrate.show(title: "Calibrate", size: NSSize(width: 480, height: 360),
                       view: CalibrateView(model: model, close: { [weak self] in self?.calibrate.close() })) { [weak self] in
            self?.calibrateModel?.stop()
            self?.calibrateModel = nil
        }
    }
}
