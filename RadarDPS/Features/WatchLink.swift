import Foundation
import WatchConnectivity

@MainActor
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    private var lastSent = Date.distantPast
    private var lastAlert: String?

    func activate() {
        guard WCSession.isSupported(), !Demo.on else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private var ready: Bool { WCSession.isSupported() && WCSession.default.activationState == .activated && WCSession.default.isPaired && WCSession.default.isWatchAppInstalled }

    func sync(_ r: RadarStore) {
        guard ready, Date().timeIntervalSince(lastSent) > 8 else { return }
        lastSent = .now
        let snap = SharedStore.snapshot
        var ctx: [String: Any] = ["count": snap.count, "speed": snap.speed, "street": snap.street, "alertsOn": SharedStore.alertsOn, "voice": AppSettings.shared.voice,
                                  "trip": TripManager.shared.current != nil, "km": (TripManager.shared.current?.distance ?? 0) / 1000, "at": Date().timeIntervalSince1970]
        if let l = snap.limit { ctx["limit"] = l }
        if let a = r.alert { ctx["alert"] = a.title; ctx["dist"] = a.dist; ctx["icon"] = a.icon }
        else if let f = snap.items.first { ctx["near"] = f.title; ctx["dist"] = f.dist; ctx["icon"] = f.icon }
        try? WCSession.default.updateApplicationContext(ctx)
    }

    func urgent(key: String, title: String, dist: Double, icon: String, close: Bool) {
        guard ready, WCSession.default.isReachable, lastAlert != key else { return }
        lastAlert = key
        WCSession.default.sendMessage(["type": "alert", "title": title, "dist": dist, "icon": icon, "close": close], replyHandler: nil)
    }

    nonisolated func session(_ s: WCSession, activationDidCompleteWith st: WCSessionActivationState, error: Error?) {}
    nonisolated func sessionDidBecomeInactive(_ s: WCSession) {}
    nonisolated func sessionDidDeactivate(_ s: WCSession) { s.activate() }

    nonisolated func session(_ s: WCSession, didReceiveMessage m: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let action = m["action"] as? String ?? ""
        let value = m["value"] as? Bool
        Task { @MainActor in
            let app = AppModel.shared
            switch action {
            case "dps", "accident", "camera": await app.radar.report(type: action)
            case "alerts": SharedStore.alertsOn = value ?? !SharedStore.alertsOn
            case "voice": AppSettings.shared.voice = value ?? !AppSettings.shared.voice
            case "trip": if TripManager.shared.current == nil { TripManager.shared.begin() } else { TripManager.shared.finish() }
            default: break
            }
            self.lastSent = .distantPast
            self.sync(app.radar)
        }
        replyHandler(["ok": true])
    }
}
