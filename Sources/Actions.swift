import Cocoa

/// Tags events MovseMeh posts itself, so its own event tap lets them through.
let synthMarker: Int64 = 0x4D4F5653 // "MOVS"

enum Actions {
    static func perform(_ a: Action, down: Bool, at location: CGPoint) {
        switch a.type {
        case .key:
            if down, let code = KeyCodes.code(name: a.key, raw: a.keyCode) {
                sendKey(code, flags: Modifiers.parse(a.modifiers))
            }
        case .button:
            if let b = a.button { postButton(b, down: down, at: location) }
        case .shell:
            if down, let c = a.command { runShell(c) }
        case .none, .passthrough, .spaceGesture:
            break
        }
    }

    static func sendKey(_ code: CGKeyCode, flags: CGEventFlags) {
        var f = flags
        if KeyCodes.fnKeys.contains(code) { f.insert(.maskSecondaryFn) }
        if KeyCodes.arrows.contains(code) { f.insert(.maskNumericPad) }
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down) else { continue }
            e.flags = f
            e.setIntegerValueField(.eventSourceUserData, value: synthMarker)
            e.post(tap: .cghidEventTap)
        }
    }

    /// Ctrl+Left / Ctrl+Right: macOS "Move left/right a space".
    static func switchSpace(right: Bool) {
        sendKey(right ? 124 : 123, flags: .maskControl)
    }

    static func click(button: Int, at loc: CGPoint) {
        postButton(button, down: true, at: loc)
        postButton(button, down: false, at: loc)
    }

    static func postButton(_ button: Int, down: Bool, at loc: CGPoint) {
        let type: CGEventType
        let mb: CGMouseButton
        switch button {
        case 0: type = down ? .leftMouseDown : .leftMouseUp; mb = .left
        case 1: type = down ? .rightMouseDown : .rightMouseUp; mb = .right
        default: type = down ? .otherMouseDown : .otherMouseUp; mb = CGMouseButton(rawValue: UInt32(button)) ?? .center
        }
        guard let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: loc, mouseButton: mb) else { return }
        e.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
        e.setIntegerValueField(.eventSourceUserData, value: synthMarker)
        e.flags = []
        e.post(tap: .cghidEventTap)
    }

    static func runShell(_ cmd: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", cmd]
        do { try p.run() } catch { NSLog("MovseMeh: shell action failed: \(error)") }
    }

    static var cursorLocation: CGPoint { CGEvent(source: nil)?.location ?? .zero }
}
