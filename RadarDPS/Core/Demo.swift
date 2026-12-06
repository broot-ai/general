import Foundation
import CoreLocation
import UIKit

@MainActor
enum Demo {
    nonisolated static let screen: String? = UserDefaults.standard.string(forKey: "demo")
    nonisolated static var on: Bool { screen != nil }
    static let home = CLLocationCoordinate2D(latitude: 61.2540, longitude: 73.3960)

    static var driving: Bool { ["drive", "nav", "hud", "near", "route"].contains(screen ?? "") }

    static func boot(_ m: AppModel) async {
        let s = screen ?? "map"
        if s == "login" { m.bot = "radar_dps_bot"; m.phase = .login; return }
        m.me = me
        m.bot = "radar_dps_bot"
        m.groupLink = "https://t.me/+radar"
        m.phase = .ready
        m.radar.start()
        LocationService.shared.inject(home, speed: driving ? 16.5 : 0, course: 35)
        LocationService.shared.start()
        await m.radar.loadReports(force: true)
        await m.radar.loadCams(home)
        await m.radar.loadWeather(home)
        await m.help.load()
        await m.chats.loadRooms()
        await m.near.load()
        m.radar.street = "проспект Ленина"
        m.radar.limit = 60
        m.near.road = "проспект Ленина"
        switch s {
        case "drive":
            m.radar.alert = AlertBanner(key: "r1", title: "ДПС", sub: "пр. Ленина, 45 · подтвердили 4", icon: ReportType.of("dps").icon, color: ReportType.of("dps").color, cam: false, dist: 640)
            m.radar.flow = FlowResp(cur: 42, free: 60, closed: false, conf: 1)
        case "report": m.radar.selected = m.radar.reports.first
        case "types": m.radar.showTypes = true
        case "search": m.radar.showSearch = true
        case "route":
            m.radar.dest = SearchItem(name: "ТРЦ «Аура»", addr: "Нефтеюганское ш., 1", lat: 61.2621, lon: 73.4302)
            await m.radar.calcRoute(fit: true)
        case "nav":
            m.radar.dest = SearchItem(name: "ТРЦ «Аура»", addr: "Нефтеюганское ш., 1", lat: 61.2621, lon: 73.4302)
            await m.radar.calcRoute()
            m.radar.startNav()
        case "layers": m.radar.showLayers = true
        case "hud": m.radar.hud = true
        case "near": m.near.open = true
        case "help": m.tab = .help
        case "helpnew": m.tab = .help; m.showHelpCreate = true
        case "helpdetail": m.tab = .help; m.openHelpId = 31
        case "accept": m.tab = .help; m.openHelpId = 31; m.help.acceptFor = 31
        case "active": m.tab = .help; m.openHelpId = 27
        case "call": CallManager.shared.call(helpId: 27)
        case "chats": m.tab = .chats
        case "chat": m.tab = .chats; m.openRoom = "main"
        case "profile": m.tab = .me
        case "car": m.tab = .me; m.profileSheet = "car"
        case "voice": m.tab = .me; m.profileSheet = "voice"
        case "invites": m.tab = .me; m.profileSheet = "invites"
        case "admin": m.tab = .me; m.profileSheet = "admin"
        case "live": LiveRadar.shared.demoStart()
        case "trips", "signs":
            m.tab = .me
            if TripManager.shared.history.isEmpty {
                for i in 0..<9 {
                    let start = Date().addingTimeInterval(-Double(i) * 86400 * 1.4 - 3600)
                    let end = start.addingTimeInterval(Double(900 + i * 240))
                    let dist = Double(4200 + (i * 3700) % 21000)
                    let to = i % 2 == 0 ? "Нефтеюганское шоссе" : "улица 30 лет Победы"
                    var t = Trip(start: start, end: end, distance: dist, maxSpeed: Double(72 + i * 4), from: "проспект Ленина", to: to)
                    var list: [TripAlert] = []
                    for k in 0..<(i % 4 + 1) {
                        let dps = k % 2 == 0
                        let at = start.addingTimeInterval(Double(k) * 200)
                        list.append(TripAlert(id: "d\(i)-\(k)", title: dps ? "ДПС" : "Камера", icon: dps ? "light.beacon.max.fill" : "camera.fill", at: at, dist: 600))
                    }
                    t.alerts = list
                    TripManager.shared.history.append(t)
                }
            }
            m.profileSheet = "trips"
        case "medals":
            m.tab = .me
            for (c, v) in [(Counter.reports, 48.0), (.confirms, 132), (.navDone, 3), (.avoided, 6), (.km, 640), (.cleanKm, 100), (.ether, 31), (.helps, 9), (.days, 12), (.nightDrives, 4)] { Achievements.shared.set(c, atLeast: v) }
            m.profileSheet = "medals"
        default: break
        }
    }

