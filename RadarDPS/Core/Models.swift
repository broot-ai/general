import Foundation
import CoreLocation
import SwiftUI

struct FlexString: Codable, Hashable {
    let value: String
    init(_ v: String) { value = v }
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s }
        else if let i = try? c.decode(Int.self) { value = String(i) }
        else if let x = try? c.decode(Double.self) { value = String(x) }
        else { value = "" }
    }
    func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(value) }
}

struct Me: Codable, Equatable {
    struct Car: Codable, Equatable {
        var plate: String?
        var model: String?
        var color: String?
        var photo: Int?
    }
    var id: Int
    var name: String
    var username: String?
    var reports: Int?
    var confirms: Int?
    var admin: Bool?
    var mod: Bool?
    var phone: String?
    var car: Car?
    var helpNotify: Bool?
    var needDocs: Bool?
    var helps: Int?
    var rating: Double?
    var ratingCnt: Int?

    var isAdmin: Bool { admin == true }
    var isMod: Bool { mod == true || admin == true }
}

struct MeResp: Decodable { let me: Me; let token: String? }

struct AuthCode: Decodable { let code: String; let bot: String?; let link: String }
struct AuthPoll: Decodable { let token: String?; let me: Me?; let wait: Bool?; let error: String? }

struct ReportType: Identifiable, Hashable {
    let id: String
    let name: String
    let icon: String
    let color: Color
    let ttl: Int

    static let all: [ReportType] = [
        ReportType(id: "dps", name: "ДПС", icon: "light.beacon.max.fill", color: Color(hex: 0xFF3B30), ttl: 60),
        ReportType(id: "post", name: "Пост ДПС", icon: "shield.lefthalf.filled", color: Color(hex: 0xC7001E), ttl: 240),
        ReportType(id: "camera", name: "Камера", icon: "camera.fill", color: Color(hex: 0x007AFF), ttl: 1440),
        ReportType(id: "accident", name: "ДТП", icon: "car.side.rear.and.collision.and.car.side.front", color: Color(hex: 0xAF52DE), ttl: 45),
        ReportType(id: "roadwork", name: "Ремонт дороги", icon: "cone.fill", color: Color(hex: 0xFF9500), ttl: 480),
    ]
    static func of(_ id: String?) -> ReportType { all.first { $0.id == id } ?? all[0] }
}

struct Report: Codable, Identifiable, Equatable {
    var id: Int
    var type: String
    var lat: Double
    var lon: Double
    var addr: String?
    var created: Int?
    var expires: Int?
    var confirms: Int?
    var denies: Int?
    var active: Int?
    var mine: Bool?
    var my: Int?

    var coord: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    var kind: ReportType { ReportType.of(type) }
}

struct ReportsResp: Decodable { let now: Int?; let reports: [Report] }
struct ReportResp: Decodable { let report: Report?; let merged: Bool?; let ok: Bool? }

struct Cam: Codable, Identifiable, Equatable {
    var id: Int
    var lat: Double
    var lon: Double
    var ms: Int?
    var dir: Double?
    var k: String?
    var coord: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    var title: String { k == "avg" ? "Средняя скорость" : k == "light" ? "Камера на светофоре" : "Камера" }
}
struct CamsResp: Decodable { let cams: [Cam] }

struct ReverseResp: Decodable {
    var street: String?
    var addr: String?
    var city: String?
    var limit: Int?
    var cross: String?
}

struct FlowResp: Decodable { var cur: Double?; var free: Double?; var closed: Bool?; var conf: Double? }
struct WeatherResp: Decodable { var t: Int?; var code: Int?; var wind: Double?; var day: Int? }
struct SnapResp: Decodable { var lat: Double?; var lon: Double?; var limit: Int? }

struct SearchItem: Codable, Identifiable, Hashable {
    var name: String
    var addr: String?
    var lat: Double?
    var lon: Double?
    var phone: String?
    var url: String?
    var cat: String?
    var dist: Double?
    var detour: Double?
    var avail: Avail?
    struct Avail: Codable, Hashable { var free: Int; var total: Int }
    var id: String { "\(name)|\(lat ?? 0)|\(lon ?? 0)" }
    var coord: CLLocationCoordinate2D? { lat.flatMap { la in lon.map { CLLocationCoordinate2D(latitude: la, longitude: $0) } } }
}
struct SearchResp: Decodable { let results: [SearchItem] }
struct AutoResp: Decodable { let results: [String] }

