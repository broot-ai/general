import Foundation
import SwiftUI
import ActivityKit
import WidgetKit
import AppIntents
import CoreLocation

@MainActor
final class LiveRadar {
    static let shared = LiveRadar()

    private var activity: Activity<RadarActivityAttributes>?
    private var lastPush = Date.distantPast
    private var lastState: RadarActivityAttributes.ContentState?
    private var lastWidget = Date.distantPast
    private var lastSnap = Date.distantPast
    private var idleSince: Date?
    private var urgentKey: String?
    private var urgentAt = Date.distantPast

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "live.enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "live.enabled"); if !newValue { end() } }
    }

    func refreshSnapshot(_ r: RadarStore) {
        guard let f = r.cur ?? r.mapCenter.map({ Fix(coord: $0, speed: 0, course: 0, acc: 0, time: .now) }) else { return }
        SharedStore.snapshot = snapshot(r, f, nearest(r, f))
    }

    private func snapshot(_ r: RadarStore, _ f: Fix, _ items: [SharedStore.Item]) -> SharedStore.Snapshot {
        let trip = TripManager.shared.current
        return SharedStore.Snapshot(active: true, driving: LocationService.shared.driving, count: items.count, street: r.street,
                                    speed: Int((f.speed * 3.6).rounded()), limit: r.limit, items: Array(items.prefix(5)), updated: .now,
                                    tripKm: trip.map { $0.distance / 1000 }, tripMin: trip.map { $0.duration / 60 }, tripAlerts: trip?.alerts.count,
                                    weather: r.weather.map { WeatherRoad.summary($0) }, warning: WeatherRoad.shared.warning.map { "\($0.title): \($0.detail)" })
    }

    func tick(_ r: RadarStore) {
        guard let f = r.cur, Demo.screen != "live" else { return }
        let items = nearest(r, f)
        if Date().timeIntervalSince(lastSnap) > 4 {
            lastSnap = .now
            SharedStore.snapshot = snapshot(r, f, items)
        }
        if Date().timeIntervalSince(lastWidget) > 300 {
            lastWidget = .now
            WidgetCenter.shared.reloadAllTimelines()
        }
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let moving = LocationService.shared.driving || r.nav
        if moving { idleSince = nil } else if idleSince == nil { idleSince = .now }
        if activity == nil {
            if moving { start(state(r, f, items)) }
            return
        }
        if let s = idleSince, Date().timeIntervalSince(s) > 180, r.alert == nil { end(); return }
        push(state(r, f, items))
    }

    private func nearest(_ r: RadarStore, _ f: Fix) -> [SharedStore.Item] {
        var out: [SharedStore.Item] = []
        for rep in r.reports {
            let d = Geo.dist(f.coord, rep.coord)
            if d < 15000 { out.append(.init(title: rep.kind.name, icon: rep.kind.icon, color: hex(rep.type), dist: d)) }
        }
        if AppSettings.shared.osmCams {
            for c in r.cams {
                let d = Geo.dist(f.coord, c.coord)
                if d < 5000 { out.append(.init(title: c.title, icon: "camera.fill", color: 0x5856D6, dist: d)) }
            }
        }
        return out.sorted { $0.dist < $1.dist }
    }

    private func hex(_ t: String) -> UInt32 {
        switch t {
        case "dps": return 0xFF3B30
        case "post": return 0xC7001E
        case "camera": return 0x007AFF
        case "accident": return 0xAF52DE
        case "roadwork": return 0xFF9500
        default: return 0xF41A24
        }
    }

    private func compass(_ d: Double) -> String {
        let names = ["С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З", "СЗ"]
        return names[Int(((d.truncatingRemainder(dividingBy: 360) + 360 + 22.5) / 45).rounded(.down)) % 8]
    }

    private func state(_ r: RadarStore, _ f: Fix, _ items: [SharedStore.Item]) -> RadarActivityAttributes.ContentState {
        var st = baseState(r, f, items)
        st.heading = f.speed > 2 ? compass(f.course) : nil
        st.voice = AppSettings.shared.voice && SharedStore.voiceOn
        if let t = TripManager.shared.current { st.trip = String(format: "%.1f км", t.distance / 1000).replacingOccurrences(of: ".", with: ",") }
        return st
    }

    private func baseState(_ r: RadarStore, _ f: Fix, _ items: [SharedStore.Item]) -> RadarActivityAttributes.ContentState {
        let sp = Int((f.speed * 3.6).rounded())
        if let a = r.alert, SharedStore.alertsOn {
            let eta = f.speed > 2 ? Date().addingTimeInterval(a.dist / f.speed) : nil
            return .init(mode: "alert", title: a.title, subtitle: a.sub.isEmpty ? r.street : a.sub, icon: a.icon, color: a.cam ? 0x5856D6 : colorHex(a), distance: a.dist,
                         speed: sp, limit: r.limit, street: r.street, count: items.count, urgent: a.dist < 400, eta: eta)
        }
        if r.nav, let n = r.navNext {
            return .init(mode: "nav", title: Fmt.dist(r.navNextDist) + " · " + (n.st?.isEmpty == false ? n.st! : "по маршруту"), subtitle: n.msg ?? "",
                         icon: maneuverIcon(n.m), color: 0x0A84FF, distance: r.remaining, speed: sp, limit: r.limit, street: r.street,
                         count: items.count, urgent: false, eta: Date().addingTimeInterval(r.remainingTime))
        }
        let first = items.first { $0.dist < 5000 }
        return .init(mode: "drive", title: SharedStore.alertsOn ? "Радар активен" : "Оповещения выключены",
                     subtitle: first.map { "Ближайшее: \($0.title) · \(Fmt.dist($0.dist))" } ?? (r.street.isEmpty ? "Рядом чисто" : r.street),
                     icon: SharedStore.alertsOn ? "dot.radiowaves.left.and.right" : "bell.slash.fill", color: 0xF41A24, distance: 0,
                     speed: sp, limit: r.limit, street: r.street, count: items.count, urgent: false, eta: nil)
    }

    private func colorHex(_ a: AlertBanner) -> UInt32 {
        switch a.icon {
        case ReportType.of("post").icon: return 0xC7001E
        case ReportType.of("camera").icon: return 0x007AFF
        case ReportType.of("accident").icon: return 0xAF52DE
        case ReportType.of("roadwork").icon: return 0xFF9500
        default: return 0xFF3B30
        }
    }

    private func start(_ s: RadarActivityAttributes.ContentState) {
        do {
            let a: Activity<RadarActivityAttributes>
            if IOSPush.base != nil, !Demo.on, let x = try? Activity.request(attributes: RadarActivityAttributes(started: .now), content: .init(state: s, staleDate: .now.addingTimeInterval(600)), pushType: .token) {
                a = x
                Task { for await t in x.pushTokenUpdates { IOSPush.liveToken(t, activity: x.id) } }
            } else {
                a = try Activity.request(attributes: RadarActivityAttributes(started: .now), content: .init(state: s, staleDate: .now.addingTimeInterval(600)), pushType: nil)
            }
            activity = a
            lastState = s
            lastPush = .now
        } catch {}
    }

    private func push(_ s: RadarActivityAttributes.ContentState) {
        guard let activity else { return }
        let changedMode = lastState?.mode != s.mode || lastState?.title != s.title
        let interval: Double = s.mode == "alert" ? 2 : 6
        guard changedMode || Date().timeIntervalSince(lastPush) > interval else { return }
        lastPush = .now
        lastState = s
        Task { await activity.update(.init(state: s, staleDate: .now.addingTimeInterval(600))) }
    }

    func urgent(key: String, title: String, body: String) {
        guard enabled, SharedStore.alertsOn, let activity, let s = lastState else { return }
        guard urgentKey != key || Date().timeIntervalSince(urgentAt) > 60 else { return }
        urgentKey = key
        urgentAt = .now
        var st = s
        st.urgent = true
        let alert = AlertConfiguration(title: LocalizedStringResource(stringLiteral: title), body: LocalizedStringResource(stringLiteral: body), sound: .default)
        Task { await activity.update(.init(state: st, staleDate: .now.addingTimeInterval(600)), alertConfiguration: alert) }
    }

    func demoStart() {
        end()
        start(.sampleAlert)
    }

    func end() {
        guard let a = activity else { return }
        activity = nil
        lastState = nil
        Task { await a.end(nil, dismissalPolicy: .immediate) }
    }

    func endAllStale() {
        Task { for a in Activity<RadarActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
    }

    func handlePending() {
        guard let a = SharedStore.pendingAction else { return }
        SharedStore.pendingAction = nil
        let m = AppModel.shared
        guard m.phase == .ready else { return }
        switch a {
        case "dps": m.tab = .map; Task { await m.radar.report(type: "dps") }
        case "accident": m.tab = .map; Task { await m.radar.report(type: "accident") }
        case "trip-start": m.tab = .map; TripManager.shared.begin()
        case "trip-end": if m.radar.nav { m.radar.stopNav() }; TripManager.shared.finish()
        case "voice-on": AppSettings.shared.voice = true; SharedStore.voiceOn = true
        case "voice-off": AppSettings.shared.voice = false; SharedStore.voiceOn = false
        case "focus": break
        default: m.tab = .map
        }
    }

    func observe() {
        NotificationCenter.default.addObserver(forName: .radarIntent, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LiveRadar.shared.handlePending() }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                LiveRadar.shared.handlePending()
                ControlCenter.shared.reloadAllControls()
            }
        }
    }
}

