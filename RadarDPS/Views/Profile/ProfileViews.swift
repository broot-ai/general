import SwiftUI
import PhotosUI
import AVFoundation
import WidgetKit
import MessageUI

struct ProfileTab: View {
    @Environment(AppModel.self) private var m
    @State private var confirmDelete = false
    @State private var confirmLogout = false
    @State private var path: [String] = []

    var body: some View {
        @Bindable var am = m
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    header
                    quickGrid
                    medalsStrip
                    myHelpCard
                    menu
                    Text("Радар ДПС \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .font(.caption).foregroundStyle(.tertiary).padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .scrollIndicators(.hidden)
            .refreshable { await m.refreshMe() }
            .navigationTitle("Профиль")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: "settings") { Image(systemName: "gearshape") }.accessibilityLabel("Настройки")
                }
            }
            .navigationDestination(for: String.self) { k in
                if k == "settings" { SettingsScreen() }
            }
            .sheet(item: Binding(get: { am.profileSheet.map { SheetKey(id: $0) } }, set: { am.profileSheet = $0?.id })) { k in
                switch k.id {
                case "car": CarEditView()
                case "phone": PhoneEditView().presentationDetents([.medium])
                case "voice": VoiceSettingsView()
                case "invites": InvitesView()
                case "admin": AdminView()
                case "medals": MedalsView()
                case "trips": TripsView()
                case "signs": SignScannerView()
                default: ServerView()
                }
            }
            .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmLogout, titleVisibility: .visible) { Button("Выйти", role: .destructive) { m.logout() } }
            .confirmationDialog("Удалить аккаунт и все данные?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Удалить навсегда", role: .destructive) { Task { let _: OK? = try? await API.shared.post("/api/me/delete"); m.logout() } }
            } message: { Text("Отметки останутся анонимно, профиль, машина и сообщения будут удалены.") }
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            VStack(spacing: 8) {
                Avatar(id: m.me?.id, name: m.me?.name ?? "?", size: 92)
                    .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 4))
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                Text(m.me?.name ?? "").font(.title2.bold()).lineLimit(1)
                HStack(spacing: 6) {
                    if let u = m.me?.username, !u.isEmpty { Text("@" + u).font(.subheadline).foregroundStyle(.secondary) }
                    if m.me?.isAdmin == true { badge("Админ", "crown.fill", .orange) }
                    else if m.me?.isMod == true { badge("Модератор", "shield.fill", .blue) }
                }
            }
            .padding(.top, 8)
            HStack(spacing: 0) {
                stat("\(m.me?.reports ?? 0)", "отметок", "mappin.and.ellipse", .radar)
                Divider().frame(height: 36)
                stat("\(m.me?.confirms ?? 0)", "подтверждений", "checkmark.seal.fill", .green)
                Divider().frame(height: 36)
                stat(m.me?.rating.map { (m.me?.ratingCnt ?? 0) > 0 ? String(format: "%.1f", $0) : "—" } ?? "—", "рейтинг", "star.fill", .orange)
            }
            .padding(.vertical, 12)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
        }
    }

    private func badge(_ t: String, _ i: String, _ c: Color) -> some View {
        Label(t, systemImage: i).font(.caption.weight(.semibold)).foregroundStyle(c)
            .padding(.horizontal, 8).padding(.vertical, 3).background(c.opacity(0.14), in: .capsule)
    }

    private func stat(_ v: String, _ l: String, _ icon: String, _ c: Color) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.caption.weight(.bold)).foregroundStyle(c)
                Text(v).font(.title3.bold()).monospacedDigit()
            }
            Text(l).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var quickGrid: some View {
        let car = [m.me?.car?.model, m.me?.car?.plate].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let tm = TripManager.shared
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            tile("car.fill", .blue, "Моя машина", car.isEmpty ? "Добавить" : car) { m.profileSheet = "car" }
            tile("chart.xyaxis.line", .teal, "Поездки", tm.current != nil ? "Идёт поездка" : "\(Int(tm.totalKm)) км · \(tm.history.count)") { m.profileSheet = "trips" }
            tile("person.badge.plus", .green, "Пригласить", "Из контактов или ссылкой") { m.profileSheet = "invites" }
            tile("phone.fill", .orange, "Телефон", (m.me?.phone ?? "").ifEmpty("Не указан")) { m.profileSheet = "phone" }
        }
    }

    private func tile(_ icon: String, _ c: Color, _ title: String, _ sub: String, _ a: @escaping () -> Void) -> some View {
        Button { Haptic.light(); a() } label: {
            VStack(alignment: .leading, spacing: 10) {
                IconTile(icon: icon, color: c, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }

    private var medalsStrip: some View {
        let a = Achievements.shared
        let list = Achievements.medals.sorted { (a.unlocked.contains($0.id) ? 0 : 1, -a.progress($0)) < (a.unlocked.contains($1.id) ? 0 : 1, -a.progress($1)) }
        return Button { m.profileSheet = "medals" } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Медали").font(.headline).foregroundStyle(.primary)
                    Text("\(a.unlocked.count) из \(Achievements.medals.count)").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(list) { md in
                            Image(md.image).resizable().scaledToFit().frame(width: 58, height: 58)
                                .saturation(a.unlocked.contains(md.id) ? 1 : 0).opacity(a.unlocked.contains(md.id) ? 1 : 0.4)
                        }
                    }
                }
                .allowsHitTesting(false)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var myHelpCard: some View {
        let all = m.help.mine + m.help.history
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Мои заявки и помощь").font(.headline)
                    Spacer()
                    Button("Все") { m.tab = .help }.font(.subheadline)
                }
                .padding(.horizontal, 14).padding(.top, 12)
                ForEach(all.prefix(3)) { h in
                    Button { m.tab = .help; m.openHelpId = h.id } label: { HelpRow(help: h) }.buttonStyle(.plain)
                }
            }
            .padding(.bottom, 4)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
        }
    }

    private var menu: some View {
        VStack(spacing: 0) {
            NavigationLink(value: "settings") { MenuRow(icon: "gearshape.fill", color: .gray, title: "Настройки", sub: "Оповещения, голос, карта, iPhone") }
            Divider().padding(.leading, 60)
            if let g = m.groupLink {
                Button { m.openTelegram(link: g) } label: { MenuRow(icon: "person.3.fill", color: .blue, title: "Группа водителей", sub: nil) }
                Divider().padding(.leading, 60)
            }
            if let b = m.bot {
                Button { m.openTelegram(link: "https://t.me/\(b)") } label: { MenuRow(icon: "paperplane.fill", color: .cyan, title: "Бот Радара", sub: "@" + b) }
                Divider().padding(.leading, 60)
            }
            Button { m.tab = .chats; m.openRoom = "admin" } label: { MenuRow(icon: "questionmark.bubble.fill", color: .orange, title: "Поддержка", sub: nil) }
            if m.me?.isAdmin == true {
                Divider().padding(.leading, 60)
                Button { m.profileSheet = "admin" } label: { MenuRow(icon: "crown.fill", color: .yellow, title: "Админ‑панель", sub: nil) }
            }
            Divider().padding(.leading, 60)
            Button { confirmLogout = true } label: { MenuRow(icon: "rectangle.portrait.and.arrow.right", color: .red, title: "Выйти", sub: nil, chevron: false) }
        }
        .buttonStyle(.plain)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
        .overlay(alignment: .bottom) {
            Button("Удалить аккаунт", role: .destructive) { confirmDelete = true }.font(.footnote).offset(y: 34)
        }
        .padding(.bottom, 30)
    }
}

