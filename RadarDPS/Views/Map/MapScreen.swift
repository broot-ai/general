import SwiftUI
import MapKit

struct MapScreen: View {
    @Environment(AppModel.self) private var m
    @State private var position: MapCameraPosition = .userLocation(fallback: .region(MKCoordinateRegion(center: Demo.home, latitudinalMeters: 6000, longitudinalMeters: 6000)))
    @State private var camHeading: Double = 0
    @State private var camDistance: Double = 3000
    @State private var mapReady = false
    @State private var selection: Int?
    @Namespace private var mapScope

    private var r: RadarStore { m.radar }
    private var loc: LocationService { LocationService.shared }
    private var s: AppSettings { AppSettings.shared }

    var body: some View {
        @Bindable var r = m.radar
        ZStack {
            map
            if r.pickMode { pickOverlay }
            else { overlays }
            VoiceCommandOverlay()
        }
        .sheet(item: $r.selected) { ReportSheet(report: $0).presentationDetents([.height(360), .medium]).presentationBackgroundInteraction(.enabled(upThrough: .height(360))) }
        .sheet(isPresented: $r.showTypes) { TypePicker().presentationDetents([.height(340)]).presentationDragIndicator(.visible) }
        .sheet(isPresented: $r.showSearch) { SearchSheet().presentationDetents([.large]) }
        .sheet(isPresented: $r.showLayers) { LayersSheet().presentationDetents([.medium, .large]) }
        .sheet(isPresented: Binding(get: { m.near.open }, set: { m.near.open = $0 })) { NearSheet().presentationDetents([.medium, .large]).presentationBackgroundInteraction(.enabled(upThrough: .medium)) }
        .fullScreenCover(isPresented: $r.hud) { HUDView() }
        .onChange(of: selection) { _, v in
            guard let v else { return }
            Haptic.light()
            if v > 0, let rep = r.reports.first(where: { $0.id == v }) { r.selected = rep }
            else if v < 0 { m.tab = .help; m.openHelpId = -v }
            selection = nil
        }
        .onChange(of: loc.driving) { if r.follow { recenter() } }
        .onChange(of: r.nav) { if r.follow { recenter() } }
        .onChange(of: r.recenterTick) { recenter() }
        .onChange(of: r.fitTick) { fitRoute() }
        .onChange(of: s.courseUp) { recenter() }
        .onChange(of: s.view3d) { recenter() }
    }

