import Foundation
import SwiftUI

enum MapStyleKind: String, CaseIterable { case map, sat, hyb
    var title: String { self == .map ? "Карта" : self == .sat ? "Спутник" : "Гибрид" }
}

@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    var osmCams: Bool { didSet { d.set(osmCams, forKey: "s.osmCams") } }
    var hudMirror: Bool { didSet { d.set(hudMirror, forKey: "s.hudMirror") } }
    var sound: Bool { didSet { d.set(sound, forKey: "s.sound") } }
    var voice: Bool { didSet { d.set(voice, forKey: "s.voice") } }
    var vibro: Bool { didSet { d.set(vibro, forKey: "s.vibro") } }
    var avoid: Bool { didSet { d.set(avoid, forKey: "s.avoid") } }
    var traffic: Bool { didSet { d.set(traffic, forKey: "s.traffic") } }
    var view3d: Bool { didSet { d.set(view3d, forKey: "s.view3d") } }
    var courseUp: Bool { didSet { d.set(courseUp, forKey: "s.courseUp") } }
    var shake: Bool { didSet { d.set(shake, forKey: "s.shake") } }
    var gestures: Bool { didSet { d.set(gestures, forKey: "s.gestures") } }
    var compass: Bool { didSet { d.set(compass, forKey: "s.compass") } }
    var alertDist: Int { didSet { d.set(alertDist, forKey: "s.alertDist") } }
    var mapType: MapStyleKind { didSet { d.set(mapType.rawValue, forKey: "s.mapType") } }
    var range: Bool { didSet { d.set(range, forKey: "s.range") } }
    var voiceId: String { didSet { d.set(voiceId, forKey: "s.voiceId") } }
    var voiceRate: Double { didSet { d.set(voiceRate, forKey: "s.voiceRate") } }
    var background: Bool { didSet { d.set(background, forKey: "s.background") } }
    var nearRadius: Int { didSet { d.set(nearRadius, forKey: "s.nearR") } }
    var nearOnlyRoad: Bool { didSet { d.set(nearOnlyRoad, forKey: "s.nearRoad") } }
    var callBot: Bool { didSet { d.set(callBot, forKey: "s.callBot") } }
    var recent: [SearchItem] {
        didSet { if let data = try? JSONEncoder().encode(recent) { d.set(data, forKey: "s.recent") } }
    }

    private init() {
        let d = UserDefaults.standard
        func b(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) as? Bool ?? def }
        osmCams = b("s.osmCams", true)
        hudMirror = b("s.hudMirror", true)
        sound = b("s.sound", true)
        voice = b("s.voice", true)
        vibro = b("s.vibro", true)
        avoid = b("s.avoid", true)
        traffic = b("s.traffic", true)
        view3d = b("s.view3d", true)
        courseUp = b("s.courseUp", true)
        shake = b("s.shake", true)
        gestures = b("s.gestures", true)
        compass = b("s.compass", false)
        alertDist = d.object(forKey: "s.alertDist") as? Int ?? 800
        mapType = MapStyleKind(rawValue: d.string(forKey: "s.mapType") ?? "map") ?? .map
        range = b("s.range", false)
        voiceId = d.string(forKey: "s.voiceId") ?? ""
        voiceRate = d.object(forKey: "s.voiceRate") as? Double ?? 0.53
        background = b("s.background", true)
        nearRadius = d.object(forKey: "s.nearR") as? Int ?? 5000
        nearOnlyRoad = b("s.nearRoad", false)
        callBot = b("s.callBot", false)
        if let data = d.data(forKey: "s.recent"), let r = try? JSONDecoder().decode([SearchItem].self, from: data) { recent = r } else { recent = [] }
    }

    func remember(_ it: SearchItem) {
        var r = recent.filter { $0.name != it.name }
        r.insert(SearchItem(name: it.name, addr: it.addr, lat: it.lat, lon: it.lon), at: 0)
        recent = Array(r.prefix(8))
    }
}
