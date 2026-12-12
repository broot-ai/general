import SwiftUI
import MapKit

struct ReportSheet: View {
    let report: Report
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    @State private var share = false

    var body: some View {
        let r = m.radar.selected ?? report
        let t = r.kind
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                IconTile(icon: t.icon, color: t.color, size: 54)
                VStack(alignment: .leading, spacing: 3) {
                    Text(t.name).font(.title2.bold())
                    Text(r.addr ?? "").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
            }
            HStack(spacing: 8) {
                Pill(text: "Отмечено " + Fmt.ago(r.created), icon: "clock")
                if let e = r.expires { Pill(text: "ещё " + Fmt.time(Double(max(60, e - nowS()))), icon: "hourglass") }
                if let f = LocationService.shared.fix { Pill(text: Fmt.dist(Geo.dist(f.coord, r.coord)), icon: "location.fill", color: .blue) }
            }
            HStack(spacing: 16) {
                Label("\(r.confirms ?? 0) подтвердили", systemImage: "hand.thumbsup.fill").foregroundStyle(.green)
                Label("\(r.denies ?? 0) уехали", systemImage: "hand.thumbsdown.fill").foregroundStyle(.secondary)
            }.font(.subheadline)
            if r.mine == true {
                Text("Это ваша отметка").font(.footnote).foregroundStyle(.secondary)
            }
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button { Task { await m.radar.vote(r.id, 1) } } label: {
                        Label(r.my == 1 ? "Вы подтвердили" : "Ещё стоят", systemImage: "checkmark").frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent).tint(.green).controlSize(.large).disabled(r.mine == true || r.my == 1)
                    Button { Task { await m.radar.vote(r.id, -1) } } label: {
                        Label(r.my == -1 ? "Отмечено" : "Уехали", systemImage: "xmark").frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glass).controlSize(.large).disabled(r.mine == true || r.my == -1)
                }
            }
            HStack(spacing: 10) {
                actionTile("arrow.triangle.turn.up.right.diamond.fill", "Маршрут", .blue) { m.radar.choose(SearchItem(name: t.name, addr: r.addr, lat: r.lat, lon: r.lon)); dismiss() }
                actionTile("square.and.arrow.up", "Поделиться", .primary) { share = true }
                if r.mine == true || m.me?.isMod == true {
                    actionTile("trash", "Удалить", .red) { Task { await m.radar.remove(r.id) } }
                }
            }
        }
        .padding(22)
        .sheet(isPresented: $share) {
            ShareSheet(items: ["\(t.name): \(r.addr ?? "")\nhttps://maps.apple.com/?ll=\(r.lat),\(r.lon)\n" + (AppModel.shared.bot.map { "https://t.me/\($0)?startapp=r\(r.id)" } ?? "")])
        }
    }
}

