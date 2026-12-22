import Foundation

struct Favorite: Codable, Equatable {
    var host: String
    var port: Int
    var name: String = ""
    var password: String = ""
    var key: String { "\(host):\(port)" }
}

struct Config: Codable {
    var nickname = ""
    var language = "auto"
    var gtaDir = ""
    var clientExe = "samp.exe"
    var launchArgs = "{host}:{port}"
    var passwordArgs = "-z {password}"
    var wine = ""  // пусто = найти автоматически
    var prefix = Paths.data.appendingPathComponent("prefix").path
    var apiURL = "https://api.open.mp/servers"
    var virtualDesktop = false
    var desktopSize = ""
    var killErrorDialog = true
    var favorites: [Favorite] = []

    static func load() -> Config {
        guard let data = try? Data(contentsOf: Paths.config),
              let cfg = try? JSONDecoder().decode(Config.self, from: data) else { return Config() }
        return cfg
    }

    func save() {
        try? FileManager.default.createDirectory(at: Paths.data, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(self).write(to: Paths.config, options: .atomic)
    }
}

enum Paths {
    static let data = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/SA-MP Launcher")
    static let config = data.appendingPathComponent("config-swift.json")
    static let log = data.appendingPathComponent("wine.log")
}

/// Строка интерфейса на выбранном языке.
func L(_ ru: String, _ en: String) -> String {
    var lang = UserDefaults.standard.string(forKey: "language") ?? "auto"
    if lang != "ru" && lang != "en" {
        let system = Locale.preferredLanguages.first ?? "en"
        lang = ["ru", "uk", "be", "kk"].contains { system.hasPrefix($0) } ? "ru" : "en"
    }
    return lang == "ru" ? ru : en
}

func parseAddress(_ text: String) -> (host: String, port: Int)? {
    var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
    for scheme in ["samp://", "omp://"] where s.hasPrefix(scheme) { s.removeFirst(scheme.count) }
    while s.hasSuffix("/") { s.removeLast() }
    let parts = s.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
    if parts.count == 1, !parts[0].isEmpty { return (parts[0], 7777) }
    guard parts.count == 2, !parts[0].isEmpty, let port = Int(parts[1]), (1...65535).contains(port) else { return nil }
    return (parts[0], port)
}
