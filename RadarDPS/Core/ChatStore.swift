import Foundation
import SwiftUI
import UIKit

@MainActor
@Observable
final class RoomChat {
    let room: String
    var msgs: [ChatMsg] = []
    var users: [String: ChatUser] = [:]
    var replies: [String: ChatMsg] = [:]
    var helps: [String: HelpMini] = [:]
    var head: ChatHead?
    var pin: HelpMini?
    var loaded = false
    var loadingOlder = false
    var noMore = false
    var sending = false
    var lastNow = 0
    private var task: Task<Void, Never>?

    init(room: String) { self.room = room }

    func start() {
        task?.cancel()
        task = Task { [weak self] in
            await self?.loadInitial()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                await self?.poll()
            }
        }
    }

    func stop() { task?.cancel() }

    private func merge(_ r: ChatResp) {
        for (k, v) in r.users ?? [:] { users[k] = v }
        for (k, v) in r.replies ?? [:] { replies[k] = v }
        for (k, v) in r.helps ?? [:] { helps[k] = v }
        if let h = r.head { head = h }
        pin = r.pin
        if let n = r.now { lastNow = n }
    }

    func loadInitial() async {
        guard let r: ChatResp = try? await API.shared.get("/api/chat", ["room": room]) else { loaded = true; return }
        merge(r)
        msgs = r.msgs
        noMore = r.msgs.count < 60
        loaded = true
        markRead()
    }

    func poll() async {
        guard loaded else { return }
        let after = msgs.last?.id ?? 0
        guard let r: ChatResp = try? await API.shared.get("/api/chat", ["room": room, "after": String(after), "since": String(lastNow)]) else { return }
        merge(r)
        for c in r.changed ?? [] { if let i = msgs.firstIndex(where: { $0.id == c.id }) { msgs[i] = c } }
        let fresh = r.msgs.filter { m in !msgs.contains { $0.id == m.id } }
        if !fresh.isEmpty {
            withAnimation(.snappy) { msgs.append(contentsOf: fresh) }
            if fresh.contains(where: { $0.u != AppModel.shared.me?.id }) { Haptic.light() }
            markRead()
        }
    }

    func loadOlder() async {
        guard !loadingOlder, !noMore, let first = msgs.first else { return }
        loadingOlder = true
        defer { loadingOlder = false }
        guard let r: ChatResp = try? await API.shared.get("/api/chat", ["room": room, "before": String(first.id)]) else { return }
        merge(r)
        if r.msgs.isEmpty { noMore = true; return }
        msgs.insert(contentsOf: r.msgs, at: 0)
        if r.msgs.count < 50 { noMore = true }
    }

    func markRead() {
        guard let last = msgs.last?.id else { return }
        AppModel.shared.chats.setRead(room, last)
    }

    private func appendSent(_ r: ChatSendResp) {
        for (k, v) in r.users ?? [:] { users[k] = v }
        for (k, v) in r.replies ?? [:] { replies[k] = v }
        if !msgs.contains(where: { $0.id == r.msg.id }) { withAnimation(.snappy) { msgs.append(r.msg) } }
        markRead()
        Haptic.light()
    }

    func send(text: String, reply: Int?) async -> Bool {
        let t = text.trimmed
        guard !t.isEmpty else { return false }
        sending = true
        defer { sending = false }
        var b: [String: Any] = ["room": room, "kind": "text", "text": t]
        if let reply { b["reply_to"] = reply }
        do { let r: ChatSendResp = try await API.shared.post("/api/chat", b); appendSent(r); return true }
        catch { AppModel.shared.show(error.localizedDescription); return false }
    }

    func sendSticker(_ s: String) async {
        do { let r: ChatSendResp = try await API.shared.post("/api/chat", ["room": room, "kind": "sticker", "sticker": s]); appendSent(r) }
        catch { AppModel.shared.show(error.localizedDescription) }
    }

    func sendLocation() async {
        guard let c = LocationService.shared.fix?.coord else { AppModel.shared.show("Жду геопозицию…"); return }
        do { let r: ChatSendResp = try await API.shared.post("/api/chat", ["room": room, "kind": "loc", "lat": c.latitude, "lon": c.longitude]); appendSent(r) }
        catch { AppModel.shared.show(error.localizedDescription) }
    }

    func sendPhoto(_ img: UIImage, caption: String, reply: Int?) async {
        guard let data = HelpStore.jpeg(img) else { return }
        sending = true
        defer { sending = false }
        var f = ["room": room, "text": caption.trimmed]
        if let reply { f["reply_to"] = String(reply) }
        do { let r: ChatSendResp = try await API.shared.upload("/api/chat/photo", fields: f, file: data, field: "photo", filename: "photo.jpg", mime: "image/jpeg"); appendSent(r) }
        catch { AppModel.shared.show(error.localizedDescription) }
    }

    func react(_ id: Int, _ emoji: String) async {
        do {
            let r: ChatMsgResp = try await API.shared.post("/api/chat/\(id)/react", ["emoji": emoji])
            if let i = msgs.firstIndex(where: { $0.id == id }) { withAnimation(.snappy) { msgs[i] = r.msg } }
            Haptic.select()
        } catch { AppModel.shared.show(error.localizedDescription) }
    }

    func edit(_ id: Int, _ text: String) async {
        do {
            let r: ChatMsgResp = try await API.shared.patch("/api/chat/\(id)", ["text": text.trimmed])
            if let i = msgs.firstIndex(where: { $0.id == id }) { msgs[i] = r.msg }
        } catch { AppModel.shared.show(error.localizedDescription) }
    }

    func remove(_ id: Int) async {
        do {
            let _: OK = try await API.shared.delete("/api/chat/\(id)")
            if let i = msgs.firstIndex(where: { $0.id == id }) { withAnimation { msgs[i].d = 1; msgs[i].t = ""; msgs[i].f = nil; msgs[i].re = [:] } }
            Haptic.ok()
        } catch { AppModel.shared.show(error.localizedDescription) }
    }

    func name(_ uid: Int?) -> String {
        guard let uid else { return "" }
        return users[String(uid)]?.name ?? "Водитель"
    }
}

