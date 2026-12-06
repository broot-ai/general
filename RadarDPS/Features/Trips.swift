import Foundation
import SwiftUI
import CoreMotion
import CoreLocation
import Charts
import MapKit
import UserNotifications

struct TripPoint: Codable, Hashable {
    var t: Double
    var lat: Double
    var lon: Double
    var v: Double
}

struct TripAlert: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var icon: String
    var at: Date
    var dist: Double
}

struct Trip: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var start: Date
    var end: Date?
    var distance: Double = 0
    var maxSpeed: Double = 0
    var alerts: [TripAlert] = []
    var reports = 0
    var overspeed = 0
    var points: [TripPoint] = []
    var from: String = ""
    var to: String = ""
    var weather: String?

    var duration: Double { (end ?? .now).timeIntervalSince(start) }
    var moving: Double { points.count > 1 ? points.reduce(0.0) { $0 + ($1.v > 1.5 ? 1 : 0) } : duration }
    var avgSpeed: Double { duration > 30 ? distance / duration * 3.6 : 0 }
}

@MainActor
@Observable
final class TripManager {
    static let shared = TripManager()

    var current: Trip?
    var history: [Trip] = []
    var automotive = false
    var autoStart: Bool { didSet { UserDefaults.standard.set(autoStart, forKey: "trip.auto") } }

