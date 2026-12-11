import Foundation
import SwiftUI
import CoreLocation
import MapKit

struct AlertBanner: Equatable {
    var key: String
    var title: String
    var sub: String
    var icon: String
    var color: Color
    var cam: Bool
    var dist: Double
}

struct PreparedRoute {
    var data: RouteData
    var coords: [CLLocationCoordinate2D]
    var cum: [Double]
    var total: Double
    var progress: Double = 0
    var hint: Int?
    var hits: [Int] { data.hits ?? [] }

    init(_ d: RouteData) {
        data = d
        coords = d.points.compactMap { $0.count >= 2 ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil }
        var c: [Double] = [0]
        for i in 1..<max(1, coords.count) { c.append(c[i - 1] + Geo.dist(coords[i - 1], coords[i])) }
        cum = c
        total = c.last ?? d.len
        if total <= 0 { total = d.len }
    }

    struct Proj { var d: Double; var idx: Int; var t: Double; var offset: Double; var bearing: Double; var coord: CLLocationCoordinate2D }

    func project(_ p: CLLocationCoordinate2D, hint: Int?) -> Proj? {
        let n = coords.count
        guard n >= 2 else { return nil }
        let kx = 111_320 * cos(p.latitude * .pi / 180), ky = 110_540.0
        var i0 = 0, i1 = n - 1
        if let hint { i0 = max(0, hint - 10); i1 = min(n - 1, hint + 400) }
        var best: (d: Double, i: Int, t: Double)?
        if i0 < i1 {
            for i in i0..<i1 {
                let ax = (coords[i].longitude - p.longitude) * kx, ay = (coords[i].latitude - p.latitude) * ky
                let bx = (coords[i + 1].longitude - p.longitude) * kx, by = (coords[i + 1].latitude - p.latitude) * ky
                let dx = bx - ax, dy = by - ay, L2 = dx * dx + dy * dy
                let t = L2 > 0 ? max(0, min(1, -(ax * dx + ay * dy) / L2)) : 0
                let d = hypot(ax + dx * t, ay + dy * t)
                if best == nil || d < best!.d { best = (d, i, t) }
            }
        }
        if hint != nil && (best == nil || best!.d > 60) { return project(p, hint: nil) }
        guard let b = best else { return nil }
        let a = coords[b.i], c = coords[b.i + 1]
        let coord = CLLocationCoordinate2D(latitude: a.latitude + (c.latitude - a.latitude) * b.t, longitude: a.longitude + (c.longitude - a.longitude) * b.t)
        return Proj(d: b.d, idx: b.i, t: b.t, offset: cum[b.i] + (cum[b.i + 1] - cum[b.i]) * b.t, bearing: Geo.bearing(a, c), coord: coord)
    }
}

struct PointCard: Equatable {
    var item: SearchItem
    var addr: String?
    var cross: String?
    var car: Double?
    var walk: Double?
    var etaDone = false
}

@MainActor
@Observable
final class RadarStore {
    let loc = LocationService.shared
    let settings = AppSettings.shared

    var reports: [Report] = []
    var cams: [Cam] = []
    var incidents: [Incident] = []
    var alert: AlertBanner?
    var selected: Report?
    var street = ""
    var limit: Int?
    var flow: FlowResp?
    var weather: WeatherResp?
    var rangePolygon: [CLLocationCoordinate2D] = []

    var follow = true
    var recenterTick = 0
    var pickMode = false
    var pickCallback: ((CLLocationCoordinate2D) -> Void)?
    var pickCenter: CLLocationCoordinate2D?
    var mapCenter: CLLocationCoordinate2D?
    var visible: MKCoordinateRegion?

    var point: PointCard?
    var dest: SearchItem?
    var routeMode = "car"
    var route: PreparedRoute?
    var alts: [PreparedRoute] = []
    var routeInfo: RouteResp?
    var routeBusy = false
    var routeError: String?
    var nav = false
    var navNext: RouteInstr?
    var navNextDist: Double = 0
    var hud = false
    var showTypes = false
    var showSearch = false
    var showLayers = false
    var pendingQuery: String?

