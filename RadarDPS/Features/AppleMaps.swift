import Foundation
import MapKit
import CoreLocation

@MainActor
final class Completer: NSObject, MKLocalSearchCompleterDelegate {
    static let shared = Completer()
    private let c = MKLocalSearchCompleter()
    private var cont: CheckedContinuation<[String], Never>?

    override init() {
        super.init()
        c.delegate = self
        c.resultTypes = [.address, .pointOfInterest, .query]
    }

    func suggest(_ q: String, near: CLLocationCoordinate2D?) async -> [String] {
        cont?.resume(returning: [])
        cont = nil
        if let near { c.region = MKCoordinateRegion(center: near, latitudinalMeters: 60000, longitudinalMeters: 60000) }
        return await withCheckedContinuation { k in
            cont = k
            c.queryFragment = q
        }
    }

    nonisolated func completerDidUpdateResults(_ x: MKLocalSearchCompleter) {
        let r = x.results.prefix(8).map { $0.subtitle.isEmpty ? $0.title : "\($0.title), \($0.subtitle)" }
        Task { @MainActor in self.cont?.resume(returning: Array(r)); self.cont = nil }
    }

    nonisolated func completer(_ x: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.cont?.resume(returning: []); self.cont = nil }
    }
}

@MainActor
enum AppleMaps {
    static let chipCategories: [String: [MKPointOfInterestCategory]] = [
        "Рядом": [.restaurant, .cafe, .gasStation, .parking, .pharmacy, .store, .hospital],
        "Зарядки": [.evCharger],
        "АЗС": [.gasStation],
        "Шиномонтаж": [.automotiveRepair],
        "Автомойка": [],
        "Парковка": [.parking],
        "Кафе": [.cafe, .restaurant, .bakery],
        "Аптека": [.pharmacy],
    ]

    static func catName(_ c: MKPointOfInterestCategory?) -> String? {
        guard let c else { return nil }
        switch c {
        case .gasStation: return "АЗС"
        case .evCharger: return "Зарядная станция"
        case .automotiveRepair: return "Автосервис"
        case .parking: return "Парковка"
        case .cafe: return "Кафе"
        case .restaurant: return "Ресторан"
        case .bakery: return "Пекарня"
        case .pharmacy: return "Аптека"
        case .hospital: return "Больница"
        case .store: return "Магазин"
        case .hotel: return "Гостиница"
        case .police: return "Полиция"
        default: return nil
        }
    }

    static func item(_ m: MKMapItem, from: CLLocationCoordinate2D?) -> SearchItem {
        let c = m.location.coordinate
        var it = SearchItem(name: m.name ?? "Точка", addr: m.address?.shortAddress ?? m.address?.fullAddress, lat: c.latitude, lon: c.longitude)
        it.phone = m.phoneNumber
        it.url = m.url?.absoluteString
        it.cat = catName(m.pointOfInterestCategory)
        if let from { it.dist = Geo.dist(from, c) }
        return it
    }

    static func search(_ q: String, near: CLLocationCoordinate2D?) async -> [SearchItem] {
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = q
        r.resultTypes = [.address, .pointOfInterest]
        if let near { r.region = MKCoordinateRegion(center: near, latitudinalMeters: 40000, longitudinalMeters: 40000) }
        guard let resp = try? await MKLocalSearch(request: r).start() else { return [] }
        return resp.mapItems.map { item($0, from: near) }.sorted { ($0.dist ?? 0) < ($1.dist ?? 0) }
    }

    static func category(_ chip: String, near: CLLocationCoordinate2D?) async -> [SearchItem] {
        guard let near else { return [] }
        if (chipCategories[chip] ?? []).isEmpty { return await search(chip, near: near) }
        let r = MKLocalPointsOfInterestRequest(center: near, radius: chip == "Рядом" ? 1500 : 6000)
        r.pointOfInterestFilter = MKPointOfInterestFilter(including: chipCategories[chip] ?? [])
        guard let resp = try? await MKLocalSearch(request: r).start() else { return await search(chip, near: near) }
        let out = resp.mapItems.map { item($0, from: near) }.sorted { ($0.dist ?? 0) < ($1.dist ?? 0) }
        return out.isEmpty ? await search(chip, near: near) : out
    }

    static func along(_ chip: String, route: PreparedRoute, from: CLLocationCoordinate2D?) async -> [SearchItem] {
        var found: [SearchItem] = []
        let n = route.coords.count
        guard n > 1 else { return [] }
        let samples = stride(from: 0, to: n, by: max(1, n / 5)).map { route.coords[$0] }
        for c in samples {
            let r = MKLocalPointsOfInterestRequest(center: c, radius: 3000)
            r.pointOfInterestFilter = MKPointOfInterestFilter(including: chipCategories[chip] ?? [.gasStation])
            if let resp = try? await MKLocalSearch(request: r).start() {
                for m in resp.mapItems {
                    var it = item(m, from: from)
                    guard let ic = it.coord, let p = route.project(ic, hint: nil), p.d < 600 else { continue }
                    it.detour = p.d * 2 / 10
                    if !found.contains(where: { $0.name == it.name && abs(($0.lat ?? 0) - (it.lat ?? 0)) < 0.0005 }) { found.append(it) }
                }
            }
        }
        return found.sorted { ($0.dist ?? 0) < ($1.dist ?? 0) }
    }