extension ReportSheet {
    func actionTile(_ icon: String, _ title: String, _ c: Color, _ a: @escaping () -> Void) -> some View {
        Button { Haptic.light(); a() } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                Text(title).font(.caption.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(c)
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

struct TypePicker: View {
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    @State private var type = "dps"
    @State private var addr: String?
    @State private var sending = false

    var body: some View {
        let t = ReportType.of(type)
        VStack(spacing: 18) {
            HStack(spacing: 14) {
                IconTile(icon: t.icon, color: t.color, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Отметить: \(t.name)").font(.title3.bold())
                    Label(addr ?? "Определяю адрес…", systemImage: "location.fill").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ReportType.all) { rt in
                        Button { withAnimation(.snappy) { type = rt.id }; Haptic.select() } label: {
                            Label(rt.name, systemImage: rt.icon)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(type == rt.id ? .white : .primary)
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .background(type == rt.id ? rt.color : Color(.tertiarySystemFill), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(type == rt.id ? .isSelected : [])
                    }
                }
            }
            Text("Отметку увидят водители рядом, и она пропадёт сама, когда её перестанут подтверждать.")
                .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 10) {
                Button {
                    sending = true
                    Task { await m.radar.report(type: type); sending = false; dismiss() }
                } label: {
                    HStack { if sending { ProgressView().tint(.white) }; Text("Подтвердить отметку").font(.headline) }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent).tint(t.color).controlSize(.large).disabled(sending)
                HStack(spacing: 10) {
                    Button {
                        let tp = type
                        dismiss()
                        m.radar.enterPick { c in Task { await m.radar.report(type: tp, at: c) } }
                    } label: { Label("Другое место", systemImage: "mappin.and.ellipse").frame(maxWidth: .infinity) }
                        .buttonStyle(.glass)
                    Button("Отмена", role: .cancel) { dismiss() }.buttonStyle(.glass).frame(maxWidth: .infinity)
                }
                .controlSize(.large)
            }
        }
        .padding(20)
        .task {
            guard let c = await LocationService.shared.current(timeout: 6)?.coord ?? m.radar.mapCenter else { addr = "Место не определено"; return }
            if let req = MKReverseGeocodingRequest(location: CLLocation(latitude: c.latitude, longitude: c.longitude)), let it = try? await req.mapItems.first {
                addr = it.address?.shortAddress ?? it.name ?? "Рядом с вами"
            } else { addr = m.radar.street.isEmpty ? "Рядом с вами" : m.radar.street }
        }
    }
}

struct SearchSheet: View {
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    @State private var sugg: [String] = []
    @State private var results: [SearchItem] = []
    @State private var busy = false
    @State private var chip: String?
    @FocusState private var focus: Bool

    static let chips: [(String, String)] = [("Рядом", "location.circle"), ("Зарядки", "bolt.car"), ("АЗС", "fuelpump"), ("Шиномонтаж", "tire"), ("Автомойка", "car.side.and.exclamationmark"), ("Парковка", "parkingsign.circle"), ("Кафе", "cup.and.saucer"), ("Аптека", "cross.case")]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Self.chips, id: \.0) { c in
                                Button { Task { await runChip(c.0) } } label: {
                                    Label(c.0, systemImage: c.1).font(.subheadline.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 8)
                                }
                                .buttonStyle(.plain)
                                .glassEffect(chip == c.0 ? .regular.tint(Color.radar.opacity(0.35)).interactive() : .regular.interactive(), in: .capsule)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                    .listRowBackground(Color.clear)
                }
                if busy { HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear) }
                if !sugg.isEmpty && results.isEmpty {
                    Section {
                        ForEach(sugg, id: \.self) { s in
                            Button { q = s; Task { await search(s) } } label: { Label(s, systemImage: "magnifyingglass").foregroundStyle(.primary) }
                        }
                    }
                }
                if !results.isEmpty {
                    Section(chip ?? "Результаты") {
                        ForEach(results) { it in row(it) }
                    }
                }
                if q.isEmpty && results.isEmpty && !AppSettings.shared.recent.isEmpty {
                    Section("Недавние") {
                        ForEach(AppSettings.shared.recent) { it in row(it, recent: true) }
                        Button("Очистить историю", role: .destructive) { AppSettings.shared.recent = [] }
                    }
                }
                if m.radar.route != nil, !results.isEmpty || q.isEmpty {
                    Section {
                        Button { Task { await along("АЗС") } } label: { Label("АЗС по маршруту", systemImage: "fuelpump.fill") }
                        Button { Task { await along("Кафе") } } label: { Label("Кафе по маршруту", systemImage: "cup.and.saucer.fill") }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Поиск")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Адрес, место или организация")
            .searchFocused($focus)
            .onSubmit(of: .search) { Task { await search(q) } }
            .task(id: q) {
                guard q.count >= 2, chip == nil || !q.isEmpty else { sugg = []; return }
                try? await Task.sleep(for: .milliseconds(280))
                sugg = await Completer.shared.suggest(q, near: here)
                if results.isEmpty == false && !q.isEmpty { results = [] ; chip = nil }
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
            .onAppear {
                if let pq = m.radar.pendingQuery { m.radar.pendingQuery = nil; q = pq; Task { await search(pq) }; return }
                if !Demo.on { focus = true } else { Task { await runChip("АЗС") } }
            }
        }
    }

    private var here: CLLocationCoordinate2D? { LocationService.shared.fix?.coord ?? m.radar.mapCenter }
    private var lat: String? { (LocationService.shared.fix?.coord ?? m.radar.mapCenter).map { String(format: "%.5f", $0.latitude) } }
    private var lon: String? { (LocationService.shared.fix?.coord ?? m.radar.mapCenter).map { String(format: "%.5f", $0.longitude) } }

    @ViewBuilder private func row(_ it: SearchItem, recent: Bool = false) -> some View {
        Button {
            dismiss()
            m.radar.showPoint(it)
        } label: {
            HStack(spacing: 12) {
                IconTile(icon: recent ? "clock.arrow.circlepath" : icon(it), color: recent ? .gray : .radar, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(it.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                    Text([it.cat, it.addr].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let a = it.avail { Text("Свободно \(a.free) из \(a.total)").font(.caption.weight(.semibold)).foregroundStyle(a.free > 0 ? .green : .red) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    if let d = it.dist { Text(Fmt.dist(d)).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                    if let dt = it.detour { Text("+" + Fmt.time(dt)).font(.caption2).foregroundStyle(.orange) }
                }
            }
        }
        .swipeActions {
            Button { dismiss(); m.radar.choose(it) } label: { Label("Маршрут", systemImage: "arrow.triangle.turn.up.right.diamond.fill") }.tint(.blue)
        }
    }

    private func icon(_ it: SearchItem) -> String {
        let c = (it.cat ?? "").lowercased()
        if c.contains("азс") || c.contains("заправ") { return "fuelpump.fill" }
        if c.contains("заряд") { return "bolt.car.fill" }
        if c.contains("шин") { return "tire" }
        if c.contains("мойк") { return "drop.fill" }
        if c.contains("парков") { return "parkingsign" }
        if c.contains("кафе") || c.contains("ресторан") { return "fork.knife" }
        if c.contains("аптек") { return "cross.case.fill" }
        return "mappin"
    }

    private func search(_ text: String) async {
        guard !text.trimmed.isEmpty else { return }
        busy = true; defer { busy = false }
        chip = nil
        sugg = []
        results = await AppleMaps.search(text, near: here)
        if results.isEmpty { m.show("Ничего не нашлось") }
    }

    private func runChip(_ c: String) async {
        Haptic.select()
        chip = c
        busy = true; defer { busy = false }
        sugg = []
        results = await AppleMaps.category(c, near: here)
    }

    private func along(_ c: String) async {
        guard let rt = m.radar.route else { return }
        busy = true; defer { busy = false }
        chip = c + " по маршруту"
        results = await AppleMaps.along(c, route: rt, from: here)
    }
}

struct PointCardView: View {
    let card: PointCard
    @Environment(AppModel.self) private var m
    var body: some View {
        let it = card.item
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(it.name).font(.title3.bold()).lineLimit(2)
                    Text([it.cat, card.addr].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    if let c = card.cross, !c.isEmpty { Text("Пересечение: " + c).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Button { withAnimation { m.radar.point = nil } } label: { Image(systemName: "xmark").font(.subheadline.bold()).frame(width: 32, height: 32) }
                    .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
            }
            HStack(spacing: 10) {
                Button { m.radar.choose(it, mode: "car") } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "car.fill")
                        Text(card.etaDone ? Fmt.minutes(card.car) : "…").font(.caption.weight(.semibold))
                    }.frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.glassProminent)
                Button { m.radar.choose(it, mode: "walk") } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "figure.walk")
                        Text(card.etaDone ? Fmt.minutes(card.walk) : "…").font(.caption.weight(.semibold))
                    }.frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.glass)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if let p = it.phone, !p.isEmpty { Button { phoneCall(p) } label: { Label("Позвонить", systemImage: "phone.fill") }.buttonStyle(.glass) }
                    if let u = it.url, !u.isEmpty { Button { openURL(u) } label: { Label("Сайт", systemImage: "safari") }.buttonStyle(.glass) }
                    if let c = it.coord {
                        Button { Task { await m.radar.report(type: "dps", at: c) } } label: { Label("ДПС здесь", systemImage: "light.beacon.max.fill") }.buttonStyle(.glass)
                        Button { Task { await m.radar.showRange(c) } } label: { Label("Зона 10 мин", systemImage: "circle.dashed") }.buttonStyle(.glass)
                        Button { openInMaps(c.latitude, c.longitude, name: it.name) } label: { Label("Навигатор", systemImage: "arrow.up.forward.app") }.buttonStyle(.glass)
                    }
                }
            }
            .font(.subheadline)
        }
        .padding(18)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
    }
}

