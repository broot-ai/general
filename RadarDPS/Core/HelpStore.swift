import Foundation
import SwiftUI
import CoreLocation
import UIKit

struct HelpDraft {
    var type: String = ""
    var answers: [String: String] = [:]
    var descr = ""
    var photos: [UIImage] = []
    var pm = "free"
    var price = ""
    var coord: CLLocationCoordinate2D?
    var addr = ""
    var phone = ""
}

struct AcceptForm {
    var name = ""
    var phone = ""
    var callBot = false
    var plate = ""
    var car = ""
    var color = ""
    var share = true
    var photo = true
}

@MainActor
@Observable
final class HelpStore {
    var open: [Help] = []
    var mine: [Help] = []
    var history: [Help] = []
    var loaded = false
    var current: Help?
    var busy = false
    var autoNav = false
    var acceptFor: Int?
    private var statusSeen: [Int: String] = [:]
    private var posAt = Date.distantPast
    private var watchAt = Date.distantPast
    private var notified = Set<Int>()

    var activeOwn: Help? { mine.first { $0.isOwn && $0.isActive } }
    var helpingNow: Help? { mine.first { $0.isHelping && ["accepted", "arrived"].contains($0.status) } }
    var activeCount: Int { mine.filter { $0.isActive }.count }

    private func here() -> CLLocationCoordinate2D? { LocationService.shared.fix?.coord ?? AppModel.shared.radar.mapCenter }

    func load() async {
        var q: [String: String?] = [:]
        if let c = here() { q["lat"] = String(format: "%.5f", c.latitude); q["lon"] = String(format: "%.5f", c.longitude) }
        guard let r: HelpListResp = try? await API.shared.get("/api/help", q) else { return }
        let newOpen = r.open.filter { !notified.contains($0.id) }
        if loaded, AppModel.shared.me?.helpNotify != false {
            for h in newOpen where (h.dist ?? 0) < 15000 {
                AppModel.shared.notify(title: "🆘 Нужна помощь: \(h.typeName ?? h.kind.name)", body: [h.addr, h.dist.map { Fmt.dist($0) }].compactMap { $0 }.joined(separator: " · "), id: "help-\(h.id)")
            }
        }
        for h in r.open { notified.insert(h.id) }
        for h in r.mine { track(h) }
        withAnimation(.snappy) {
            open = r.open
            mine = r.mine
            history = r.history
        }
        loaded = true
        if let c = current, let upd = (r.mine + r.open + r.history).first(where: { $0.id == c.id }) { current = mergeFull(c, upd) }
    }

    private func mergeFull(_ old: Help, _ new: Help) -> Help {
        var h = new
        if h.owner == nil { h.owner = old.owner }
        if h.helper == nil { h.helper = old.helper }
        if h.photos == nil { h.photos = old.photos }
        if h.lines == nil { h.lines = old.lines }
        return h
    }

    private func track(_ h: Help) {
        if let prev = statusSeen[h.id], prev != h.status {
            statusChanged(h, from: prev)
        }
        statusSeen[h.id] = h.status
    }

    private func statusChanged(_ h: Help, from: String) {
        let nm = h.typeName ?? h.kind.name
        var msg: String?
        if h.isOwn {
            switch h.status {
            case "accepted": msg = "Заявку «\(nm)» приняли — \(h.helper?.name ?? "водитель") едет к вам"
            case "arrived": msg = "Помощник на месте"
            case "open" where from == "accepted": msg = "Помощник отказался. Заявка снова открыта"
            default: break
            }
        } else if h.isHelping {
            switch h.status {
            case "cancel": msg = "Заявку отменили"
            case "done": msg = "Заявка закрыта. Спасибо за помощь!"
            default: break
            }
        }
        guard let msg else { return }
        Haptic.ok()
        Tones.shared.chime("ok")
        Speech.shared.say(msg)
        AppModel.shared.show(msg, icon: h.kind.icon, actions: [Toast.Action(label: "Открыть") { AppModel.shared.tab = .help; AppModel.shared.openHelpId = h.id }], seconds: 7)
        AppModel.shared.notify(title: "Помощь на дороге", body: msg, id: "hs-\(h.id)-\(h.status)")
    }

    func watchTick() async {
        let n = Date()
        if let h = helpingNow, let f = LocationService.shared.fix, n.timeIntervalSince(posAt) > 8 {
            posAt = n
            struct PosResp: Decodable { let eta: Double? }
            let _: PosResp? = try? await API.shared.post("/api/help/\(h.id)/pos", ["lat": f.coord.latitude, "lon": f.coord.longitude, "h": f.course])
        }
        if let c = current, c.isActive, (c.isOwn || c.isHelping), n.timeIntervalSince(watchAt) > 6 {
            watchAt = n
            await open(c.id, silent: true)
        } else if activeOwn != nil || helpingNow != nil, n.timeIntervalSince(watchAt) > 12 {
            watchAt = n
            await load()
        }
    }

    func open(_ id: Int, silent: Bool = false) async {
        do {
            let r: HelpResp = try await API.shared.get("/api/help/\(id)")
            track(r.help)
            current = r.help
            if let i = mine.firstIndex(where: { $0.id == id }) { mine[i] = r.help }
        } catch { if !silent { AppModel.shared.show(error.localizedDescription) } }
    }

