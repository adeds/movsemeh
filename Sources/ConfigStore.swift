import Foundation

enum Paths {
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let configDir = home.appendingPathComponent(".config/movsemeh")
    static let config = configDir.appendingPathComponent("config.json")
    static let backup = configDir.appendingPathComponent("config.backup.json")
    static var presetsDir: URL? { Bundle.main.resourceURL?.appendingPathComponent("presets") }
    /// Where the app was built from (written into Info.plist by scripts/build.sh).
    static var sourceDir: String? { Bundle.main.object(forInfoDictionaryKey: "MovseMehSourceDir") as? String }
}

struct Preset {
    let id: String
    let name: String
    let url: URL
}

final class ConfigStore {
    static let shared = ConfigStore()

    private(set) var config: Config?
    /// Set when the file exists but can't be parsed (the previous good config keeps running).
    private(set) var error: String?
    private(set) var warnings: [String] = []
    var onChange: (() -> Void)?

    private var lastModified: Date?
    private var timer: Timer?

    static let emptyTemplate = """
    {
      "version": 1,
      "countsPerCm": 0,
      "mappings": []
    }

    """

    func ensureExists() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: Paths.config.path) else { return }
        try? fm.createDirectory(at: Paths.configDir, withIntermediateDirectories: true)
        try? ConfigStore.emptyTemplate.write(to: Paths.config, atomically: true, encoding: .utf8)
    }

    func load() {
        lastModified = modificationDate()
        do {
            let data = try Data(contentsOf: Paths.config)
            let c = try JSONDecoder().decode(Config.self, from: data)
            config = c
            error = nil
            warnings = c.validate()
        } catch let e as DecodingError {
            error = describe(e)
        } catch {
            self.error = error.localizedDescription
        }
        onChange?()
    }

    /// Reloads automatically when the file changes on disk.
    func startWatching() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if self.modificationDate() != self.lastModified { self.load() }
        }
    }

    private func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: Paths.config.path))?[.modificationDate] as? Date
    }

    // MARK: - Presets

    func presets() -> [Preset] {
        guard let dir = Paths.presetsDir,
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url),
                  let c = try? JSONDecoder().decode(Config.self, from: data) else { return nil }
            let id = c.preset ?? url.deletingPathExtension().lastPathComponent
            return Preset(id: id, name: c.name ?? id, url: url)
        }.sorted { $0.name < $1.name }
    }

    /// Copies a preset over the user's config, keeping their calibration and a backup.
    func apply(_ preset: Preset) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Paths.configDir, withIntermediateDirectories: true)
        let keepCalibration = config?.countsPerCm ?? 0
        if fm.fileExists(atPath: Paths.config.path) {
            try? fm.removeItem(at: Paths.backup)
            try fm.copyItem(at: Paths.config, to: Paths.backup)
        }
        var text = try String(contentsOf: preset.url, encoding: .utf8)
        if keepCalibration > 0 { text = ConfigStore.setting(countsPerCm: keepCalibration, in: text) }
        try text.write(to: Paths.config, atomically: true, encoding: .utf8)
        load()
    }

    func currentPreset() -> Preset? {
        guard let id = config?.preset else { return nil }
        return presets().first { $0.id == id }
    }

    // MARK: - Calibration

    /// Edits only the countsPerCm value so the rest of the file keeps its formatting.
    func save(countsPerCm: Double) throws {
        ensureExists()
        let text = try String(contentsOf: Paths.config, encoding: .utf8)
        try ConfigStore.setting(countsPerCm: countsPerCm, in: text).write(to: Paths.config, atomically: true, encoding: .utf8)
        load()
    }

    static func setting(countsPerCm: Double, in text: String) -> String {
        let value = String(format: "%.1f", countsPerCm)
        let pattern = "\"countsPerCm\"\\s*:\\s*(null|-?[0-9.eE+-]+)"
        if let re = try? NSRegularExpression(pattern: pattern),
           let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let r = Range(m.range, in: text) {
            return text.replacingCharacters(in: r, with: "\"countsPerCm\": \(value)")
        }
        guard let brace = text.firstIndex(of: "{") else { return text }
        return text.replacingCharacters(in: brace...brace, with: "{\n  \"countsPerCm\": \(value),")
    }

    private func describe(_ e: DecodingError) -> String {
        func path(_ ctx: DecodingError.Context) -> String {
            let p = ctx.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
            return p.isEmpty ? "" : " at \(p.hasPrefix(".") ? String(p.dropFirst()) : p)"
        }
        switch e {
        case .dataCorrupted(let ctx): return "Invalid JSON\(path(ctx)): \(ctx.debugDescription)"
        case .keyNotFound(let k, let ctx): return "Missing \"\(k.stringValue)\"\(path(ctx))"
        case .typeMismatch(_, let ctx): return "Wrong type\(path(ctx)): \(ctx.debugDescription)"
        case .valueNotFound(_, let ctx): return "Missing value\(path(ctx))"
        @unknown default: return e.localizedDescription
        }
    }
}