struct MenuRow: View {
    let icon: String
    let color: Color
    let title: String
    let sub: String?
    var chevron = true
    var body: some View {
        HStack(spacing: 12) {
            IconTile(icon: icon, color: color, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(.primary)
                if let sub { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            if chevron { Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary) }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

struct SettingsScreen: View {
    @Environment(AppModel.self) private var m
    @State private var taps = 0

    var body: some View {
        @Bindable var s = AppSettings.shared
        Form {
            Section {
                Toggle(isOn: Binding(get: { SharedStore.alertsOn }, set: { SharedStore.alertsOn = $0; ControlCenter.shared.reloadAllControls() })) { row("dot.radiowaves.left.and.right", .red, "Оповещения о ДПС") }
                Toggle(isOn: $s.sound) { row("speaker.wave.2.fill", .pink, "Звук") }
                Toggle(isOn: $s.voice) { row("waveform", .purple, "Голос Милены") }
                Toggle(isOn: $s.vibro) { row("iphone.radiowaves.left.and.right", .orange, "Вибрация") }
                Picker(selection: $s.alertDist) { ForEach([300, 500, 800, 1000, 1500, 2000], id: \.self) { Text(Fmt.radius($0)).tag($0) } } label: { row("bell.badge.fill", .red, "Предупреждать за") }
                Button { m.profileSheet = "voice" } label: { row("person.wave.2.fill", .indigo, "Голос, громкость, скорость", chevron: true) }
            } header: { Text("Оповещения") }
            Section {
                Toggle(isOn: Binding(get: { m.me?.helpNotify != false }, set: { v in Task { if let r: MeResp = try? await API.shared.patch("/api/me", ["helpNotify": v]) { m.me = r.me } } })) { row("sos", .red, "Просьбы о помощи рядом") }
                Toggle(isOn: $s.background) { row("moon.fill", .teal, "Работать в фоне") }
                    .onChange(of: s.background) { if s.background { LocationService.shared.requestAlways() }; LocationService.shared.applyBackground() }
                Toggle(isOn: Binding(get: { LiveRadar.shared.enabled }, set: { LiveRadar.shared.enabled = $0 })) { row("platter.filled.top.iphone", .black, "Dynamic Island") }
                if IOSPush.base != nil {
                    Button { Task { m.show(await IOSPush.test() ? "Отправили проверочное уведомление" : "Не получилось: проверьте разрешение на уведомления", icon: "bell.badge") } } label: { row("bell.badge.fill", .red, "Проверить уведомления", chevron: true) }
                }
            } header: { Text("Фон и уведомления") } footer: { Text("Виджеты и кнопки Пункта управления добавляются через «+» на экране «Домой» и в Пункте управления. Siri: «Включи Радар ДПС», «Что впереди в Радар ДПС».") }
            Section("Карта и маршрут") {
                Toggle(isOn: $s.avoid) { row("shield.lefthalf.filled", .blue, "Объезжать ДПС") }
                Toggle(isOn: $s.traffic) { row("car.2.fill", .orange, "Пробки") }
                Toggle(isOn: $s.view3d) { row("view.3d", .cyan, "3D‑наклон") }
                Toggle(isOn: $s.courseUp) { row("location.north.line", .green, "По направлению движения") }
                Toggle(isOn: $s.osmCams) { row("camera.fill", .indigo, "Камеры OpenStreetMap") }
                Toggle(isOn: $s.hudMirror) { row("rectangle.portrait.on.rectangle.portrait.angled", .gray, "Зеркальный HUD") }
                Button { m.profileSheet = "signs" } label: { row("camera.viewfinder", .indigo, "Распознавание знаков камерой", chevron: true) }
            }
            Section("Жесты") {
                Toggle(isOn: $s.shake) { row("hand.raised.fill", .brown, "Встряхнуть — отметить ДПС") }
                Toggle(isOn: $s.compass) { row("safari.fill", .red, "Компас на стоянке") }
                Toggle(isOn: $s.gestures) { row("hand.draw.fill", .mint, "Жесты на карте") }
            }
            Section("Документы") {
                Button { openURL(Server.address + "/terms") } label: { row("doc.text", .gray, "Пользовательское соглашение", chevron: true) }
                Button { openURL(Server.address + "/privacy") } label: { row("lock.doc", .gray, "Политика конфиденциальности", chevron: true) }
                Button { openURL(Server.address + "/consent") } label: { row("checkmark.shield", .gray, "Согласие на обработку данных", chevron: true) }
            }
            Section {} footer: {
                Text("Версия \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                    .frame(maxWidth: .infinity)
                    .onTapGesture { taps += 1; if taps >= 7 { taps = 0; m.profileSheet = "server" } }
            }
        }
        .navigationTitle("Настройки")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ icon: String, _ c: Color, _ title: String, chevron: Bool = false) -> some View {
        HStack(spacing: 12) {
            IconTile(icon: icon, color: c, size: 30)
            Text(title).foregroundStyle(.primary)
            if chevron { Spacer(); Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary) }
        }
    }
}

struct SheetKey: Identifiable { let id: String }

extension String { func ifEmpty(_ d: String) -> String { isEmpty ? d : self } }

struct PhoneEditView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    @State private var phone = ""
    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("+7 900 000-00-00", text: $phone).keyboardType(.phonePad) } footer: { Text("Номер видит только водитель, который принял вашу заявку или чью заявку приняли вы.") }
            }
            .navigationTitle("Телефон").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(role: .close) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сохранить") { Task { if let r: MeResp = try? await API.shared.patch("/api/me", ["phone": phone]) { m.me = r.me; Haptic.ok() }; dismiss() } }.bold()
                }
            }
            .onAppear { phone = m.me?.phone ?? "" }
        }
    }
}

