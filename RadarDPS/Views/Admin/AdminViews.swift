import SwiftUI
import WebKit

typealias JSON = [String: Any]

extension Dictionary where Key == String, Value == Any {
    func int(_ k: String) -> Int? { (self[k] as? NSNumber)?.intValue ?? (self[k] as? String).flatMap { Int($0) } }
    func str(_ k: String) -> String? { (self[k] as? String) ?? (self[k] as? NSNumber)?.stringValue }
    func obj(_ k: String) -> JSON? { self[k] as? JSON }
    func arr(_ k: String) -> [JSON] { (self[k] as? [JSON]) ?? [] }
}

@MainActor
func rawJSON(_ path: String, method: String = "GET", query: [String: String?] = [:], body: [String: Any]? = nil) async throws -> JSON {
    let d = try await API.shared.raw(path, method: method, query: query, body: body)
    return (try? JSONSerialization.jsonObject(with: d)) as? JSON ?? [:]
}

struct AdminView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            Group {
                switch tab {
                case 0: AdminStats()
                case 1: AdminUsers()
                case 2: AdminHelpReports()
                case 3: AdminBroadcast()
                default: AdminWeb()
                }
            }
            .navigationTitle("Админ‑панель")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                Picker("", selection: $tab) {
                    Text("Сводка").tag(0); Text("Люди").tag(1); Text("Заявки").tag(2); Text("Рассылка").tag(3); Text("Группа").tag(4)
                }
                .pickerStyle(.segmented).padding(.horizontal, 12).padding(.bottom, 6)
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
        }
    }
}

