import Foundation

struct WineError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// Запуск Windows-игры через Wine. На Apple Silicon сборка Wine для Intel идёт через Rosetta 2.
struct WineRunner {
    let cfg: Config
    let screenSize: String

    static var candidates: [String] {
        let apps = ["/Applications", NSHomeDirectory() + "/Applications"]
        var bundles = ["Stable", "Staging", "Devel"].map { "Wine \($0).app/Contents/Resources/wine/bin" }
        bundles.append("CrossOver.app/Contents/SharedSupport/CrossOver/bin")
        var dirs = apps.flatMap { app in bundles.map { "\(app)/\($0)" } }
        dirs += ["/opt/homebrew/bin", "/usr/local/bin"]
        return dirs.flatMap { ["\($0)/wine", "\($0)/wine64"] }
    }

    func winePath() throws -> String {
        let list = cfg.wine.isEmpty ? Self.candidates : [cfg.wine]
        if let found = list.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) { return found }
        throw WineError(L("Wine не найден. Перетащите Wine Stable в «Программы» или укажите полный путь в настройках.",
                          "Wine not found. Drag Wine Stable into Applications or set its full path in Settings."))
    }

    private func wineserver() throws -> String {
        URL(fileURLWithPath: try winePath()).resolvingSymlinksInPath()
            .deletingLastPathComponent().appendingPathComponent("wineserver").path
    }

    var prefixReady: Bool { FileManager.default.fileExists(atPath: cfg.prefix + "/system.reg") }

    private var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = cfg.prefix
        env["WINEDEBUG"] = "err+all,fixme-all,trace+dialog"
        if env["WINEDLLOVERRIDES"] == nil { env["WINEDLLOVERRIDES"] = "mscoree,mshtml=" }
        return env
    }

    private func appendLog() throws -> FileHandle {
        try FileManager.default.createDirectory(at: Paths.data, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: Paths.log.path) {
            FileManager.default.createFile(atPath: Paths.log.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: Paths.log)
        try handle.seekToEnd()
        return handle
    }

    @discardableResult
    private func start(_ executable: String, _ arguments: [String], in directory: String? = nil) throws -> Process {
        let log = try appendLog()
        log.write(Data("\n=== \(Date()) \(executable) \(arguments.joined(separator: " "))\n".utf8))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = log
        process.standardError = log
        if let directory { process.currentDirectoryURL = URL(fileURLWithPath: directory) }
        try process.run()
        return process
    }

    private func run(_ executable: String, _ arguments: [String]) throws {
        let process = try start(executable, arguments)
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw WineError(L("Wine завершился с кодом ", "Wine exited with code ") + "\(process.terminationStatus)")
        }
    }

    func setupPrefix() throws {
        try FileManager.default.createDirectory(atPath: cfg.prefix, withIntermediateDirectories: true)
        try run(try winePath(), ["wineboot", "-i"])
        try run(try wineserver(), ["-w"])
    }

    static func windowsPath(_ path: String) -> String {
        "Z:" + URL(fileURLWithPath: path).resolvingSymlinksInPath().path.replacingOccurrences(of: "/", with: "\\")
    }

    func writeRegistry() throws {
        func quoted(_ v: String) -> String {
            v.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        }
        let lines = [
            "Windows Registry Editor Version 5.00", "",
            "[HKEY_CURRENT_USER\\Software\\SAMP]",
            "\"PlayerName\"=\"\(quoted(cfg.nickname))\"",
            "\"gta_sa_exe\"=\"\(quoted(Self.windowsPath(cfg.gtaDir + "/gta_sa.exe")))\"", "",
            "[HKEY_CURRENT_USER\\Software\\Wine\\WineDbg]",
            "\"ShowCrashDialog\"=dword:00000000", "", "",
        ]
        var data = Data([0xFF, 0xFE])
        data.append(lines.joined(separator: "\r\n").data(using: .utf16LittleEndian)!)
        try FileManager.default.createDirectory(at: Paths.data, withIntermediateDirectories: true)
        let file = Paths.data.appendingPathComponent("launcher.reg")
        try data.write(to: file)
        try run(try winePath(), ["regedit", "/S", Self.windowsPath(file.path)])
    }

    /// Шаблон делится на аргументы до подстановки, поэтому пробелы в пароле не ломают его.
    private func arguments(_ template: String, _ values: [String: String]) -> [String] {
        template.split(separator: " ").map { part in
            values.reduce(String(part)) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
        }
    }

    func launch(host: String, port: Int, password: String) throws {
        let values = ["host": host, "port": String(port), "nick": cfg.nickname, "password": password]
        var args = [cfg.gtaDir + "/" + cfg.clientExe] + arguments(cfg.launchArgs, values)
        if !password.isEmpty { args += arguments(cfg.passwordArgs, values) }
        if cfg.virtualDesktop {
            let size = cfg.desktopSize.isEmpty ? screenSize : cfg.desktopSize
            args = ["explorer", "/desktop=SAMP,\(size)"] + args
        }
        let offset = (try? FileManager.default.attributesOfItem(atPath: Paths.log.path)[.size] as? UInt64) ?? 0
        try start(try winePath(), args, in: cfg.gtaDir)
        if cfg.killErrorDialog { watchExitError(from: offset) }
    }

    /// Окно ошибки после долгой игры — это R6025 при выходе через /q: закрываем все процессы игры.
    private func watchExitError(from offset: UInt64) {
        DispatchQueue.global().async {
            guard let server = try? wineserver(), let wait = try? start(server, ["-w"]) else { return }
            let began = Date()
            var position = offset
            while wait.isRunning {
                Thread.sleep(forTimeInterval: 0.5)
                guard let log = try? FileHandle(forReadingFrom: Paths.log) else { continue }
                try? log.seek(toOffset: position)
                let chunk = (try? log.readToEnd()) ?? Data()
                position += UInt64(chunk.count)
                try? log.close()
                if Date().timeIntervalSince(began) > 20, chunk.range(of: Data("MSGBOX_DlgProc".utf8)) != nil {
                    _ = try? start(server, ["-k"])
                    break
                }
            }
        }
    }

    func runProgram(_ path: String) throws {
        try start(try winePath(), [path], in: URL(fileURLWithPath: path).deletingLastPathComponent().path)
    }

    func winecfg() throws {
        try start(try winePath(), ["winecfg"])
    }
}