    private var map: some View {
        Map(position: $position, interactionModes: .all, selection: $selection, scope: mapScope) {
            if !r.rangePolygon.isEmpty {
                MapPolygon(coordinates: r.rangePolygon).foregroundStyle(Color.blue.opacity(0.12)).stroke(.blue.opacity(0.6), lineWidth: 2)
            }
            ForEach(Array(r.alts.enumerated()), id: \.offset) { i, a in
                MapPolyline(coordinates: a.coords).stroke(.gray.opacity(0.55), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            }
            if let rt = r.route {
                MapPolyline(coordinates: rt.coords).stroke(Color(hex: 0x0A84FF).opacity(0.35), style: StrokeStyle(lineWidth: 13, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: rt.coords).stroke(Color(hex: 0x0A84FF), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                ForEach(rt.data.jams ?? [], id: \.self) { j in
                    if j.s < j.e, j.e < rt.coords.count {
                        MapPolyline(coordinates: Array(rt.coords[j.s...j.e])).stroke(j.d ?? 0 > 120 ? Color.red : Color.orange, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    }
                }
                if let d = r.dest?.coord {
                    Marker(r.dest?.name ?? "Финиш", systemImage: "flag.checkered", coordinate: d).tint(Color.radar)
                }
            }
            ForEach(r.reports) { rep in
                Marker(rep.kind.name, systemImage: rep.kind.icon, coordinate: rep.coord)
                    .tint(rep.kind.color)
                    .tag(rep.id)
            }
            if s.osmCams {
                ForEach(r.cams) { c in
                    Annotation(c.title, coordinate: c.coord) {
                        ZStack {
                            Circle().fill(Color(hex: 0x5856D6)).frame(width: 20, height: 20)
                            if let ms = c.ms { Text("\(ms)").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white) }
                            else { Image(systemName: "camera.fill").font(.system(size: 9)).foregroundStyle(.white) }
                        }
                        .overlay(Circle().stroke(.white, lineWidth: 1.5))
                        .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                    }
                    .annotationTitles(.hidden)
                }
            }
            ForEach(r.routeInfo?.incidents ?? []) { i in
                Annotation(i.title, coordinate: i.coord) {
                    Image(systemName: i.icon).font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 26, height: 26).background(Color.orange, in: .circle).overlay(Circle().stroke(.white, lineWidth: 2))
                }
                .annotationTitles(.hidden)
            }
            ForEach(m.near.visible.filter { $0.lat != nil && $0.k != "voice" && $0.k != "text" }) { n in
                Annotation(NearKind.of(n.k).name, coordinate: CLLocationCoordinate2D(latitude: n.lat!, longitude: n.lon!)) {
                    Image(systemName: NearKind.of(n.k).icon).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(NearKind.of(n.k).color, in: .circle).overlay(Circle().stroke(.white, lineWidth: 2))
                        .onTapGesture { m.near.open = true }
                }
                .annotationTitles(.hidden)
            }
            if let h = m.help.activeOwn, let p = h.helper?.pos {
                Annotation(h.helper?.name ?? "Помощник", coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)) {
                    Image(systemName: "car.fill").foregroundStyle(.white).frame(width: 32, height: 32).background(Color.green, in: .circle).overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
            ForEach(m.help.open) { h in
                Marker(h.typeName ?? h.kind.name, systemImage: "sos", coordinate: h.coord)
                    .tint(h.kind.color)
                    .tag(-h.id)
            }
            if let p = r.point?.item.coord {
                Marker(r.point?.item.name ?? "", systemImage: "mappin", coordinate: p).tint(Color.radar)
            }
            UserAnnotation()
        }
        .mapStyle(mapStyle)
        .tint(Color(hex: 0x0A84FF))
        .mapControls { MapScaleView(scope: mapScope) }
        .safeAreaPadding(.top, 70)
        .safeAreaPadding(.bottom, r.route != nil || r.point != nil ? 230 : 128)
        .mapScope(mapScope)
        .onMapCameraChange(frequency: .onEnd) { ctx in
            if r.follow && !position.followsUserLocation && position.positionedByUser { r.follow = false }
            camHeading = ctx.camera.heading
            camDistance = ctx.camera.distance
            r.setVisible(ctx.region)
        }
        .onMapCameraChange(frequency: .continuous) { ctx in
            camHeading = ctx.camera.heading
            if r.pickMode { r.pickCenter = ctx.region.center }
        }
        .ignoresSafeArea(edges: .top)
    }

    private var mapStyle: MapStyle {
        switch s.mapType {
        case .map: return .standard(elevation: s.view3d ? .realistic : .flat, pointsOfInterest: .excludingAll, showsTraffic: s.traffic)
        case .sat: return .imagery(elevation: s.view3d ? .realistic : .flat)
        case .hyb: return .hybrid(elevation: s.view3d ? .realistic : .flat, pointsOfInterest: .excludingAll, showsTraffic: s.traffic)
        }
    }

    private func recenter() {
        if let t = r.focusTarget {
            withAnimation(.smooth) { position = .camera(MapCamera(centerCoordinate: t, distance: 1800, heading: 0, pitch: 0)) }
            r.focusTarget = nil
            return
        }
        r.follow = true
        let moving = loc.driving || r.nav
        if moving, s.view3d, let f = loc.fix {
            withAnimation(.smooth(duration: 0.6)) {
                position = .camera(MapCamera(centerCoordinate: f.coord, distance: max(600, min(1400, 600 + f.speed * 40)), heading: s.courseUp ? loc.heading : 0, pitch: 50))
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(650))
                if r.follow { position = .userLocation(followsHeading: s.courseUp, fallback: .automatic) }
            }
        } else {
            withAnimation(.smooth(duration: 0.5)) { position = .userLocation(followsHeading: moving && s.courseUp, fallback: .automatic) }
        }
    }

    private func fitRoute() {
        guard let rt = r.route, !rt.coords.isEmpty else { return }
        var rect = MKMapRect.null
        for c in rt.coords {
            let p = MKMapPoint(c)
            rect = rect.union(MKMapRect(x: p.x, y: p.y, width: 1, height: 1))
        }
        let pad = max(rect.width, rect.height) * 0.25
        rect = rect.insetBy(dx: -pad, dy: -pad * 1.6)
        withAnimation(.smooth) { position = .rect(rect) }
    }

    private var overlays: some View {
        GeometryReader { geo in
            ZStack {
                VStack(spacing: 8) {
                    if r.nav { NavBanner() } else { topBar }
                    if let a = r.alert { AlertBannerView(a: a).transition(.move(edge: .top).combined(with: .opacity)) }
                    else if !r.nav, let w = WeatherRoad.shared.warning, w.level >= 2 { RoadWarningChip(w: w).transition(.move(edge: .top).combined(with: .opacity)) }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)

                HStack {
                    Spacer()
                    rightColumn
                }
                .padding(.trailing, 12)
                .padding(.top, r.nav ? 168 : (r.alert != nil || (WeatherRoad.shared.warning?.level ?? 0) >= 2 ? 150 : 70))
                .animation(.snappy, value: r.alert)
                .frame(maxHeight: .infinity, alignment: .top)

                VStack(spacing: 10) {
                    Spacer()
                    if let p = r.point, !r.nav { PointCardView(card: p).transition(.move(edge: .bottom).combined(with: .opacity)) }
                    else if r.route != nil, !r.nav { RouteCard().transition(.move(edge: .bottom).combined(with: .opacity)) }
                    else { bottomRow }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
        }
        .animation(.spring(duration: 0.35), value: r.alert)
        .animation(.spring(duration: 0.35), value: r.point)
        .animation(.spring(duration: 0.35), value: r.nav)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { r.showSearch = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    Text("Куда едем?").foregroundStyle(.secondary)
                    Spacer()
                    Color.clear.frame(width: 30)
                }
                .font(.body)
                .padding(.horizontal, 16).frame(height: 50)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .overlay(alignment: .trailing) {
                Button { Haptic.light(); withAnimation(.spring(duration: 0.35)) { VoiceCommands.shared.toggle() } } label: {
                    Image(systemName: VoiceCommands.shared.listening ? "waveform" : "mic.fill").foregroundStyle(VoiceCommands.shared.listening ? Color.radar : .secondary)
                        .frame(width: 44, height: 44).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6)
                .accessibilityLabel("Голосовая команда")
            }
            if let w = r.weather, let t = w.t {
                HStack(spacing: 4) {
                    Image(systemName: weatherIcon(w)).symbolRenderingMode(.multicolor)
                    Text("\(t > 0 ? "+" : "")\(t)°").font(.subheadline.weight(.semibold).monospacedDigit())
                }
                .padding(.horizontal, 12).frame(height: 50)
                .glassEffect(.regular, in: .capsule)
            }
        }
    }

    private func weatherIcon(_ w: WeatherResp) -> String {
        let night = w.day == 0
        switch w.code ?? 0 {
        case 0: return night ? "moon.stars.fill" : "sun.max.fill"
        case 1, 2: return night ? "cloud.moon.fill" : "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    private var rightColumn: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                mapButton("map", "Слои карты") { r.showLayers = true }
                Divider().frame(width: 28)
                mapButton(s.voice ? "speaker.wave.2.fill" : "speaker.slash.fill", s.voice ? "Выключить голос" : "Включить голос") {
                    s.voice.toggle()
                    m.show(s.voice ? "Голос Милены включён" : "Голос выключен", icon: s.voice ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
                Divider().frame(width: 28)
                mapButton(r.follow ? (loc.driving && s.courseUp ? "location.north.line.fill" : "location.fill") : "location", "Моё местоположение", tint: r.follow ? .blue : nil) { r.recenter() }
            }
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))
            if abs(camHeading) > 2 && !r.follow {
                Button {
                    withAnimation { position = .camera(MapCamera(centerCoordinate: r.mapCenter ?? Demo.home, distance: camDistance, heading: 0, pitch: 0)) }
                } label: {
                    Image(systemName: "location.north.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(.red)
                        .rotationEffect(.degrees(-camHeading)).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Повернуть карту на север")
            }
            Button { Haptic.light(); m.near.open = true } label: {
                Image(systemName: "antenna.radiowaves.left.and.right").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.radar)
                    .frame(width: 44, height: 44).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .overlay(alignment: .topTrailing) {
                if m.near.unheard > 0 {
                    Text("\(m.near.unheard)").font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17)
                        .background(Color.radar, in: .capsule).offset(x: 3, y: -3)
                }
            }
            .accessibilityLabel("Авторация — рация водителей")
        }
        .animation(.snappy, value: r.follow)
    }

    private func mapButton(_ icon: String, _ label: String, tint: Color? = nil, _ a: @escaping () -> Void) -> some View {
        Button { Haptic.light(); a() } label: {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundStyle(tint ?? .primary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var bottomRow: some View {
        HStack(alignment: .bottom, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                SpeedView()
                if !r.street.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "road.lanes").font(.caption)
                        Text(r.street).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                }
            }
            Spacer()
            ReportButton()
        }
    }

    private var pickOverlay: some View {
        ZStack {
            VStack(spacing: 0) {
                Image(systemName: "mappin").font(.system(size: 44, weight: .bold)).foregroundStyle(Color.radar).shadow(radius: 4)
                Ellipse().fill(.black.opacity(0.25)).frame(width: 14, height: 5)
            }
            .offset(y: -22)
            .allowsHitTesting(false)
            VStack {
                Text("Передвиньте карту, чтобы выбрать точку").font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16).padding(.vertical, 12).glassEffect(.regular, in: .capsule).padding(.top, 8)
                Spacer()
                HStack(spacing: 12) {
                    Button { r.cancelPick() } label: { Text("Отмена").frame(maxWidth: .infinity).padding(.vertical, 6) }.buttonStyle(.glass).controlSize(.large)
                    Button { Haptic.ok(); r.confirmPick() } label: { Text("Готово").frame(maxWidth: .infinity).padding(.vertical, 6) }.buttonStyle(.glassProminent).controlSize(.large)
                }
                .padding(.horizontal, 16).padding(.bottom, 12)
            }
        }
    }
}

struct ReportPin: View {
    let rep: Report
    var selected = false
    var body: some View {
        let t = rep.kind
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(.white).frame(width: selected ? 46 : 38, height: selected ? 46 : 38)
                Circle().fill(t.color.gradient).frame(width: selected ? 40 : 32, height: selected ? 40 : 32)
                Image(systemName: t.icon).font(.system(size: selected ? 18 : 15, weight: .bold)).foregroundStyle(.white)
            }
            .overlay(alignment: .topTrailing) {
                if (rep.confirms ?? 0) > 1 {
                    Text("\(rep.confirms!)").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16).background(Color.black.opacity(0.75), in: .capsule).offset(x: 4, y: -2)
                }
            }
            Triangle().fill(.white).frame(width: 12, height: 7)
        }
        .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
        .animation(.spring(duration: 0.3), value: selected)
    }
}

struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)); p.closeSubpath() }
    }
}

struct SpeedView: View {
    @Environment(AppModel.self) private var m
    var body: some View {
        let sp = Int(((LocationService.shared.fix?.speed ?? 0) * 3.6).rounded())
        let lim = m.radar.limit
        let over = lim.map { sp > $0 + 5 } ?? false
        HStack(spacing: 8) {
            VStack(spacing: -2) {
                Text("\(min(sp, 299))").font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(over ? .red : .primary)
                    .contentTransition(.numericText(value: Double(sp)))
                Text("км/ч").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            }
            .frame(width: 62, height: 62)
            .glassEffect(over ? .regular.tint(.red.opacity(0.25)) : .regular, in: .circle)
            if let lim {
                ZStack {
                    Circle().fill(.white)
                    Circle().stroke(Color.red, lineWidth: 5).padding(2.5)
                    Text("\(lim)").font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundStyle(.black)
                }
                .frame(width: 46, height: 46)
            }
            if let f = m.radar.flow, let cur = f.cur, let free = f.free, free > 0, LocationService.shared.driving {
                let k = cur / free
                Image(systemName: f.closed == true ? "nosign" : "car.2.fill")
                    .foregroundStyle(f.closed == true ? .red : k < 0.4 ? .red : k < 0.75 ? .orange : .green)
                    .frame(width: 40, height: 40).glassEffect(.regular, in: .circle)
            }
        }
        .animation(.snappy, value: sp)
    }
}

