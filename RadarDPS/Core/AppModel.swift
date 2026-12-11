import Foundation
import SwiftUI
import CoreLocation
import UserNotifications

enum AppTab: Hashable { case map, help, chats, me }

enum Phase: Equatable {
    case loading, server, login, join(String?), docs, ready, failed(String)
}

struct Toast: Identifiable, Equatable {
    struct Action: Identifiable, Equatable {
        let id = UUID()
        let label: String
        let run: () -> Void
        static func == (a: Action, b: Action) -> Bool { a.id == b.id }
    }
    let id = UUID()
    var text: String
    var icon: String?
    var actions: [Action] = []
    var seconds: Double = 3.5
}

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    var phase: Phase = .loading
    var me: Me?
    var tab: AppTab = .map
    var toast: Toast?
    var bot: String?
    var groupLink: String?
    var loginCode: AuthCode?
    var loginBusy = false
    var openHelpId: Int?
    var openRoom: String?
    var showHelpCreate = false
    var profileSheet: String?
    var pendingDraft: HelpDraft?

    let radar = RadarStore()
    let help = HelpStore()
    let chats = ChatStore()
    let near = NearStore()

    private var pollTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    init() {
        API.shared.onAuthLost = { [weak self] in self?.authLost() }
        API.shared.onJoinNeeded = { [weak self] link in self?.phase = .join(link) }
    }

    func boot() async {
        if Demo.on { await Demo.boot(self); return }
        guard Server.isSet else { phase = .server; return }
        guard API.shared.token != nil else { phase = .login; return }
        await refreshMe()
    }

    func refreshMe() async {
        do {
            let r: MeResp = try await API.shared.get("/api/me")
            me = r.me
            if let t = r.token { API.shared.token = t }
            phase = r.me.needDocs == true ? .docs : .ready
            if phase == .ready { await afterReady() }
        } catch let e as APIError {
            switch e.code {
            case "auth", "register": phase = .login
            case "join": phase = .join(e.link)
            case "banned": phase = .failed(e.message)
            default:
                if me != nil { phase = .ready } else { phase = .failed(e.message) }
            }
        } catch { phase = .failed("Нет связи с сервером") }
    }

    func afterReady() async {
        LocationService.shared.start()
        radar.start()
        await help.load()
        await chats.loadRooms()
        if let c: ConfigResp = try? await API.shared.get("/api/config") { bot = c.bot; groupLink = c.groupLink; IOSPush.base = c.iosPush }
        CallManager.shared.startPolling()
        startPolling()
        Push.setup()
        await Push.send()
        Achievements.shared.syncFromProfile(me)
        Achievements.shared.trackDay()
        Achievements.shared.authenticate()
        LiveRadar.shared.handlePending()
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard let self, self.phase == .ready else { continue }
                n += 1
                await self.help.watchTick()
                if n % 5 == 0 { await self.chats.loadRooms() }
                if n % 8 == 0 { await self.help.load() }
            }
        }
    }

    func startLogin() async {
        loginBusy = true
        defer { loginBusy = false }
        do {
            let c: AuthCode = try await API.shared.post("/api/auth/code")
            loginCode = c
            bot = c.bot
            openTelegram(link: c.link)
            Task { await pollLogin(c.code) }
        } catch { show(error.localizedDescription, icon: "exclamationmark.triangle") }
    }

    func openTelegram(link: String) {
        var target = URL(string: link)
        if let u = URL(string: link), u.host == "t.me" {
            let parts = u.path.split(separator: "/")
            if let bot = parts.first {
                var c = URLComponents(string: "tg://resolve")!
                var q = [URLQueryItem(name: "domain", value: String(bot))]
                for it in URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? [] { q.append(it) }
                c.queryItems = q
                if let tg = c.url, UIApplication.shared.canOpenURL(tg) { target = tg }
            }
        }
        if let target { UIApplication.shared.open(target) }
    }

    private func pollLogin(_ code: String) async {
        for _ in 0..<300 {
            try? await Task.sleep(for: .seconds(2))
            guard loginCode?.code == code else { return }
            guard let r: AuthPoll = try? await API.shared.get("/api/auth/poll", ["code": code]) else { continue }
            if let t = r.token {
                API.shared.token = t
                me = r.me
                loginCode = nil
                Haptic.ok()
                await refreshMe()
                return
            }
            if r.error == "expired" { loginCode = nil; show("Ссылка устарела, нажмите «Войти» ещё раз"); return }
            if r.error == "banned" { loginCode = nil; phase = .failed("Доступ ограничен администратором"); return }
        }
    }

    func acceptDocs() async {
        do {
            let r: MeResp = try await API.shared.post("/api/me/consent", ["terms": true, "consent": true])
            me = r.me
            phase = .ready
            Haptic.ok()
            await afterReady()
        } catch { show(error.localizedDescription) }
    }

    func logout() {
        API.shared.token = nil
        me = nil
        pollTask?.cancel()
        radar.stop()
        phase = .login
    }

    private func authLost() {
        guard phase == .ready || phase == .loading else { return }
        API.shared.token = nil
        phase = .login
    }

    func show(_ text: String, icon: String? = nil, actions: [Toast.Action] = [], seconds: Double = 3.5) {
        let t = Toast(text: text, icon: icon, actions: actions, seconds: seconds)
        withAnimation(.spring(duration: 0.35)) { toast = t }
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, self.toast?.id == t.id else { return }
            withAnimation(.easeOut(duration: 0.25)) { self.toast = nil }
        }
    }

    func handle(url: URL) {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let q = Dictionary(uniqueKeysWithValues: (c.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        if let s = q["server"], !s.isEmpty { Server.address = s; Task { await boot() } }
        if let h = q["help"], let id = Int(h) { tab = .help; openHelpId = id }
        if let r = q["room"], !r.isEmpty { tab = .chats; openRoom = r }
        if let t = q["token"], !t.isEmpty { API.shared.token = t; Task { await refreshMe() } }
        if let r = q["report"], let id = Int(r) { tab = .map; Task { await radar.focusReport(id) } }
        if let ch = q["callh"], let id = Int(ch) { CallManager.shared.call(helpId: id) }
        if let cl = q["call"], let id = Int(cl) { Task { await CallManager.shared.openLink(id) } }
    }

    func botAction(_ act: String) {
        let parts = act.split(separator: ":", maxSplits: 1).map(String.init)
        let k = parts.first ?? "", v = parts.count > 1 ? parts[1] : ""
        switch k {
        case "new": tab = .help; showHelpCreate = true
        case "tab":
            tab = v == "help" ? .help : v == "chat" ? .chats : v == "me" ? .me : .map
        case "help": if let id = Int(v) { tab = .help; openHelpId = id }
        case "room": tab = .chats; openRoom = v
        case "call": if let id = Int(v) { CallManager.shared.call(helpId: id) }
        case "share": if let id = Int(v) { Task { await help.share(id) } }
        default: break
        }
    }

    func notify(title: String, body: String, id: String) {
        guard UIApplication.shared.applicationState != .active else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        Push.decorate(c, id: id)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }
}
