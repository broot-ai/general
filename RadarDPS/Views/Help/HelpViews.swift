import SwiftUI
import PhotosUI
import MapKit

struct HelpTab: View {
    @Environment(AppModel.self) private var m
    @State private var mode = 0
    @State private var preset: String?
    @State private var filter: String?
    @State private var histOpen = false

    var body: some View {
        @Bindable var am = m
        let h = m.help
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("", selection: $mode) {
                        Text("Мне нужна помощь").tag(0)
                        Text("Помочь другим").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.top, 4)
                    if mode == 0 { needView } else { helpView }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .animation(.snappy, value: mode)
            }
            .background(Color(.systemGroupedBackground))
            .scrollIndicators(.hidden)
            .refreshable { await h.load() }
            .navigationTitle("Помощь на дороге")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $am.showHelpCreate, onDismiss: { preset = nil }) { HelpCreateView(preset: preset) }
            .sheet(item: Binding(get: { m.openHelpId.map { IdBox(id: $0) } }, set: { m.openHelpId = $0?.id })) { b in
                HelpDetailView(id: b.id).presentationDetents([.large])
            }
            .sheet(item: Binding(get: { h.shareItem }, set: { h.shareItem = $0 })) { s in ShareSheet(items: [s.text]) }
            .onAppear { if h.helpingNow != nil && h.activeOwn == nil { mode = 1 } }
        }
    }

    @ViewBuilder private var needView: some View {
        let h = m.help
        if let a = h.activeOwn {
            HelpProgressCard(help: a)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "sos.circle.fill").font(.system(size: 40)).foregroundStyle(.white, Color.radar)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Что случилось?").font(.title3.bold())
                        Text("Выберите — водители рядом получат уведомление").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(HelpType.all) { t in
                        Button { preset = t.id; m.showHelpCreate = true; Haptic.light() } label: {
                            HStack(spacing: 10) {
                                IconTile(icon: t.icon, color: t.color, size: 36)
                                Text(t.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).multilineTextAlignment(.leading).lineLimit(2)
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, minHeight: 58)
                            .background(Color(.tertiarySystemGroupedBackground), in: .rect(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))

            Button { phoneCall("112") } label: {
                HStack(spacing: 12) {
                    IconTile(icon: "phone.fill", color: .red, size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Экстренный вызов 112").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Text("Если есть пострадавшие или угроза жизни").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
            }
            .buttonStyle(.plain)
        }
        let mine = h.history.filter { $0.isOwn }
        if !mine.isEmpty { historyCard("Мои прошлые заявки", mine) }
    }

    @ViewBuilder private var helpView: some View {
        let h = m.help
        if let a = h.helpingNow { HelpProgressCard(help: a) }
        Toggle(isOn: Binding(get: { m.me?.helpNotify != false }, set: { v in Task { await setNotify(v) } })) {
            Label("Сообщать о просьбах рядом", systemImage: "bell.badge.fill")
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
        let list = h.open.filter { filter == nil || $0.type == filter }.sorted { ($0.dist ?? 1e9) < ($1.dist ?? 1e9) }
        if !h.open.isEmpty {
            Map(initialPosition: .automatic) {
                ForEach(h.open) { x in
                    Annotation(x.typeName ?? x.kind.name, coordinate: x.coord) {
                        Image(systemName: x.kind.icon).font(.caption.bold()).foregroundStyle(.white).frame(width: 30, height: 30)
                            .background(x.kind.color, in: .circle).overlay(Circle().stroke(.white, lineWidth: 2))
                            .onTapGesture { m.openHelpId = x.id }
                    }
                }
                UserAnnotation()
            }
            .frame(height: 180)
            .clipShape(.rect(cornerRadius: 22))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("Все", nil)
                    ForEach(HelpType.all.filter { t in h.open.contains { $0.type == t.id } }) { t in chip(t.name, t.id) }
                }
            }
        }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Просят помощи рядом").font(.headline)
                Spacer()
                Text("\(list.count)").font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
            if list.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill").font(.title).foregroundStyle(.green)
                    Text(h.loaded ? "Рядом никто не просит помощи" : "Загружаю…").font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 22)
            }
            ForEach(list) { x in
                Button { m.openHelpId = x.id } label: { HelpRow(help: x) }.buttonStyle(.plain)
                if x.id != list.last?.id { Divider().padding(.leading, 70) }
            }
        }
        .padding(.bottom, 6)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
        let helped = h.history.filter { $0.isHelping }
        if !helped.isEmpty { historyCard("Кому я помог", helped) }
    }

    private func chip(_ t: String, _ id: String?) -> some View {
        Button { withAnimation(.snappy) { filter = id }; Haptic.select() } label: {
            Text(t).font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 7)
                .foregroundStyle(filter == id ? .white : .primary)
                .background(filter == id ? Color.radar : Color(.secondarySystemGroupedBackground), in: .capsule)
        }
        .buttonStyle(.plain)
    }

    private func historyCard(_ title: String, _ list: [Help]) -> some View {
        VStack(spacing: 0) {
            Button { withAnimation(.snappy) { histOpen.toggle() } } label: {
                HStack {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text("\(list.count)").foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary).rotationEffect(.degrees(histOpen ? 0 : -90))
                }
                .padding(16).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if histOpen {
                ForEach(list) { x in Button { m.openHelpId = x.id } label: { HelpRow(help: x) }.buttonStyle(.plain) }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
    }

    private func setNotify(_ v: Bool) async {
        if let r: MeResp = try? await API.shared.patch("/api/me", ["helpNotify": v]) { m.me = r.me }
        else { m.me?.helpNotify = v }
    }
}

struct HelpProgressCard: View {
    let help: Help
    @Environment(AppModel.self) private var m

    private var step: Int {
        switch help.status {
        case "open": return 0
        case "accepted": return 1
        case "arrived": return 2
        case "done": return 3
        default: return 0
        }
    }

    var body: some View {
        let steps = help.isOwn ? ["Отправлено", "Едут к вам", "На месте", "Готово"] : ["Принято", "Вы в пути", "На месте", "Готово"]
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconTile(icon: help.kind.icon, color: help.kind.color, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(help.isOwn ? "Ваша заявка" : "Вы помогаете").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(help.typeName ?? help.kind.name).font(.headline)
                }
                Spacer()
                if let e = (help.isOwn ? help.helper?.eta : nil), help.status == "accepted" {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(Fmt.time(e)).font(.title3.bold()).foregroundStyle(.blue)
                        Text("до приезда").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    VStack(spacing: 6) {
                        ZStack {
                            Circle().fill(i <= step ? help.kind.color : Color(.tertiarySystemFill)).frame(width: 22, height: 22)
                            if i < step { Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(.white) }
                            else if i == step { Circle().fill(.white).frame(width: 8, height: 8) }
                        }
                        Text(s).font(.caption2.weight(i == step ? .bold : .regular)).foregroundStyle(i <= step ? .primary : .secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .background(alignment: .top) {
                        if i < steps.count - 1 {
                            Rectangle().fill(i < step ? help.kind.color : Color(.tertiarySystemFill)).frame(height: 3).offset(x: 40, y: 9.5).padding(.horizontal, 14)
                        }
                    }
                }
            }
            if help.status == "open", help.isOwn {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Ищем водителя рядом" + (help.notified.map { " · уведомили \($0)" } ?? "")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            let other = help.isOwn ? help.helper : help.owner
            if let p = other, help.status != "open" {
                HStack(spacing: 10) {
                    Avatar(id: p.id, name: p.name ?? "В", size: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.name ?? "Водитель").font(.subheadline.weight(.semibold))
                        Text([p.car, p.color, p.plate].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ").ifEmpty(help.addr ?? "")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                }
            }
            HStack(spacing: 8) {
                if help.status != "open" {
                    Button { CallManager.shared.call(helpId: help.id) } label: { Label("Позвонить", systemImage: "phone.fill").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(.green)
                    Button { m.tab = .chats; m.openRoom = "h\(help.id)" } label: { Image(systemName: "bubble.left.fill").frame(width: 30) }.buttonStyle(.glass)
                }
                if help.isHelping && help.status == "accepted" {
                    Button { m.radar.choose(SearchItem(name: help.typeName ?? "Заявка", addr: help.addr, lat: help.lat, lon: help.lon)); m.help.autoNav = true } label: { Image(systemName: "location.north.line.fill").frame(width: 30) }.buttonStyle(.glass)
                }
                Button { m.openHelpId = help.id } label: { Text(help.status == "open" ? "Подробнее" : "Ещё").frame(maxWidth: help.status == "open" ? .infinity : nil) }.buttonStyle(.glass)
            }
            .controlSize(.large)
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(help.kind.color.opacity(0.35), lineWidth: 1.5))
    }
}

struct IdBox: Identifiable { let id: Int }

struct HelpRow: View {
    let help: Help
    var body: some View {
        let t = help.kind
        HStack(spacing: 12) {
            IconTile(icon: t.icon, color: t.color, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(help.typeName ?? t.name).font(.body.weight(.semibold)).lineLimit(1)
                    Spacer()
                    if let p = help.priceText, !p.isEmpty { Text(p).font(.subheadline.weight(.semibold)).foregroundStyle(.green) }
                }
                Text([help.addr, help.dist.map { Fmt.dist($0) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    StatusPill(status: help.status, text: help.statusText)
                    Text(Fmt.ago(help.created)).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

struct StatusPill: View {
    let status: String
    var text: String?
    var body: some View {
        let c: Color = switch status {
        case "open": .orange
        case "accepted": .blue
        case "arrived": .green
        case "done": .green
        default: .gray
        }
        Pill(text: text ?? status, color: c)
    }
}

struct ActiveHelpCard: View {
    let help: Help
    @Environment(AppModel.self) private var m
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                IconTile(icon: help.kind.icon, color: help.kind.color, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(help.isOwn ? "Ваша заявка" : "Вы помогаете").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(help.typeName ?? help.kind.name).font(.headline)
                }
                Spacer()
                StatusPill(status: help.status, text: help.statusText)
            }
            if help.isOwn, let hp = help.helper {
                HStack(spacing: 10) {
                    Avatar(id: hp.id, name: hp.name ?? "П", size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(hp.name ?? "Помощник").font(.subheadline.weight(.semibold))
                        Text([hp.car, hp.color, hp.plate].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let e = hp.eta { Text("≈ " + Fmt.time(e)).font(.subheadline.bold()).foregroundStyle(.blue) }
                }
            }
            HStack(spacing: 10) {
                Button { m.openHelpId = help.id } label: { Text("Открыть").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent)
                if help.status != "open" {
                    Button { CallManager.shared.call(helpId: help.id) } label: { Image(systemName: "phone.fill").frame(width: 34) }.buttonStyle(.glass)
                    Button { m.tab = .chats; m.openRoom = "h\(help.id)" } label: { Image(systemName: "bubble.left.fill").frame(width: 34) }.buttonStyle(.glass)
                }
            }
        }
        .padding(16)
        .glassEffect(.regular.tint(help.kind.color.opacity(0.12)), in: .rect(cornerRadius: 26))
    }
}

struct HelpDetailView: View {
    let id: Int
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    @State private var showAccept = false
    @State private var confirm: String?
    @State private var photo: Int?

    var body: some View {
        let h = m.help.current?.id == id ? m.help.current : nil
        NavigationStack {
            Group {
                if let h { content(h) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .navigationTitle(h?.typeName ?? "Заявка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } }
                if let h, h.isOwn || h.status == "open" {
                    ToolbarItem(placement: .topBarLeading) { Button { Task { await m.help.share(h.id) } } label: { Image(systemName: "square.and.arrow.up") } }
                }
            }
            .background(Color(.systemGroupedBackground))
        }
        .task { await m.help.open(id) }
        .onChange(of: m.help.acceptFor) { showAccept = m.help.acceptFor == id }
        .onAppear { if m.help.acceptFor == id { showAccept = true } }
        .sheet(isPresented: $showAccept, onDismiss: { m.help.acceptFor = nil }) { if let h { AcceptView(help: h) } }
        .sheet(item: Binding(get: { photo.map { IdBox(id: $0) } }, set: { photo = $0?.id })) { b in
            RemoteImage(url: API.shared.fileURL(b.id), mode: .fit).background(.black).ignoresSafeArea()
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            if let c = confirm, let h {
                Button(confirmTitle, role: c == "done" ? nil : .destructive) { Task { await m.help.setStatus(h.id, c) } }
            }
        }
    }

    private var confirmTitle: String {
        switch confirm {
        case "cancel": return "Отменить заявку?"
        case "decline": return "Отказаться от заявки?"
        case "done": return "Помощь оказана?"
        default: return ""
        }
    }

    @ViewBuilder private func content(_ h: Help) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 14) {
                    IconTile(icon: h.kind.icon, color: h.kind.color, size: 58)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(h.typeName ?? h.kind.name).font(.title2.bold())
                        HStack { StatusPill(status: h.status, text: h.statusText); Text(Fmt.ago(h.created)).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    if let p = h.priceText, !p.isEmpty { Text(p).font(.title3.bold()).foregroundStyle(.green) }
                }
                .cardStyle()

                Map(initialPosition: .region(MKCoordinateRegion(center: h.coord, latitudinalMeters: 1500, longitudinalMeters: 1500))) {
                    Marker(h.typeName ?? "", systemImage: "sos", coordinate: h.coord).tint(h.kind.color)
                    if let p = h.helper?.pos { Annotation(h.helper?.name ?? "", coordinate: .init(latitude: p.lat, longitude: p.lon)) { Image(systemName: "car.fill").foregroundStyle(.white).padding(7).background(.green, in: .circle) } }
                    UserAnnotation()
                }
                .frame(height: 190)
                .clipShape(.rect(cornerRadius: 22))
                .overlay(alignment: .bottomLeading) {
                    Text([h.addr, h.dist.map { Fmt.dist($0) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6).glassEffect(.regular, in: .capsule).padding(10)
                }

                if !(h.lines ?? []).isEmpty || !(h.descr ?? "").isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(h.lines ?? [], id: \.self) { l in Label(l, systemImage: "checkmark.circle.fill").font(.subheadline) }
                        if let d = h.descr, !d.isEmpty { Text(d).font(.body).padding(.top, 4) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).cardStyle()
                }
                if let ph = h.photos, !ph.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ph, id: \.self) { p in
                                RemoteImage(url: API.shared.fileURL(p)).frame(width: 120, height: 120).clipShape(.rect(cornerRadius: 16)).onTapGesture { photo = p }
                            }
                        }
                    }
                }
                if let o = h.owner, !h.isOwn { person("Просит помощь", o, h) }
                if let hp = h.helper, h.status != "open" { person(h.isOwn ? "Помощник" : "Вы", hp, h) }
                if h.isOwn, h.status == "open", let n = h.notified {
                    Label("Разослано водителям рядом: \(n)", systemImage: "paperplane.fill").font(.footnote).foregroundStyle(.secondary)
                }
                actions(h)
            }
            .padding(16)
        }
    }

    private func person(_ title: String, _ p: HelpPerson, _ h: Help) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Avatar(id: p.id, name: p.name ?? "В", size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    HStack { Text(p.name ?? "Водитель").font(.headline); if let r = p.rating { Label(String(format: "%.1f", r), systemImage: "star.fill").font(.caption.bold()).foregroundStyle(.orange) } }
                    let car = [p.car, p.color, p.plate].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                    if !car.isEmpty { Text(car).font(.caption).foregroundStyle(.secondary) }
                    if let e = p.eta, h.status == "accepted" { Text("Приедет примерно через " + Fmt.time(e)).font(.caption.weight(.semibold)).foregroundStyle(.blue) }
                }
                Spacer()
            }
            if let ph = p.photo { RemoteImage(url: API.shared.fileURL(ph)).frame(height: 150).clipShape(.rect(cornerRadius: 16)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).cardStyle()
    }

    @ViewBuilder private func actions(_ h: Help) -> some View {
        VStack(spacing: 10) {
            if h.status == "open" && !h.isOwn {
                Button { showAccept = true } label: { Label("Помогу", systemImage: "hand.raised.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6) }
                    .buttonStyle(.glassProminent).controlSize(.large)
                Button { m.radar.choose(SearchItem(name: h.typeName ?? "Заявка", addr: h.addr, lat: h.lat, lon: h.lon)); dismiss() } label: { Label("Показать маршрут", systemImage: "arrow.triangle.turn.up.right.diamond").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
            }
            if ["accepted", "arrived"].contains(h.status) && (h.isOwn || h.isHelping) {
                HStack(spacing: 10) {
                    Button { CallManager.shared.call(helpId: h.id) } label: { Label("Позвонить", systemImage: "phone.fill").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(.green)
                    Button { dismiss(); m.tab = .chats; m.openRoom = "h\(h.id)" } label: { Label("Чат", systemImage: "bubble.left.fill").frame(maxWidth: .infinity) }.buttonStyle(.glass)
                }
                .controlSize(.large)
                let other = h.isOwn ? h.helper : h.owner
                if let ph = other?.phone, !ph.isEmpty, h.callBot != true || h.isHelping {
                    Button { phoneCall(ph) } label: { Label("Позвонить на \(ph)", systemImage: "phone.arrow.up.right").frame(maxWidth: .infinity) }.buttonStyle(.glass)
                }
            }
            if h.isHelping && h.status == "accepted" {
                Button { m.radar.choose(SearchItem(name: h.typeName ?? "Заявка", addr: h.addr, lat: h.lat, lon: h.lon)); m.help.autoNav = true; dismiss() } label: { Label("Навигация к водителю", systemImage: "location.north.line.fill").frame(maxWidth: .infinity) }.buttonStyle(.glass)
                Button { Task { await m.help.setStatus(h.id, "arrived") } } label: { Label("Я на месте", systemImage: "mappin.circle.fill").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent)
            }
            if h.isOwn && ["accepted", "arrived"].contains(h.status) {
                Button { confirm = "done" } label: { Label("Помощь оказана", systemImage: "checkmark.seal.fill").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).tint(.green)
            }
            if h.isHelping && ["accepted", "arrived"].contains(h.status) {
                Button(role: .destructive) { confirm = "decline" } label: { Text("Отказаться").frame(maxWidth: .infinity) }.buttonStyle(.glass)
            }
            if h.isOwn && h.isActive {
                Button(role: .destructive) { confirm = "cancel" } label: { Text("Отменить заявку").frame(maxWidth: .infinity) }.buttonStyle(.glass)
            }
            if h.isOwn && h.status == "done" && h.rating == nil && h.helper != nil {
                VStack(spacing: 8) {
                    Text("Оцените помощь").font(.headline)
                    HStack(spacing: 12) {
                        ForEach(1...5, id: \.self) { s in
                            Button { Task { await m.help.rate(h.id, s) } } label: { Image(systemName: "star.fill").font(.title).foregroundStyle(.orange) }.buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: .infinity).cardStyle()
            }
            if let r = h.rating { Label("Оценка: \(r) из 5", systemImage: "star.fill").foregroundStyle(.orange) }
        }
    }
}

struct AcceptView: View {
    let help: Help
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    @State private var f = AcceptForm()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Как вас зовут", text: $f.name)
                    Toggle(isOn: $f.callBot) { Label("Звонок через бота (номер скрыт)", systemImage: "phone.badge.waveform") }
                    if !f.callBot { TextField("Телефон", text: $f.phone).keyboardType(.phonePad) }
                } header: { Text("Связь") } footer: { Text("При звонке через бота водитель увидит только кнопку «Позвонить» — ваш номер останется скрыт.") }
                Section("Ваша машина") {
                    TextField("Госномер", text: $f.plate).textInputAutocapitalization(.characters)
                        .onChange(of: f.plate) { f.plate = Plate.norm(f.plate) }
                    TextField("Марка и модель", text: $f.car)
                    TextField("Цвет", text: $f.color)
                    Toggle(isOn: $f.photo) { Label("Показать фото машины", systemImage: "car.side") }
                    Toggle(isOn: $f.share) { Label("Показывать, где я еду", systemImage: "location.fill") }
                }
                Section {
                    Button {
                        Task { if await m.help.accept(help.id, f) { dismiss() } }
                    } label: {
                        HStack { Spacer(); if m.help.busy { ProgressView() } else { Text("Принять заявку").bold() }; Spacer() }
                    }
                    .disabled(f.name.trimmed.isEmpty || (!f.callBot && f.phone.filter(\.isNumber).count < 10))
                }
            }
            .navigationTitle("Помочь водителю")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
            .onAppear {
                let me = m.me
                f.name = me?.name ?? ""
                f.phone = me?.phone ?? ""
                f.plate = me?.car?.plate ?? ""
                f.car = me?.car?.model ?? ""
                f.color = me?.car?.color ?? ""
                f.callBot = AppSettings.shared.callBot
                f.photo = me?.car?.photo != nil
            }
        }
    }
}

struct HelpCreateView: View {
    var preset: String? = nil
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    @State private var d = HelpDraft()
    @State private var picks: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var placeLabel = "Моё местоположение"

    var body: some View {
        NavigationStack {
            Form {
                Section("Что случилось?") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(HelpType.all) { t in
                            Button { withAnimation(.snappy) { d.type = t.id; d.answers = [:] }; Haptic.select() } label: {
                                VStack(spacing: 6) {
                                    IconTile(icon: t.icon, color: t.color, size: 44)
                                    Text(t.name).font(.caption.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2).foregroundStyle(.primary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 92)
                                .background(d.type == t.id ? t.color.opacity(0.18) : Color.clear, in: .rect(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(d.type == t.id ? t.color : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                if let spec = HelpQuestions.spec[d.type] {
                    ForEach(spec.q, id: \.k) { q in
                        Section(q.l + (q.req ? " *" : "")) { question(q) }
                    }
                    Section("Подробности" + (spec.req ? " *" : "")) {
                        TextField(spec.d, text: $d.descr, axis: .vertical).lineLimit(3...6)
                    }
                }
                Section("Фото") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(d.photos.enumerated()), id: \.offset) { i, img in
                                Image(uiImage: img).resizable().scaledToFill().frame(width: 76, height: 76).clipShape(.rect(cornerRadius: 12))
                                    .overlay(alignment: .topTrailing) {
                                        Button { d.photos.remove(at: i) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.white, .black.opacity(0.6)) }.padding(3)
                                    }
                            }
                            if d.photos.count < 4 {
                                PhotosPicker(selection: $picks, maxSelectionCount: 4 - d.photos.count, matching: .images) {
                                    Image(systemName: "photo.on.rectangle.angled").font(.title2).frame(width: 76, height: 76).background(.quaternary, in: .rect(cornerRadius: 12))
                                }
                                Button { camera = true } label: {
                                    Image(systemName: "camera.fill").font(.title2).frame(width: 76, height: 76).background(.quaternary, in: .rect(cornerRadius: 12))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                Section("Оплата") {
                    Picker("Оплата", selection: $d.pm) {
                        Text("Бесплатно").tag("free")
                        Text("Договоримся").tag("deal")
                        Text("Сумма").tag("sum")
                    }
                    .pickerStyle(.segmented)
                    if d.pm == "sum" { TextField("Сколько готовы заплатить, ₽", text: $d.price).keyboardType(.numberPad) }
                }
                Section("Где вы") {
                    Label(placeLabel, systemImage: d.coord == nil ? "location.fill" : "mappin.and.ellipse")
                    Button { pickPlace() } label: { Label("Указать точку на карте", systemImage: "map") }
                    if d.coord != nil { Button("Использовать моё местоположение") { d.coord = nil; placeLabel = "Моё местоположение" } }
                }
                Section {
                    TextField("Телефон для связи (необязательно)", text: $d.phone).keyboardType(.phonePad)
                } footer: { Text("Заявку увидят водители рядом и получат уведомление. Номер увидит только тот, кто примет заявку.") }
            }
            .navigationTitle("Попросить помощь")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(role: .close) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { if await m.help.create(d) != nil { dismiss() } } } label: { if m.help.busy { ProgressView() } else { Text("Отправить").bold() } }
                        .buttonStyle(.glassProminent)
                        .disabled(!valid || m.help.busy)
                }
            }
            .onChange(of: picks) { Task { d.photos += await loadPicked(picks); picks = [] } }
            .sheet(isPresented: $camera) { CameraPicker { d.photos.append($0) }.ignoresSafeArea() }
            .onAppear {
                if let p = m.pendingDraft {
                    d = p
                    m.pendingDraft = nil
                    placeLabel = "Точка на карте"
                    if let c = p.coord { Task { if let r: ReverseResp = try? await API.shared.get("/api/reverse", ["x": "1", "lat": String(format: "%.6f", c.latitude), "lon": String(format: "%.6f", c.longitude)]) { placeLabel = r.addr ?? r.street ?? placeLabel } } }
                    return
                }
                d.phone = m.me?.phone ?? ""
                if Demo.on { d.type = "fuel"; d.answers = ["fuel": "АИ-95"]; d.pm = "sum"; d.price = "500" }
                if let preset, d.type.isEmpty { d.type = preset }
            }
        }
    }

    private var valid: Bool {
        guard let spec = HelpQuestions.spec[d.type] else { return false }
        for q in spec.q where q.req { if (d.answers[q.k] ?? "").trimmed.isEmpty { return false } }
        if spec.req && d.descr.trimmed.count < 10 { return false }
        return true
    }

    @ViewBuilder private func question(_ q: HelpQuestion) -> some View {
        if !q.o.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(q.o, id: \.self) { o in
                        let on = d.answers[q.k] == o
                        Button { d.answers[q.k] = on ? nil : o; Haptic.select() } label: {
                            Text(o).font(.subheadline.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 8)
                                .foregroundStyle(on ? .white : .primary)
                                .background(on ? Color.radar : Color(.tertiarySystemFill), in: .capsule)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        if q.text || q.number {
            TextField(q.ph, text: Binding(get: { q.o.contains(d.answers[q.k] ?? "") ? "" : (d.answers[q.k] ?? "").replacingOccurrences(of: q.suf, with: "") }, set: { d.answers[q.k] = $0.isEmpty ? nil : $0 + (q.number ? q.suf : "") }))
                .keyboardType(q.number ? .numberPad : .default)
        }
    }

    private func pickPlace() {
        let draft = d
        dismiss()
        m.radar.enterPick { c in
            var nd = draft
            nd.coord = c
            Task {
                m.tab = .help
                try? await Task.sleep(for: .milliseconds(300))
                m.pendingDraft = nd
                m.showHelpCreate = true
            }
        }
    }
}