struct ETAResp: Decodable {
    struct V: Decodable { let t: Double?; let l: Double?; let d: Double? }
    let car: [V?]?
    let walk: [V?]?
}

struct RangeResp: Decodable { let boundary: [[Double]] }

struct Incident: Codable, Identifiable, Hashable {
    var id: FlexString?
    var lat: Double
    var lon: Double
    var cat: Int?
    var mag: Int?
    var delay: Double?
    var desc: String?
    var from: String?
    var to: String?
    var key: String { id?.value ?? "\(lat),\(lon)" }
    var coord: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }

    static let names: [Int: (String, String)] = [
        1: ("ДТП", "car.side.rear.and.collision.and.car.side.front"), 2: ("Туман", "cloud.fog.fill"), 3: ("Опасный участок", "exclamationmark.triangle.fill"),
        4: ("Ливень", "cloud.heavyrain.fill"), 5: ("Гололёд", "snowflake"), 6: ("Пробка", "car.2.fill"), 7: ("Сужение", "cone.fill"),
        8: ("Перекрытие", "nosign"), 9: ("Ремонт", "cone.fill"), 10: ("Сильный ветер", "wind"), 11: ("Подтопление", "water.waves"), 14: ("Сломанная машина", "car.fill"),
    ]
    static let alertCats: Set<Int> = [1, 3, 5, 7, 8, 9, 11, 14]
    var title: String { Incident.names[cat ?? 0]?.0 ?? "Происшествие" }
    var icon: String { Incident.names[cat ?? 0]?.1 ?? "exclamationmark.triangle.fill" }
    var id_: String { key }
}
struct IncidentsResp: Decodable { let incidents: [Incident] }

struct RouteInstr: Codable, Hashable { var o: Double; var m: String?; var msg: String?; var st: String? }
struct RouteJam: Codable, Hashable { var s: Int; var e: Int; var c: String?; var d: Double?; var sp: Double?; var m: Int? }
struct RouteData: Codable {
    var points: [[Double]]
    var len: Double
    var time: Double
    var delay: Double?
    var instr: [RouteInstr]?
    var jams: [RouteJam]?
    var avoided: Bool?
    var hits: [Int]?
}
struct RouteResp: Decodable {
    let mode: String?
    let routes: [RouteData]
    let baseTime: Double?
    let baseHits: Int?
    let incidents: [Incident]?
}

struct HelpType: Identifiable, Hashable {
    let id: String
    let name: String
    let icon: String
    let color: Color
    static let all: [HelpType] = [
        HelpType(id: "tow", name: "Отбуксировать", icon: "truck.box.fill", color: Color(hex: 0x5856D6)),
        HelpType(id: "fuel", name: "Привезти топливо", icon: "fuelpump.fill", color: Color(hex: 0xFF9500)),
        HelpType(id: "jump", name: "Прикурить", icon: "minus.plus.batteryblock.fill", color: Color(hex: 0x34C759)),
        HelpType(id: "wheel", name: "Заменить колесо", icon: "tire", color: Color(hex: 0x8E8E93)),
        HelpType(id: "stuck", name: "Вытащить", icon: "snowflake", color: Color(hex: 0x32ADE6)),
        HelpType(id: "lock", name: "Открыть машину", icon: "key.fill", color: Color(hex: 0xFFCC00)),
        HelpType(id: "other", name: "Другая помощь", icon: "sos", color: Color(hex: 0xFF3B30)),
    ]
    static func of(_ id: String?) -> HelpType { all.first { $0.id == id } ?? all.last! }
}

struct HelpQuestion: Hashable {
    let k: String
    let l: String
    var o: [String] = []
    var text: Bool = false
    var number: Bool = false
    var ph: String = ""
    var suf: String = ""
    var req: Bool = false
}