struct RouteCard: View {
    @Environment(AppModel.self) private var m
    var body: some View {
        let r = m.radar
        let s = AppSettings.shared
        VStack(alignment: .leading, spacing: 12) {
            if let rt = r.route {
                HStack(alignment: .firstTextBaseline) {
                    Text(Fmt.time(rt.data.time)).font(.system(size: 30, weight: .bold, design: .rounded))
                    Text(Fmt.dist(rt.data.len)).font(.headline).foregroundStyle(.secondary)
                    Spacer()
                    Button { r.stopNav() } label: { Image(systemName: "xmark").font(.subheadline.bold()).frame(width: 32, height: 32) }
                        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
                }
                Text(r.dest?.name ?? "").font(.subheadline.weight(.medium)).lineLimit(1)
                HStack(spacing: 8) {
                    if rt.hits.isEmpty { Pill(text: "ДПС на маршруте нет", icon: "checkmark.shield.fill", color: .green) }
                    else { Pill(text: "ДПС на маршруте: \(rt.hits.count)", icon: "light.beacon.max.fill", color: .red) }
                    if let d = rt.data.delay, d > 60 { Pill(text: "пробки +" + Fmt.time(d), icon: "car.2.fill", color: .orange) }
                    if rt.data.avoided == true, let b = r.routeInfo?.baseTime { Pill(text: "объезд +" + Fmt.time(max(0, rt.data.time - b)), icon: "arrow.triangle.branch", color: .blue) }
                }
                Toggle(isOn: Binding(get: { s.avoid }, set: { _ in r.toggleAvoid() })) {
                    Label("Объезжать ДПС и камеры", systemImage: "shield.lefthalf.filled")
                }
                .font(.subheadline)
                if !r.alts.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(r.alts.enumerated()), id: \.offset) { i, a in
                                Button { r.pickAlt(i) } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(Fmt.time(a.data.time)).font(.subheadline.bold())
                                        Text(Fmt.dist(a.data.len) + (a.hits.isEmpty ? " · без ДПС" : " · ДПС \(a.hits.count)")).font(.caption).foregroundStyle(.secondary)
                                    }.padding(.horizontal, 12).padding(.vertical, 8)
                                }
                                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                            }
                        }
                    }
                }
                Button { r.startNav() } label: { Label("Поехали", systemImage: "location.north.line.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6) }
                    .buttonStyle(.glassProminent).controlSize(.large)
            } else if r.routeBusy {
                HStack { ProgressView(); Text("Строю маршрут…") }.frame(maxWidth: .infinity)
            }
        }
        .padding(18)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
    }
}