    private var alerted: [String: (v: Double, close: Bool, at: Date)] = [:]
    private var passAsk = Set<String>()
    private var minD: [String: Double] = [:]
    private var offsets: [String: Double] = [:]
    private var spoke = Set<String>()
    private var offCount = 0
    private var lastReroute = Date.distantPast
    private var loadTask: Task<Void, Never>?
    private var lastLoad = Date.distantPast
    private var revAt = Date.distantPast
    private var revPos: CLLocationCoordinate2D?
    private var flowAt = Date.distantPast
    private var posAt = Date.distantPast
    private var camAt = Date.distantPast
    private var camPos: CLLocationCoordinate2D?
    private var wxAt = Date.distantPast
    private var alertHide: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    var lastBBox = ""

    var cur: Fix? { loc.fix }
    var here: CLLocationCoordinate2D? { loc.fix?.coord ?? mapCenter }

    func start() {
        loc.onFix = { [weak self] f in self?.onFix(f) }
        loc.onShake = { [weak self] in self?.shakeReport() }
        timer?.cancel()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                await self?.loadReports(force: true)
            }
        }
    }

    func stop() { timer?.cancel() }

    private func onFix(_ f: Fix) {
        checkAlerts()
        if route != nil { updateRouteProgress(f) }
        let n = Date()
        if n.timeIntervalSince(revAt) > 8, revPos == nil || Geo.dist(revPos!, f.coord) > 60 || n.timeIntervalSince(revAt) > 30 {
            revAt = n; revPos = f.coord
            Task { await reverseHere(f) }
        }
        if f.speed > 4, n.timeIntervalSince(flowAt) > 45 { flowAt = n; Task { await loadFlow(f) } }
        if n.timeIntervalSince(posAt) > 60 { posAt = n; Task { let _: OK? = try? await API.shared.post("/api/me/pos", ["lat": f.coord.latitude, "lon": f.coord.longitude]) } }
        if settings.osmCams, camPos == nil || Geo.dist(camPos!, f.coord) > 6000 || n.timeIntervalSince(camAt) > 600 { camAt = n; camPos = f.coord; Task { await loadCams(f.coord) } }
        if n.timeIntervalSince(wxAt) > 900 { wxAt = n; Task { await loadWeather(f.coord); if loc.driving { WeatherRoad.shared.announce() } } }
        if n.timeIntervalSince(lastLoad) > 25, visible == nil { Task { await loadReports(force: true) } }
        AppModel.shared.near.tick()
        LiveRadar.shared.tick(self)
        TripManager.shared.onFix(f, driving: loc.driving || nav, street: street)
        WatchLink.shared.sync(self)
        IOSPush.position(f)
        BackgroundGeo.shared.onFix(f, driving: loc.driving, nav: nav)
        Achievements.shared.trackFix(f, limit: limit, driving: loc.driving || nav)
    }

    func setVisible(_ r: MKCoordinateRegion) {
        visible = r
        mapCenter = r.center
        if pickMode { pickCenter = r.center }
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            await self?.loadReports(force: false)
        }
    }

    func loadReports(force: Bool) async {
        let r: MKCoordinateRegion
        if let v = visible { r = v }
        else if let c = cur?.coord { r = MKCoordinateRegion(center: c, latitudinalMeters: 20000, longitudinalMeters: 20000) }
        else { return }
        let pad = 1.4
        let w = r.center.longitude - r.span.longitudeDelta * pad / 2, e = r.center.longitude + r.span.longitudeDelta * pad / 2
        var s = r.center.latitude - r.span.latitudeDelta * pad / 2, n = r.center.latitude + r.span.latitudeDelta * pad / 2
        if let c = cur?.coord { s = min(s, c.latitude - 0.05); n = max(n, c.latitude + 0.05) }
        let key = [w, s, e, n].map { String(format: "%.3f", $0) }.joined(separator: ",")
        if !force && key == lastBBox && Date().timeIntervalSince(lastLoad) < 20 { return }
        lastBBox = key
        lastLoad = Date()
        guard let resp: ReportsResp = try? await API.shared.get("/api/reports", ["bbox": key]) else { return }
        withAnimation(.snappy) { reports = resp.reports }
        if let s = selected, let upd = resp.reports.first(where: { $0.id == s.id }) { selected = upd }
        computeOffsets()
        checkAlerts()
    }

    func loadCams(_ c: CLLocationCoordinate2D) async {
        guard settings.osmCams else { cams = []; return }
        if let r: CamsResp = try? await API.shared.get("/api/cams", ["lat": String(format: "%.4f", c.latitude), "lon": String(format: "%.4f", c.longitude)]) { cams = r.cams }
    }

    func loadWeather(_ c: CLLocationCoordinate2D) async {
        if let w: WeatherResp = try? await API.shared.get("/api/weather", ["lat": String(format: "%.3f", c.latitude), "lon": String(format: "%.3f", c.longitude)]), w.t != nil { weather = w }
    }

    private func reverseHere(_ f: Fix) async {
        guard let r: ReverseResp = try? await API.shared.get("/api/reverse", ["lat": String(format: "%.6f", f.coord.latitude), "lon": String(format: "%.6f", f.coord.longitude), "h": f.speed > 2 ? String(Int(f.course)) : nil]) else { return }
        street = r.street ?? r.addr ?? ""
        AppModel.shared.near.road = street
        if let l = r.limit { limit = l }
    }

    private func loadFlow(_ f: Fix) async {
        flow = try? await API.shared.get("/api/flow", ["lat": String(format: "%.5f", f.coord.latitude), "lon": String(format: "%.5f", f.coord.longitude)])
    }


    func report(type: String, at coord: CLLocationCoordinate2D? = nil) async {
        var here = coord ?? cur?.coord
        if here == nil { here = await loc.current()?.coord }
        guard let c = here ?? mapCenter else { return }
        Haptic.medium()
        var body: [String: Any] = ["type": type, "lat": c.latitude, "lon": c.longitude]
        if coord == nil, let f = cur, f.speed > 2 { body["heading"] = f.course }
        do {
            let r: ReportResp = try await API.shared.post("/api/reports", body)
            Haptic.ok()
            HapticEngine.shared.play(.report)
            Achievements.shared.add(.reports)
            TripManager.shared.logReport()
            Tones.shared.chime("ok")
            let t = ReportType.of(type)
            AppModel.shared.show(r.merged == true ? "Подтвердили отметку рядом: \(t.name)" : "\(t.name) — отмечено. Спасибо!", icon: "checkmark.circle.fill")
            await loadReports(force: true)
        } catch {
            Haptic.err()
            AppModel.shared.show(error.localizedDescription, icon: "exclamationmark.triangle")
        }
    }

    func shakeReport() {
        guard AppModel.shared.phase == .ready else { return }
        Haptic.heavy()
        AppModel.shared.show("Встряхнули — отметить ДПС здесь?", icon: "iphone.radiowaves.left.and.right", actions: [
            Toast.Action(label: "Отметить") { Task { await self.report(type: "dps") } }
        ], seconds: 6)
        Speech.shared.say("Отметить ДПС?")
    }

    func vote(_ id: Int, _ v: Int) async {
        do {
            let r: ReportResp = try await API.shared.post("/api/reports/\(id)/vote", ["v": v])
            Haptic.ok()
            if let rep = r.report {
                if let i = reports.firstIndex(where: { $0.id == id }) { reports[i] = rep }
                if selected?.id == id { selected = rep }
                if rep.active == 0 { reports.removeAll { $0.id == id }; if selected?.id == id { selected = nil } }
            }
            AppModel.shared.show(v > 0 ? "Спасибо! Отметка подтверждена" : "Спасибо! Учтём, что уехали")
            Achievements.shared.add(.confirms)
        } catch { AppModel.shared.show(error.localizedDescription) }
    }

    func remove(_ id: Int) async {
        do {
            let _: OK = try await API.shared.delete("/api/reports/\(id)")
            reports.removeAll { $0.id == id }
            selected = nil
            Haptic.ok()
            AppModel.shared.show("Отметка удалена")
        } catch { AppModel.shared.show(error.localizedDescription) }
    }

    func focusReport(_ id: Int) async {
        if let r = reports.first(where: { $0.id == id }) { selected = r; follow = false; mapCenter = r.coord; recenterTo(r.coord); return }
        struct One: Decodable { let report: Report }
        if let o: One = try? await API.shared.get("/api/reports/\(id)") { selected = o.report; follow = false; recenterTo(o.report.coord) }
    }

    var focusTarget: CLLocationCoordinate2D?
    func recenterTo(_ c: CLLocationCoordinate2D) { follow = false; focusTarget = c; recenterTick += 1 }
    func recenter() { follow = true; focusTarget = nil; recenterTick += 1 }


    private func thresholds() -> [Double] {
        let sp = cur?.speed ?? 0
        let a = max(Double(settings.alertDist), min(2000, (sp * 28 / 50).rounded() * 50))
        let b = max(400, min(900, (sp * 13 / 50).rounded() * 50))
        var t = [a]
        if b < a - 150 { t.append(b) }
        t.append(max(150, min(300, (sp * 5).rounded())))
        return t
    }

    private struct Cand { var key: String; var coord: CLLocationCoordinate2D; var cam: Cam?; var rep: Report? }

    func checkAlerts() {
        guard let f = cur else { return }
        let th = thresholds()
        if let r = route, let incs = routeInfo?.incidents {
            for i in incs where Incident.alertCats.contains(i.cat ?? 0) {
                guard let off = offsets["inc" + i.key] else { continue }
                let ahead = off - r.progress
                if ahead < 0 || ahead > 700 { continue }
                let k = "inc" + i.key
                if alerted[k] != nil { continue }
                alerted[k] = (0, true, Date())
                AppModel.shared.show("Впереди: \(i.title)" + ((i.desc ?? "").isEmpty ? "" : " — \(i.desc!)"), icon: i.icon, seconds: 7)
                Tones.shared.chime()
                Speech.shared.say("\(i.title) через \(Fmt.distVoice(ahead))")
                Haptic.vibrate(times: 2)
            }
        }
        var cands = reports.map { Cand(key: "r\($0.id)", coord: $0.coord, cam: nil, rep: $0) }
        if settings.osmCams {
            for c in cams where Geo.dist(f.coord, c.coord) < 2500 {
                if reports.contains(where: { $0.type == "camera" && Geo.dist($0.coord, c.coord) < 60 }) { continue }
                cands.append(Cand(key: "c\(c.id)", coord: c.coord, cam: c, rep: nil))
            }
        }
        for c in cands {
            var d = Geo.dist(f.coord, c.coord)
            if d > th[0] + 400 { continue }
            if let r = route, let off = offsets[c.key] {
                let ahead = off - r.progress
                if ahead < -40 { passed(c); continue }
                d = max(0, ahead)
            } else {
                if f.speed < 2 && d > 150 { continue }
                let ad = Geo.angDiff(Geo.bearing(f.coord, c.coord), f.course)
                let lim: Double = d > 600 ? 55 : d > 250 ? 45 : 35
                if ad > 90 && d < 250 { passed(c); continue }
                if ad > lim && d > 60 { continue }
                if let cam = c.cam, let dir = cam.dir, Geo.angDiff(f.course, dir) > 75, Geo.angDiff(f.course, (dir + 180).truncatingRemainder(dividingBy: 360)) > 75 { continue }
            }
            minD[c.key] = min(minD[c.key] ?? 1e9, d)
            var tt = th
            if c.cam != nil { tt[0] = min(tt[0], 700) }
            var lv = -1
            for i in stride(from: tt.count - 1, through: 0, by: -1) where d <= tt[i] { lv = i; break }
            if lv >= 0 {
                let close = lv == tt.count - 1
                let st = alerted[c.key]
                let due = st == nil || (close && !(st!.close)) || (!close && !(st!.close) && tt[lv] < st!.v - 150 && Date().timeIntervalSince(st!.at) > 8)
                if due {
                    alerted[c.key] = (tt[lv], close || (st?.close ?? false), Date())
                    fire(c, d: d, level: close ? 2 : (lv > 0 ? 1 : 0))
                }
            }
            if alert?.key == c.key {
                alert?.dist = d
                if let cam = c.cam, let ms = cam.ms, f.speed * 3.6 > Double(ms + 5), d < 350, alerted[c.key + ":over"] == nil {
                    alerted[c.key + ":over"] = (0, true, Date())
                    Tones.shared.beep(3)
                    Haptic.vibrate(times: 2)
                    Speech.shared.say("Снизьте скорость! Ограничение \(ms)")
                }
            }
        }
    }

    private func name(_ c: Cand) -> String { c.cam?.title ?? c.rep?.kind.name ?? "ДПС" }

    private func fire(_ c: Cand, d: Double, level: Int) {
        let close = level == 2
        let t = c.rep?.kind ?? ReportType.of("camera")
        let sub: String
        if let cam = c.cam { sub = cam.ms.map { "Ограничение \($0) км/ч" } ?? "Камера из базы OpenStreetMap" }
        else { sub = (c.rep?.addr ?? "") + ((c.rep?.confirms ?? 0) > 1 ? " · подтвердили \(c.rep!.confirms!)" : "") }
        withAnimation(.spring(duration: 0.35)) {
            alert = AlertBanner(key: c.key, title: name(c), sub: sub, icon: c.cam != nil ? "camera.fill" : t.icon, color: c.cam != nil ? Color(hex: 0x5856D6) : t.color, cam: c.cam != nil, dist: d)
        }
        alertHide?.cancel()
        alertHide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(close ? 9 : 7))
            withAnimation { self?.alert = nil }
        }
        guard SharedStore.alertsOn else { return }
        let nm = name(c)
        Tones.shared.chime(close ? "close" : c.cam != nil ? "cam" : "")
        let hk: HapticKind = c.rep?.type == "accident" ? .accident : c.rep?.type == "roadwork" ? .danger : close ? .close : c.cam != nil ? .camera : level > 0 ? .near : .far
        TripManager.shared.logAlert(key: c.key, title: nm, icon: c.cam != nil ? "camera.fill" : t.icon, dist: d)
        WatchLink.shared.urgent(key: c.key + (close ? ":c" : ""), title: nm, dist: d, icon: c.cam != nil ? "camera.fill" : t.icon, close: close)
        if !HapticEngine.shared.play(hk) { Haptic.vibrate(times: close ? 2 : level > 0 ? 3 : 1) }
        Haptic.warn()
        let txt: String
        if let cam = c.cam { txt = close ? nm + (cam.ms.map { ", \($0)" } ?? "") : nm + " через " + Fmt.distVoice(d) + (cam.ms.map { ". Ограничение \($0)" } ?? "") }
        else { txt = MilenaPhrases.alert(nm, dist: d, close: close, speed: (cur?.speed ?? 0) * 3.6, confirms: c.rep?.confirms ?? 0) }
        Task { @MainActor in try? await Task.sleep(for: .milliseconds(close ? 500 : 350)); VoiceEngine.shared.say(txt, priority: close ? .critical : .high) }
        AppModel.shared.notify(title: "⚠️ " + nm + (close ? " рядом" : " через " + Fmt.dist(d)), body: sub, id: "alert-" + c.key)
        LiveRadar.shared.urgent(key: c.key + (close ? ":c" : ""), title: nm + (close ? " рядом" : " через " + Fmt.dist(d)), body: sub)
    }

    private func passed(_ c: Cand) {
        if alert?.key == c.key { withAnimation { alert = nil } }
        guard let r = c.rep, c.cam == nil else { return }
        if let m = minD[c.key], m < 120, !passAsk.contains(c.key), r.mine != true, r.my == nil {
            passAsk.insert(c.key)
            AppModel.shared.show("Проехали: \(r.kind.name). Ещё там?", icon: r.kind.icon, actions: [
                Toast.Action(label: "Стоят") { Task { await self.vote(r.id, 1) } },
                Toast.Action(label: "Уехали") { Task { await self.vote(r.id, -1) } },
            ], seconds: 12)
        }
    }


    func showPoint(_ it: SearchItem) {
        guard let c = it.coord else { return }
        point = PointCard(item: it, addr: it.addr)
        recenterTo(c)
        Task {
            if (it.addr ?? "").isEmpty, let req = MKReverseGeocodingRequest(location: CLLocation(latitude: c.latitude, longitude: c.longitude)), let m = try? await req.mapItems.first {
                if point?.item == it { point?.addr = m.address?.shortAddress ?? m.address?.fullAddress ?? m.name }
            }
            if let f = cur {
                async let car = AppleMaps.eta(from: f.coord, to: c, walk: false)
                async let walk = AppleMaps.eta(from: f.coord, to: c, walk: true)
                let (ec, ew) = await (car, walk)
                if point?.item == it {
                    point?.car = ec
                    point?.walk = ew
                    point?.etaDone = true
                }
            } else { point?.etaDone = true }
        }
    }

    func choose(_ it: SearchItem, mode: String = "car") {
        guard it.coord != nil else { return }
        settings.remember(it)
        routeMode = mode
        point = nil
        dest = it
        Task { await calcRoute(fit: true) }
    }

    func showRange(_ c: CLLocationCoordinate2D, minutes: Int = 10) async {
        settings.range = true
        guard let r: RangeResp = try? await API.shared.get("/api/range", ["lat": String(format: "%.5f", c.latitude), "lon": String(format: "%.5f", c.longitude), "min": String(minutes)]) else { return }
        rangePolygon = r.boundary.compactMap { $0.count >= 2 ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil }
    }
    func clearRange() { rangePolygon = []; settings.range = false }


    var fitTick = 0

    func calcRoute(fit: Bool = false, silent: Bool = false) async {
        guard let d = dest, let dc = d.coord, !routeBusy else { return }
        guard let f = await loc.current() else { return }
        routeBusy = true
        routeError = nil
        defer { routeBusy = false }
        do {
            let r = try await AppleMaps.route(from: f.coord, to: dc, walk: routeMode == "walk", avoid: settings.avoid, reports: reports)
            guard !r.routes.isEmpty else { throw APIError(code: "route", message: "Маршрут не найден", status: 0, raw: [:]) }
            let ps = r.routes.map { PreparedRoute($0) }
            routeInfo = r
            route = ps[0]
            alts = Array(ps.dropFirst())
            lastReroute = Date()
            offCount = 0
            spoke = []
            computeOffsets()
            if fit { fitTick += 1; follow = false }
            if silent && nav { Speech.shared.say((route?.hits.isEmpty ?? true) ? "Маршрут перестроен в объезд." : "Маршрут перестроен.") }
            if AppModel.shared.help.autoNav { AppModel.shared.help.autoNav = false; startNav() }
        } catch {
            routeError = error.localizedDescription
            if !silent { AppModel.shared.show("Маршрут: " + error.localizedDescription) }
        }
    }

    func pickAlt(_ i: Int) {
        guard i < alts.count, let r = route else { return }
        var a = alts[i]; a.progress = 0; a.hint = nil
        alts[i] = r
        route = a
        computeOffsets()
        Haptic.select()
    }

    func toggleAvoid() { settings.avoid.toggle(); Haptic.select(); Task { await calcRoute() } }

    func startNav() {
        guard let r = route else { return }
        AppModel.shared.tab = .map
        nav = true
        follow = true
        spoke = []
        recenterTick += 1
        Haptic.heavy()
        UIApplication.shared.isIdleTimerDisabled = true
        Speech.shared.say("Поехали. " + (r.hits.isEmpty ? "ДПС на маршруте нет." : "На маршруте есть ДПС."))
        if let f = cur { updateRouteProgress(f) }
    }

    func stopNav() {
        nav = false
        route = nil
        alts = []
        dest = nil
        routeInfo = nil
        routeMode = "car"
        navNext = nil
        offsets = offsets.filter { !$0.key.hasPrefix("inc") }
        UIApplication.shared.isIdleTimerDisabled = false
        recenter()
    }

    private func computeOffsets() {
        offsets = [:]
        guard let r = route else { return }
        let avoidTypes: Set<String> = ["dps", "post", "camera", "accident", "roadwork"]
        for rep in reports where avoidTypes.contains(rep.type) {
            if let p = r.project(rep.coord, hint: nil), p.d < 45 { offsets["r\(rep.id)"] = p.offset }
        }
        for c in cams {
            if let p = r.project(c.coord, hint: nil), p.d < 45 { offsets["c\(c.id)"] = p.offset }
        }
        for i in routeInfo?.incidents ?? [] {
            if let p = r.project(i.coord, hint: nil), p.d < 60 { offsets["inc" + i.key] = p.offset }
        }
    }

    private func updateRouteProgress(_ f: Fix) {
        guard var r = route else { return }
        if let p = r.project(f.coord, hint: r.hint) {
            if p.d < 45 { r.progress = max(r.progress, p.offset - 5); r.hint = p.idx; offCount = 0 }
            else if f.speed > 2 { offCount += 1 }
        }
        route = r
        guard nav else { return }
        let prog = r.progress
        let instr = r.data.instr ?? []
        var ni = -1
        navNext = nil
        for (i, s) in instr.enumerated() where s.o > prog + 5 { navNext = s; ni = i; break }
        if r.total - prog < 30 {
            AppModel.shared.show("Вы на месте!", icon: "flag.checkered")
            Achievements.shared.add(.navDone)
            if r.data.avoided == true { Achievements.shared.add(.avoided) }
            Speech.shared.say("Вы прибыли.")
            Haptic.vibrate(times: 2)
            if let h = AppModel.shared.help.helpingNow, h.status == "accepted" { Task { await AppModel.shared.help.setStatus(h.id, "arrived") } }
            stopNav()
            return
        }
        if let n = navNext {
            let dd = n.o - prog
            navNextDist = dd
            let far: Double = f.speed > 20 ? 700 : 300
            if dd <= far && dd > 120 && !spoke.contains("\(ni)f") { spoke.insert("\(ni)f"); Speech.shared.say("Через " + Fmt.distVoice(dd) + ". " + (n.msg ?? "")) }
            if dd <= 60 && !spoke.contains("\(ni)n") { spoke.insert("\(ni)n"); Speech.shared.say(n.msg ?? ""); Haptic.medium() }
        }
        if offCount >= 3, Date().timeIntervalSince(lastReroute) > 8, !routeBusy {
            offCount = 0
            AppModel.shared.show("Перестраиваю маршрут…", icon: "arrow.triangle.turn.up.right.diamond")
            Task { await calcRoute(silent: true) }
        }
    }

    var remaining: Double { guard let r = route else { return 0 }; return max(0, r.total - r.progress) }
    var remainingTime: Double { guard let r = route else { return 0 }; return r.data.time * remaining / max(1, r.total) }

    func enterPick(_ cb: @escaping (CLLocationCoordinate2D) -> Void) {
        AppModel.shared.tab = .map
        pickCallback = cb
        pickCenter = mapCenter ?? cur?.coord
        pickMode = true
        follow = false
    }
    func confirmPick() {
        let c = pickCenter ?? mapCenter ?? cur?.coord
        pickMode = false
        if let c { pickCallback?(c) }
        pickCallback = nil
    }
    func cancelPick() { pickMode = false; pickCallback = nil }
}
