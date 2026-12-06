import Foundation
import SwiftUI
import GameKit

struct Medal: Identifiable, Hashable {
    let id: String
    let image: String
    let title: String
    let detail: String
    let counter: String
    let goal: Int
    var gcId: String { "ru.radardps.medal." + id }
}

enum Counter: String, CaseIterable {
    case reports, confirms, navDone, km, nightDrives, avoided, cleanKm, ether, helps, days
}

@MainActor
@Observable
final class Achievements {
    static let shared = Achievements()

    static let medals: [Medal] = [
        Medal(id: "first", image: "Medal-first", title: "Первый сигнал", detail: "Поставьте первую отметку ДПС", counter: "reports", goal: 1),
        Medal(id: "hunter", image: "Medal-hunter", title: "Охотник за радарами", detail: "Отметьте 25 постов и камер", counter: "reports", goal: 25),
        Medal(id: "cartographer", image: "Medal-cartographer", title: "Картограф", detail: "Подтвердите 50 отметок других водителей", counter: "confirms", goal: 50),
        Medal(id: "finish", image: "Medal-finish", title: "Финиш", detail: "Доедьте до места по маршруту Радара", counter: "navDone", goal: 1),
        Medal(id: "detour", image: "Medal-detour", title: "Объезд", detail: "10 раз проедьте маршрутом в объезд ДПС", counter: "avoided", goal: 10),
        Medal(id: "nofines", image: "Medal-nofines", title: "Без штрафов", detail: "100 км без превышения скорости", counter: "cleanKm", goal: 100),
        Medal(id: "longhaul", image: "Medal-longhaul", title: "Дальнобой", detail: "Проедьте 1000 км с включённым Радаром", counter: "km", goal: 1000),
        Medal(id: "night", image: "Medal-night", title: "Ночной дозор", detail: "10 поездок с полуночи до 5 утра", counter: "nightDrives", goal: 10),
        Medal(id: "ether", image: "Medal-ether", title: "В эфире", detail: "Отправьте 30 сообщений в Авторацию", counter: "ether", goal: 30),
        Medal(id: "rescuer", image: "Medal-rescuer", title: "Спасатель", detail: "Помогите 5 водителям на дороге", counter: "helps", goal: 5),
        Medal(id: "champion", image: "Medal-champion", title: "Чемпион", detail: "Поставьте 200 отметок", counter: "reports", goal: 200),
        Medal(id: "legend", image: "Medal-legend", title: "Легенда Радара", detail: "Пользуйтесь Радаром 30 дней", counter: "days", goal: 30),
    ]

    static let leaderboardReports = "ru.radardps.board.reports"
    static let leaderboardKm = "ru.radardps.board.km"

    private let d = UserDefaults.standard
    var counters: [String: Double] = [:]
    var unlocked: Set<String> = []
    var gcReady = false
    var justUnlocked: Medal?
    private var lastFix: Fix?
    private var driveStart: Date?
    private var nightCounted = false
    private var reportedAt = Date.distantPast

    init() {
        counters = (d.dictionary(forKey: "ach.counters") as? [String: Double]) ?? [:]
        unlocked = Set(d.stringArray(forKey: "ach.unlocked") ?? [])
    }

    func value(_ c: String) -> Double { counters[c] ?? 0 }

    func progress(_ m: Medal) -> Double { min(1, value(m.counter) / Double(m.goal)) }

    func add(_ c: Counter, _ v: Double = 1) {
        counters[c.rawValue, default: 0] += v
        save()
        check()
    }

    func set(_ c: Counter, atLeast v: Double) {
        guard v > value(c.rawValue) else { return }
        counters[c.rawValue] = v
        save()
        check()
    }

    private func save() { d.set(counters, forKey: "ach.counters") }

    private func check() {
        for m in Self.medals where !unlocked.contains(m.id) && progress(m) >= 1 {
            unlocked.insert(m.id)
            d.set(Array(unlocked), forKey: "ach.unlocked")
            justUnlocked = m
            HapticEngine.shared.play(.ok)
            Tones.shared.chime("ok")
            AppModel.shared.show("Новая медаль: \(m.title)", icon: "medal.fill", seconds: 5)
        }
        if Date().timeIntervalSince(reportedAt) > 30 { reportedAt = .now; Task { await reportGC() } }
    }

    func trackDay() {
        let key = "ach.day." + DateFormatter.localizedString(from: .now, dateStyle: .short, timeStyle: .none)
        guard !d.bool(forKey: key) else { return }
        d.set(true, forKey: key)
        add(.days)
    }

    func trackFix(_ f: Fix, limit: Int?, driving: Bool) {
        defer { lastFix = f }
        guard driving, let l = lastFix else { driveStart = nil; nightCounted = false; return }
        let dd = Geo.dist(l.coord, f.coord)
        guard dd < 300, f.time.timeIntervalSince(l.time) < 30 else { return }
        if driveStart == nil { driveStart = .now }
        let km = dd / 1000
        counters[Counter.km.rawValue, default: 0] += km
        if let limit, f.speed * 3.6 > Double(limit + 10) { counters[Counter.cleanKm.rawValue] = 0 }
        else { counters[Counter.cleanKm.rawValue, default: 0] += km }
        let h = Calendar.current.component(.hour, from: .now)
        if !nightCounted, h < 5, let s = driveStart, Date().timeIntervalSince(s) > 600 { nightCounted = true; counters[Counter.nightDrives.rawValue, default: 0] += 1 }
        if Int(value("km") * 10) % 5 == 0 { save(); check() }
    }