struct CarEditView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    @State private var plate = ""
    @State private var model = ""
    @State private var color = ""
    @State private var pick: PhotosPickerItem?
    @State private var camera = false
    @State private var busy = false
    @State private var photoTick = 0

    static let colors = ["Белый", "Чёрный", "Серый", "Серебристый", "Красный", "Синий", "Зелёный", "Коричневый", "Бежевый", "Жёлтый"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ZStack {
                        if let p = m.me?.car?.photo {
                            RemoteImage(url: API.shared.fileURL(p)).id(photoTick)
                        } else {
                            VStack(spacing: 8) { Image(systemName: "car.side.fill").font(.system(size: 54)); Text("Фото машины").font(.subheadline) }.foregroundStyle(.secondary)
                        }
                    }
                    .frame(height: 180).frame(maxWidth: .infinity).clipShape(.rect(cornerRadius: 16))
                    .listRowInsets(EdgeInsets())
                    HStack {
                        PhotosPicker(selection: $pick, matching: .images) { Label("Выбрать", systemImage: "photo") }
                        Spacer()
                        Button { camera = true } label: { Label("Снять", systemImage: "camera") }.buttonStyle(.borderless)
                        if m.me?.car?.photo != nil {
                            Spacer()
                            Button(role: .destructive) { Task { let _: OK? = try? await API.shared.delete("/api/me/carphoto"); await m.refreshMe() } } label: { Label("Удалить", systemImage: "trash") }.buttonStyle(.borderless)
                        }
                    }
                } footer: { Text("Фото увидит водитель, которому вы едете помогать, — так он быстрее вас узнает.") }
                Section("Госномер") {
                    HStack(spacing: 0) {
                        let parts = Plate.split(plate)
                        let main = parts.0
                        let reg = parts.1
                        Text(main.isEmpty ? "А000АА" : main).font(.system(size: 26, weight: .bold, design: .monospaced)).foregroundStyle(main.isEmpty ? .secondary : .primary).padding(.horizontal, 12)
                        Divider().frame(height: 36)
                        VStack(spacing: 0) { Text(reg.isEmpty ? "000" : reg).font(.system(size: 18, weight: .bold, design: .monospaced)); Text("RUS").font(.system(size: 8, weight: .bold)) }.padding(.horizontal, 10)
                    }
                    .padding(.vertical, 6).background(.white, in: .rect(cornerRadius: 8)).foregroundStyle(.black)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.black, lineWidth: 2))
                    .frame(maxWidth: .infinity)
                    TextField("А777МР186", text: $plate).textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .onChange(of: plate) { plate = Plate.norm(plate) }
                }
                Section("Машина") {
                    TextField("Марка и модель", text: $model)
                    Picker("Цвет", selection: $color) {
                        Text("—").tag("")
                        ForEach(Self.colors + (Self.colors.contains(color) || color.isEmpty ? [] : [color]), id: \.self) { Text($0).tag($0) }
                    }
                }
            }
            .navigationTitle("Моя машина").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(role: .close) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await save() } } label: { if busy { ProgressView() } else { Text("Сохранить").bold() } }
                }
            }
            .onAppear { plate = m.me?.car?.plate ?? ""; model = m.me?.car?.model ?? ""; color = m.me?.car?.color ?? "" }
            .onChange(of: pick) { Task { if let p = pick, let img = await loadPicked([p]).first { await upload(img) }; pick = nil } }
            .sheet(isPresented: $camera) { CameraPicker { img in Task { await upload(img) } }.ignoresSafeArea() }
        }
    }

    private func upload(_ img: UIImage) async {
        guard let d = HelpStore.jpeg(img, maxSide: 1280) else { return }
        busy = true; defer { busy = false }
        do {
            let _: OK = try await API.shared.upload("/api/me/carphoto", fields: [:], file: d, field: "photo", filename: "car.jpg", mime: "image/jpeg")
            await m.refreshMe()
            photoTick += 1
            Haptic.ok()
        } catch { m.show(error.localizedDescription) }
    }

    private func save() async {
        busy = true; defer { busy = false }
        do {
            let r: MeResp = try await API.shared.patch("/api/me", ["plate": plate, "model": model.trimmed, "color": color])
            m.me = r.me
            Haptic.ok()
            dismiss()
        } catch { m.show(error.localizedDescription) }
    }
}