struct NavBanner: View {
    @Environment(AppModel.self) private var m
    var body: some View {
        let r = m.radar
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                Image(systemName: maneuverIcon(r.navNext?.m)).font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 58, height: 58).background(Color(hex: 0x0A84FF).gradient, in: .rect(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.dist(r.navNextDist)).font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                    Text(r.navNext?.msg ?? "Следуйте по маршруту").font(.subheadline).lineLimit(2)
                }
                Spacer()
            }
            HStack {
                Label(Fmt.time(r.remainingTime), systemImage: "clock")
                Text("·")
                Text(Fmt.dist(r.remaining))
                Text("·")
                Text("прибытие " + Fmt.hhmm(Date().addingTimeInterval(r.remainingTime)))
                Spacer()
                Button { r.hud = true } label: { Image(systemName: "rectangle.portrait.on.rectangle.portrait.angled").frame(width: 30, height: 30) }
                    .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
                Button(role: .destructive) { r.stopNav() } label: { Text("Завершить").font(.subheadline.bold()) }
                    .buttonStyle(.glassProminent).tint(.red).controlSize(.small)
            }
            .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}

func maneuverIcon(_ m: String?) -> String {
    let s = (m ?? "").uppercased()
    if s.contains("ARRIVE") { return "flag.checkered" }
    if s.contains("ROUNDABOUT") { return "arrow.triangle.capsulepath" }
    if s.contains("UTURN") || s.contains("U_TURN") { return "arrow.uturn.left" }
    if s.contains("SHARP_LEFT") || s.contains("TURN_LEFT") { return "arrow.turn.up.left" }
    if s.contains("SHARP_RIGHT") || s.contains("TURN_RIGHT") { return "arrow.turn.up.right" }
    if s.contains("BEAR_LEFT") || s.contains("KEEP_LEFT") { return "arrow.up.left" }
    if s.contains("BEAR_RIGHT") || s.contains("KEEP_RIGHT") { return "arrow.up.right" }
    if s.contains("MOTORWAY") || s.contains("ENTER") { return "arrow.merge" }
    return "arrow.up"
}

