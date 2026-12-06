import Foundation
import CoreLocation
import UIKit
import UserNotifications

@MainActor
final class BackgroundGeo: NSObject, CLLocationManagerDelegate {
    static let shared = BackgroundGeo()
    private let mgr = CLLocationManager()
    private var monitored: [String: Report] = [:]
    private var lastRebuild = Date.distantPast
    private var rebuildPos: CLLocationCoordinate2D?
    private var inBackground = false
    private var lowPower = false

    override init() {
        super.init()
        mgr.delegate = self
    }

    func observe() {
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { BackgroundGeo.shared.enterBackground() }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { BackgroundGeo.shared.enterForeground() }
        }
    }

    private var authorizedAlways: Bool { mgr.authorizationStatus == .authorizedAlways }

    func enterBackground() {
        inBackground = true
        guard AppSettings.shared.background else { return }
        if authorizedAlways { mgr.startMonitoringSignificantLocationChanges() }
        rebuild(force: true)
        tune(speed: LocationService.shared.fix?.speed ?? 0, driving: LocationService.shared.driving, nav: AppModel.shared.radar.nav)
    }

    func enterForeground() {
        inBackground = false
        lowPower = false
        mgr.stopMonitoringSignificantLocationChanges()
        LocationService.shared.setPower(low: false)
    }

    func onFix(_ f: Fix, driving: Bool, nav: Bool) {
        tune(speed: f.speed, driving: driving, nav: nav)
        if rebuildPos == nil || Geo.dist(rebuildPos!, f.coord) > 3000 || Date().timeIntervalSince(lastRebuild) > 600 { rebuild(force: false) }
    }

    private func tune(speed: Double, driving: Bool, nav: Bool) {
        guard inBackground, AppSettings.shared.background else { return }
        let low = !driving && !nav && speed < 2
        if low != lowPower {
            lowPower = low
            LocationService.shared.setPower(low: low)
        }
    }

    func rebuild(force: Bool) {
        guard authorizedAlways, CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        guard let here = LocationService.shared.fix?.coord else { return }
        if !force, Date().timeIntervalSince(lastRebuild) < 60 { return }
        lastRebuild = .now
        rebuildPos = here
        let r = AppModel.shared.radar
        let candidates = r.reports.filter { ["dps", "post", "camera", "accident"].contains($0.type) }
            .sorted { Geo.dist(here, $0.coord) < Geo.dist(here, $1.coord) }
            .prefix(18)
        let wanted = Dictionary(uniqueKeysWithValues: candidates.map { ("r\($0.id)", $0) })
        for region in mgr.monitoredRegions where region.identifier.hasPrefix("r") && wanted[region.identifier] == nil {
            mgr.stopMonitoring(for: region)
        }
        let radius = min(mgr.maximumRegionMonitoringDistance, Double(max(300, min(1000, AppSettings.shared.alertDist))))
        for (id, rep) in wanted where !mgr.monitoredRegions.contains(where: { $0.identifier == id }) {
            let reg = CLCircularRegion(center: rep.coord, radius: radius, identifier: id)
            reg.notifyOnEntry = true
            reg.notifyOnExit = false
            mgr.startMonitoring(for: reg)
        }
        monitored = wanted
    }

    nonisolated func locationManager(_ m: CLLocationManager, didEnterRegion region: CLRegion) {
        let id = region.identifier
        Task { @MainActor in self.entered(id) }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        Task { @MainActor in if self.inBackground { self.rebuild(force: false) } }
    }

    nonisolated func locationManager(_ m: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {}

    private func entered(_ id: String) {
        guard SharedStore.alertsOn, UIApplication.shared.applicationState != .active else { return }
        guard let rep = monitored[id] ?? AppModel.shared.radar.reports.first(where: { "r\($0.id)" == id }) else { return }
        if LocationService.shared.driving, AppModel.shared.radar.alert != nil { return }
        let c = UNMutableNotificationContent()
        c.title = "⚠️ \(rep.kind.name) рядом"
        c.body = [rep.addr, "в радиусе \(Fmt.radius(AppSettings.shared.alertDist))"].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        c.sound = .defaultCritical
        c.interruptionLevel = .timeSensitive
        c.categoryIdentifier = "RADAR_ALERT"
        c.threadIdentifier = "alerts"
        c.userInfo = ["report": rep.id]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "geo-\(id)-\(Int(Date().timeIntervalSince1970 / 600))", content: c, trigger: nil))
        HapticEngine.shared.play(.near)
        VoiceEngine.shared.say("\(rep.kind.name) рядом", priority: .high)
        LiveRadar.shared.urgent(key: id, title: "\(rep.kind.name) рядом", body: rep.addr ?? "")
    }
}