    static func feedLocation(_ l: LocationService) {
        let moving = driving
        Task { @MainActor in
            var c = home
            for _ in 0..<3 {
                l.inject(c, speed: moving ? 16.5 : 0, course: 35)
                if moving { c = Geo.offset(c, meters: 15, bearing: 35) }
                try? await Task.sleep(for: .milliseconds(1100))
            }
            if moving {
                while true {
                    try? await Task.sleep(for: .seconds(1))
                    l.inject(c, speed: 16.5, course: 35)
                }
            }
        }
    }

    static let me = Me(id: 6254951831, name: "Сергей", username: "sergey", reports: 48, confirms: 132, admin: true, mod: true, phone: "+7 922 555-12-34",
                       car: Me.Car(plate: "А777МР186", model: "Toyota Camry", color: "Белый", photo: nil), helpNotify: true, needDocs: false, helps: 9, rating: 4.9, ratingCnt: 11)

    static func file(_ url: URL) -> Data {
        let n = Int(url.lastPathComponent) ?? 1
        let name = String(format: "stk%03d", (n % 16) + 1)
        if let u = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Stickers") ?? Bundle.main.url(forResource: name, withExtension: "png"), let d = try? Data(contentsOf: u) { return d }
        return UIImage(systemName: "car.fill")?.pngData() ?? Data()
    }

    static func p(_ dn: Double, _ de: Double) -> (Double, Double) { (home.latitude + dn / 111_000, home.longitude + de / (111_000 * cos(home.latitude * .pi / 180))) }

