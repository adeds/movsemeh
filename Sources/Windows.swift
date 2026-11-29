import Cocoa
import SwiftUI

/// Keeps one window per kind and runs a callback when it closes.
final class WindowSlot: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var onClose: (() -> Void)?

    func show<V: View>(title: String, size: NSSize, view: V, onClose: (() -> Void)? = nil) {
        if let w = window {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.title = title
        w.contentViewController = NSHostingController(rootView: view)
        w.setContentSize(size)
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        self.onClose = onClose
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        let cb = onClose
        onClose = nil
        window = nil
        cb?()
    }
}

// MARK: - Permissions

final class PermissionModel: ObservableObject {
    @Published var accessibility = Permissions.accessibility
    @Published var inputMonitoring = Permissions.inputMonitoring
    @Published var engineRunning = false
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    deinit { timer?.invalidate() }

    func refresh() {
        accessibility = Permissions.accessibility
        inputMonitoring = Permissions.inputMonitoring
        engineRunning = Engine.shared.tapRunning && Engine.shared.hidRunning
    }
}

struct PermissionRow: View {
    let title: String
    let why: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundColor(granted ? .green : .secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(why).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !granted { Button("Open Settings", action: action) }
        }
    }
}

struct OnboardingView: View {
    @StateObject private var model = PermissionModel()
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Welcome to MovseMeh").font(.title).bold()
            Text("Your meh mouse, made great. MovseMeh needs two macOS permissions. Click Open Settings, then switch MovseMeh on in the list.")
                .fixedSize(horizontal: false, vertical: true)
            PermissionRow(title: "Accessibility",
                          why: "Lets MovseMeh catch your mouse buttons and replace what they do.",
                          granted: model.accessibility,
                          action: Permissions.requestAccessibility)
            PermissionRow(title: "Input Monitoring",
                          why: "Lets MovseMeh tell which device sent a button, and measure gestures.",
                          granted: model.inputMonitoring,
                          action: Permissions.requestInputMonitoring)
            Divider()
            if model.accessibility && model.inputMonitoring {
                if model.engineRunning {
                    Text("All set. Next: pick your mouse from the menu bar icon › Presets, or use Detect Buttons… to see what your buttons send.")
                        .fixedSize(horizontal: false, vertical: true)
                    HStack { Spacer(); Button("Done", action: close).keyboardShortcut(.defaultAction) }
                } else {
                    Text("Permissions granted. macOS needs MovseMeh to restart before they take effect.")
                        .fixedSize(horizontal: false, vertical: true)
                    HStack { Spacer(); Button("Restart MovseMeh") { App.relaunch() }.keyboardShortcut(.defaultAction) }
                }
            } else {
                Text("Already switched on but still unchecked? Remove MovseMeh from the list with the − button, then open this window again. This can happen after an update.")
                    .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24)
        .frame(width: 520)
    }
}

// MARK: - Detect buttons

final class DetectModel: ObservableObject {
    @Published var lines: [String] = []
    func append(_ s: String) {
        lines.append(s)
        if lines.count > 500 { lines.removeFirst(lines.count - 500) }
    }
}

struct DetectView: View {
    @ObservedObject var model: DetectModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Press your mouse buttons one at a time.").font(.headline)
            Text("Mappings are paused while this window is open. Each press shows what the button sends, plus a ready-to-paste trigger for your config.")
                .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(model.lines.enumerated()), id: \.offset) { i, line in
                            Text(line).font(.system(.caption, design: .monospaced)).textSelection(.enabled).id(i)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }
                .background(Color(nsColor: .textBackgroundColor))
                .onChange(of: model.lines.count) { n in
                    if n > 0 { proxy.scrollTo(n - 1, anchor: .bottom) }
                }
            }
            HStack {
                Button("Clear") { model.lines.removeAll() }
                Spacer()
                Button("Copy All") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.lines.joined(separator: "\n"), forType: .string)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 420)
    }
}

// MARK: - Calibrate

final class CalibrateModel: ObservableObject {
    enum Phase { case ready, measuring, done }
    @Published var phase: Phase = .ready
    @Published var counts = 0
    let distanceCm = 10.0

    var countsPerCm: Double { Double(abs(counts)) / distanceCm }
    var dpi: Int { Int((countsPerCm * 2.54).rounded()) }
    var liveCm: Double { Double(abs(counts)) / Engine.shared.countsPerCm }

    func start() {
        counts = 0
        phase = .measuring
        Engine.shared.calibrationSink = { [weak self] dx in self?.counts += dx }
        Engine.shared.freezeCursor(true)
    }

    func finish() {
        stop()
        phase = counts == 0 ? .ready : .done
    }

    func stop() {
        guard phase == .measuring else { return }
        Engine.shared.calibrationSink = nil
        Engine.shared.freezeCursor(false)
    }
}

struct CalibrateView: View {
    @ObservedObject var model: CalibrateModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Calibrate gesture distance").font(.title2).bold()
            Text("MovseMeh measures gestures in real centimetres on your desk, so a slow swipe and a fast swipe count the same. Calibrate once, and again if you change your mouse's DPI.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("1. Put a ruler next to your mouse.")
                Text("2. Click Start. The cursor stays still while you measure.")
                Text("3. Move the mouse exactly 10 cm to the right.")
                Text("4. Press Return.")
            }
            Divider()
            switch model.phase {
            case .ready:
                HStack { Spacer(); Button("Start", action: model.start).keyboardShortcut(.defaultAction) }
            case .measuring:
                Text(String(format: "Measuring… %d counts (≈ %.1f cm with the current setting)", abs(model.counts), model.liveCm))
                    .font(.system(.body, design: .monospaced))
                HStack { Spacer(); Button("Done (Return)", action: model.finish).keyboardShortcut(.defaultAction) }
            case .done:
                Text(String(format: "%.1f counts per cm (about %d DPI).", model.countsPerCm, model.dpi))
                    .font(.headline)
                HStack {
                    Button("Measure Again", action: model.start)
                    Spacer()
                    Button("Save") {
                        do { try ConfigStore.shared.save(countsPerCm: model.countsPerCm); close() }
                        catch { showAlert("Couldn't save calibration", error.localizedDescription) }
                    }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 480)
    }
}