struct LayersSheet: View {
    @Environment(AppModel.self) private var m
    var body: some View {
        @Bindable var s = AppSettings.shared
        NavigationStack {
            Form {
                Section {
                    Picker("Вид карты", selection: $s.mapType) {
                        ForEach(MapStyleKind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                }
                Section {
                    Toggle(isOn: $s.traffic) { Label("Пробки", systemImage: "car.2.fill") }
                    Toggle(isOn: $s.view3d) { Label("3D‑наклон при движении", systemImage: "view.3d") }
                    Toggle(isOn: $s.courseUp) { Label("Карта по направлению движения", systemImage: "location.north.line") }
                    Toggle(isOn: $s.osmCams) { Label("Камеры из OpenStreetMap", systemImage: "camera.fill") }
                        .onChange(of: s.osmCams) { if let c = LocationService.shared.fix?.coord { Task { await m.radar.loadCams(c) } } }
                }
                Section {
                    Button {
                        if m.radar.rangePolygon.isEmpty, let c = LocationService.shared.fix?.coord ?? m.radar.mapCenter { Task { await m.radar.showRange(c) } } else { m.radar.clearRange() }
                    } label: { Label(m.radar.rangePolygon.isEmpty ? "Куда доеду за 10 минут" : "Скрыть зону 10 минут", systemImage: "circle.dashed") }
                    Button { m.radar.showLayers = false; m.radar.hud = true } label: { Label("Режим HUD (на лобовое стекло)", systemImage: "rectangle.portrait.on.rectangle.portrait.angled") }
                    Toggle(isOn: $s.hudMirror) { Label("Зеркалить HUD", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right") }
                }
                Section("Оповещения") {
                    Picker(selection: $s.alertDist) {
                        ForEach([300, 500, 800, 1000, 1500, 2000], id: \.self) { Text(Fmt.radius($0)).tag($0) }
                    } label: { Label("Предупреждать за", systemImage: "bell.badge.fill") }
                    Toggle(isOn: $s.sound) { Label("Звук", systemImage: "speaker.wave.2.fill") }
                    Toggle(isOn: $s.voice) { Label("Голос", systemImage: "waveform") }
                    Toggle(isOn: $s.vibro) { Label("Вибрация", systemImage: "iphone.radiowaves.left.and.right") }
                }
            }
            .navigationTitle("Слои и настройки")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct HUDView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let sp = Int(((LocationService.shared.fix?.speed ?? 0) * 3.6).rounded())
        let r = m.radar
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 20) {
                Text("\(sp)").font(.system(size: 170, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(r.limit.map { sp > $0 + 5 } == true ? .red : Color(hex: 0x30D158))
                Text("км/ч").font(.system(size: 30, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                if let a = r.alert {
                    HStack(spacing: 14) {
                        Image(systemName: a.icon).font(.system(size: 48, weight: .bold))
                        Text(a.title + " " + Fmt.dist(a.dist)).font(.system(size: 44, weight: .heavy))
                    }
                    .foregroundStyle(a.color == .clear ? .red : Color(hex: 0xFF453A))
                } else if r.nav, let n = r.navNext {
                    HStack(spacing: 14) {
                        Image(systemName: maneuverIcon(n.m)).font(.system(size: 52, weight: .bold))
                        Text(Fmt.dist(r.navNextDist)).font(.system(size: 48, weight: .heavy))
                    }
                    .foregroundStyle(Color(hex: 0x64D2FF))
                }
                if let l = r.limit { Text("Ограничение \(l)").font(.system(size: 28, weight: .bold)).foregroundStyle(.white.opacity(0.6)) }
            }
            .scaleEffect(x: AppSettings.shared.hudMirror ? -1 : 1, y: 1)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onTapGesture { dismiss() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = r.nav }
        .overlay(alignment: .bottom) { Text("Коснитесь, чтобы выйти").font(.footnote).foregroundStyle(.white.opacity(0.35)).padding() }
    }
}