struct VoiceSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        @Bindable var s = AppSettings.shared
        NavigationStack {
            Form {
                Section {
                    Slider(value: $s.voiceRate, in: 0.35...0.65) { Text("Скорость") } minimumValueLabel: { Image(systemName: "tortoise.fill") } maximumValueLabel: { Image(systemName: "hare.fill") }
                    Button { VoiceEngine.shared.say("ДПС через 500 метров", priority: .critical, haptic: .near, force: true) } label: { Label("Прослушать", systemImage: "play.circle.fill") }
                } header: { Text("Скорость речи") }
                Section {
                    Slider(value: Binding(get: { VoiceEngine.shared.volume }, set: { VoiceEngine.shared.volume = $0 }), in: 0.2...1) { Text("Громкость") } minimumValueLabel: { Image(systemName: "speaker.fill") } maximumValueLabel: { Image(systemName: "speaker.wave.3.fill") }
                } header: { Text("Громкость голоса") } footer: { Text("Во время подсказки музыка в машине становится тише и возвращается сама. Предупреждения о ДПС рядом прерывают менее важные фразы.") }
                Section {
                    Button { s.voiceId = ""; Speech.shared.say("Голос по умолчанию", force: true) } label: {
                        HStack { Text("Автоматически (лучший)").foregroundStyle(.primary); Spacer(); if s.voiceId.isEmpty { Image(systemName: "checkmark").foregroundStyle(Color.radar) } }
                    }
                    ForEach(Speech.russianVoices, id: \.identifier) { v in
                        Button { s.voiceId = v.identifier; Speech.shared.say("Камера через 300 метров", force: true) } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(v.name).foregroundStyle(.primary)
                                    Text(v.quality == .premium ? "Премиум" : v.quality == .enhanced ? "Улучшенный" : "Стандартный").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if s.voiceId == v.identifier { Image(systemName: "checkmark").foregroundStyle(Color.radar) }
                            }
                        }
                    }
                } header: { Text("Голос") } footer: { Text("Больше качественных русских голосов: Настройки → Универсальный доступ → Устный контент → Голоса → Русский. Скачайте «Улучшенный» или «Премиум» — они появятся здесь.") }
            }
            .navigationTitle("Голос").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
        }
    }
}