struct ReportButton: View {
    @Environment(AppModel.self) private var m
    var body: some View {
        Button { Haptic.medium(); m.radar.showTypes = true } label: {
            VStack(spacing: 2) {
                Image(systemName: "light.beacon.max.fill").font(.system(size: 24, weight: .bold))
                Text("Тут ДПС").font(.system(size: 11, weight: .heavy))
            }
            .foregroundStyle(.white)
            .frame(width: 76, height: 76)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Color.radar.opacity(0.92)).interactive(), in: .circle)
        .accessibilityLabel("Отметить ДПС")
        .accessibilityHint("Откроет подтверждение")
    }
}

struct AlertBannerView: View {
    let a: AlertBanner
    @Environment(AppModel.self) private var m
    var body: some View {
        HStack(spacing: 12) {
            IconTile(icon: a.icon, color: a.color, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).font(.headline)
                if !a.sub.isEmpty { Text(a.sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            Text(Fmt.dist(a.dist)).font(.system(size: 24, weight: .heavy, design: .rounded).monospacedDigit()).foregroundStyle(a.color)
                .contentTransition(.numericText(value: a.dist))
        }
        .padding(12)
        .glassEffect(.regular.tint(a.color.opacity(0.18)), in: .rect(cornerRadius: 26))
        .onTapGesture { withAnimation { m.radar.alert = nil } }
    }
}
