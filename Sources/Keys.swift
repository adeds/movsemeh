import CoreGraphics

/// Virtual keycodes (ANSI layout) by name, as used in config files.
enum KeyCodes {
    static let byName: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26,
        "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35,
        "return": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43,
        "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50,
        "delete": 51, "escape": 53,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111,
        "home": 115, "pageup": 116, "forwarddelete": 117, "end": 119, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126,
    ]

    private static let byCode: [CGKeyCode: String] = {
        var m: [CGKeyCode: String] = [:]
        for (name, code) in byName where m[code] == nil { m[code] = name }
        return m
    }()

    static func name(for code: Int) -> String? { byCode[CGKeyCode(code)] }

    static func code(name: String?, raw: Int?) -> CGKeyCode? {
        if let raw = raw { return CGKeyCode(raw) }
        if let n = name?.lowercased() { return byName[n] }
        return nil
    }

    static let arrows: Set<CGKeyCode> = [123, 124, 125, 126]
    /// Keys macOS reports with the fn flag set (needed so system shortcuts like
    /// Ctrl+Up for Mission Control match synthetic presses).
    static let fnKeys: Set<CGKeyCode> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111,
                                         115, 116, 117, 119, 121, 123, 124, 125, 126]
}

enum Modifiers {
    /// Modifiers that count when matching triggers (fn / numeric-pad are ignored).
    static let relevant: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]

    static func isKnown(_ name: String) -> Bool { flag(for: name) != nil }

    static func flag(for name: String) -> CGEventFlags? {
        switch name.lowercased() {
        case "cmd", "command": return .maskCommand
        case "shift": return .maskShift
        case "opt", "option", "alt": return .maskAlternate
        case "ctrl", "control": return .maskControl
        case "fn": return .maskSecondaryFn
        default: return nil
        }
    }

    static func parse(_ names: [String]?) -> CGEventFlags {
        var f = CGEventFlags()
        for n in names ?? [] { if let x = flag(for: n) { f.insert(x) } }
        return f
    }

    static func names(_ f: CGEventFlags) -> [String] {
        var n: [String] = []
        if f.contains(.maskControl) { n.append("ctrl") }
        if f.contains(.maskAlternate) { n.append("option") }
        if f.contains(.maskShift) { n.append("shift") }
        if f.contains(.maskCommand) { n.append("cmd") }
        return n
    }

    static func matches(_ wanted: [String]?, _ actual: CGEventFlags) -> Bool {
        parse(wanted).intersection(relevant) == actual.intersection(relevant)
    }
}