    static func respond(method: String, path: String, query: [String: String?], body: [String: Any]?) throws -> Data {
        let t = nowS()
        let obj: Any
        switch (method, path) {
        case (_, "/api/me"), (_, "/api/me/consent"): obj = ["me": meJSON(), "token": "demo"]
        case (_, "/api/config"): obj = ["bot": "radar_dps_bot", "groupLink": "https://t.me/+radar", "types": [:]]
        case ("GET", "/api/reports"):
            let a = p(700, 480), b = p(-900, 300), c = p(1600, 1100), d = p(350, -620), e = p(-400, -900)
            obj = ["now": t, "reports": [
                ["id": 1, "type": "dps", "lat": a.0, "lon": a.1, "addr": "пр. Ленина, 45", "created": t - 900, "expires": t + 2700, "confirms": 4, "denies": 0, "active": 1],
                ["id": 2, "type": "camera", "lat": b.0, "lon": b.1, "addr": "ул. 30 лет Победы", "created": t - 86000, "expires": t + 4000, "confirms": 12, "denies": 1, "active": 1],
                ["id": 3, "type": "accident", "lat": c.0, "lon": c.1, "addr": "Югорский тракт", "created": t - 600, "expires": t + 2100, "confirms": 2, "denies": 0, "active": 1],
                ["id": 4, "type": "post", "lat": d.0, "lon": d.1, "addr": "ул. Мира, 12", "created": t - 3000, "expires": t + 11000, "confirms": 7, "denies": 0, "active": 1, "mine": true],
                ["id": 5, "type": "roadwork", "lat": e.0, "lon": e.1, "addr": "ул. Энергетиков", "created": t - 7200, "expires": t + 21000, "confirms": 3, "denies": 0, "active": 1],
            ] as [[String: Any]]]
        case ("POST", "/api/reports"): obj = ["report": ["id": 9, "type": body?["type"] ?? "dps", "lat": home.latitude, "lon": home.longitude, "active": 1]]
        case (_, "/api/cams"):
            let a = p(1200, 900), b = p(-1500, -400)
            obj = ["cams": [["id": 101, "lat": a.0, "lon": a.1, "ms": 60, "dir": 35, "k": "speed"], ["id": 102, "lat": b.0, "lon": b.1, "ms": 40, "k": "light"]] as [[String: Any]]]
        case (_, "/api/reverse"): obj = ["street": "проспект Ленина", "addr": "пр. Ленина, 41", "city": "Сургут", "limit": 60, "cross": "ул. Энгельса"]
        case (_, "/api/flow"): obj = ["cur": 42, "free": 60, "closed": false, "conf": 1]
        case (_, "/api/weather"): obj = ["t": -14, "code": 3, "wind": 4.2, "day": 1]
        case (_, "/api/autocomplete"): obj = ["results": ["Аура ТРЦ", "Аэропорт Сургут", "Ауди центр"]]
        case (_, "/api/search"), (_, "/api/nearby"), (_, "/api/ev"), (_, "/api/along"):
            let a = p(2100, 2600), b = p(900, -300), c = p(-1200, 1500), d = p(300, 1700)
            obj = ["results": [
                ["name": "ТРЦ «Аура»", "addr": "Нефтеюганское ш., 1", "lat": 61.2621, "lon": 73.4302, "cat": "Торговый центр", "dist": 2300, "phone": "+7 3462 55-55-55", "url": "https://aura-surgut.ru"],
                ["name": "Лукойл АЗС №86", "addr": "пр. Ленина, 60", "lat": a.0, "lon": a.1, "cat": "АЗС", "dist": 3400],
                ["name": "Шиномонтаж «Колесо»", "addr": "ул. Мира, 3", "lat": b.0, "lon": b.1, "cat": "Шиномонтаж", "dist": 950],
                ["name": "Зарядка Россети", "addr": "ул. Университетская, 9", "lat": c.0, "lon": c.1, "cat": "Зарядная станция", "dist": 1900, "avail": ["free": 2, "total": 4]],
                ["name": "Кофейня «Север»", "addr": "ул. Энгельса, 11", "lat": d.0, "lon": d.1, "cat": "Кафе", "dist": 1750],
            ] as [[String: Any]]]
        case (_, "/api/eta"): obj = ["car": [["t": 540, "l": 4300]], "walk": [["t": 3100, "l": 3900]]]
        case (_, "/api/range"):
            var ring: [[Double]] = []
            for i in 0..<36 { let a = Double(i) * 10, r = 3500 + 1500 * sin(Double(i) * 0.9); let c = Geo.offset(home, meters: r, bearing: a); ring.append([c.longitude, c.latitude]) }
            obj = ["boundary": ring]
        case (_, "/api/incidents"): obj = ["incidents": []]
        case (_, "/api/route"): obj = routeJSON()
        case (_, "/api/snap"): obj = ["lat": home.latitude, "lon": home.longitude, "limit": 60]
        case ("GET", "/api/help"): obj = ["open": [help(31, "fuel", "open", own: false)], "mine": [help(27, "jump", "accepted", own: true)], "history": [help(12, "wheel", "done", own: false, helping: true), help(9, "tow", "done", own: true)]]
        case (_, _) where path.hasPrefix("/api/help/"):
            let id = Int(path.split(separator: "/")[2]) ?? 31
            obj = ["help": id == 27 ? help(27, "jump", "accepted", own: true) : help(id, id == 31 ? "fuel" : "wheel", id == 31 ? "open" : "done", own: false), "now": t, "id": "p1", "link": "https://t.me/radar_dps_bot?startapp=h31", "text": "Нужна помощь на дороге"]
        case ("POST", "/api/help"): obj = ["help": help(40, "other", "open", own: true)]
        case (_, "/api/rooms"):
            obj = ["members": 1284, "online": 96, "rooms": [
                ["room": "main", "title": "Чат водителей", "kind": "main", "pinned": true, "lastName": "Дмитрий", "lastAt": t - 60, "unread": 3, "last": msg(1, 2, "Ленина/Энгельса стоят с радаром", t - 60)],
                ["room": "h27", "title": "Алексей", "kind": "help", "type": "jump", "status": "accepted", "other": ["id": 2, "name": "Алексей"], "own": true, "lastName": "Алексей", "lastAt": t - 240, "unread": 1, "last": msg(2, 2, "Буду через 7 минут", t - 240)],
                ["room": "admin", "title": "Администратор", "kind": "admin", "lastAt": t - 7200, "unread": 0, "last": msg(3, 0, "Новая заявка о помощи", t - 7200)],
            ] as [[String: Any]]]
        case ("GET", "/api/chat"):
            let l = p(700, 480)
            obj = ["msgs": [
                msg(10, 3, "Всем привет! Кто сейчас на Югорском?", t - 1500),
                msg(11, 4, "Чисто до моста, пробок нет", t - 1400, reply: 10),
                msg(12, 0, "", t - 1200, kind: "report", rep: 1),
                msg(13, 5, "005", t - 900, kind: "sticker"),
                msg(14, 6262, "Спасибо, объехал 👍", t - 600, re: ["👍": 4, "🔥": 1]),
                ["room": "main", "id": 15, "u": 4, "k": "loc", "t": "", "lat": l.0, "lon": l.1, "c": t - 300, "re": [:]] as [String: Any],
                msg(16, 2, "Ленина/Энгельса стоят с радаром", t - 60, re: ["🚓": 3]),
            ] as [[String: Any]], "users": ["3": ["name": "Ирина"], "4": ["name": "Дмитрий"], "5": ["name": "Антон"], "6262": ["name": "Сергей"], "2": ["name": "Алексей"]],
                   "replies": ["10": msg(10, 3, "Всем привет! Кто сейчас на Югорском?", t - 1500)],
                   "head": ["title": "Чат водителей", "members": 1284, "online": 96], "now": t]
        case ("POST", "/api/chat"): obj = ["msg": msg(99, Int(me.id), (body?["text"] as? String) ?? "", t), "users": [:]]
        case ("GET", "/api/near"):
            let a = p(800, 500), b = p(-300, 200), c = p(1500, 900)
            obj = ["drivers": 14, "r": 5000, "now": t, "msgs": [
                ["id": 1, "k": "voice", "t": "", "road": "проспект Ленина", "at": t - 90, "uid": 2, "name": "Алексей", "th": 3, "f": 5, "dur": 6, "d": 950, "rel": "ahead", "same": true],
                ["id": 2, "k": "dps", "t": "у ТЦ Сити Молл", "road": "проспект Ленина", "at": t - 240, "uid": 3, "name": "Ирина", "th": 7, "d": 1200, "rel": "ahead", "same": true, "lat": a.0, "lon": a.1],
                ["id": 3, "k": "jam", "t": "", "road": "ул. 30 лет Победы", "at": t - 500, "uid": 4, "name": "Дмитрий", "th": 1, "d": 2100, "rel": "side", "same": false, "lat": c.0, "lon": c.1],
                ["id": 4, "k": "text", "t": "На мосту гололёд, аккуратнее", "road": "проспект Ленина", "at": t - 900, "uid": 5, "name": "Антон", "th": 5, "my": true, "d": 400, "rel": "behind", "same": true, "lat": b.0, "lon": b.1],
            ] as [[String: Any]]]
        case ("POST", _) where path.hasPrefix("/api/near"): obj = ["msg": ["id": 50, "k": body?["kind"] ?? "text", "t": body?["text"] ?? "", "at": t, "mine": true, "name": "Сергей", "th": 0], "th": 4, "ok": true]
        case (_, "/api/invites"):
            obj = ["links": [["token": "a1", "url": "https://t.me/+AbCdEf1", "created": t - 86400, "used": t - 4000, "by": "Ирина"], ["token": "a2", "url": "https://t.me/+AbCdEf2", "created": t - 3600]] as [[String: Any]], "mine": ["total": 12, "used": 9, "unused": 3], "limit": 20]
        case (_, "/api/calls/ice"): obj = ["iceServers": [["urls": "stun:stun.l.google.com:19302"]]]
        case (_, _) where path.hasPrefix("/api/calls"): obj = ["call": NSNull()]
        case (_, "/api/admin/stats"):
            obj = ["users": 1284, "registered": 1190, "online": 96, "day": 412, "week": 905, "reports": 77, "reportsDay": 63, "helpOpen": 2, "helpDay": 6, "msgsDay": 540, "banned": 4, "near": 38, "calls": 3, "groupMembers": 1302]
        case (_, "/api/admin/users"):
            obj = ["users": [
                ["id": 2, "name": "Алексей", "username": "alex_s", "reports": 31, "last_seen": t - 50, "phone": "+79220001122", "plate": "В123ОК186"],
                ["id": 3, "name": "Ирина", "username": "irina", "reports": 18, "last_seen": t - 600, "mod": true],
                ["id": 4, "name": "Дмитрий", "reports": 7, "last_seen": t - 7200, "banned": true],
            ] as [[String: Any]], "total": 1284]
        default: obj = ["ok": true]
        }
        return try JSONSerialization.data(withJSONObject: obj)
    }

