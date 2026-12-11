import SwiftUI
import PhotosUI
import MapKit

struct ChatsTab: View {
    @Environment(AppModel.self) private var m
    @State private var path: [String] = []
    @State private var query = ""

    var body: some View {
        let c = m.chats
        let rooms = c.rooms.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || (c.preview($0.last)).localizedCaseInsensitiveContains(query) }
        let main = rooms.filter { $0.kind == "main" }
        let rest = rooms.filter { $0.kind != "main" }
        NavigationStack(path: $path) {
            List {
                if let r = main.first {
                    Section {
                        NavigationLink(value: r.room) {
                            HStack(spacing: 14) {
                                IconTile(icon: "person.3.fill", color: .radar, size: 52).clipShape(Circle())
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(r.title).font(.headline)
                                        Spacer()
                                        if let u = r.unread, u > 0 { Text("\(u)").font(.caption.bold()).foregroundStyle(.white).padding(.horizontal, 7).frame(minHeight: 22).background(Color.radar, in: .capsule) }
                                    }
                                    HStack(spacing: 10) {
                                        Label("\(c.members)", systemImage: "person.2.fill")
                                        Label("\(c.online) онлайн", systemImage: "circle.fill").foregroundStyle(.green)
                                    }
                                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    Text((r.lastName.map { $0 + ": " } ?? "") + c.preview(r.last)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }
                Section {
                    if rest.isEmpty {
                        Text(query.isEmpty ? "Здесь появятся переписки по заявкам о помощи и с поддержкой" : "Ничего не найдено").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(rest) { r in
                        NavigationLink(value: r.room) { RoomRow(room: r) }
                            .swipeActions(edge: .leading) {
                                if (r.unread ?? 0) > 0, let last = r.last?.id {
                                    Button { c.setRead(r.room, last) } label: { Label("Прочитано", systemImage: "envelope.open.fill") }.tint(.blue)
                                }
                            }
                    }
                } header: { if !rest.isEmpty { Text("Личные и заявки") } }
                if let g = m.groupLink {
                    Section {
                        Button { m.openTelegram(link: g) } label: { Label("Группа водителей в Telegram", systemImage: "paperplane.fill") }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(14)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Поиск по чатам")
            .refreshable { await c.loadRooms() }
            .navigationTitle("Чаты")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: String.self) { ChatRoomView(room: $0) }
        }
        .onChange(of: m.openRoom) { open() }
        .onAppear { open() }
    }

    private func open() {
        guard let r = m.openRoom else { return }
        m.openRoom = nil
        path = [r]
    }
}

struct RoomRow: View {
    let room: Room
    @Environment(AppModel.self) private var m
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                switch room.kind {
                case "main": IconTile(icon: "person.3.fill", color: .radar, size: 52).clipShape(Circle())
                case "admin", "support": IconTile(icon: "shield.lefthalf.filled", color: .blue, size: 52).clipShape(Circle())
                default: Avatar(id: room.other?.id, name: room.title, size: 52)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if room.kind == "help" { Image(systemName: HelpType.of(room.type).icon).font(.system(size: 10, weight: .bold)).foregroundStyle(.white).frame(width: 20, height: 20).background(HelpType.of(room.type).color, in: .circle).overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2)) }
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    if room.pinned == true { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary) }
                    Text(room.title).font(.body.weight(.semibold)).lineLimit(1)
                    Spacer()
                    if let t = room.lastAt, t > 0 { Text(Calendar.current.isDateInToday(t.date) ? Fmt.clock(t) : Fmt.dayLabel(t)).font(.caption).foregroundStyle(.secondary) }
                }
                HStack(alignment: .top) {
                    Text((room.lastName.map { $0 + ": " } ?? "") + m.chats.preview(room.last)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    if let u = room.unread, u > 0 {
                        Text("\(u)").font(.caption.bold()).foregroundStyle(.white).padding(.horizontal, 7).frame(minWidth: 22, minHeight: 22).background(Color.radar, in: .capsule)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct ChatRoomView: View {
    let room: String
    @Environment(AppModel.self) private var m
    @State private var chat: RoomChat?
    @State private var text = ""
    @State private var replyTo: ChatMsg?
    @State private var editing: ChatMsg?
    @State private var stickers = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var photoView: Int?
    @FocusState private var focus: Bool

    var body: some View {
        Group {
            if let chat { content(chat) } else { ProgressView() }
        }
        .navigationTitle(chat?.head?.title ?? m.chats.rooms.first { $0.room == room }?.title ?? "Чат")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(chat?.head?.title ?? "Чат").font(.headline).lineLimit(1)
                    if let h = chat?.head {
                        Text(h.sub ?? (h.members.map { "\($0) участников" + (h.online.map { ", \($0) онлайн" } ?? "") } ?? "")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if let hid = chat?.head?.help {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { CallManager.shared.call(helpId: hid) } label: { Label("Позвонить", systemImage: "phone.fill") }
                        Button { m.tab = .help; m.openHelpId = hid } label: { Label("Заявка", systemImage: "doc.text") }
                    } label: { Image(systemName: "phone.fill") }
                }
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            let c = m.chats.chat(room)
            chat = c
            c.start()
        }
        .onDisappear { chat?.stop() }
        .onChange(of: picks) {
            Task {
                for img in await loadPicked(picks) { await chat?.sendPhoto(img, caption: text, reply: replyTo?.id) }
                picks = []
                text = ""
                replyTo = nil
            }
        }
        .sheet(isPresented: $camera) { CameraPicker { img in Task { await chat?.sendPhoto(img, caption: "", reply: replyTo?.id) } }.ignoresSafeArea() }
        .sheet(item: Binding(get: { photoView.map { IdBox(id: $0) } }, set: { photoView = $0?.id })) { b in
            ZStack { Color.black.ignoresSafeArea(); RemoteImage(url: API.shared.fileURL(b.id), mode: .fit) }
        }
    }

    @ViewBuilder private func content(_ c: RoomChat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    if !c.noMore && c.loaded {
                        ProgressView().padding().onAppear { Task { await c.loadOlder() } }
                    }
                    ForEach(Array(c.msgs.enumerated()), id: \.element.id) { i, msg in
                        if i == 0 || !Calendar.current.isDate(msg.c.date, inSameDayAs: c.msgs[i - 1].c.date) {
                            Text(Fmt.dayLabel(msg.c)).font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 4)
                                .glassEffect(.regular, in: .capsule).padding(.vertical, 6)
                        }
                        let prev = i > 0 ? c.msgs[i - 1] : nil
                        let next = i + 1 < c.msgs.count ? c.msgs[i + 1] : nil
                        MessageView(msg: msg, chat: c, first: !MessageView.same(prev, msg), last: !MessageView.same(msg, next), onReply: { replyTo = msg; focus = true }, onEdit: { editing = msg; text = msg.t; focus = true }, onPhoto: { photoView = $0 })
                            .id(msg.id)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: c.msgs.last?.id) { if let l = c.msgs.last?.id { withAnimation { proxy.scrollTo(l, anchor: .bottom) } } }
            .background(Image("Wall").resizable().scaledToFill().opacity(0.55).ignoresSafeArea())
            .safeAreaInset(edge: .top) { if let p = c.pin { PinnedHelp(pin: p) } }
            .safeAreaInset(edge: .bottom) { composer(c) }
        }
    }

    private func composer(_ c: RoomChat) -> some View {
        VStack(spacing: 6) {
            if let r = replyTo ?? editing {
                HStack {
                    Image(systemName: editing != nil ? "pencil" : "arrowshape.turn.up.left.fill").foregroundStyle(Color.radar)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(editing != nil ? "Редактирование" : c.name(r.u)).font(.caption.bold()).foregroundStyle(Color.radar)
                        Text(m.chats.preview(r)).font(.caption).lineLimit(1)
                    }
                    Spacer()
                    Button { replyTo = nil; if editing != nil { editing = nil; text = "" } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .glassEffect(.regular, in: .rect(cornerRadius: 18))
            }
            if stickers {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(1...16, id: \.self) { i in
                            let id = String(format: "%03d", i)
                            Button { Task { await c.sendSticker(id) }; stickers = false } label: {
                                StickerImage(id: id).frame(width: 72, height: 72)
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                }
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
            }
            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    Button { camera = true } label: { Label("Камера", systemImage: "camera.fill") }
                    PhotosPicker(selection: $picks, maxSelectionCount: 5, matching: .images) { Label("Фото", systemImage: "photo.on.rectangle") }
                    Button { Task { await c.sendLocation() } } label: { Label("Моя геопозиция", systemImage: "location.fill") }
                    Button { stickers.toggle() } label: { Label("Стикеры", systemImage: "face.smiling") }
                } label: {
                    Image(systemName: "plus").font(.title3.weight(.semibold)).frame(width: 46, height: 46)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                TextField("Сообщение", text: $text, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($focus)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .glassEffect(.regular, in: .rect(cornerRadius: 23))
                if text.trimmed.isEmpty {
                    Button { stickers.toggle() } label: { Image(systemName: "face.smiling").font(.title3).frame(width: 46, height: 46) }
                        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
                } else {
                    Button { send(c) } label: { Image(systemName: editing != nil ? "checkmark" : "arrow.up").font(.headline.bold()).foregroundStyle(.white).frame(width: 46, height: 46) }
                        .buttonStyle(.plain).glassEffect(.regular.tint(Color.radar.opacity(0.95)).interactive(), in: .circle)
                        .disabled(c.sending)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    private func send(_ c: RoomChat) {
        let t = text
        if let e = editing {
            editing = nil
            text = ""
            Task { await c.edit(e.id, t) }
            return
        }
        text = ""
        let r = replyTo?.id
        replyTo = nil
        Task { if !(await c.send(text: t, reply: r)) { text = t } }
    }
}

struct StickerImage: View {
    let id: String
    var body: some View {
        if let u = Bundle.main.url(forResource: "stk" + id, withExtension: "png", subdirectory: "Stickers") ?? Bundle.main.url(forResource: "stk" + id, withExtension: "png"),
           let i = UIImage(contentsOfFile: u.path) {
            Image(uiImage: i).resizable().scaledToFit()
        } else {
            Image(systemName: "face.smiling").resizable().scaledToFit().foregroundStyle(.secondary)
        }
    }
}

struct PinnedHelp: View {
    let pin: HelpMini
    @Environment(AppModel.self) private var m
    var body: some View {
        let t = HelpType.of(pin.type)
        Button { m.tab = .help; m.openHelpId = pin.id } label: {
            HStack(spacing: 10) {
                Rectangle().fill(t.color).frame(width: 3, height: 34)
                Image(systemName: t.icon).foregroundStyle(t.color)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Нужна помощь: " + pin.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text([pin.addr, pin.dist.map { Fmt.dist($0) }, pin.priceText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .padding(.horizontal, 10)
    }
}

struct MessageView: View {
    let msg: ChatMsg
    let chat: RoomChat
    var first = true
    var last = true
    let onReply: () -> Void
    let onEdit: () -> Void
    let onPhoto: (Int) -> Void
    @Environment(AppModel.self) private var m

    static let emojis = ["👍", "❤️", "🔥", "😂", "😮", "😢", "👎", "🚓"]

    static func same(_ a: ChatMsg?, _ b: ChatMsg?) -> Bool {
        guard let a, let b, a.k != "sys", b.k != "sys", a.k != "bot", b.k != "bot" else { return false }
        return a.u == b.u && abs(b.c - a.c) < 300 && Calendar.current.isDate(a.c.date, inSameDayAs: b.c.date)
    }

    private var shape: UnevenRoundedRectangle {
        let big: CGFloat = 18, small: CGFloat = 6
        return mine
            ? UnevenRoundedRectangle(topLeadingRadius: big, bottomLeadingRadius: big, bottomTrailingRadius: last ? small : big, topTrailingRadius: first ? big : small)
            : UnevenRoundedRectangle(topLeadingRadius: first ? big : small, bottomLeadingRadius: last ? small : big, bottomTrailingRadius: big, topTrailingRadius: big)
    }

    private var mine: Bool { msg.u == m.me?.id && msg.k != "bot" && msg.k != "sys" }

    var body: some View {
        if msg.k == "sys" {
            Text(msg.t).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 5).glassEffect(.regular, in: .capsule).frame(maxWidth: .infinity)
        } else {
            HStack(alignment: .bottom, spacing: 6) {
                if mine { Spacer(minLength: 50) }
                else if msg.k != "bot" {
                    if last { Avatar(id: msg.u, name: chat.name(msg.u), size: 30) } else { Color.clear.frame(width: 30, height: 1) }
                }
                VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                    bubble
                    if let re = msg.re, !re.isEmpty {
                        HStack(spacing: 4) {
                            ForEach(re.sorted { $0.value > $1.value }, id: \.key) { e, n in
                                Button { Task { await chat.react(msg.id, e) } } label: {
                                    Text("\(e) \(n)").font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(msg.my == e ? Color.radar.opacity(0.25) : Color(.secondarySystemBackground).opacity(0.9), in: .capsule)
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                if !mine { Spacer(minLength: 50) }
            }
            .padding(.top, first ? 6 : 0)
            .contextMenu { if !msg.deleted { menu } } preview: { bubble.padding(6) }
        }
    }

    @ViewBuilder private var menu: some View {
        ControlGroup {
            ForEach(Self.emojis.prefix(4), id: \.self) { e in Button(e) { Task { await chat.react(msg.id, e) } } }
        }
        Menu("Ещё реакции") { ForEach(Self.emojis.dropFirst(4), id: \.self) { e in Button(e) { Task { await chat.react(msg.id, e) } } } }
        Button { onReply() } label: { Label("Ответить", systemImage: "arrowshape.turn.up.left") }
        if !msg.t.isEmpty && msg.k == "text" { Button { UIPasteboard.general.string = msg.t } label: { Label("Копировать", systemImage: "doc.on.doc") } }
        if mine && (msg.k == "text" || msg.k == "photo") && nowS() - msg.c < 48 * 3600 { Button { onEdit() } label: { Label("Изменить", systemImage: "pencil") } }
        if mine || m.me?.isMod == true { Button(role: .destructive) { Task { await chat.remove(msg.id) } } label: { Label("Удалить", systemImage: "trash") } }
    }

    @ViewBuilder private var bubble: some View {
        if msg.deleted {
            Label("Сообщение удалено", systemImage: "trash").font(.subheadline.italic()).foregroundStyle(.secondary).padding(10).background(.thinMaterial, in: .rect(cornerRadius: 18))
        } else if msg.k == "sticker" {
            VStack(alignment: .trailing, spacing: 2) {
                StickerImage(id: msg.t).frame(width: 140, height: 140)
                Text(Fmt.clock(msg.c)).font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 6).background(.thinMaterial, in: .capsule)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if !mine && msg.k != "bot" && first { Text(chat.name(msg.u)).font(.caption.weight(.semibold)).foregroundStyle(Avatar.colors[abs(msg.u ?? 0) % Avatar.colors.count]) }
                if let r = msg.r, let rm = chat.replies[String(r)] {
                    HStack(spacing: 6) {
                        Rectangle().fill(Color.radar).frame(width: 3)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(chat.name(rm.u)).font(.caption.bold()).foregroundStyle(Color.radar)
                            Text(m.chats.preview(rm)).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                        }
                    }
                    .padding(6).background(Color.radar.opacity(0.08), in: .rect(cornerRadius: 8))
                }
                bodyContent
                HStack(spacing: 4) {
                    Spacer(minLength: 0)
                    if msg.edited { Text("изм.").font(.caption2) }
                    Text(Fmt.clock(msg.c)).font(.caption2)
                    if mine { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
                }
                .foregroundStyle(mine ? AnyShapeStyle(.white.opacity(0.75)) : AnyShapeStyle(.secondary))
            }
            .foregroundStyle(mine ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .tint(mine ? .white : Color.radar)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(mine ? AnyShapeStyle(LinearGradient(colors: [Color.radar, Color.radarDeep], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color(.systemBackground).opacity(0.95)), in: shape)
            .frame(maxWidth: 300, alignment: mine ? .trailing : .leading)
        }
    }

    @ViewBuilder private var bodyContent: some View {
        switch msg.k {
        case "photo":
            if let f = msg.f {
                RemoteImage(url: API.shared.fileURL(f)).frame(width: 230, height: 230).clipShape(.rect(cornerRadius: 14)).onTapGesture { onPhoto(f) }
            }
            if !msg.t.isEmpty { Text(msg.t) }
        case "loc":
            if let la = msg.lat, let lo = msg.lon {
                let c = CLLocationCoordinate2D(latitude: la, longitude: lo)
                Map(initialPosition: .region(MKCoordinateRegion(center: c, latitudinalMeters: 700, longitudinalMeters: 700)), interactionModes: []) { Marker("", coordinate: c).tint(Color.radar) }
                    .frame(width: 230, height: 140).clipShape(.rect(cornerRadius: 14))
                    .onTapGesture { m.tab = .map; m.radar.showPoint(SearchItem(name: "Геопозиция от \(chat.name(msg.u))", lat: la, lon: lo)) }
            }
        case "report":
            let t = ReportType.of(msg.rt)
            Button { if let r = msg.rep { m.tab = .map; Task { await m.radar.focusReport(r) } } } label: {
                HStack(spacing: 10) {
                    IconTile(icon: t.icon, color: t.color, size: 38)
                    VStack(alignment: .leading) {
                        Text("Отметка: " + t.name).font(.subheadline.bold())
                        Text(msg.t.isEmpty ? "Показать на карте" : msg.t).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }.buttonStyle(.plain)
        case "help":
            if let h = msg.h.flatMap({ chat.helps[String($0)] }) {
                let t = HelpType.of(h.type)
                Button { m.tab = .help; m.openHelpId = h.id } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack { IconTile(icon: t.icon, color: t.color, size: 38); VStack(alignment: .leading) { Text("🆘 " + h.name).font(.subheadline.bold()); Text(h.addr ?? "").font(.caption).foregroundStyle(.secondary) } }
                        ForEach(h.lines ?? [], id: \.self) { Text("• " + $0).font(.caption) }
                        if let p = h.priceText, !p.isEmpty { Text(p).font(.caption.bold()).foregroundStyle(.green) }
                        Text(h.status == "open" ? "Открыть заявку →" : "Статус: \(h.status)").font(.caption.bold()).foregroundStyle(Color.radar)
                    }
                }.buttonStyle(.plain)
            } else { Text(msg.t.isEmpty ? "Заявка о помощи" : msg.t) }
        case "bot":
            if let b = msg.bot {
                Text(LocalizedStringKey(b.t)).font(.subheadline)
                ForEach(Array((b.b ?? []).enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 6) {
                        ForEach(row, id: \.self) { btn in
                            Button { if let a = btn.act { m.botAction(a) } } label: { Text(btn.text).font(.caption.weight(.semibold)).frame(maxWidth: .infinity) }
                                .buttonStyle(.glass).controlSize(.small)
                        }
                    }
                }
            } else { Text(msg.t) }
        default:
            Text(LocalizedStringKey(msg.t)).font(.body).textSelection(.enabled)
        }
    }
}
