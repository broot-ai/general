import Foundation
import UIKit
import UserNotifications
import CoreLocation

@MainActor
enum Push {
    static func setup() {
        let confirm = UNNotificationAction(identifier: "CONFIRM", title: "Стоят", options: [])
        let deny = UNNotificationAction(identifier: "DENY", title: "Уехали", options: [.destructive])
        let open = UNNotificationAction(identifier: "OPEN", title: "Показать на карте", options: [.foreground])
        let alert = UNNotificationCategory(identifier: "RADAR_ALERT", actions: [confirm, deny, open], intentIdentifiers: [], options: [])
        let accept = UNNotificationAction(identifier: "OPEN", title: "Открыть заявку", options: [.foreground])
        let help = UNNotificationCategory(identifier: "RADAR_HELP", actions: [accept], intentIdentifiers: [], options: [])
        let reply = UNTextInputNotificationAction(identifier: "REPLY", title: "Ответить", options: [], textInputButtonTitle: "Отправить", textInputPlaceholder: "Сообщение")
        let chat = UNNotificationCategory(identifier: "RADAR_CHAT", actions: [reply], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([alert, help, chat])
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge, .timeSensitive]) { ok, _ in
            if ok { Task { @MainActor in UIApplication.shared.registerForRemoteNotifications() } }
        }
    }

    static func category(for id: String) -> String? {
        if id.hasPrefix("alert-") { return "RADAR_ALERT" }
        if id.hasPrefix("help-") || id.hasPrefix("hs-") { return "RADAR_HELP" }
        if id.hasPrefix("room-") { return "RADAR_CHAT" }
        return nil
    }

    static func decorate(_ c: UNMutableNotificationContent, id: String) {
        c.categoryIdentifier = category(for: id) ?? ""
        if SharedStore.focusQuiet, id.hasPrefix("room-") || id.hasPrefix("near-") { c.interruptionLevel = .passive; c.sound = nil }
        if id.hasPrefix("alert-") || id.hasPrefix("call-") || id.hasPrefix("hs-") {
            c.interruptionLevel = .timeSensitive
            c.threadIdentifier = "alerts"
            if id.hasPrefix("alert-"), let rid = Int(id.dropFirst("alert-r".count)), id.hasPrefix("alert-r") { c.userInfo["report"] = rid }
        } else if id.hasPrefix("room-") {
            c.threadIdentifier = String(id.split(separator: "-")[1])
            c.userInfo["room"] = c.threadIdentifier
        }
    }

    static func token(_ data: Data) {
        let hex = data.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(hex, forKey: "apns.token")
        Task { await send() }
    }

    static func send() async {
        guard let t = UserDefaults.standard.string(forKey: "apns.token"), API.shared.token != nil, !Demo.on else { return }
        #if DEBUG
        let env = "sandbox"
        #else
        let env = "production"
        #endif
        if IOSPush.base != nil, await IOSPush.post("/v1/device", ["token": t, "env": env, "bundle": Bundle.main.bundleIdentifier ?? ""]) { return }
        let _: OK? = try? await API.shared.post("/api/me/apns", ["token": t, "env": env, "bundle": Bundle.main.bundleIdentifier ?? ""])
    }

    static func handle(_ r: UNNotificationResponse) async {
        let info = r.notification.request.content.userInfo
        let m = AppModel.shared
        switch r.actionIdentifier {
        case "CONFIRM": if let id = info["report"] as? Int { await m.radar.vote(id, 1) }
        case "DENY": if let id = info["report"] as? Int { await m.radar.vote(id, -1) }
        case "REPLY":
            if let t = (r as? UNTextInputNotificationResponse)?.userText, let room = info["room"] as? String {
                _ = await m.chats.chat(room).send(text: t, reply: nil)
            }
        case "OPEN":
            if let id = info["report"] as? Int { m.tab = .map; await m.radar.focusReport(id) }
        default:
            if let id = info["report"] as? Int { m.tab = .map; await m.radar.focusReport(id) }
            if let h = info["help"] as? Int { m.tab = .help; m.openHelpId = h }
            if let room = info["room"] as? String { m.tab = .chats; m.openRoom = room }
        }
    }
}

@MainActor
enum IOSPush {
    static var base: String? {
        get { UserDefaults.standard.string(forKey: "ios.push.base") }
        set { UserDefaults.standard.set(newValue, forKey: "ios.push.base") }
    }
    private static var posAt = Date.distantPast
    private static var posCoord: CLLocationCoordinate2D?

    static var apsEnv: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    @discardableResult
    static func post(_ path: String, _ body: [String: Any], method: String = "POST") async -> Bool {
        guard let b = base, !Demo.on, let tok = API.shared.token, let url = URL(string: b.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path) else { return false }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.timeoutInterval = 15
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.setValue("Bearer " + tok, forHTTPHeaderField: "authorization")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (_, resp) = try? await URLSession.shared.data(for: r), let h = resp as? HTTPURLResponse else { return false }
        return (200..<300).contains(h.statusCode)
    }

    static func position(_ f: Fix, force: Bool = false) {
        guard base != nil, SharedStore.alertsOn else { return }
        let interval: Double = f.speed > 3 ? 60 : 300
        if !force, Date().timeIntervalSince(posAt) < interval, let c = posCoord, Geo.dist(c, f.coord) < 800 { return }
        posAt = .now
        posCoord = f.coord
        Task { await post("/v1/pos", ["lat": f.coord.latitude, "lon": f.coord.longitude, "h": f.course, "v": f.speed]) }
    }

    static func liveToken(_ data: Data, activity: String) {
        let hex = data.map { String(format: "%02x", $0) }.joined()
        Task { await post("/v1/live", ["token": hex, "activity": activity, "env": apsEnv, "bundle": Bundle.main.bundleIdentifier ?? ""]) }
    }

    static func test() async -> Bool { await post("/v1/test", [:]) }
}
