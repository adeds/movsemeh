import Foundation

/// What starts a mapping.
struct Trigger: Decodable {
    enum Kind: String, Decodable { case button, key, hid }
    let type: Kind
    /// button: mouse button number (0 left, 1 right, 2 middle, 3 back, 4 forward, 5+ extra)
    let button: Int?
    /// key: incoming key name (see README) or raw virtual keycode
    let key: String?
    let keyCode: Int?
    /// button/key: modifiers that must be held (exact match)
    let modifiers: [String]?
    /// optional: only when sent by a device whose name contains this text
    let device: String?
    /// hid: raw HID usage page and usage
    let page: Int?
    let usage: Int?
}

/// What a mapping does.
struct Action: Decodable {
    enum Kind: String, Decodable { case key, button, shell, none, passthrough, spaceGesture }
    let type: Kind
    /// key
    let key: String?
    let keyCode: Int?
    let modifiers: [String]?
    /// button
    let button: Int?
    /// shell
    let command: String?
    /// spaceGesture
    let cmPerStep: Double?
    let deadzoneCm: Double?
}

struct Mapping: Decodable {
    let name: String?
    let trigger: Trigger
    let action: Action
    /// Per-app overrides, keyed by bundle id (e.g. "com.apple.Safari").
    let apps: [String: Action]?

    func action(forApp bundleID: String?) -> Action {
        if let id = bundleID, let a = apps?[id] { return a }
        return action
    }

    var label: String { name ?? "mapping" }
}

struct Config: Decodable {
    let version: Int?
    let preset: String?
    let name: String?
    /// Raw sensor counts per centimetre of mouse travel (set by Calibrate…). 0 = not calibrated.
    let countsPerCm: Double?
    let mappings: [Mapping]

    /// Human-readable problems that don't stop the config from loading.
    func validate() -> [String] {
        var w: [String] = []
        for (i, m) in mappings.enumerated() {
            let where_ = "mapping \(i + 1) (\(m.label))"
            let t = m.trigger
            switch t.type {
            case .button:
                if t.button == nil { w.append("\(where_): button trigger needs \"button\"") }
            case .key:
                if KeyCodes.code(name: t.key, raw: t.keyCode) == nil {
                    w.append("\(where_): unknown trigger key \"\(t.key ?? "")\"")
                }
            case .hid:
                if t.page == nil || t.usage == nil { w.append("\(where_): hid trigger needs \"page\" and \"usage\"") }
            }
            for name in t.modifiers ?? [] where !Modifiers.isKnown(name) {
                w.append("\(where_): unknown modifier \"\(name)\"")
            }
            var actions = [("action", m.action)]
            for (app, a) in m.apps ?? [:] { actions.append(("apps.\(app)", a)) }
            for (label, a) in actions {
                let at = "\(where_) \(label)"
                switch a.type {
                case .key:
                    if KeyCodes.code(name: a.key, raw: a.keyCode) == nil { w.append("\(at): unknown key \"\(a.key ?? "")\"") }
                case .button:
                    if a.button == nil { w.append("\(at): button action needs \"button\"") }
                case .shell:
                    if (a.command ?? "").isEmpty { w.append("\(at): shell action needs \"command\"") }
                case .spaceGesture:
                    if t.type != .button { w.append("\(at): spaceGesture only works with a button trigger") }
                case .none, .passthrough:
                    break
                }
                for name in a.modifiers ?? [] where !Modifiers.isKnown(name) {
                    w.append("\(at): unknown modifier \"\(name)\"")
                }
            }
        }
        return w
    }
}
