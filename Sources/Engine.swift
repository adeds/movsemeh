import Cocoa
import IOKit.hid

private let tapCallback: CGEventTapCallBack = { _, type, event, _ in
    Engine.shared.handle(type: type, event: event)
}

private let hidCallback: IOHIDValueCallback = { _, _, _, value in
    Engine.shared.handleHID(value)
}

private let systemDefined = CGEventType(rawValue: 14)!

private let usageNames: [Int: String] = [
    0xC0223: "AC Home", 0xC0224: "AC Back", 0xC0225: "AC Forward", 0xC0221: "AC Search",
    0xC00E9: "Volume Up", 0xC00EA: "Volume Down", 0xC00E2: "Mute", 0xC00CD: "Play/Pause",
    0xC00B5: "Next Track", 0xC00B6: "Prev Track", 0xC0192: "Calculator", 0xC0194: "My Computer",
    0xC018A: "Email", 0xC0196: "Browser", 0xC022A: "Bookmarks", 0xC0227: "Refresh",
]

/// Intercepts mouse buttons and device keystrokes (CGEventTap) and reads raw
/// HID input (IOHIDManager) for device attribution, HID triggers and gestures.
final class Engine {
    static let shared = Engine()

    var enabled = true { didSet { if !enabled { resetState() } } }
    /// Detect mode: mappings paused, every input logged here.
    var detectLog: ((String) -> Void)? { didSet { resetState() } }
    /// Calibration: receives raw horizontal sensor counts.
    var calibrationSink: ((Int) -> Void)?
    var frontmostBundleID: String?

    private(set) var tapRunning = false
    private(set) var hidRunning = false

    private var tap: CFMachPort?
    private var hidManager: IOHIDManager?
    private let startTime = Date()

    private var activeButtons: [Int: Action] = [:]
    private var activeKeys: [Int: Action] = [:]
    private var activeHID: [String: Action] = [:]
    private var lastKeyPress: [String: Date] = [:]
    private var lastButtonPress: [String: Date] = [:]
    private var gesture: Gesture?
    private var frozenAt: CGPoint?

    /// How close (seconds) a HID report and a CGEvent must be to count as the same press.
    private let attributionWindow: TimeInterval = 0.15
    /// Used until the user calibrates (≈ 800 DPI).
    static let defaultCountsPerCm = 315.0

    private struct Gesture {
        let button: Int
        let start: CGPoint
        let stepCounts: Double
        let deadzoneCounts: Double
        let id = UUID()
        var acc = 0.0
        var net = 0.0
        var maxAbsNet = 0.0
        var steps = 0
    }

    private var mappings: [Mapping] { ConfigStore.shared.config?.mappings ?? [] }

    var countsPerCm: Double {
        let v = ConfigStore.shared.config?.countsPerCm ?? 0
        return v > 0 ? v : Engine.defaultCountsPerCm
    }

    // MARK: - Start