    func authenticate() {
        guard !Demo.on else { return }
        GKLocalPlayer.local.authenticateHandler = { vc, err in
            Task { @MainActor in
                if let vc { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first?.present(vc, animated: true) }
                self.gcReady = GKLocalPlayer.local.isAuthenticated
                if self.gcReady { GKAccessPoint.shared.isActive = false; await self.reportGC() }
            }
        }
    }

    func reportGC() async {
        guard GKLocalPlayer.local.isAuthenticated else { return }
        let list = Self.medals.map { m -> GKAchievement in
            let a = GKAchievement(identifier: m.gcId)
            a.percentComplete = progress(m) * 100
            a.showsCompletionBanner = true
            return a
        }
        try? await GKAchievement.report(list)
        try? await GKLeaderboard.submitScore(Int(value("reports")), context: 0, player: GKLocalPlayer.local, leaderboardIDs: [Self.leaderboardReports])
        try? await GKLeaderboard.submitScore(Int(value("km")), context: 0, player: GKLocalPlayer.local, leaderboardIDs: [Self.leaderboardKm])
    }

    func syncFromProfile(_ me: Me?) {
        guard let me else { return }
        set(.reports, atLeast: Double(me.reports ?? 0))
        set(.helps, atLeast: Double(me.helps ?? 0))
    }
}

struct GameCenterSheet: UIViewControllerRepresentable {
    let state: GKGameCenterViewControllerState
    func makeUIViewController(context: Context) -> GKGameCenterViewController {
        let vc = GKGameCenterViewController(state: state)
        vc.gameCenterDelegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: GKGameCenterViewController, context: Context) {}
    func makeCoordinator() -> C { C() }
    final class C: NSObject, GKGameCenterControllerDelegate {
        func gameCenterViewControllerDidFinish(_ vc: GKGameCenterViewController) { vc.dismiss(animated: true) }
    }
}

struct MedalsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var a = Achievements.shared
    @State private var gc: GKGameCenterViewControllerState?
    @State private var detail: Medal?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        stat("\(a.unlocked.count)/\(Achievements.medals.count)", "медалей")
                        stat("\(Int(a.value("km")))", "км с Радаром")
                        stat("\(Int(a.value("reports")))", "отметок")
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 18) {
                        ForEach(Achievements.medals) { m in
                            let got = a.unlocked.contains(m.id)
                            Button { detail = m } label: {
                                VStack(spacing: 6) {
                                    Image(m.image).resizable().scaledToFit().frame(height: 96)
                                        .saturation(got ? 1 : 0).opacity(got ? 1 : 0.45)
                                        .overlay(alignment: .bottomTrailing) { if !got { Image(systemName: "lock.fill").font(.caption.bold()).padding(5).glassEffect(.regular, in: .circle) } }
                                    Text(m.title).font(.caption.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).foregroundStyle(.primary)
                                    ProgressView(value: a.progress(m)).tint(Color(rgb: 0x9BE22B))
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if a.gcReady {
                        HStack(spacing: 10) {
                            Button { gc = .achievements } label: { Label("Достижения", systemImage: "rosette").frame(maxWidth: .infinity) }.buttonStyle(.glass)
                            Button { gc = .leaderboards } label: { Label("Лидеры", systemImage: "list.number").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent)
                        }
                        .controlSize(.large)
                    } else {
                        Text("Войдите в Game Center в Настройках iPhone, чтобы медали появились в Game Center и в таблице лидеров.")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Медали").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
            .sheet(item: $detail) { m in
                VStack(spacing: 14) {
                    Image(m.image).resizable().scaledToFit().frame(height: 200).saturation(a.unlocked.contains(m.id) ? 1 : 0)
                    Text(m.title).font(.title2.bold())
                    Text(m.detail).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    ProgressView(value: a.progress(m)).tint(Color(rgb: 0x9BE22B))
                    Text("\(min(Int(a.value(m.counter)), m.goal)) из \(m.goal)").font(.headline.monospacedDigit())
                }
                .padding(28)
                .presentationDetents([.medium])
            }
            .fullScreenCover(item: Binding(get: { gc.map { GCBox(state: $0) } }, set: { gc = $0?.state })) { b in GameCenterSheet(state: b.state).ignoresSafeArea() }
        }
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) { Text(v).font(.title3.bold()); Text(l).font(.caption).foregroundStyle(.secondary) }
            .frame(maxWidth: .infinity).padding(.vertical, 12).background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18))
    }
}

struct GCBox: Identifiable { let state: GKGameCenterViewControllerState; var id: Int { state.rawValue } }
