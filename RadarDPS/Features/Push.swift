import Foundation
import UIKit
import UserNotifications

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