    static func meJSON() -> [String: Any] {
        ["id": me.id, "name": me.name, "username": me.username ?? "", "reports": 48, "confirms": 132, "admin": true, "mod": true, "phone": me.phone ?? "",
         "car": ["plate": "А777МР186", "model": "Toyota Camry", "color": "Белый"], "helpNotify": true, "needDocs": false, "helps": 9, "rating": 4.9, "ratingCnt": 11]
    }

    static func msg(_ id: Int, _ u: Int, _ text: String, _ c: Int, kind: String = "text", reply: Int? = nil, rep: Int? = nil, re: [String: Int] = [:]) -> [String: Any] {
        var m: [String: Any] = ["room": "main", "id": id, "u": u, "k": kind, "t": text, "c": c, "re": re]
        if let reply { m["r"] = reply }
        if let rep { m["rep"] = rep; m["rt"] = "dps" }
        if u == Int(me.id) { m["u"] = Int(me.id) }
        return m
    }

    static func help(_ id: Int, _ type: String, _ status: String, own: Bool, helping: Bool = false) -> [String: Any] {
        let t = nowS()
        let ht = HelpType.of(type)
        let pt = p(-600, 900)
        let hp = p(-200, 400)
        var h: [String: Any] = ["id": id, "type": type, "typeName": ht.name, "descr": type == "fuel" ? "Встал на трассе, не дотянул до заправки. Деньги за бензин отдам сразу." : "Села батарея на морозе, машина во дворе",
                                "price": 500, "pm": "sum", "priceText": "500 ₽", "lat": pt.0, "lon": pt.1, "addr": "Югорский тракт, 4", "status": status,
                                "statusText": ["open": "ищем помощника", "accepted": "помощник едет", "done": "помощь оказана"][status] ?? status,
                                "created": t - 700, "updated": t - 120, "own": own, "helping": helping, "dist": 1400, "callBot": true, "notified": 23,
                                "lines": type == "fuel" ? ["Топливо: АИ-95", "Объём: 10 л"] : ["Провода: Есть провода", "Машина: Легковая 12 В"],
                                "owner": ["id": 5, "name": own ? "Сергей" : "Антон", "phone": "+7 922 111-22-33"]]
        if status != "open" {
            h["helper"] = ["id": 2, "name": "Алексей", "phone": "+7 922 000-11-22", "plate": "В123ОК186", "car": "Lada Vesta", "color": "серый", "share": true, "eta": 420, "rating": 4.8,
                           "pos": ["lat": hp.0, "lon": hp.1, "h": 200, "at": t - 5]]
        }
        if status == "done" { h["closed"] = t - 86000 * (id % 5 + 1); h["rating"] = 5 }
        return h
    }

