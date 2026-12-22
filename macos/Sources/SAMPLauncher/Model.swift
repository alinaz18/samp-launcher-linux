import AppKit
import SwiftUI

struct Server: Identifiable {
    var host: String
    var port: Int
    var name = ""
    var players = -1
    var maxPlayers = 0
    var ping = 99999
    var mode = ""
    var language = ""
    var password = false

    var id: String { "\(host):\(port)" }
    var title: String { name.isEmpty ? id : name }
    var playersText: String { players < 0 ? "—" : "\(players) / \(maxPlayers)" }
    var pingText: String { ping == 99999 ? "—" : "\(ping)" }
}

private struct ListEntry: Decodable {
    var ip: String?
    var hn: String?
    var pc: Int?
    var pm: Int?
    var gm: String?
    var la: String?
    var pa: Bool?
}

enum ListTab: Hashable { case favorites, internet }

let nickCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_[].$=@()")

@MainActor
final class Model: ObservableObject {
    @Published var cfg = Config.load()
    @Published var tab = ListTab.favorites
    @Published var favorites: [Server] = []
    @Published var internet: [Server] = []
    @Published var selection: String?
    @Published var players: [Player] = []
    @Published var playersNote = ""
    @Published var status = ""
    @Published var search = ""
    @Published var hideEmpty = false
    @Published var hideFull = false
    @Published var hideLocked = false
    @Published var sortOrder = [KeyPathComparator(\Server.players, order: .reverse)]

    init() {
        favorites = cfg.favorites.map { Server(host: $0.host, port: $0.port, name: $0.name) }
        status = gtaStatus
        refreshFavorites()
    }

    var visible: [Server] {
        let source = tab == .favorites ? favorites : internet
        return source.filter { s in
            (!hideEmpty || s.players != 0)
                && (!hideFull || s.maxPlayers == 0 || s.players < s.maxPlayers)
                && (!hideLocked || !s.password)
                && (search.isEmpty || [s.name, s.id, s.mode, s.language]
                    .contains { $0.localizedCaseInsensitiveContains(search) })
        }.sorted(using: sortOrder)
    }

    var selected: Server? {
        (tab == .favorites ? favorites : internet).first { $0.id == selection }
    }

    var nickProblem: String? {
        if cfg.nickname.isEmpty {
            return L("Введите ник — под ним вас увидят на сервере.", "Enter a nickname — other players will see you by it.")
        }
        if cfg.nickname.count < 3 {
            return L("Слишком короткий: нужно от 3 до 24 символов.", "Too short: 3 to 24 characters required.")
        }
        return nil
    }

    var gtaStatus: String {
        if cfg.gtaDir.isEmpty {
            return L("Укажите папку GTA San Andreas в настройках (⌘,).", "Set the GTA San Andreas folder in Settings (⌘,).")
        }
        let exe = cfg.gtaDir + "/gta_sa.exe"
        guard let size = try? FileManager.default.attributesOfItem(atPath: exe)[.size] as? Int else {
            return L("Не найден gta_sa.exe в ", "gta_sa.exe not found in ") + cfg.gtaDir
        }
        var text = "GTA: \(cfg.gtaDir)"
        if size != 14_383_616 { text += L("  (не похоже на версию 1.0 US)", "  (does not look like version 1.0 US)") }
        if !FileManager.default.fileExists(atPath: cfg.gtaDir + "/" + cfg.clientExe) {
            text += L("  · нет клиента SA-MP", "  · SA-MP client is missing")
        }
        return text
    }

    func runner() -> WineRunner {
        let size = NSScreen.main?.frame.size ?? CGSize(width: 1920, height: 1080)
        return WineRunner(cfg: cfg, screenSize: "\(Int(size.width))x\(Int(size.height))")
    }

    // MARK: серверы

    private func apply(_ id: String, _ change: (inout Server) -> Void) {
        if let i = favorites.firstIndex(where: { $0.id == id }) { change(&favorites[i]) }
        if let i = internet.firstIndex(where: { $0.id == id }) { change(&internet[i]) }
    }

    func update(_ server: Server) async {
        let id = server.id
        guard let info = try? await queryInfo(host: server.host, port: server.port) else {
            apply(id) { $0.ping = 99999 }
            return
        }
        apply(id) {
            $0.name = info.name
            $0.players = info.players
            $0.maxPlayers = info.maxPlayers
            $0.ping = info.ping
            $0.mode = info.mode
            $0.language = info.language
            $0.password = info.password
        }
        if let i = cfg.favorites.firstIndex(where: { $0.key == id }), cfg.favorites[i].name != info.name {
            cfg.favorites[i].name = info.name
            cfg.save()
        }
    }

