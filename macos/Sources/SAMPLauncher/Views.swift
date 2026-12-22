import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: Model
    @State private var adding = false
    @State private var address = ""
    private let timer = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 8) {
            NickPanel()
            filters
            VSplitView {
                ServerList().frame(minHeight: 220)
                InfoPanel().frame(minHeight: 140)
            }
            Text(model.status).font(.callout).foregroundStyle(.secondary)
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .toolbar { toolbar }
        .alert(L("Добавить сервер", "Add server"), isPresented: $adding) {
            TextField(L("ip:порт", "ip:port"), text: $address)
            Button("OK") {
                model.addFavorite(address)
                model.tab = .favorites
                address = ""
            }
            Button(L("Отмена", "Cancel"), role: .cancel) { address = "" }
        }
        .onChange(of: model.selection) { _ in Task { await model.select() } }
        .onChange(of: model.tab) { tab in
            model.selection = nil
            if tab == .internet && model.internet.isEmpty { Task { await model.loadInternet() } }
        }
        .onReceive(timer) { _ in
            if NSApp.isActive, let server = model.selected { Task { await model.update(server) } }
        }
    }

    private var filters: some View {
        HStack {
            Picker("", selection: $model.tab) {
                Text(L("Избранное", "Favorites")).tag(ListTab.favorites)
                Text(L("Интернет", "Internet")).tag(ListTab.internet)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            TextField(L("Поиск по названию, адресу, режиму…", "Search by name, address, mode…"), text: $model.search)
                .textFieldStyle(.roundedBorder)
            Toggle(L("Не пустые", "Not empty"), isOn: $model.hideEmpty)
            Toggle(L("Не полные", "Not full"), isOn: $model.hideFull)
            Toggle(L("Без пароля", "No password"), isOn: $model.hideLocked)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            button(L("Добавить сервер", "Add server"), "plus") { adding = true }
            button(L("В избранное", "Add to favorites"), "star") {
                if let id = model.selection { model.addFavorite(id) }
            }
            button(L("Удалить", "Remove"), "trash") { model.removeFavorite() }
            button(L("Обновить", "Refresh"), "arrow.clockwise") { model.refresh() }
            button(L("Копировать адрес", "Copy address"), "doc.on.doc") { model.copyAddress() }
            button(L("Папка GTA", "GTA folder"), "folder") { model.openGTAFolder() }
        }
    }

    private func button(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: icon) }.help(title)
    }
}