struct AdminStats: View {
    @State private var d: JSON = [:]
    var body: some View {
        List {
            let u = d.obj("users") ?? [:]
            let r = d.obj("reports") ?? [:]
            let h = d.obj("help") ?? [:]
            Section("Пользователи") {
                grid([("Всего", u.int("total")), ("Зарегистр.", u.int("reg")), ("В группе", u.int("mem")), ("Активны 24ч", u.int("act")), ("Забанены", u.int("ban")), ("Сейчас едут", d.int("live"))])
            }
            Section("Отметки и помощь") {
                grid([("Активных", r.int("active")), ("За сутки", r.int("today")), ("Всего", r.int("week")), ("Помощь сейчас", h.int("active")), ("Оказано", h.int("done")), ("Заявок", h.int("total"))])
            }
            Section("Группа и бот") {
                LabeledContent("Участников группы", value: d.int("groupCount").map(String.init) ?? "—")
                if let w = d.obj("webhook") {
                    LabeledContent("Очередь вебхука", value: w.int("pending").map(String.init) ?? "0")
                    if let e = w.str("error") { Text("Ошибка: " + e).font(.caption).foregroundStyle(.red) }
                }
            }
            if !d.arr("types").isEmpty {
                Section("Активные по типам") {
                    ForEach(Array(d.arr("types").enumerated()), id: \.offset) { _, t in
                        LabeledContent(ReportType.of(t.str("type")).name, value: t.int("c").map(String.init) ?? "0")
                    }
                }
            }
            if !d.arr("top").isEmpty {
                Section("Топ по отметкам") {
                    ForEach(Array(d.arr("top").enumerated()), id: \.offset) { i, t in
                        HStack { Text("\(i + 1).").foregroundStyle(.secondary); Text(t.str("name") ?? ""); Spacer(); Text("\(t.int("reports_count") ?? 0)").bold() }
                    }
                }
            }
            Section {
                Button("Переустановить вебхук и команды бота") { Task { _ = try? await rawJSON("/api/admin/resetup", method: "POST", body: [:]); AppModel.shared.show("Готово") } }
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        if Demo.on {
            d = ["users": ["total": 1284, "reg": 1190, "mem": 1250, "act": 412, "ban": 4], "reports": ["active": 77, "today": 63, "week": 940], "help": ["active": 2, "done": 41, "total": 57], "live": 38, "groupCount": 1302,
                 "types": [["type": "dps", "c": 41], ["type": "camera", "c": 22], ["type": "accident", "c": 6]], "top": [["name": "Ирина", "reports_count": 312], ["name": "Алексей", "reports_count": 270], ["name": "Сергей", "reports_count": 48]]]
            return
        }
        d = (try? await rawJSON("/api/admin/stats")) ?? [:]
    }

    private func grid(_ items: [(String, Int?)]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                VStack(spacing: 2) { Text(it.1.map(String.init) ?? "—").font(.title3.bold()); Text(it.0).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 6)
    }
}

struct AdminUsers: View {
    @State private var q = ""
    @State private var users: [JSON] = []
    @State private var next: Int?
    @State private var sel: JSON?

    var body: some View {
        List {
            ForEach(Array(users.enumerated()), id: \.offset) { _, u in
                Button { sel = u } label: {
                    HStack(spacing: 12) {
                        Avatar(id: u.int("id"), name: u.str("name") ?? "?", size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(u.str("name") ?? "").foregroundStyle(.primary)
                                if u.int("banned") == 1 || (u["banned"] as? Bool) == true { Pill(text: "бан", color: .red) }
                                if u.int("mod") == 1 || (u["mod"] as? Bool) == true { Pill(text: "мод", color: .blue) }
                            }
                            Text([u.str("username").map { "@" + $0 }, u.str("id"), u.int("last_seen").map { Fmt.ago($0) }].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(u.int("reports_count") ?? u.int("reports") ?? 0)").font(.caption.bold()).foregroundStyle(.secondary)
                    }
                }
            }
            if let n = next { ProgressView().frame(maxWidth: .infinity).onAppear { Task { await load(off: n) } } }
        }
        .searchable(text: $q, prompt: "Имя, @ник или ID")
        .task(id: q) { try? await Task.sleep(for: .milliseconds(300)); users = []; await load(off: 0) }
        .sheet(item: Binding(get: { sel.flatMap { $0.int("id") }.map { IdBox(id: $0) } }, set: { if $0 == nil { sel = nil } })) { b in AdminUserSheet(id: b.id, name: sel?.str("name") ?? "") }
    }

    private func load(off: Int) async {
        guard let d = try? await rawJSON("/api/admin/users", query: ["q": q.isEmpty ? nil : q, "off": String(off)]) else { return }
        users += d.arr("users")
        next = d.int("next")
    }
}

struct AdminUserSheet: View {
    let id: Int
    let name: String
    @Environment(\.dismiss) private var dismiss
    @State private var info: JSON = [:]
    @State private var tag = ""
    @State private var dm = ""
    @State private var minutes = 60

    var body: some View {
        NavigationStack {
            Form {
                let u = info.obj("user") ?? [:]
                Section {
                    LabeledContent("ID", value: String(id))
                    if let un = u.str("username") { LabeledContent("Ник", value: "@" + un) }
                    if let p = u.str("phone") { LabeledContent("Телефон", value: p) }
                    if let p = u.str("plate") { LabeledContent("Госномер", value: p) }
                    LabeledContent("Отметок", value: String(u.int("reports_count") ?? 0))
                    if let s = info.obj("member")?.str("status") { LabeledContent("В группе", value: s) }
                }
                Section("Права") {
                    act("Сделать модератором", "mod"); act("Снять модератора", "unmod")
                    act("Админ в группе", "gadmin"); act("Снять админа группы", "gunadmin")
                }
                Section("Тег в группе") {
                    TextField("Например: Помощник", text: $tag)
                    Button("Поставить тег") { Task { await run("tag", ["tag": tag]) } }
                }
                Section("Ограничения") {
                    Stepper("Мут: \(minutes) мин", value: $minutes, in: 5...10080, step: minutes < 60 ? 5 : 60)
                    Button("Замутить") { Task { await run("mute", ["minutes": minutes]) } }
                    act("Снять мут", "unmute")
                    act("Удалить сообщения", "clear", destructive: true)
                    act("Исключить из группы", "kick", destructive: true)
                    act("Забанить", "ban", destructive: true)
                    act("Разбанить", "unban")
                }
                Section("Личное сообщение от бота") {
                    TextField("Текст", text: $dm, axis: .vertical).lineLimit(2...6)
                    Button("Отправить") { Task { await run("dm", ["html": dm]) } }.disabled(dm.trimmed.isEmpty)
                }
            }
            .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
            .task { info = (try? await rawJSON("/api/admin/user", query: ["id": String(id)])) ?? [:] }
        }
    }

    private func act(_ t: String, _ a: String, destructive: Bool = false) -> some View {
        Button(t, role: destructive ? .destructive : nil) { Task { await run(a) } }
    }

    private func run(_ action: String, _ extra: [String: Any] = [:]) async {
        var b: [String: Any] = ["id": id, "action": action]
        for (k, v) in extra { b[k] = v }
        do {
            let r = try await rawJSON("/api/admin/user", method: "POST", body: b)
            Haptic.ok()
            AppModel.shared.show((r["ok"] as? Bool) == false ? (r.str("message") ?? "Не получилось") : "Готово")
        } catch { AppModel.shared.show(error.localizedDescription) }
    }
}

struct AdminHelpReports: View {
    @State private var helps: [Help] = []
    @State private var reports: [Report] = []
    @State private var mode = 0
    var body: some View {
        List {
            Picker("", selection: $mode) { Text("Помощь").tag(0); Text("Отметки").tag(1) }.pickerStyle(.segmented).listRowBackground(Color.clear)
            if mode == 0 {
                ForEach(helps) { h in HelpRow(help: h).onTapGesture { AppModel.shared.profileSheet = nil; AppModel.shared.tab = .help; AppModel.shared.openHelpId = h.id } }
            } else {
                ForEach(reports) { r in
                    HStack(spacing: 10) {
                        IconTile(icon: r.kind.icon, color: r.kind.color, size: 34)
                        VStack(alignment: .leading) { Text(r.kind.name + " · " + (r.addr ?? "")).lineLimit(1); Text(Fmt.ago(r.created) + " · +\(r.confirms ?? 0) / −\(r.denies ?? 0)").font(.caption).foregroundStyle(.secondary) }
                    }
                    .swipeActions { Button(role: .destructive) { Task { await AppModel.shared.radar.remove(r.id); reports.removeAll { $0.id == r.id } } } label: { Label("Удалить", systemImage: "trash") } }
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }
    private func load() async {
        struct HR: Decodable { let help: [Help] }
        struct RR: Decodable { let reports: [Report] }
        if Demo.on { helps = AppModel.shared.help.mine + AppModel.shared.help.open; reports = AppModel.shared.radar.reports; return }
        if let h: HR = try? await API.shared.get("/api/admin/help") { helps = h.help }
        if let r: RR = try? await API.shared.get("/api/admin/reports") { reports = r.reports }
    }
}

struct AdminBroadcast: View {
    @State private var text = ""
    @State private var groupText = ""
    @State private var busy = false
    @State private var result = ""
    var body: some View {
        Form {
            Section {
                TextField("Текст рассылки (HTML можно)", text: $text, axis: .vertical).lineLimit(4...10)
                Button { Task { await broadcast() } } label: { HStack { if busy { ProgressView() }; Text("Разослать всем в личку бота") } }.disabled(text.trimmed.isEmpty || busy)
                if !result.isEmpty { Text(result).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("Рассылка пользователям") }
            Section("Сообщение в группу") {
                TextField("Текст", text: $groupText, axis: .vertical).lineLimit(3...8)
                Button("Отправить в группу") { Task { await group("send", ["html": groupText]) } }.disabled(groupText.trimmed.isEmpty)
                Button("Открепить все сообщения", role: .destructive) { Task { await group("unpinall", [:]) } }
            }
        }
    }
    private func broadcast() async {
        busy = true; defer { busy = false }
        var off = 0, sent = 0, failed = 0
        while true {
            guard let r = try? await rawJSON("/api/admin/broadcast", method: "POST", body: ["html": text, "off": off]) else { break }
            sent += r.int("sent") ?? 0; failed += r.int("failed") ?? 0
            result = "Отправлено: \(sent), ошибок: \(failed)"
            guard let n = r.int("next") else { break }
            off = n
        }
        Haptic.ok()
    }
    private func group(_ a: String, _ extra: [String: Any]) async {
        var b: [String: Any] = ["action": a]
        for (k, v) in extra { b[k] = v }
        let r = try? await rawJSON("/api/admin/group", method: "POST", body: b)
        AppModel.shared.show((r?["ok"] as? Bool) == true ? "Готово" : (r?.str("message") ?? "Не получилось"))
    }
}

struct AdminWeb: View {
    var body: some View {
        VStack(spacing: 0) {
            Text("Расширенные настройки группы и бота — как в мини‑приложении").font(.footnote).foregroundStyle(.secondary).padding(8)
            WebPanel(url: Server.base, token: API.shared.token)
        }
    }
}

struct WebPanel: UIViewRepresentable {
    let url: URL?
    let token: String?
    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        if let token {
            let js = "try{localStorage.setItem('radar_t',JSON.stringify(\(String(reflecting: token))))}catch(e){}"
            cfg.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.isOpaque = false
        if let url { w.load(URLRequest(url: url)) }
        return w
    }
    func updateUIView(_ v: WKWebView, context: Context) {}
}