    func select() async {
        players = []
        playersNote = ""
        guard let server = selected else { return }
        await update(server)
        do {
            let list = try await queryPlayers(host: server.host, port: server.port)
            if selection == server.id { players = list }
        } catch {
            if selection == server.id {
                playersNote = L("Список игроков недоступен", "Player list unavailable")
            }
        }
    }

    func refreshFavorites() {
        for server in favorites { Task { await update(server) } }
    }

    func refresh() {
        if tab == .favorites { refreshFavorites() } else { Task { await loadInternet() } }
    }

    func loadInternet() async {
        status = L("Загрузка списка серверов…", "Loading server list…")
        do {
            guard let url = URL(string: cfg.apiURL) else { throw URLError(.badURL) }
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.setValue("samp-launcher-macos", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: request)
            var seen = Set<String>()
            internet = try JSONDecoder().decode([ListEntry].self, from: data).compactMap { e in
                guard let address = parseAddress(e.ip ?? "") else { return nil }
                let server = Server(host: address.host, port: address.port, name: e.hn ?? "",
                                    players: e.pc ?? 0, maxPlayers: e.pm ?? 0, mode: e.gm ?? "",
                                    language: e.la ?? "", password: e.pa ?? false)
                return seen.insert(server.id).inserted ? server : nil
            }
            status = L("Серверов: ", "Servers: ") + "\(internet.count)   ·   \(gtaStatus)"
        } catch {
            status = L("Не удалось загрузить список: ", "Failed to load the list: ") + error.localizedDescription
        }
    }

    func addFavorite(_ address: String) {
        guard let a = parseAddress(address) else {
            status = L("Неверный адрес.", "Invalid address.")
            return
        }
        let favorite = Favorite(host: a.host, port: a.port)
        guard !cfg.favorites.contains(where: { $0.key == favorite.key }) else { return }
        cfg.favorites.append(favorite)
        cfg.save()
        let server = internet.first { $0.id == favorite.key } ?? Server(host: a.host, port: a.port)
        favorites.append(server)
        Task { await update(server) }
    }

    func removeFavorite() {
        guard tab == .favorites, let id = selection else { return }
        cfg.favorites.removeAll { $0.key == id }
        favorites.removeAll { $0.id == id }
        cfg.save()
        selection = nil
    }

    func copyAddress() {
        guard let id = selection else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(id, forType: .string)
        status = L("Скопировано: ", "Copied: ") + id
    }

    func openGTAFolder() {
        if !cfg.gtaDir.isEmpty { NSWorkspace.shared.open(URL(fileURLWithPath: cfg.gtaDir)) }
    }

    // MARK: игра

    private func alert(_ text: String) {
        let box = NSAlert()
        box.messageText = text
        box.runModal()
    }

    private func askPassword() -> String? {
        let box = NSAlert()
        box.messageText = L("Сервер закрыт паролем:", "This server is password protected:")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        box.accessoryView = field
        box.addButton(withTitle: "OK")
        box.addButton(withTitle: L("Отмена", "Cancel"))
        return box.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    func play() {
        guard let server = selected else { return alert(L("Выберите сервер в списке.", "Select a server in the list.")) }
        if let problem = nickProblem { return alert(problem) }
        let files = FileManager.default
        guard files.fileExists(atPath: cfg.gtaDir + "/gta_sa.exe") else {
            return alert(L("Укажите папку GTA San Andreas (с gta_sa.exe) в настройках (⌘,).",
                           "Set the GTA San Andreas folder (with gta_sa.exe) in Settings (⌘,)."))
        }
        guard files.fileExists(atPath: cfg.gtaDir + "/" + cfg.clientExe) else {
            return alert(L("В папке игры нет клиента: ", "The client is missing in the game folder: ") + cfg.clientExe)
        }
        var password = cfg.favorites.first { $0.key == server.id }?.password ?? ""
        if server.password && password.isEmpty {
            guard let typed = askPassword() else { return }
            password = typed
        }
        cfg.save()
        background(L("Игра запускается… (первый запуск занимает около минуты)",
                     "Starting the game… (the first launch takes about a minute)")) { runner in
            if !runner.prefixReady { try runner.setupPrefix() }
            try runner.writeRegistry()
            try runner.launch(host: server.host, port: server.port, password: password)
        }
    }

    func background(_ message: String, _ work: @escaping (WineRunner) throws -> Void) {
        status = message
        let runner = runner()
        DispatchQueue.global().async {
            do {
                try work(runner)
            } catch {
                DispatchQueue.main.async {
                    self.status = error.localizedDescription
                    self.alert(error.localizedDescription + "\n\n" + Paths.log.path)
                }
            }
        }
    }
}