enum HelpQuestions {
    static let spec: [String: (q: [HelpQuestion], d: String, req: Bool)] = [
        "tow": ([HelpQuestion(k: "rope", l: "Есть трос для буксировки?", o: ["Есть трос", "Нет троса"], req: true),
                 HelpQuestion(k: "to", l: "Куда буксировать?", text: true, ph: "Например: СТО на Профсоюзов, 3 км")],
                "Что с машиной? Например: не заводится, нужно дотянуть до сервиса", false),
        "fuel": ([HelpQuestion(k: "fuel", l: "Какое топливо привезти?", o: ["АИ-92", "АИ-95", "АИ-98", "Дизель"], req: true),
                  HelpQuestion(k: "liters", l: "Сколько литров?", o: ["5 л", "10 л", "20 л"], number: true, ph: "Другой объём", suf: " л", req: true)],
                 "Комментарий. Например: деньги за топливо отдам сразу", false),
        "jump": ([HelpQuestion(k: "wires", l: "Есть провода «крокодилы»?", o: ["Есть провода", "Нет проводов"], req: true),
                  HelpQuestion(k: "volt", l: "Какая машина?", o: ["Легковая 12 В", "Грузовая 24 В"])],
                 "Комментарий. Например: машина стоит во дворе, капот открывается", false),
        "wheel": ([HelpQuestion(k: "spare", l: "Есть запасное колесо?", o: ["Есть запаска", "Нет запаски"], req: true),
                   HelpQuestion(k: "jack", l: "Есть домкрат?", o: ["Есть", "Нет"], req: true),
                   HelpQuestion(k: "wrench", l: "Есть баллонный ключ?", o: ["Есть", "Нет"], req: true),
                   HelpQuestion(k: "size", l: "Размер колеса", o: ["R13–14", "R15", "R16", "R17", "R18+"]),
                   HelpQuestion(k: "secret", l: "Секретки на колёсах?", o: ["Нет", "Есть, ключ есть", "Есть, ключа нет"])],
                  "Что случилось? Например: пробил колесо, переднее правое", false),
        "stuck": ([HelpQuestion(k: "rope", l: "Есть трос?", o: ["Есть трос", "Нет троса"], req: true),
                   HelpQuestion(k: "level", l: "Насколько сильно застряли?", o: ["Слегка, буксую", "Сильно", "Сел на брюхо"], req: true),
                   HelpQuestion(k: "where", l: "Где застряли?", o: ["Снег", "Грязь", "Песок", "Кювет"])],
                  "Комментарий. Например: нужна машина с полным приводом", false),
        "lock": ([HelpQuestion(k: "model", l: "Точная модель машины", text: true, ph: "Например: Kia Rio 2019, седан", req: true),
                  HelpQuestion(k: "keys", l: "Где ключи?", o: ["Внутри машины", "Потерял", "Сломался ключ", "Села батарейка"])],
                 "Комментарий", false),
        "other": ([], "Опишите подробно, что случилось и какая помощь нужна", true),
    ]
}

struct HelpPerson: Codable, Equatable {
    var id: Int?
    var name: String?
    var phone: String?
    var plate: String?
    var car: String?
    var color: String?
    var photo: Int?
    var share: Bool?
    var pos: Pos?
    var eta: Double?
    var rating: Double?
    struct Pos: Codable, Equatable { var lat: Double; var lon: Double; var h: Double?; var at: Int? }
}

struct Help: Codable, Identifiable, Equatable {
    var id: Int
    var type: String
    var typeName: String?
    var descr: String?
    var price: Int?
    var pm: String?
    var priceText: String?
    var lat: Double
    var lon: Double
    var addr: String?
    var status: String
    var statusText: String?
    var created: Int?
    var updated: Int?
    var closed: Int?
    var details: [String: String]?
    var lines: [String]?
    var photos: [Int]?
    var own: Bool?
    var helping: Bool?
    var rating: Int?
    var callBot: Bool?
    var notified: Int?
    var owner: HelpPerson?
    var helper: HelpPerson?
    var dist: Double?

    var kind: HelpType { HelpType.of(type) }
    var isOwn: Bool { own == true }
    var isHelping: Bool { helping == true }
    var isActive: Bool { ["open", "accepted", "arrived"].contains(status) }
    var coord: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

struct HelpListResp: Decodable { let open: [Help]; let mine: [Help]; let history: [Help] }
struct HelpResp: Decodable { let help: Help }
struct IdResp: Decodable { let id: Int? }
struct ShareResp: Decodable { let id: String?; let link: String?; let text: String? }

struct Room: Codable, Identifiable, Equatable {
    struct Other: Codable, Equatable { var id: Int?; var name: String? }
    var room: String
    var title: String
    var kind: String
    var pinned: Bool?
    var type: String?
    var status: String?
    var other: Other?
    var own: Bool?
    var expires: Int?
    var last: ChatMsg?
    var lastName: String?
    var lastAt: Int?
    var unread: Int?
    var id: String { room }
}
struct RoomsResp: Decodable { let rooms: [Room]; let members: Int?; let online: Int? }

struct ChatMsg: Codable, Identifiable, Equatable {
    var room: String?
    var id: Int
    var h: Int?
    var u: Int?
    var k: String
    var t: String
    var r: Int?
    var lat: Double?
    var lon: Double?
    var f: Int?
    var rep: Int?
    var rt: String?
    var c: Int
    var e: Int?
    var d: Int?
    var re: [String: Int]?
    var my: String?