    private let activity = CMMotionActivityManager()
    private var last: Fix?
    private var stopSince: Date?
    private var lastPoint = Date.distantPast
    private var offered = Date.distantPast
    private var file: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("trips.json") }
    private var curFile: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("trip-current.json") }

    init() {
        autoStart = UserDefaults.standard.object(forKey: "trip.auto") as? Bool ?? true
        if let d = try? Data(contentsOf: file), let h = try? JSONDecoder().decode([Trip].self, from: d) { history = h }
        if let d = try? Data(contentsOf: curFile), let c = try? JSONDecoder().decode(Trip.self, from: d) {
            if Date().timeIntervalSince(c.points.last.map { Date(timeIntervalSince1970: $0.t) } ?? c.start) < 900 { current = c } else { var x = c; x.end = c.points.last.map { Date(timeIntervalSince1970: $0.t) } ?? .now; archive(x) }
        }
    }

    func startMotion() {
        guard CMMotionActivityManager.isActivityAvailable(), !Demo.on else { return }
        activity.startActivityUpdates(to: .main) { [weak self] a in
            guard let a else { return }
            MainActor.assumeIsolated { self?.motion(a) }
        }
    }

    private func motion(_ a: CMMotionActivity) {
        let car = a.automotive && a.confidence != .low
        automotive = car
        if car, current == nil, UIApplication.shared.applicationState != .active, Date().timeIntervalSince(offered) > 1800 {
            offered = .now
            let c = UNMutableNotificationContent()
            c.title = "Похоже, вы за рулём"
            c.body = "Откройте Радар, чтобы получать предупреждения о ДПС и камерах"
            c.sound = .default
            c.interruptionLevel = .timeSensitive
            c.userInfo = ["action": "trip"]
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "trip-offer", content: c, trigger: nil))
        }
    }

    func onFix(_ f: Fix, driving: Bool, street: String) {
        let fast = f.speed > 5.5
        if current == nil {
            if autoStart && driving && (fast || automotive) { begin(street: street, auto: true) }
            last = f
            return
        }
        guard var t = current else { return }
        if let l = last {
            let d = Geo.dist(l.coord, f.coord)
            let dt = f.time.timeIntervalSince(l.time)
            if d < 400, dt > 0, dt < 60, d / dt < 70 { t.distance += d }
        }
        last = f
        t.maxSpeed = max(t.maxSpeed, f.speed * 3.6)
        if t.from.isEmpty, !street.isEmpty { t.from = street }
        if !street.isEmpty { t.to = street }
        if Date().timeIntervalSince(lastPoint) > 5 {
            lastPoint = .now
            t.points.append(TripPoint(t: f.time.timeIntervalSince1970, lat: f.coord.latitude, lon: f.coord.longitude, v: f.speed * 3.6))
            if t.points.count > 4000 { t.points = stride(from: 0, to: t.points.count, by: 2).map { t.points[$0] } }
        }
        if let lim = AppModel.shared.radar.limit, f.speed * 3.6 > Double(lim + 10), t.points.last.map({ $0.v <= Double(lim + 10) }) ?? true { t.overspeed += 1 }
        current = t
        if f.speed < 1.5 { if stopSince == nil { stopSince = .now } } else { stopSince = nil }
        if let s = stopSince, Date().timeIntervalSince(s) > 300, !AppModel.shared.radar.nav, !automotive { finish(auto: true) }
        if t.points.count % 6 == 0 { saveCurrent() }
    }

    func begin(street: String = "", auto: Bool = false) {
        guard current == nil else { return }
        current = Trip(start: .now, from: street)
        stopSince = nil
        HapticEngine.shared.play(.tripStart)
        VoiceEngine.shared.say(auto ? "Поездка началась. Слежу за дорогой." : "Поехали. Радар включён.", priority: .normal)
        if let w = AppModel.shared.radar.weather { current?.weather = WeatherRoad.summary(w) }
        WeatherRoad.shared.announce(force: true)
        saveCurrent()
    }

    func finish(auto: Bool = false) {
        guard var t = current else { return }
        t.end = stopSince ?? .now
        current = nil
        stopSince = nil
        try? FileManager.default.removeItem(at: curFile)
        LiveRadar.shared.end()
        guard t.distance > 300 else { return }
        archive(t)
        HapticEngine.shared.play(.tripEnd)
        let km = String(format: "%.1f", t.distance / 1000).replacingOccurrences(of: ".", with: ",")
        VoiceEngine.shared.say("Поездка завершена. \(km) километра, предупреждений: \(t.alerts.count).", priority: .low)
        if auto, UIApplication.shared.applicationState != .active {
            let c = UNMutableNotificationContent()
            c.title = "Поездка завершена"
            c.body = "\(km) км · \(Fmt.time(t.duration)) · предупреждений: \(t.alerts.count)"
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "trip-end-\(t.id)", content: c, trigger: nil))
        }
    }

    private func archive(_ t: Trip) {
        history.insert(t, at: 0)
        if history.count > 200 { history = Array(history.prefix(200)) }
        if let d = try? JSONEncoder().encode(history) { try? d.write(to: file, options: .atomic) }
    }

    private func saveCurrent() {
        if let c = current, let d = try? JSONEncoder().encode(c) { try? d.write(to: curFile, options: .atomic) }
    }

    func logAlert(key: String, title: String, icon: String, dist: Double) {
        guard current != nil, !(current?.alerts.contains { $0.id == key } ?? false) else { return }
        current?.alerts.append(TripAlert(id: key, title: title, icon: icon, at: .now, dist: dist))
    }

    func logReport() { current?.reports += 1 }

    func delete(_ t: Trip) {
        history.removeAll { $0.id == t.id }
        if let d = try? JSONEncoder().encode(history) { try? d.write(to: file, options: .atomic) }
    }

    var totalKm: Double { history.reduce(0) { $0 + $1.distance } / 1000 }
    var totalTime: Double { history.reduce(0) { $0 + $1.duration } }
    var totalAlerts: Int { history.reduce(0) { $0 + $1.alerts.count } }
}

struct DayStat: Identifiable { let id: Date; let km: Double; let alerts: Int }

