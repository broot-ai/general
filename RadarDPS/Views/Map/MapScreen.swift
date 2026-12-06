import SwiftUI
import MapKit

struct MapScreen: View {
    @Environment(AppModel.self) private var m
    @State private var position: MapCameraPosition = .userLocation(fallback: .region(MKCoordinateRegion(center: Demo.home, latitudinalMeters: 6000, longitudinalMeters: 6000)))
    @State private var camHeading: Double = 0
    @State private var camDistance: Double = 3000
    @State private var mapReady = false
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
        .sheet(isPresented: $r.showTypes) { TypePicker().presentationDetents([.height(430)]) }
        .sheet(isPresented: $r.showSearch) { SearchSheet().presentationDetents([.large]) }
        .sheet(isPresented: $r.showLayers) { LayersSheet().presentationDetents([.medium, .large]) }
        .sheet(isPresented: Binding(get: { m.near.open }, set: { m.near.open = $0 })) { NearSheet().presentationDetents([.medium, .large]).presentationBackgroundInteraction(.enabled(upThrough: .medium)) }
        .fullScreenCover(isPresented: $r.hud) { HUDView() }
        .onChange(of: loc.fix) { _, f in follow(f) }
        .onChange(of: r.recenterTick) { recenter() }
        .onChange(of: r.fitTick) { fitRoute() }
        .onChange(of: s.courseUp) { recenter() }
        .onChange(of: s.view3d) { recenter() }
    }

    private var map: some View {
        Map(position: $position, interactionModes: .all, scope: mapScope) {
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
                    Annotation(r.dest?.name ?? "", coordinate: d, anchor: .bottom) {
                        Image(systemName: "flag.checkered.circle.fill").font(.system(size: 34)).foregroundStyle(.white, Color.radar).shadow(radius: 3)
                    }
                }
            }
            ForEach(r.reports) { rep in
                Annotation(rep.kind.name, coordinate: rep.coord, anchor: .bottom) {
                    ReportPin(rep: rep, selected: r.selected?.id == rep.id)
                        .onTapGesture { Haptic.light(); r.selected = rep }
                }
                .annotationTitles(.hidden)
            }
            if s.osmCams {
                ForEach(r.cams) { c in
                    Annotation(c.title, coordinate: c.coord) {
                        ZStack {
                            Circle().fill(.white).frame(width: 26, height: 26)
                            Circle().fill(Color(hex: 0x5856D6)).frame(width: 22, height: 22)
                            if let ms = c.ms { Text("\(ms)").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white) }
                            else { Image(systemName: "camera.fill").font(.system(size: 10)).foregroundStyle(.white) }
                        }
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
                Annotation(h.typeName ?? h.kind.name, coordinate: h.coord) {
                    Image(systemName: "sos").font(.system(size: 11, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 30, height: 30).background(h.kind.color, in: .circle).overlay(Circle().stroke(.white, lineWidth: 2))
                        .onTapGesture { m.tab = .help; m.openHelpId = h.id }
                }
                .annotationTitles(.hidden)
            }
            if let p = r.point?.item.coord {
                Marker(r.point?.item.name ?? "", systemImage: "mappin", coordinate: p).tint(Color.radar)
            }
            if let f = loc.fix {
                if loc.driving || r.nav {
                    Annotation("", coordinate: f.coord) {
                        Image("Pyramid").resizable().scaledToFit().frame(width: 40, height: 40)
                            .rotationEffect(.degrees(loc.heading - camHeading))
                            .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
                    }
                } else {
                    UserAnnotation()
                }
            } else {
                UserAnnotation()
            }
        }
        .mapStyle(mapStyle)
        .mapControls { MapScaleView(scope: mapScope) }
        .mapScope(mapScope)
        .onMapCameraChange(frequency: .onEnd) { ctx in
            camHeading = ctx.camera.heading
            camDistance = ctx.camera.distance
            r.setVisible(ctx.region)
        }
        .onMapCameraChange(frequency: .continuous) { ctx in
            camHeading = ctx.camera.heading
            if r.pickMode { r.pickCenter = ctx.region.center }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in if r.follow { r.follow = false } })
        .ignoresSafeArea(edges: .top)
    }

    private var mapStyle: MapStyle {
        switch s.mapType {
        case .map: return .standard(elevation: s.view3d ? .realistic : .flat, pointsOfInterest: .excludingAll, showsTraffic: s.traffic)
        case .sat: return .imagery(elevation: s.view3d ? .realistic : .flat)
        case .hyb: return .hybrid(elevation: s.view3d ? .realistic : .flat, pointsOfInterest: .excludingAll, showsTraffic: s.traffic)
        }
    }

    private func follow(_ f: Fix?) {
        guard let f, r.follow, !r.pickMode else { return }
        let moving = loc.driving || r.nav
        let dist: Double = moving ? max(500, min(1600, 500 + f.speed * 45)) : min(camDistance, 2500)
        let heading = s.courseUp && moving ? loc.heading : (moving ? 0 : camHeading)
        let pitch: Double = s.view3d && moving ? 55 : 0
        let center = moving ? Geo.offset(f.coord, meters: dist * 0.18, bearing: loc.heading) : f.coord
        withAnimation(.linear(duration: 0.9)) {
            position = .camera(MapCamera(centerCoordinate: center, distance: dist, heading: heading, pitch: pitch))
        }
    }

    private func recenter() {
        if let t = r.focusTarget {
            withAnimation(.smooth) { position = .camera(MapCamera(centerCoordinate: t, distance: 1800, heading: 0, pitch: 0)) }
            r.focusTarget = nil
            return
        }
        if let f = loc.fix { r.follow = true; follow(f) }
        else { withAnimation { position = .userLocation(followsHeading: false, fallback: .automatic) } }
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
                .frame(maxHeight: .infinity, alignment: .center)
                .offset(y: geo.size.height * 0.06)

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
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                GlassCircleButton(icon: "square.3.layers.3d", size: 48) { r.showLayers = true }
                GlassCircleButton(icon: "antenna.radiowaves.left.and.right", tint: .radar, size: 48, badge: m.near.unheard) { m.near.open = true }
                GlassCircleButton(icon: s.voice ? "speaker.wave.2.fill" : "speaker.slash.fill", size: 48) {
                    s.voice.toggle()
                    m.show(s.voice ? "Голосовые подсказки включены" : "Голос выключен", icon: s.voice ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
                if abs(camHeading) > 2 && !r.follow {
                    GlassCircleButton(icon: "location.north.line.fill", size: 48) {
                        withAnimation { position = .camera(MapCamera(centerCoordinate: r.mapCenter ?? Demo.home, distance: camDistance, heading: 0, pitch: 0)) }
                    }
                    .rotationEffect(.degrees(-camHeading))
                }
                GlassCircleButton(icon: r.follow ? "location.fill" : "location", tint: r.follow ? .blue : nil, size: 48) { r.recenter() }
            }
        }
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
    @State private var pressed = false
    var body: some View {
        VStack(spacing: 10) {
            Button { m.radar.showTypes = true } label: {
                Image(systemName: "plus").font(.system(size: 20, weight: .bold)).frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            Button {
                Task { await m.radar.report(type: "dps") }
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "light.beacon.max.fill").font(.system(size: 26, weight: .bold))
                    Text("Тут ДПС").font(.system(size: 11, weight: .heavy))
                }
                .foregroundStyle(.white)
                .frame(width: 82, height: 82)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.tint(Color.radar.opacity(0.9)).interactive(), in: .circle)
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in Haptic.heavy(); m.radar.showTypes = true })
        }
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