    var deleted: Bool { d == 1 }
    var edited: Bool { e == 1 }

    struct BotPayload: Decodable {
        struct Btn: Decodable, Hashable { let text: String; let act: String? }
        let t: String
        let b: [[Btn]]?
    }
    var bot: BotPayload? {
        guard k == "bot", let d = t.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(BotPayload.self, from: d)
    }
}

struct ChatUser: Codable, Equatable { var name: String; var username: String?; var admin: Bool? }
struct HelpMini: Codable, Equatable {
    var id: Int
    var type: String
    var name: String
    var status: String
    var priceText: String?
    var addr: String?
    var descr: String?
    var lines: [String]?
    var photos: [Int]?
    var lat: Double?
    var lon: Double?
    var own: Bool?
    var helping: Bool?
    var created: Int?
    var dist: Double?
    var msg: Int?
}
struct ChatHead: Codable, Equatable {
    var title: String?
    var sub: String?
    var other: Int?
    var kind: String?
    var help: Int?
    var expires: Int?
    var members: Int?
    var online: Int?
}
struct ChatResp: Decodable {
    let msgs: [ChatMsg]
    let changed: [ChatMsg]?
    let replies: [String: ChatMsg]?
    let users: [String: ChatUser]?
    let helps: [String: HelpMini]?
    let head: ChatHead?
    let pin: HelpMini?
    let now: Int?
}
struct ChatSendResp: Decodable { let msg: ChatMsg; let users: [String: ChatUser]?; let replies: [String: ChatMsg]? }
struct ChatMsgResp: Decodable { let msg: ChatMsg }

struct NearMsg: Codable, Identifiable, Equatable {
    var id: Int
    var k: String
    var t: String?
    var road: String?
    var at: Int
    var uid: Int?
    var name: String?
    var mine: Bool?
    var th: Int?
    var my: Bool?
    var reply: Int?
    var lat: Double?
    var lon: Double?
    var h: Double?
    var f: Int?
    var dur: Int?
    var d: Double?
    var rel: String?
    var same: Bool?
}
struct NearResp: Decodable { let msgs: [NearMsg]; let drivers: Int?; let r: Int?; let now: Int? }
struct NearSendResp: Decodable { let msg: NearMsg? }
struct ThanksResp: Decodable { let th: Int? }

struct CallPeer: Codable, Equatable { var id: Int?; var name: String? }
struct CallInfo: Codable, Equatable {
    var id: Int
    var help: Int?
    var status: String
    var outgoing: Bool?
    var created: Int?
    var answered: Int?
    var ended: Int?
    var offer: String?
    var answer: String?
    var peer: CallPeer?
}
struct CallResp: Decodable { let call: CallInfo? }
struct IceServer: Decodable {
    let urls: FlexList
    let username: String?
    let credential: String?
}
struct FlexList: Decodable {
    let list: [String]
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if let s = try? c.decode(String.self) { list = [s] } else { list = (try? c.decode([String].self)) ?? [] }
    }
}
struct IceResp: Decodable { let iceServers: [IceServer] }

struct InviteLink: Codable, Identifiable { var token: String; var url: String; var created: Int?; var used: Int?; var by: String?; var id: String { token } }
struct InvStats: Codable { var total: Int?; var used: Int?; var unused: Int? }
struct InvitesResp: Decodable { let links: [InviteLink]; let mine: InvStats?; let limit: Int? }
struct NewInvitesResp: Decodable { let links: [String] }

struct ConfigResp: Decodable { let bot: String?; let groupLink: String?; var iosPush: String? = nil }

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
    static let radar = Color(hex: 0xF41A24)
    static let radarDeep = Color(hex: 0xDC000F)
}