    @discardableResult
    func startTap() -> Bool {
        if tapRunning { return true }
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .mouseMoved,
            .keyDown, .keyUp, systemDefined,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                        options: .defaultTap, eventsOfInterest: mask,
                                        callback: tapCallback, userInfo: nil) else { return false }
        tap = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        tapRunning = true
        return true
    }

    @discardableResult
    func startHID() -> Bool {
        if hidRunning { return true }
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(mgr, nil)
        IOHIDManagerRegisterInputValueCallback(mgr, hidCallback, nil)
        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let r = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            return false
        }
        hidManager = mgr
        hidRunning = true
        return true
    }

    private func resetState() {
        endGesture(click: false)
        activeButtons.removeAll()
        activeKeys.removeAll()
        activeHID.removeAll()
    }

    // MARK: - Cursor freeze (gesture + calibration)

    func freezeCursor(_ on: Bool) {
        if on {
            frozenAt = Actions.cursorLocation
            CGAssociateMouseAndMouseCursorPosition(0)
        } else {
            CGAssociateMouseAndMouseCursorPosition(1)
            if let p = frozenAt { CGWarpMouseCursorPosition(p) }
            frozenAt = nil
        }
    }

    // MARK: - CGEvent tap

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return pass
        }
        if event.getIntegerValueField(.eventSourceUserData) == synthMarker { return pass }

        let isMove = type == .mouseMoved || type == .leftMouseDragged
            || type == .rightMouseDragged || type == .otherMouseDragged
        if isMove, let p = frozenAt {
            // Fallback in case disassociating the cursor didn't take: pin it in place.
            if event.location != p { CGWarpMouseCursorPosition(p) }
            return nil
        }
        if type == .mouseMoved { return pass }

        if let log = detectLog {
            logCGEvent(type, event, log)
            return pass
        }
        guard enabled else { return pass }

        switch type {
        case .keyDown, .keyUp:
            return handleKey(down: type == .keyDown, event) ? nil : pass
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            return handleButton(down: true, event) ? nil : pass
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            return handleButton(down: false, event) ? nil : pass
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            let b = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            if let a = activeButtons[b], a.type != .button { return nil }
            return pass
        default:
            return pass
        }
    }

    /// Returns true when the event was consumed.
    private func handleKey(down: Bool, _ event: CGEvent) -> Bool {
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        if !down {
            guard let a = activeKeys.removeValue(forKey: code) else { return false }
            Actions.perform(a, down: false, at: Actions.cursorLocation)
            return true
        }
        if activeKeys[code] != nil { return true } // autorepeat of a key we took over
        guard let m = mappings.first(where: { keyMatches($0.trigger, code: code, flags: event.flags) }) else { return false }
        let a = m.action(forApp: frontmostBundleID)
        if a.type == .passthrough { return false }
        activeKeys[code] = a
        Actions.perform(a, down: true, at: Actions.cursorLocation)
        return true
    }

    private func keyMatches(_ t: Trigger, code: Int, flags: CGEventFlags) -> Bool {
        guard t.type == .key, let c = KeyCodes.code(name: t.key, raw: t.keyCode), Int(c) == code else { return false }
        guard Modifiers.matches(t.modifiers, flags) else { return false }
        if let d = t.device { return recentlyPressed(d, in: lastKeyPress) }
        return true
    }

    private func handleButton(down: Bool, _ event: CGEvent) -> Bool {
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        if !down {
            guard let a = activeButtons.removeValue(forKey: button) else { return false }
            if a.type == .spaceGesture { endGesture(click: true) }
            else { Actions.perform(a, down: false, at: event.location) }
            return true
        }
        guard let m = mappings.first(where: { buttonMatches($0.trigger, button: button, flags: event.flags) }) else { return false }
        let a = m.action(forApp: frontmostBundleID)
        switch a.type {
        case .passthrough:
            return false
        case .spaceGesture:
            activeButtons[button] = a
            beginGesture(button: button, action: a, at: event.location)
        default:
            activeButtons[button] = a
            Actions.perform(a, down: true, at: event.location)
        }
        return true
    }

    private func buttonMatches(_ t: Trigger, button: Int, flags: CGEventFlags) -> Bool {
        guard t.type == .button, t.button == button else { return false }
        if t.modifiers != nil && !Modifiers.matches(t.modifiers, flags) { return false }
        if let d = t.device { return recentlyPressed(d, in: lastButtonPress) }
        return true
    }

    private func recentlyPressed(_ device: String, in table: [String: Date]) -> Bool {
        let now = Date()
        return table.contains { name, t in
            name.localizedCaseInsensitiveContains(device) && now.timeIntervalSince(t) < attributionWindow
        }
    }

    // MARK: - Space gesture

    private func beginGesture(button: Int, action: Action, at loc: CGPoint) {
        let cpc = countsPerCm
        gesture = Gesture(button: button, start: loc,
                          stepCounts: max(1, (action.cmPerStep ?? 3) * cpc),
                          deadzoneCounts: (action.deadzoneCm ?? 0.5) * cpc)
        freezeCursor(true)
    }

    private func gestureMoved(_ dx: Int) {
        guard var g = gesture else { return }
        g.acc += Double(dx)
        g.net += Double(dx)
        g.maxAbsNet = max(g.maxAbsNet, abs(g.net))
        while abs(g.acc) >= g.stepCounts {
            let right = g.acc > 0
            g.acc += right ? -g.stepCounts : g.stepCounts
            g.steps += 1
            Actions.switchSpace(right: right)
        }
        gesture = g
    }

    private func endGesture(click: Bool) {
        guard let g = gesture else { return }
        gesture = nil
        freezeCursor(false)
        if click && g.steps == 0 && g.maxAbsNet < g.deadzoneCounts {
            Actions.click(button: g.button, at: g.start)
        }
    }

    // MARK: - HID

    func handleHID(_ value: IOHIDValue) {
        let el = IOHIDValueGetElement(value)
        let page = Int(IOHIDElementGetUsagePage(el))
        let usage = Int(IOHIDElementGetUsage(el))
        let v = IOHIDValueGetIntegerValue(value)
        if usage == 0 || usage > 0xFFFF { return }

        if page == 1 && usage == 0x30 { // X axis
            if IOHIDElementIsRelative(el) && v != 0 {
                if gesture != nil { gestureMoved(v) }
                calibrationSink?(v)
            }
            return
        }
        if page == 1 && (0x31...0x38).contains(usage) { return } // Y, wheel, etc.
        if page == 0x0C && usage == 0x238 { return }             // horizontal pan
        if page == 7 && usage <= 3 { return }                    // keyboard error codes
        if page >= 0xFF00 { return }                             // vendor status reports

        let device = IOHIDElementGetDevice(el)
        let product = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "Unknown device"

        if v != 0 {
            if page == 7 && !(0xE0...0xE7).contains(usage) { lastKeyPress[product] = Date() }
            if page == 9 { lastButtonPress[product] = Date() }
        } else if page == 9, let g = gesture, usage == g.button + 1 {
            // Safety net: if the matching CGEvent "up" never arrives, end the gesture anyway.
            let id = g.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self = self, let cur = self.gesture, cur.id == id else { return }
                self.activeButtons.removeValue(forKey: cur.button)
                self.endGesture(click: false)
            }
        }

        if let log = detectLog {
            if page == 7 && (0xE0...0xE7).contains(usage) { return } // modifiers show in [key] lines
            let name = usageNames[(page << 16) | usage].map { " \($0)" } ?? ""
            log(String(format: "%@ [hid]    page %d usage 0x%X%@ %@  — %@",
                       stamp(), page, usage, name, v != 0 ? "down" : "up", product))
            if v != 0 && page != 7 && page != 9 {
                log("           trigger: {\"type\": \"hid\", \"page\": \(page), \"usage\": \(usage), \"device\": \"\(product)\"}")
            }
            return
        }
        guard enabled else { return }

        let key = "\(product)|\(page)|\(usage)"
        if v != 0 {
            guard let m = mappings.first(where: { hidMatches($0.trigger, page: page, usage: usage, product: product) }) else { return }
            let a = m.action(forApp: frontmostBundleID)
            if a.type == .passthrough || a.type == .spaceGesture { return }
            activeHID[key] = a
            Actions.perform(a, down: true, at: Actions.cursorLocation)
        } else if let a = activeHID.removeValue(forKey: key) {
            Actions.perform(a, down: false, at: Actions.cursorLocation)
        }
    }

    private func hidMatches(_ t: Trigger, page: Int, usage: Int, product: String) -> Bool {
        guard t.type == .hid, t.page == page, t.usage == usage else { return false }
        if let d = t.device, !product.localizedCaseInsensitiveContains(d) { return false }
        if t.modifiers != nil {
            return Modifiers.matches(t.modifiers, CGEventSource.flagsState(.combinedSessionState))
        }
        return true
    }

    // MARK: - Detect log

    private func stamp() -> String { String(format: "%7.2fs", Date().timeIntervalSince(startTime)) }

    private func recentDevice(_ table: [String: Date]) -> String? {
        let now = Date()
        return table.filter { now.timeIntervalSince($0.value) < attributionWindow }
            .max { $0.value < $1.value }?.key
    }

    private func logCGEvent(_ type: CGEventType, _ event: CGEvent, _ log: (String) -> Void) {
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp:
            let b = event.getIntegerValueField(.mouseEventButtonNumber)
            let down = type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown
            log("\(stamp()) [mouse]  button \(b) \(down ? "down" : "up")")
            if down {
                var t = "{\"type\": \"button\", \"button\": \(b)"
                if let d = recentDevice(lastButtonPress) { t += ", \"device\": \"\(d)\"" }
                log("           trigger: \(t)}")
            }
        case .keyDown, .keyUp:
            let down = type == .keyDown
            if down && event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return }
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            let name = KeyCodes.name(for: code) ?? "keyCode \(code)"
            let mods = Modifiers.names(event.flags)
            let combo = (mods + [name]).joined(separator: "+")
            log("\(stamp()) [key]    \(combo) \(down ? "down" : "up")")
            if down {
                var t = KeyCodes.name(for: code) != nil
                    ? "{\"type\": \"key\", \"key\": \"\(name)\""
                    : "{\"type\": \"key\", \"keyCode\": \(code)"
                if !mods.isEmpty { t += ", \"modifiers\": [\(mods.map { "\"\($0)\"" }.joined(separator: ", "))]" }
                if let d = recentDevice(lastKeyPress) { t += ", \"device\": \"\(d)\"" }
                log("           trigger: \(t)}")
            }
        default:
            break
        }
    }
}
