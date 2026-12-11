import SwiftUI
import PhotosUI
import AVFoundation
import WidgetKit

struct ProfileTab: View {
    @Environment(AppModel.self) private var m
    @State private var histOpen = false
    @State private var confirmDelete = false
    @State private var confirmLogout = false

    var body: some View {
        @Bindable var am = m
        @Bindable var s = AppSettings.shared
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Avatar(id: m.me?.id, name: m.me?.name ?? "?", size: 66)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(m.me?.name ?? "").font(.title2.bold())
                            if let u = m.me?.username, !u.isEmpty { Text("@" + u).foregroundStyle(.secondary) }
                            HStack(spacing: 6) {
                                if m.me?.isAdmin == true { Pill(text: "Админ", icon: "crown.fill", color: .orange) }
                                else if m.me?.isMod == true { Pill(text: "Модератор", icon: "shield.fill", color: .blue) }
                                if let r = m.me?.rating, (m.me?.ratingCnt ?? 0) > 0 { Pill(text: String(format: "%.1f", r), icon: "star.fill", color: .orange) }
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                    HStack {
                        stat("\(m.me?.reports ?? 0)", "отметок")
                        Divider()
                        stat("\(m.me?.confirms ?? 0)", "подтвердили")
                        Divider()
                        stat("\(m.me?.helps ?? 0)", "помощи")
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    Button { am.profileSheet = "car" } label: {
                        HStack(spacing: 12) {
                            IconTile(icon: "car.fill", color: .blue, size: 32)
                            VStack(alignment: .leading) {
                                Text("Моя машина").foregroundStyle(.primary)
                                Text([m.me?.car?.model, m.me?.car?.color, m.me?.car?.plate].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ").ifEmpty("Не указана")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                        }
                    }
                    Button { am.profileSheet = "phone" } label: { row("phone.fill", .green, "Телефон", m.me?.phone ?? "Не указан") }
                }
                Section {
                    DisclosureGroup(isExpanded: $histOpen) {
                        if m.help.mine.isEmpty && m.help.history.isEmpty { Text("Пока пусто").foregroundStyle(.secondary) }
                        ForEach(m.help.mine + m.help.history) { h in
                            Button { m.tab = .help; m.openHelpId = h.id } label: { HelpRow(help: h).padding(.horizontal, -16) }.buttonStyle(.plain)
                        }
                    } label: {
                        HStack(spacing: 12) { IconTile(icon: "tray.full.fill", color: .radar, size: 32); Text("Мои заявки и помощь"); Spacer(); Text("\(m.help.mine.count + m.help.history.count)").foregroundStyle(.secondary) }
                    }
                }
                Section("Оповещения") {
                    Toggle(isOn: $s.sound) { row("speaker.wave.2.fill", .pink, "Звук", nil) }
                    Toggle(isOn: $s.voice) { row("waveform", .purple, "Голосовые подсказки", nil) }
                    Toggle(isOn: $s.vibro) { row("iphone.radiowaves.left.and.right", .orange, "Вибрация", nil) }
                    Picker(selection: $s.alertDist) { ForEach([300, 500, 800, 1000, 1500, 2000], id: \.self) { Text(Fmt.radius($0)).tag($0) } } label: { row("bell.badge.fill", .red, "Предупреждать за", nil) }
                    Button { am.profileSheet = "voice" } label: { row("person.wave.2.fill", .indigo, "Голос и скорость речи", nil, chevron: true) }
                    Toggle(isOn: Binding(get: { m.me?.helpNotify != false }, set: { v in Task { if let r: MeResp = try? await API.shared.patch("/api/me", ["helpNotify": v]) { m.me = r.me } } })) { row("sos", .red, "Просьбы о помощи рядом", nil) }
                    Toggle(isOn: $s.background) { row("moon.fill", .teal, "Работать в фоне", "Оповещения при выключенном экране") }
                        .onChange(of: s.background) { if s.background { LocationService.shared.requestAlways() }; LocationService.shared.applyBackground() }
                }
                Section("Карта и маршрут") {
                    Toggle(isOn: $s.avoid) { row("shield.lefthalf.filled", .blue, "Объезжать ДПС", nil) }
                    Toggle(isOn: $s.traffic) { row("car.2.fill", .orange, "Пробки", nil) }
                    Toggle(isOn: $s.view3d) { row("view.3d", .cyan, "3D‑наклон", nil) }
                    Toggle(isOn: $s.courseUp) { row("location.north.line", .green, "По направлению движения", nil) }
                    Toggle(isOn: $s.osmCams) { row("camera.fill", .indigo, "Камеры OpenStreetMap", nil) }
                    Toggle(isOn: $s.hudMirror) { row("rectangle.portrait.on.rectangle.portrait.angled", .gray, "Зеркальный HUD", nil) }
                }
                Section("Жесты") {
                    Toggle(isOn: $s.shake) { row("hand.raised.fill", .brown, "Встряхнуть — отметить ДПС", nil) }
                    Toggle(isOn: $s.compass) { row("safari.fill", .red, "Компас на стоянке", nil) }
                    Toggle(isOn: $s.gestures) { row("hand.draw.fill", .mint, "Жесты на карте", nil) }
                }
                Section("Поездки и камера") {
                    Button { am.profileSheet = "trips" } label: { row("chart.xyaxis.line", .blue, "Поездки и статистика", TripManager.shared.current != nil ? "Идёт поездка" : "\(TripManager.shared.history.count) поездок · \(Int(TripManager.shared.totalKm)) км", chevron: true) }
                    Button { am.profileSheet = "signs" } label: { row("camera.viewfinder", .indigo, "Распознавание знаков", "Камера включается только здесь", chevron: true) }
                }
                Section("Достижения") {
                    Button { am.profileSheet = "medals" } label: {
                        HStack(spacing: 12) {
                            Image("Medal-legend").resizable().scaledToFit().frame(width: 32, height: 32)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Медали и Game Center").foregroundStyle(.primary)
                                Text("\(Achievements.shared.unlocked.count) из \(Achievements.medals.count) · таблица лидеров").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
                        }
                    }
                }
                Section {
                    Toggle(isOn: Binding(get: { LiveRadar.shared.enabled }, set: { LiveRadar.shared.enabled = $0 })) { row("platter.filled.top.iphone", .black, "Dynamic Island и экран блокировки", "Live Activity во время поездки") }
                    Toggle(isOn: Binding(get: { SharedStore.alertsOn }, set: { SharedStore.alertsOn = $0; ControlCenter.shared.reloadAllControls() })) { row("dot.radiowaves.left.and.right", .red, "Оповещения Радара", "Тот же переключатель есть в Пункте управления") }
                } header: { Text("iPhone") } footer: { Text("Виджеты: удерживайте экран «Домой» → «+» → Радар ДПС. Кнопки в Пункт управления: смахните вниз → «+» → Радар ДПС. Siri: «Включи Радар ДПС», «Что впереди в Радар ДПС».") }
                Section("Сообщество") {
                    Button { am.profileSheet = "invites" } label: { row("person.badge.plus", .green, "Пригласить друзей", nil, chevron: true) }
                    if let g = m.groupLink { Button { m.openTelegram(link: g) } label: { row("person.3.fill", .blue, "Группа водителей", nil, chevron: true) } }
                    if let b = m.bot { Button { m.openTelegram(link: "https://t.me/\(b)") } label: { row("paperplane.fill", .cyan, "Открыть бота", "@" + b, chevron: true) } }
                    Button { m.tab = .chats; m.openRoom = "admin" } label: { row("questionmark.bubble.fill", .orange, "Написать в поддержку", nil, chevron: true) }
                }
                if m.me?.isAdmin == true {
                    Section {
                        Button { am.profileSheet = "admin" } label: { row("crown.fill", .orange, "Админ‑панель", nil, chevron: true) }
                    }
                }
                if IOSPush.base != nil {
                    Section {
                        Button { Task { m.show(await IOSPush.test() ? "Отправили проверочное уведомление" : "Не получилось: проверьте разрешение на уведомления", icon: "bell.badge") } } label: { row("bell.badge.fill", .red, "Проверить push‑уведомления", "Придёт с сервера Apple за несколько секунд", chevron: true) }
                    }
                }
                Section("Документы") {
                    Button { openURL(Server.address + "/terms") } label: { row("doc.text", .gray, "Пользовательское соглашение", nil, chevron: true) }
                    Button { openURL(Server.address + "/privacy") } label: { row("lock.doc", .gray, "Политика конфиденциальности", nil, chevron: true) }
                    Button { openURL(Server.address + "/consent") } label: { row("checkmark.shield", .gray, "Согласие на обработку данных", nil, chevron: true) }
                }
                Section {
                    Button { am.profileSheet = "server" } label: { row("server.rack", .gray, "Сервер", Server.address.replacingOccurrences(of: "https://", with: ""), chevron: true) }
                    Button("Выйти") { confirmLogout = true }
                    Button("Удалить аккаунт", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Радар ДПС \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))").frame(maxWidth: .infinity)
                }
            }
            .listStyle(.insetGrouped)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await m.refreshMe() }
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

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) { Text(v).font(.title3.bold()); Text(l).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity)
    }

    private func row(_ icon: String, _ c: Color, _ title: String, _ sub: String?, chevron: Bool = false) -> some View {
        HStack(spacing: 12) {
            IconTile(icon: icon, color: c, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(.primary)
                if let sub { Text(sub).font(.caption).foregroundStyle(.secondary) }
            }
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
            .sheet(item: Binding(get: { share.map { SheetKey(id: $0) } }, set: { share = $0?.id })) { k in
                ShareSheet(items: ["Присоединяйся к водителям нашего города — Радар ДПС: посты, камеры и помощь на дороге.\n" + k.id])
            }
        }
    }

    private func stat(_ v: Int, _ l: String) -> some View { VStack { Text("\(v)").font(.title3.bold()); Text(l).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity) }

    private func load() async { data = try? await API.shared.get("/api/invites") }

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
