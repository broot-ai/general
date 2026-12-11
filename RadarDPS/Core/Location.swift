import Foundation
import CoreLocation
import CoreMotion
import UIKit

struct Fix: Equatable {
    var coord: CLLocationCoordinate2D
    var speed: Double
    var course: Double
    var acc: Double
    var time: Date
    static func == (a: Fix, b: Fix) -> Bool { a.coord.latitude == b.coord.latitude && a.coord.longitude == b.coord.longitude && a.time == b.time }
}

@MainActor
@Observable
final class LocationService: NSObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    private let mgr = CLLocationManager()
    private let motion = CMMotionManager()
    private(set) var fix: Fix?
    private(set) var heading: Double = 0
    private(set) var compassHeading: Double?
    private(set) var authorized = false
    private(set) var denied = false
    private(set) var driving = false
    private var fastSince: Date?
    private var slowSince: Date?
    private var last: Fix?
    var onFix: ((Fix) -> Void)?
    var onShake: (() -> Void)?
    private var shakeAt = Date.distantPast

    override init() {
        super.init()
        mgr.delegate = self
        mgr.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        mgr.activityType = .automotiveNavigation
        mgr.distanceFilter = kCLDistanceFilterNone
        mgr.headingFilter = 3
        mgr.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        if Demo.on { Demo.feedLocation(self); return }
        switch mgr.authorizationStatus {
        case .notDetermined: mgr.requestWhenInUseAuthorization()
        case .denied, .restricted: denied = true
        default: begin()
        }
    }

    func requestAlways() { mgr.requestAlwaysAuthorization() }

    func setPower(low: Bool) {
        if low {
            mgr.desiredAccuracy = kCLLocationAccuracyHundredMeters
            mgr.distanceFilter = 80
            mgr.pausesLocationUpdatesAutomatically = true
        } else {
            mgr.desiredAccuracy = kCLLocationAccuracyBestForNavigation
            mgr.distanceFilter = kCLDistanceFilterNone
            mgr.pausesLocationUpdatesAutomatically = false
        }
    }

    private func begin() {
        authorized = true
        denied = false
        applyBackground()
        if fix == nil, let l = mgr.location, Date().timeIntervalSince(l.timestamp) < 600 { ingest(l) }
        mgr.startUpdatingLocation()
        mgr.requestLocation()
        if CLLocationManager.headingAvailable() { mgr.startUpdatingHeading() }
        startShake()
    }

    func applyBackground() {
        let bg = AppSettings.shared.background
        if Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") != nil {
            mgr.allowsBackgroundLocationUpdates = bg
            mgr.showsBackgroundLocationIndicator = bg
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let st = m.authorizationStatus
        Task { @MainActor in
            switch st {
            case .authorizedAlways, .authorizedWhenInUse: self.begin()
            case .denied, .restricted: self.denied = true; self.authorized = false
            default: break
            }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let l = locs.last else { return }
        Task { @MainActor in self.ingest(l) }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateHeading h: CLHeading) {
        let v = h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading
        Task { @MainActor in self.compassHeading = v }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        let code = (error as? CLError)?.code
        Task { @MainActor in
            if code == .denied { self.denied = true; self.authorized = false }
            else if self.authorized { self.mgr.startUpdatingLocation() }
        }
    }

    func current(timeout: Double = 10) async -> Fix? {
        if let fix { return fix }
        if Demo.on { return fix }
        switch mgr.authorizationStatus {
        case .denied, .restricted:
            denied = true
            AppModel.shared.show("Нет доступа к геопозиции", icon: "location.slash", actions: [Toast.Action(label: "Настройки") { openURL(UIApplication.openSettingsURLString) }], seconds: 6)
            return nil
        case .notDetermined:
            mgr.requestWhenInUseAuthorization()
        default:
            mgr.startUpdatingLocation()
            mgr.requestLocation()
        }
        let start = Date()
        while Date().timeIntervalSince(start) < timeout {
            if let fix { return fix }
            try? await Task.sleep(for: .milliseconds(250))
        }
        if let l = mgr.location {
            return Fix(coord: l.coordinate, speed: max(0, l.speed), course: max(0, l.course), acc: l.horizontalAccuracy, time: l.timestamp)
        }
        AppModel.shared.show("Не удалось определить место. Выйдите под открытое небо или проверьте, включена ли геолокация", icon: "location.slash", seconds: 6)
        return nil
    }

    func inject(_ coord: CLLocationCoordinate2D, speed: Double, course: Double) {
        let l = CLLocation(coordinate: coord, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5, course: course, speed: speed, timestamp: Date())
        ingest(l)
    }

    private func ingest(_ l: CLLocation) {
        guard l.horizontalAccuracy >= 0, l.horizontalAccuracy < (last == nil ? 3000 : 300) else { return }
        var speed = l.speed >= 0 && l.speed < 70 ? l.speed : -1
        if let last {
            let dt = l.timestamp.timeIntervalSince(last.time)
            if dt <= 0.2 { return }
            let dd = Geo.dist(last.coord, l.coordinate)
            if speed < 0 { speed = dt >= 0.8 && dd / dt < 70 && l.horizontalAccuracy < 80 ? dd / dt : last.speed * 0.8 }
            speed = min(70, last.speed * 0.35 + speed * 0.65)
            if dd / dt > 90 && l.horizontalAccuracy > 30 { return }
        } else if speed < 0 { speed = 0 }
        var course = l.course >= 0 && speed > 1.5 ? l.course : (last?.course ?? 0)
        if speed <= 1.5, let last, Geo.dist(last.coord, l.coordinate) > 8, speed > 0.8 { course = Geo.bearing(last.coord, l.coordinate) }
        let f = Fix(coord: l.coordinate, speed: max(0, speed), course: course, acc: l.horizontalAccuracy, time: l.timestamp)
        last = f
        fix = f
        heading = speed > 1.5 ? course : (AppSettings.shared.compass ? (compassHeading ?? course) : course)
        updateDriving(speed)
        onFix?(f)
    }

    private func updateDriving(_ sp: Double) {
        let n = Date()
        if sp > 5.5 {
            slowSince = nil
            if fastSince == nil { fastSince = n }
            if !driving, let f = fastSince, n.timeIntervalSince(f) > 3 { driving = true }
        } else if sp < 1.5 {
            fastSince = nil
            if slowSince == nil { slowSince = n }
            if driving, let s = slowSince, n.timeIntervalSince(s) > 20 { driving = false }
        } else { fastSince = nil; slowSince = nil }
    }

    private func startShake() {
        guard motion.isAccelerometerAvailable, !motion.isAccelerometerActive else { return }
        motion.accelerometerUpdateInterval = 0.08
        motion.startAccelerometerUpdates(to: .main) { [weak self] d, _ in
            guard let a = d?.acceleration else { return }
            let g = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
            guard g > 2.6 else { return }
            MainActor.assumeIsolated {
                guard let self, AppSettings.shared.shake, Date().timeIntervalSince(self.shakeAt) > 6 else { return }
                self.shakeAt = Date()
                self.onShake?()
            }
        }
    }
}