@MainActor
@Observable
final class ChatStore {
    var rooms: [Room] = []
    var members = 0
    var online = 0
    var loaded = false
    private var read: [String: Int]
    private var open: [String: RoomChat] = [:]

    init() {
        read = (UserDefaults.standard.dictionary(forKey: "chat.read") as? [String: Int]) ?? [:]
    }

    var unread: Int { rooms.reduce(0) { $0 + ($1.unread ?? 0) } }

    func setRead(_ room: String, _ id: Int) {
        guard (read[room] ?? 0) < id else { return }
        read[room] = id
        UserDefaults.standard.set(read, forKey: "chat.read")
        if let i = rooms.firstIndex(where: { $0.room == room }) { rooms[i].unread = 0 }
    }

    func loadRooms() async {
        let q = read.map { "\($0.key):\($0.value)" }.joined(separator: ",")
        guard let r: RoomsResp = try? await API.shared.get("/api/rooms", ["read": q.isEmpty ? nil : q]) else { return }
        let before = unread
        withAnimation(.snappy) {
            rooms = r.rooms
            members = r.members ?? members
            online = r.online ?? online
        }
        loaded = true
        if loaded, unread > before, before >= 0, let top = r.rooms.filter({ ($0.unread ?? 0) > 0 }).max(by: { ($0.lastAt ?? 0) < ($1.lastAt ?? 0) }), top.room != "main" {
            AppModel.shared.notify(title: top.title, body: (top.lastName.map { $0 + ": " } ?? "") + preview(top.last), id: "room-\(top.room)-\(top.last?.id ?? 0)")
        }
    }

    func chat(_ room: String) -> RoomChat {
        if let c = open[room] { return c }
        let c = RoomChat(room: room)
        open[room] = c
        return c
    }

    func preview(_ m: ChatMsg?) -> String {
        guard let m else { return "" }
        if m.deleted { return "Сообщение удалено" }
        switch m.k {
        case "photo": return "📷 Фото" + (m.t.isEmpty ? "" : " · " + m.t)
        case "sticker": return "Стикер"
        case "loc": return "📍 Геопозиция"
        case "help": return "🆘 Заявка о помощи"
        case "report": return "🚨 Отметка на карте"
        case "bot": return m.bot?.t.replacingOccurrences(of: "\n", with: " ") ?? "Сообщение бота"
        case "sys": return m.t
        default: return m.t
        }
    }
}