    static func routeJSON() -> [String: Any] {
        let dest = CLLocationCoordinate2D(latitude: 61.2621, longitude: 73.4302)
        func line(_ bend: Double) -> [[Double]] {
            var pts: [[Double]] = []
            for i in 0...30 {
                let k = Double(i) / 30
                let lat = home.latitude + (dest.latitude - home.latitude) * k + sin(k * .pi) * bend
                let lon = home.longitude + (dest.longitude - home.longitude) * k
                pts.append([lon, lat])
            }
            return pts
        }
        let instr: [[String: Any]] = [
            ["o": 420, "m": "TURN_RIGHT", "msg": "Поверните направо на улицу Энгельса", "st": "ул. Энгельса"],
            ["o": 1350, "m": "TURN_LEFT", "msg": "Поверните налево на Нефтеюганское шоссе", "st": "Нефтеюганское ш."],
            ["o": 2900, "m": "ROUNDABOUT_RIGHT", "msg": "На кольце второй съезд", "st": ""],
            ["o": 4300, "m": "ARRIVE", "msg": "Вы прибыли", "st": ""],
        ]
        return ["mode": "car", "baseTime": 600, "baseHits": 1, "incidents": [], "routes": [
            ["points": line(0.002), "len": 4300, "time": 540, "delay": 60, "instr": instr, "jams": [["s": 8, "e": 13, "c": "#ff9500", "d": 60, "sp": 18]], "avoided": true, "hits": []] as [String: Any],
            ["points": line(-0.003), "len": 4700, "time": 600, "delay": 0, "instr": instr, "jams": [], "hits": [1]] as [String: Any],
        ]]
    }
}
