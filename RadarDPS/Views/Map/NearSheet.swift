import SwiftUI

struct NearSheet: View {
    @Environment(AppModel.self) private var m
    @State private var text = ""
    @FocusState private var focus: Bool

    var body: some View {
        let n = m.near
        @Bindable var s = AppSettings.shared
        @Bindable var nb = m.near
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach([1000, 3000, 5000, 10000, 15000], id: \.self) { r in
                            Button { s.nearRadius = r; Haptic.select(); Task { await n.load() } } label: {
                                Text(Fmt.radius(r)).font(.subheadline.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(s.nearRadius == r ? .regular.tint(Color.radar.opacity(0.4)).interactive() : .regular.interactive(), in: .capsule)
                        }
                        Button { s.nearOnlyRoad.toggle(); Haptic.select() } label: {
                            Label("Моя дорога", systemImage: "road.lanes").font(.subheadline.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(s.nearOnlyRoad ? .regular.tint(Color.blue.opacity(0.4)).interactive() : .regular.interactive(), in: .capsule)
                        Button { nb.ether.toggle(); Haptic.select() } label: {
                            Label("Эфир", systemImage: nb.ether ? "dot.radiowaves.right" : "speaker.slash").font(.subheadline.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(nb.ether ? .regular.tint(Color.green.opacity(0.4)).interactive() : .regular.interactive(), in: .capsule)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(NearKind.quick) { k in
                            Button { Task { _ = await n.send(kind: k.id) } } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: k.icon).foregroundStyle(k.color)
                                    Text(k.name).foregroundStyle(.primary)
                                }
                                .font(.subheadline.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 9)
                            }
                            .buttonStyle(.plain)
                            .glassEffect(.regular.interactive(), in: .capsule)
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 6)
                }
                List {
                    if n.visible.isEmpty {
                        ContentUnavailableView("В эфире тихо", systemImage: "antenna.radiowaves.left.and.right", description: Text("Сообщения водителей в радиусе \(Fmt.radius(s.nearRadius)) за последний час появятся здесь"))
                            .listRowBackground(Color.clear)
                    }
                    ForEach(n.visible) { msg in
                        NearRow(msg: msg)
                            .swipeActions(edge: .leading) {
                                Button { nb.replyTo = msg; focus = true } label: { Label("Ответить", systemImage: "arrowshape.turn.up.left") }.tint(.blue)
                            }
                            .swipeActions(edge: .trailing) {
                                if msg.mine == true || m.me?.isMod == true {
                                    Button(role: .destructive) { Task { await n.remove(msg) } } label: { Label("Удалить", systemImage: "trash") }
                                }
                                if msg.mine != true {
                                    Button { Task { await n.thanks(msg) } } label: { Label("Спасибо", systemImage: "hand.thumbsup") }.tint(.green)
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                composer
            }
            .navigationTitle("Авторация")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Label("\(n.drivers) рядом", systemImage: "car.2.fill").labelStyle(.titleAndIcon).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .task { await n.load() }
            .onAppear { n.unheard = 0 }
        }
    }

    private var composer: some View {
        let n = m.near
        return VStack(spacing: 6) {
            if let r = n.replyTo {
                HStack {
                    Image(systemName: "arrowshape.turn.up.left.fill").foregroundStyle(.blue)
                    Text("Ответ: \(r.name ?? "водителю")").font(.caption).lineLimit(1)
                    Spacer()
                    Button { n.replyTo = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                }
                .padding(.horizontal, 16)
            }
            HStack(spacing: 10) {
                if n.recording {
                    HStack(spacing: 8) {
                        Circle().fill(.red).frame(width: 10, height: 10)
                        TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                            Text(Fmt.sec(Date().timeIntervalSince(n.recStart ?? Date()))).monospacedDigit()
                        }
                        Capsule().fill(Color.radar.opacity(0.6)).frame(width: max(8, CGFloat(n.level) * 140), height: 6).animation(.linear(duration: 0.08), value: n.level)
                        Spacer()
                        Text("Отпустите — отправить").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16).frame(height: 50)
                    .glassEffect(.regular, in: .capsule)
                } else {
                    TextField("Сообщение водителям рядом", text: $text)
                        .focused($focus)
                        .submitLabel(.send)
                        .onSubmit { sendText() }
                        .padding(.horizontal, 16).frame(height: 50)
                        .glassEffect(.regular, in: .capsule)
                    if !text.trimmed.isEmpty {
                        Button { sendText() } label: { Image(systemName: "arrow.up").font(.headline.bold()).frame(width: 50, height: 50) }
                            .buttonStyle(.plain).foregroundStyle(.white)
                            .glassEffect(.regular.tint(.blue.opacity(0.9)).interactive(), in: .circle)
                    }
                }
                PTTButton()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
        .padding(.top, 6)
    }

    private func sendText() {
        let t = text
        guard !t.trimmed.isEmpty else { return }
        text = ""
        Task { _ = await m.near.send(kind: "text", text: t) }
    }
}

struct PTTButton: View {
    @Environment(AppModel.self) private var m
    @GestureState private var down = false
    var body: some View {
        let rec = m.near.recording
        Image(systemName: rec ? "waveform" : "mic.fill")
            .font(.system(size: 26, weight: .bold))
            .foregroundStyle(.white)
            .symbolEffect(.variableColor.iterative, isActive: rec)
            .frame(width: rec ? 76 : 64, height: rec ? 76 : 64)
            .glassEffect(.regular.tint(Color.radar.opacity(rec ? 1 : 0.85)).interactive(), in: .circle)
            .scaleEffect(down ? 1.08 : 1)
            .animation(.spring(duration: 0.25), value: rec)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($down) { _, s, _ in s = true }
                    .onChanged { _ in if !m.near.recording { m.near.startRecording() } }
                    .onEnded { v in
                        let cancel = v.translation.width < -80
                        Task { await m.near.stopRecording(send: !cancel) }
                    }
            )
            .accessibilityLabel("Удерживайте, чтобы говорить")
    }
}

struct NearRow: View {
    let msg: NearMsg
    @Environment(AppModel.self) private var m
    var body: some View {
        let k = NearKind.of(msg.k)
        HStack(alignment: .top, spacing: 12) {
            IconTile(icon: k.icon, color: k.color, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(msg.mine == true ? "Вы" : (msg.name ?? "Водитель")).font(.subheadline.weight(.semibold))
                    Text(Fmt.ago(msg.at)).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if let d = msg.d {
                        Text(Fmt.dist(d) + (msg.rel == "ahead" ? " впереди" : msg.rel == "behind" ? " позади" : "")).font(.caption.weight(.semibold))
                            .foregroundStyle(msg.rel == "ahead" ? .orange : .secondary)
                    }
                }
                if msg.k == "voice" {
                    Button { m.near.play(msg) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: m.near.playing == msg.id ? "stop.fill" : "play.fill").font(.subheadline.bold())
                                .frame(width: 34, height: 34).background(Color.radar, in: .circle).foregroundStyle(.white)
                            ProgressView(value: m.near.playing == msg.id ? m.near.progress : 0).tint(Color.radar).frame(width: 110)
                            Text("\(msg.dur ?? 1) с").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    Text((msg.t ?? "").isEmpty ? k.name : (msg.k == "text" ? (msg.t ?? "") : k.name + " · " + (msg.t ?? ""))).font(.body)
                }
                HStack(spacing: 10) {
                    if let road = msg.road, !road.isEmpty { Label(road, systemImage: "road.lanes").font(.caption).foregroundStyle(msg.same == true ? .blue : .secondary).lineLimit(1) }
                    Spacer()
                    Button { Task { await m.near.thanks(msg) } } label: {
                        Label("\(msg.th ?? 0)", systemImage: msg.my == true ? "hand.thumbsup.fill" : "hand.thumbsup").font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.plain).foregroundStyle(msg.my == true ? .green : .secondary).disabled(msg.mine == true)
                }
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Color.clear)
    }
}