struct InvitesView: View {
    @Environment(AppModel.self) private var m
    @Environment(\.dismiss) private var dismiss
    @State private var data: InvitesResp?
    @State private var busy = false
    @State private var share: String?
    @State private var count = 1
    @State private var pickContact = false
    @State private var draft: InviteDraft?

    var body: some View {
        NavigationStack {
            List {
                if let s = data?.mine {
                    Section {
                        HStack {
                            stat(s.total ?? 0, "создано"); Divider(); stat(s.used ?? 0, "вступили"); Divider(); stat(s.unused ?? 0, "свободно")
                        }
                    } footer: { Text("Каждая ссылка — одноразовая. Друг вступит в группу и сразу получит доступ к Радару. Лучшие пригласившие попадают в ежемесячный рейтинг.") }
                }
                Section {
                    Button { pickContact = true } label: {
                        HStack(spacing: 12) {
                            IconTile(icon: "person.crop.circle.badge.plus", color: .green, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Пригласить из контактов").font(.headline).foregroundStyle(.primary)
                                Text("Выберите друга — отправим ему ссылку в сообщении").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if busy { ProgressView() }
                        }
                    }
                    .disabled(busy)
                }
                Section {
                    Stepper("Создать ссылок: \(count)", value: $count, in: 1...5)
                    Button { Task { await create() } } label: { HStack { Spacer(); if busy { ProgressView() } else { Label("Создать", systemImage: "link.badge.plus").bold() }; Spacer() } }
                        .disabled(busy)
                }
                Section("Ссылки") {
                    if (data?.links ?? []).isEmpty { Text("Пока нет ссылок").foregroundStyle(.secondary) }
                    ForEach(data?.links ?? []) { l in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.url).font(.subheadline.monospaced()).lineLimit(1)
                                Text(l.used != nil ? "Вступил: \(l.by ?? "участник") · \(Fmt.ago(l.used))" : "Свободна · \(Fmt.ago(l.created))").font(.caption).foregroundStyle(l.used != nil ? .green : .secondary)
                            }
                            Spacer()
                            if l.used == nil {
                                Button { share = l.url } label: { Image(systemName: "square.and.arrow.up") }.buttonStyle(.borderless)
                                Button { UIPasteboard.general.string = l.url; m.show("Ссылка скопирована", icon: "doc.on.doc") } label: { Image(systemName: "doc.on.doc") }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Пригласить друзей").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(role: .close) { dismiss() } } }
            .task { await load() }
            .refreshable { await load() }
            .sheet(isPresented: $pickContact) {
                ContactPicker { name, phones in
                    pickContact = false
                    Task { await invite(name: name, phones: phones) }
                }
                .ignoresSafeArea()
            }
            .sheet(item: $draft) { d in
                MessageComposer(recipients: d.phones, body: d.text) { sent in
                    draft = nil
                    if sent { Haptic.ok(); m.show("Приглашение отправлено", icon: "checkmark.circle.fill") }
                    Task { await load() }
                }
                .ignoresSafeArea()
            }
            .sheet(item: Binding(get: { share.map { SheetKey(id: $0) } }, set: { share = $0?.id })) { k in
                ShareSheet(items: ["Присоединяйся к водителям нашего города — Радар ДПС: посты, камеры и помощь на дороге.\n" + k.id])
            }
        }
    }

    private func stat(_ v: Int, _ l: String) -> some View { VStack { Text("\(v)").font(.title3.bold()); Text(l).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity) }

    private func load() async { data = try? await API.shared.get("/api/invites") }

    private func invite(name: String, phones: [String]) async {
        busy = true
        defer { busy = false }
        try? await Task.sleep(for: .milliseconds(500))
        let free = data?.links.first { $0.used == nil }?.url
        var link = free
        if link == nil { link = await ContactInvite.newLink() }
        guard let link else { m.show("Не удалось создать ссылку. Попробуйте позже"); return }
        let text = ContactInvite.text(name: name, link: link)
        if MFMessageComposeViewController.canSendText() {
            draft = InviteDraft(phones: Array(phones.prefix(1)), text: text)
        } else {
            share = link
        }
    }

    private func create() async {
        busy = true; defer { busy = false }
        do {
            let r: NewInvitesResp = try await API.shared.post("/api/invites", ["count": count])
            Haptic.ok()
            await load()
            if let f = r.links.first { share = f }
        } catch { m.show(error.localizedDescription) }
    }
}