struct RadarShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: EnableAlertsIntent(), phrases: ["Включи \(.applicationName)", "Запусти \(.applicationName)", "Включи антирадар в \(.applicationName)"],
                    shortTitle: "Включить Радар", systemImageName: "dot.radiowaves.left.and.right")
        AppShortcut(intent: DisableAlertsIntent(), phrases: ["Выключи оповещения \(.applicationName)", "Отключи \(.applicationName)"],
                    shortTitle: "Выключить оповещения", systemImageName: "bell.slash")
        AppShortcut(intent: ReportDPSIntent(), phrases: ["Отметь ДПС в \(.applicationName)", "Тут ДПС \(.applicationName)"],
                    shortTitle: "Отметить ДПС", systemImageName: "light.beacon.max.fill")
        AppShortcut(intent: StartTripIntent(), phrases: ["Начни поездку в \(.applicationName)", "Поехали с \(.applicationName)"],
                    shortTitle: "Начать поездку", systemImageName: "car.fill")
        AppShortcut(intent: EndTripIntent(), phrases: ["Заверши поездку в \(.applicationName)"],
                    shortTitle: "Завершить поездку", systemImageName: "flag.checkered")
        AppShortcut(intent: ReportAccidentIntent(), phrases: ["Сообщи об аварии в \(.applicationName)", "ДТП \(.applicationName)"],
                    shortTitle: "Сообщить о ДТП", systemImageName: "car.side.rear.and.collision.and.car.side.front")
        AppShortcut(intent: NearestAlertsIntent(), phrases: ["Что впереди в \(.applicationName)", "Есть ли ДПС рядом в \(.applicationName)"],
                    shortTitle: "Что впереди", systemImageName: "binoculars.fill")
    }
}
