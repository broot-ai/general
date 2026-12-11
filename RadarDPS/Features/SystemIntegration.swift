import Foundation
import AppIntents
import BackgroundTasks
import WidgetKit
import UIKit

struct RadarFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Радар ДПС за рулём"
    static let description: IntentDescription? = IntentDescription("Во время фокуса «Вождение» Радар присылает только предупреждения о ДПС, камерах и просьбах о помощи, а чаты приходят без звука")

    @Parameter(title: "Тихие чаты", default: true) var quietChats: Bool
    @Parameter(title: "Предупреждения о ДПС", default: true) var alerts: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "Радар за рулём", subtitle: LocalizedStringResource(stringLiteral: [quietChats ? "чаты без звука" : nil, alerts ? "предупреждения вкл." : "предупреждения выкл."].compactMap { $0 }.joined(separator: ", ")))
    }

    func perform() async throws -> some IntentResult {
        SharedStore.focusQuiet = quietChats
        SharedStore.alertsOn = alerts
        await MainActor.run { NotificationCenter.default.post(name: .radarIntent, object: "focus") }
        return .result()
    }
}

@MainActor
enum BackgroundRefresh {
    static let id = "ru.radardps.app.refresh"

    nonisolated static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
            guard let t = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            let work = Task { @MainActor in
                await run()
                t.setTaskCompleted(success: true)
            }
            t.expirationHandler = { work.cancel() }
        }
    }

    static func schedule() {
        let r = BGAppRefreshTaskRequest(identifier: id)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    static func run() async {
        schedule()
        let m = AppModel.shared
        guard m.phase == .ready || API.shared.token != nil else { return }
        await m.radar.loadReports(force: true)
        if let f = LocationService.shared.fix { IOSPush.position(f, force: true) }
        LiveRadar.shared.refreshSnapshot(m.radar)
        await m.help.load()
        await m.chats.loadRooms()
        BackgroundGeo.shared.rebuild(force: true)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