struct TripsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var tm = TripManager.shared

    private var days: [DayStat] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: .now.addingTimeInterval(-13 * 86400))
        return (0..<14).map { i in
            let d = cal.date(byAdding: .day, value: i, to: start)!
            let list = tm.history.filter { cal.isDate($0.start, inSameDayAs: d) }
            return DayStat(id: d, km: list.reduce(0) { $0 + $1.distance } / 1000, alerts: list.reduce(0) { $0 + $1.alerts.count })
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let c = tm.current {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Идёт поездка", systemImage: "car.fill").font(.headline).foregroundStyle(Color.radar)
                            HStack {
                                stat(String(format: "%.1f", c.distance / 1000), "км")
                                stat(Fmt.time(c.duration), "в пути")
                                stat("\(Int(c.avgSpeed))", "ср. км/ч")
                                stat("\(c.alerts.count)", "предупр.")
                            }
                            Button(role: .destructive) { tm.finish() } label: { Text("Завершить поездку").frame(maxWidth: .infinity) }.buttonStyle(.glass)
                        }
                    }
                } else {
                    Section {
                        Button { tm.begin() } label: { Label("Начать поездку", systemImage: "play.fill").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent)
                        Toggle("Определять поездку автоматически", isOn: $tm.autoStart)
                    } footer: { Text("Поездка начинается сама, когда iPhone понимает, что вы едете в машине (датчики движения + GPS), и заканчивается после 5 минут стоянки.") }
                }
                Section("Всего") {
                    HStack {
                        stat(String(format: "%.0f", tm.totalKm), "км")
                        stat("\(tm.history.count)", "поездок")
                        stat(Fmt.time(tm.totalTime), "в пути")
                        stat("\(tm.totalAlerts)", "предупр.")
                    }
                }
                Section("Километры за 2 недели") {
                    Chart(days) { d in
                        BarMark(x: .value("День", d.id, unit: .day), y: .value("км", d.km))
                            .foregroundStyle(Color.radar.gradient).cornerRadius(4)
                    }
                    .chartXAxis { AxisMarks(values: .stride(by: .day, count: 3)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
                    .frame(height: 170)
                    .accessibilityLabel("График пройденных километров по дням")
                }
                Section("Предупреждения по дням") {
                    Chart(days) { d in
                        LineMark(x: .value("День", d.id, unit: .day), y: .value("Предупреждения", d.alerts)).interpolationMethod(.catmullRom).foregroundStyle(.orange)
                        AreaMark(x: .value("День", d.id, unit: .day), y: .value("Предупреждения", d.alerts)).interpolationMethod(.catmullRom).foregroundStyle(.orange.opacity(0.15))
                    }
                    .frame(height: 140)
                }
                Section("История") {
                    if tm.history.isEmpty { Text("Поездок пока нет").foregroundStyle(.secondary) }
                    ForEach(tm.history) { t in
                        NavigationLink(value: t) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(t.from.isEmpty ? "Поездка" : (t.to.isEmpty || t.to == t.from ? t.from : "\(t.from) → \(t.to)")).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text("\(t.start.formatted(date: .abbreviated, time: .shortened)) · \(String(format: "%.1f", t.distance / 1000)) км · \(Fmt.time(t.duration)) · ⚠️ \(t.alerts.count)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions { Button(role: .destructive) { tm.delete(t) } label: { Label("Удалить", systemImage: "trash") } }
                    }
                }
            }
            .navigationTitle("Поездки").navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Trip.self) { TripDetail(trip: $0) }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
        }
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) { Text(v).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6); Text(l).font(.caption2).foregroundStyle(.secondary) }.frame(maxWidth: .infinity)
    }
}

struct TripDetail: View {
    let trip: Trip
    var body: some View {
        List {
            Section {
                LabeledContent("Начало", value: trip.start.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Длительность", value: Fmt.time(trip.duration))
                LabeledContent("Расстояние", value: String(format: "%.1f км", trip.distance / 1000))
                LabeledContent("Средняя скорость", value: "\(Int(trip.avgSpeed)) км/ч")
                LabeledContent("Максимальная", value: "\(Int(trip.maxSpeed)) км/ч")
                LabeledContent("Превышений", value: "\(trip.overspeed)")
                LabeledContent("Ваших отметок", value: "\(trip.reports)")
                if let w = trip.weather { LabeledContent("Погода", value: w) }
            }
            if trip.points.count > 2 {
                Section("Скорость") {
                    Chart(Array(trip.points.enumerated()), id: \.offset) { _, p in
                        LineMark(x: .value("Время", Date(timeIntervalSince1970: p.t)), y: .value("км/ч", p.v)).foregroundStyle(Color.radar)
                    }
                    .frame(height: 160)
                }
                Section("Маршрут") {
                    Map(interactionModes: [.pan, .zoom]) {
                        MapPolyline(coordinates: trip.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }).stroke(Color.radar, lineWidth: 4)
                    }
                    .frame(height: 220).listRowInsets(EdgeInsets())
                }
            }
            Section("Предупреждения") {
                if trip.alerts.isEmpty { Text("Не было").foregroundStyle(.secondary) }
                ForEach(trip.alerts) { a in
                    Label { Text("\(a.title) · \(a.at.formatted(date: .omitted, time: .shortened))") } icon: { Image(systemName: a.icon) }
                }
            }
        }
        .navigationTitle("Поездка")
    }
}