    func create(_ d: HelpDraft) async -> Help? {
        guard !busy else { return nil }
        busy = true
        defer { busy = false }
        guard let c = d.coord ?? here() else { AppModel.shared.show("Нет геопозиции. Выберите точку на карте"); return nil }
        var ids: [Int] = []
        for img in d.photos {
            guard let data = Self.jpeg(img) else { continue }
            if let r: IdResp = try? await API.shared.upload("/api/help/photo", fields: [:], file: data, field: "photo", filename: "photo.jpg", mime: "image/jpeg"), let id = r.id { ids.append(id) }
        }
        var body: [String: Any] = ["type": d.type, "details": d.answers, "photos": ids, "descr": d.descr.trimmed, "pm": d.pm, "lat": c.latitude, "lon": c.longitude]
        if d.pm == "sum", let p = Int(d.price.filter(\.isNumber)) { body["price"] = p }
        if !d.phone.trimmed.isEmpty { body["phone"] = d.phone.trimmed }
        do {
            let r: HelpResp = try await API.shared.post("/api/help", body)
            Haptic.ok()
            AppModel.shared.show("Заявка отправлена водителям рядом", icon: "checkmark.circle.fill")
            statusSeen[r.help.id] = r.help.status
            current = r.help
            await load()
            return r.help
        } catch let e as APIError {
            Haptic.err()
            AppModel.shared.show(e.message, icon: "exclamationmark.triangle")
            if e.code == "exists", let id = e.id { await open(id) }
            return nil
        } catch { return nil }
    }

    static func jpeg(_ img: UIImage, maxSide: CGFloat = 1600, maxBytes: Int = 1_400_000) -> Data? {
        let s = img.size
        let k = min(1, maxSide / max(s.width, s.height))
        let size = CGSize(width: s.width * k, height: s.height * k)
        let r = UIGraphicsImageRenderer(size: size)
        let out = r.image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        var q: CGFloat = 0.8
        var d = out.jpegData(compressionQuality: q)
        while let dd = d, dd.count > maxBytes, q > 0.3 { q -= 0.15; d = out.jpegData(compressionQuality: q) }
        return d
    }

    func accept(_ id: Int, _ f: AcceptForm) async -> Bool {
        busy = true
        defer { busy = false }
        var body: [String: Any] = ["name": f.name.trimmed, "phone": f.phone.trimmed, "callBot": f.callBot, "plate": Plate.norm(f.plate), "car": f.car.trimmed, "color": f.color.trimmed, "share": f.share, "photo": f.photo]
        if f.callBot { body["phone"] = f.phone.trimmed }
        do {
            let r: HelpResp = try await API.shared.post("/api/help/\(id)/accept", body)
            statusSeen[id] = r.help.status
            current = r.help
            AppSettings.shared.callBot = f.callBot
            Haptic.ok()
            AppModel.shared.show("Вы приняли заявку. Маршрут построен", icon: "car.fill")
            await load()
            let it = SearchItem(name: r.help.typeName ?? r.help.kind.name, addr: r.help.addr, lat: r.help.lat, lon: r.help.lon)
            autoNav = true
            AppModel.shared.radar.choose(it)
            return true
        } catch {
            Haptic.err()
            AppModel.shared.show(error.localizedDescription, icon: "exclamationmark.triangle")
            await load()
            return false
        }
    }

    func setStatus(_ id: Int, _ st: String) async {
        do {
            let r: HelpResp = try await API.shared.post("/api/help/\(id)/status", ["status": st])
            statusSeen[id] = r.help.status
            current = r.help
            Haptic.ok()
            let msg: String
            switch st {
            case "cancel": msg = "Заявка отменена"
            case "done": msg = "Заявка закрыта"
            case "arrived": msg = "Отметили, что вы на месте"
            case "decline": msg = "Вы отказались от заявки"
            default: msg = "Готово"
            }
            AppModel.shared.show(msg)
            if st == "decline" || st == "cancel", AppModel.shared.radar.nav, AppModel.shared.radar.dest?.lat == r.help.lat { AppModel.shared.radar.stopNav() }
            await load()
        } catch { AppModel.shared.show(error.localizedDescription) }
    }

    func rate(_ id: Int, _ stars: Int) async {
        do {
            let _: OK = try await API.shared.post("/api/help/\(id)/rate", ["stars": stars])
            Haptic.ok()
            AppModel.shared.show("Спасибо за оценку!")
            current?.rating = stars
            await load()
        } catch { AppModel.shared.show(error.localizedDescription) }
    }

    var shareItem: ShareText?

    func share(_ id: Int) async {
        do {
            let r: ShareResp = try await API.shared.post("/api/help/\(id)/share", ["prepare": true])
            let text = [r.text, r.link].compactMap { $0 }.joined(separator: "\n")
            shareItem = ShareText(text: text.isEmpty ? "Нужна помощь на дороге" : text)
        } catch { AppModel.shared.show(error.localizedDescription) }
    }
}

struct ShareText: Identifiable { let id = UUID(); let text: String }