struct NickPanel: View {
    @EnvironmentObject var model: Model

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Ваш ник в игре", "Your in-game nickname")).font(.title2.bold())
                TextField(L("Например: Ivan_Petrov", "For example: John_Smith"), text: $model.cfg.nickname)
                    .textFieldStyle(.roundedBorder).font(.title3)
                    .onSubmit { model.play() }
                    .onChange(of: model.cfg.nickname) { value in
                        let clean = String(value.filter { nickCharacters.contains($0) }.prefix(24))
                        if clean != value { model.cfg.nickname = clean }
                        model.cfg.save()
                    }
                if let problem = model.nickProblem {
                    Text("⚠ " + problem).foregroundStyle(.red)
                } else {
                    Text(L("✓ Ник сохранён", "✓ Nickname saved")).foregroundStyle(.green)
                }
            }
            VStack {
                Button { model.play() } label: {
                    Label(L("Играть", "Play"), systemImage: "play.fill").font(.title2.bold()).frame(width: 170, height: 36)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                Text(model.selected?.title ?? L("Выберите сервер в списке", "Select a server below"))
                    .lineLimit(2).multilineTextAlignment(.center).frame(width: 220)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct ServerList: View {
    @EnvironmentObject var model: Model

    var body: some View {
        Table(model.visible, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn(L("Название сервера", "Server name"), value: \.name) { s in
                Text((s.password ? "🔒 " : "") + s.title).help(s.id)
            }
            TableColumn(L("Игроки", "Players"), value: \.players) { Text($0.playersText) }.width(90)
            TableColumn(L("Пинг", "Ping"), value: \.ping) { Text($0.pingText) }.width(60)
            TableColumn(L("Режим", "Mode"), value: \.mode) { Text($0.mode) }.width(170)
            TableColumn(L("Язык", "Language"), value: \.language) { Text($0.language) }.width(110)
        }
    }
}

struct InfoPanel: View {
    @EnvironmentObject var model: Model

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Информация о сервере", "Server info")).font(.headline)
                if let s = model.selected {
                    Text(L("Адрес: ", "Address: ") + s.id).textSelection(.enabled)
                    Text(L("Игроки: ", "Players: ") + s.playersText)
                    Text(L("Пинг: ", "Ping: ") + s.pingText)
                    Text(L("Режим: ", "Mode: ") + s.mode)
                    Text(L("Язык: ", "Language: ") + s.language)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(6)
            List {
                if !model.playersNote.isEmpty { Text(model.playersNote) }
                ForEach(model.players) { p in
                    HStack {
                        Text(p.name)
                        Spacer()
                        Text("\(p.score)").monospacedDigit()
                    }
                }
            }
            .frame(minWidth: 280)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: Model
    @AppStorage("language") private var language = "auto"

    var body: some View {
        Form {
            Picker(L("Язык интерфейса", "Interface language"), selection: $language) {
                Text(L("Авто (как в системе)", "Auto (system language)")).tag("auto")
                Text("Русский").tag("ru")
                Text("English").tag("en")
            }
            Text(L("Язык изменится после перезапуска.", "The language changes after a restart."))
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField(L("Папка GTA San Andreas", "GTA San Andreas folder"), text: $model.cfg.gtaDir)
                Button(L("Обзор…", "Browse…")) { if let p = choose(folder: true) { model.cfg.gtaDir = p } }
            }
            TextField(L("Файл клиента SA-MP", "SA-MP client file"), text: $model.cfg.clientExe)
            TextField(L("Аргументы запуска", "Launch arguments"), text: $model.cfg.launchArgs)
            TextField(L("Аргументы пароля", "Password arguments"), text: $model.cfg.passwordArgs)
            TextField(L("Список серверов (API)", "Server list (API)"), text: $model.cfg.apiURL)
            Toggle(L("Закрывать окно ошибки R6025 при выходе (/q)", "Close the R6025 error window on exit (/q)"),
                   isOn: $model.cfg.killErrorDialog)
            Toggle(L("Виртуальный рабочий стол Wine", "Wine virtual desktop"), isOn: $model.cfg.virtualDesktop)
            TextField(L("Размер окна игры (пусто = экран)", "Game window size (empty = screen)"), text: $model.cfg.desktopSize)
            TextField(L("Путь к Wine (пусто = найти)", "Wine path (empty = detect)"), text: $model.cfg.wine)
            TextField(L("Папка окружения", "Prefix folder"), text: $model.cfg.prefix)
            HStack {
                Button(L("Подготовить окружение", "Prepare prefix")) {
                    model.background(L("Подготовка окружения…", "Preparing prefix…")) { try $0.setupPrefix() }
                }
                Button(L("Установщик клиента…", "Client installer…")) {
                    if let path = choose(folder: false) {
                        model.background(L("Запуск установщика: игра на диске Z:", "Starting installer: the game is on drive Z:")) {
                            if !$0.prefixReady { try $0.setupPrefix() }
                            try $0.runProgram(path)
                        }
                    }
                }
                Button("winecfg") { model.background("winecfg") { try $0.winecfg() } }
                Button(L("Открыть лог", "Open log")) { NSWorkspace.shared.open(Paths.log) }
            }
            Text(model.status).font(.caption).lineLimit(3)
        }
        .padding(20)
        .frame(width: 640)
        .onDisappear {
            model.cfg.save()
            model.status = model.gtaStatus
        }
    }

    private func choose(folder: Bool) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = folder
        panel.canChooseFiles = !folder
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}
