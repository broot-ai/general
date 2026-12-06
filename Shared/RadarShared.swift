import Foundation
import SwiftUI
import ActivityKit
import AppIntents
import WidgetKit

enum SharedStore {
    static let group = "group.ru.radardps.app"
    static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    static var alertsOn: Bool {
        get { defaults.object(forKey: "alertsOn") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "alertsOn") }
    }

    static var voiceOn: Bool {
        get { defaults.object(forKey: "voiceOn") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "voiceOn") }
    }

    static var focusQuiet: Bool {
        get { defaults.bool(forKey: "focusQuiet") }
        set { defaults.set(newValue, forKey: "focusQuiet") }
    }

    static var pendingAction: String? {
        get { defaults.string(forKey: "pendingAction") }
        set { defaults.set(newValue, forKey: "pendingAction") }
    }

    struct Item: Codable, Hashable {
        var title: String
        var icon: String
        var color: UInt32
        var dist: Double
    }

    struct Snapshot: Codable, Hashable {
        var active: Bool
        var driving: Bool
        var count: Int
        var street: String
        var speed: Int
        var limit: Int?
        var items: [Item]
        var updated: Date
        var tripKm: Double? = nil
        var tripMin: Double? = nil
        var tripAlerts: Int? = nil
        var weather: String? = nil
        var warning: String? = nil

        static let empty = Snapshot(active: false, driving: false, count: 0, street: "", speed: 0, limit: nil, items: [], updated: .distantPast)
        static let sample = Snapshot(active: true, driving: true, count: 7, street: "проспект Ленина", speed: 58, limit: 60,
                                     items: [Item(title: "ДПС", icon: "light.beacon.max.fill", color: 0xFF3B30, dist: 820),
                                             Item(title: "Камера", icon: "camera.fill", color: 0x007AFF, dist: 1900),
                                             Item(title: "ДТП", icon: "car.side.rear.and.collision.and.car.side.front", color: 0xAF52DE, dist: 3400)],
                                     updated: .now, tripKm: 12.4, tripMin: 18, tripAlerts: 3, weather: "−14°, снег", warning: "Снег: скользкая дорога")
    }

    static var snapshot: Snapshot {
        get {
            guard let d = defaults.data(forKey: "snapshot"), let s = try? JSONDecoder().decode(Snapshot.self, from: d) else { return .empty }
            return s
        }
        set { if let d = try? JSONEncoder().encode(newValue) { defaults.set(d, forKey: "snapshot") } }
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255, opacity: 1)
    }
}

func distText(_ m: Double) -> String {
    m < 1000 ? "\(max(10, Int((m / 10).rounded()) * 10)) м" : String(format: "%.1f км", m / 1000).replacingOccurrences(of: ".", with: ",")
}

struct RadarActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var mode: String
        var title: String
        var subtitle: String
        var icon: String
        var color: UInt32
        var distance: Double
        var speed: Int
        var limit: Int?
        var street: String
        var count: Int
        var urgent: Bool
        var eta: Date?
        var heading: String? = nil
        var voice: Bool? = nil
        var trip: String? = nil
    }
    var started: Date
}

extension Notification.Name {
    static let radarIntent = Notification.Name("radar.intent")
}

struct OpenRadarIntent: AppIntent {
    static let title: LocalizedStringResource = "Открыть Радар"
    static let description = IntentDescription("Открывает карту Радара ДПС")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult {
        SharedStore.pendingAction = "open"
        return .result()
    }
}

struct ReportDPSIntent: AppIntent {
    static let title: LocalizedStringResource = "Отметить ДПС"
    static let description = IntentDescription("Ставит отметку ДПС там, где вы сейчас находитесь")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult & ProvidesDialog {
        SharedStore.pendingAction = "dps"
        await MainActor.run { NotificationCenter.default.post(name: .radarIntent, object: "dps") }
        return .result(dialog: "Отмечаю ДПС рядом с вами")
    }
}

struct ToggleAlertsIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Оповещения Радара"
    static let description = IntentDescription("Включает или выключает предупреждения о ДПС и камерах")
    @Parameter(title: "Включены") var value: Bool
    init() {}
    init(_ v: Bool) { value = v }
    func perform() async throws -> some IntentResult & ProvidesDialog {
        SharedStore.alertsOn = value
        ControlCenter.shared.reloadAllControls()
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: value ? "Оповещения Радара включены" : "Оповещения Радара выключены")
    }
}

struct EnableAlertsIntent: AppIntent {
    static let title: LocalizedStringResource = "Включить Радар"
    static let description = IntentDescription("Включает предупреждения и открывает Радар")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult & ProvidesDialog {
        SharedStore.alertsOn = true
        SharedStore.pendingAction = "open"
        ControlCenter.shared.reloadAllControls()
        return .result(dialog: "Радар включён. Хорошей дороги!")
    }
}

struct DisableAlertsIntent: AppIntent {
    static let title: LocalizedStringResource = "Выключить оповещения Радара"
    func perform() async throws -> some IntentResult & ProvidesDialog {
        SharedStore.alertsOn = false
        ControlCenter.shared.reloadAllControls()
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "Оповещения выключены")
    }
}

struct NearestAlertsIntent: AppIntent {
    static let title: LocalizedStringResource = "Что впереди на дороге"
    static let description = IntentDescription("Рассказывает о ближайших постах ДПС, камерах и происшествиях")
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let s = SharedStore.snapshot
        let text: String
        if Date().timeIntervalSince(s.updated) > 1800 {
            text = "Нет свежих данных. Откройте Радар, чтобы обновить карту."
        } else if s.items.isEmpty {
            text = "Рядом всё чисто. Отметок поблизости нет."
        } else {
            let list = s.items.prefix(3).map { "\($0.title) — \(distText($0.dist))" }.joined(separator: ", ")
            text = "Рядом отметок: \(s.count). Ближайшие: \(list)."
        }
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
    }
}

private func runInApp(_ action: String) async {
    SharedStore.pendingAction = action
    await MainActor.run { NotificationCenter.default.post(name: .radarIntent, object: action) }
}

struct StartTripIntent: AppIntent {
    static let title: LocalizedStringResource = "Начать поездку"
    static let description = IntentDescription("Запускает поездку: Радар следит за дорогой и предупреждает о ДПС")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult & ProvidesDialog {
        SharedStore.alertsOn = true
        await runInApp("trip-start")
        return .result(dialog: "Поездка началась. Хорошей дороги!")
    }
}

struct EndTripIntent: AppIntent {
    static let title: LocalizedStringResource = "Завершить поездку"
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await runInApp("trip-end")
        return .result(dialog: "Поездка завершена")
    }
}

struct ReportAccidentIntent: AppIntent {
    static let title: LocalizedStringResource = "Сообщить об аварии"
    static let description = IntentDescription("Ставит отметку ДТП в вашей точке")
    static let openAppWhenRun = true
    func perform() async throws -> some IntentResult & ProvidesDialog {
        await runInApp("accident")
        return .result(dialog: "Отмечаю ДТП рядом с вами")
    }
}

struct VoiceAlertsIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Голосовые предупреждения"
    @Parameter(title: "Включены") var value: Bool
    init() {}
    init(_ v: Bool) { value = v }
    func perform() async throws -> some IntentResult & ProvidesDialog {
        SharedStore.voiceOn = value
        await runInApp(value ? "voice-on" : "voice-off")
        ControlCenter.shared.reloadAllControls()
        return .result(dialog: value ? "Голос Милены включён" : "Голос выключен")
    }
}