    static func eta(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, walk: Bool) async -> Double? {
        let r = MKDirections.Request()
        r.source = MKMapItem(location: CLLocation(latitude: from.latitude, longitude: from.longitude), address: nil)
        r.destination = MKMapItem(location: CLLocation(latitude: to.latitude, longitude: to.longitude), address: nil)
        r.transportType = walk ? .walking : .automobile
        return try? await MKDirections(request: r).calculateETA().expectedTravelTime
    }

    static func maneuver(_ s: String, last: Bool) -> String {
        let t = s.lowercased()
        if last { return "ARRIVE" }
        if t.contains("разверн") { return "UTURN" }
        if t.contains("кольц") || t.contains("съезд") && t.contains("круг") { return "ROUNDABOUT_RIGHT" }
        if t.contains("левее") || t.contains("держитесь лев") { return "KEEP_LEFT" }
        if t.contains("правее") || t.contains("держитесь прав") { return "KEEP_RIGHT" }
        if t.contains("налево") || t.contains("left") { return "TURN_LEFT" }
        if t.contains("направо") || t.contains("right") { return "TURN_RIGHT" }
        if t.contains("въезд") || t.contains("съезд") || t.contains("merge") { return "MOTORWAY_ENTER" }
        return "STRAIGHT"
    }

    static func route(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, walk: Bool, avoid: Bool, reports: [Report]) async throws -> RouteResp {
        let r = MKDirections.Request()
        r.source = MKMapItem(location: CLLocation(latitude: from.latitude, longitude: from.longitude), address: nil)
        r.destination = MKMapItem(location: CLLocation(latitude: to.latitude, longitude: to.longitude), address: nil)
        r.transportType = walk ? .walking : .automobile
        r.requestsAlternateRoutes = true
        let resp = try await MKDirections(request: r).calculate()
        let avoidTypes: Set<String> = ["dps", "post", "camera"]
        var datas: [RouteData] = resp.routes.map { mr in
            let pc = mr.polyline.pointCount
            let pts = mr.polyline.points()
            var coords: [[Double]] = []
            coords.reserveCapacity(pc)
            for i in 0..<pc { let c = pts[i].coordinate; coords.append([c.longitude, c.latitude]) }
            var off = 0.0
            var instr: [RouteInstr] = []
            let steps = mr.steps.filter { !$0.instructions.isEmpty || $0.distance > 0 }
            for (i, s) in steps.enumerated() {
                off += s.distance
                if s.instructions.isEmpty { continue }
                instr.append(RouteInstr(o: off, m: maneuver(s.instructions, last: i == steps.count - 1), msg: s.instructions, st: s.notice))
            }
            var d = RouteData(points: coords, len: mr.distance, time: mr.expectedTravelTime, delay: nil, instr: instr, jams: [], avoided: false, hits: [])
            let pr = PreparedRoute(d)
            d.hits = reports.filter { avoidTypes.contains($0.type) }.compactMap { rep in (pr.project(rep.coord, hint: nil)?.d ?? 999) < 45 ? rep.id : nil }
            return d
        }
        guard !datas.isEmpty else { throw APIError(code: "route", message: "Маршрут не найден", status: 0, raw: [:]) }
        let fastest = datas.min { $0.time < $1.time }!
        if avoid {
            datas.sort { a, b in
                let ha = a.hits?.count ?? 0, hb = b.hits?.count ?? 0
                if ha != hb && (a.time < fastest.time * 1.35 || b.time < fastest.time * 1.35) { return ha < hb }
                return a.time < b.time
            }
            if datas[0].time > fastest.time + 1 || (datas[0].hits?.count ?? 0) < (fastest.hits?.count ?? 0) { datas[0].avoided = true }
        } else {
            datas.sort { $0.time < $1.time }
        }
        var incidents: [Incident] = []
        let lats = datas[0].points.map { $0[1] }, lons = datas[0].points.map { $0[0] }
        if let s = lats.min(), let n = lats.max(), let w = lons.min(), let e = lons.max() {
            let bbox = [w - 0.01, s - 0.01, e + 0.01, n + 0.01].map { String(format: "%.4f", $0) }.joined(separator: ",")
            if let ir: IncidentsResp = try? await API.shared.get("/api/incidents", ["bbox": bbox]) { incidents = ir.incidents }
        }
        return RouteResp(mode: walk ? "walk" : "car", routes: datas, baseTime: fastest.time, baseHits: fastest.hits?.count, incidents: incidents)
    }
}
