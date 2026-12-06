import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ app: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        MainActor.assumeIsolated {
            LiveRadar.shared.observe()
            LiveRadar.shared.endAllStale()
            BackgroundGeo.shared.observe()
        }
        return true
    }
    func application(_ app: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        MainActor.assumeIsolated { Push.token(token) }
    }
    func application(_ app: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}
    func applicationWillTerminate(_ app: UIApplication) {
        MainActor.assumeIsolated { LiveRadar.shared.end() }
    }
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let id = r.notification.request.identifier
        if r.actionIdentifier != UNNotificationDefaultActionIdentifier || r.notification.request.content.userInfo["report"] != nil {
            await Push.handle(r)
            return
        }
        await MainActor.run {
            let m = AppModel.shared
            if id.hasPrefix("help-") || id.hasPrefix("hs-"), let v = Int(id.split(separator: "-")[1]) { m.tab = .help; m.openHelpId = v }
            else if id.hasPrefix("room-") { m.tab = .chats; m.openRoom = String(id.split(separator: "-")[1]) }
            else if id.hasPrefix("near-") { m.tab = .map; m.near.open = true }
            else if id.hasPrefix("call-") { CallManager.shared.shown = true }
        }
    }
}

@main
struct RadarApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @State private var model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            if let s = Demo.screen, s.hasPrefix("w-") {
                WidgetGallery(mode: s)
            } else {
                RootView()
                .environment(model)
                .tint(.radar)
                .onOpenURL { model.handle(url: $0) }
                .task { await model.boot() }
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var m
    @State private var call = CallManager.shared
    @State private var splash = true

    var body: some View {
        ZStack {
            switch m.phase {
            case .loading: Color(.systemBackground).ignoresSafeArea()
            case .server: ServerView()
            case .login: LoginView()
            case .join(let link): JoinView(link: link)
            case .docs: DocsView()
            case .failed(let msg): FailedView(message: msg)
            case .ready: MainTabs()
            }
            if splash { SplashView().transition(.opacity).zIndex(5) }
        }
        .overlay(alignment: .top) { ToastView().zIndex(4) }
        .fullScreenCover(isPresented: Binding(get: { call.shown }, set: { call.shown = $0 })) { CallView() }
        .task {
            try? await Task.sleep(for: .seconds(Demo.on ? 0.2 : 1.1))
            withAnimation(.easeOut(duration: 0.45)) { splash = false }
        }
    }
}

struct SplashView: View {
    @State private var pulse = false
    var body: some View {
        ZStack {
            LinearGradient(colors: [.radar, .radarDeep], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ForEach(0..<3) { i in
                Circle().stroke(.white.opacity(0.35), lineWidth: 2)
                    .frame(width: 120, height: 120)
                    .scaleEffect(pulse ? 2.6 : 0.6)
                    .opacity(pulse ? 0 : 1)
                    .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false).delay(Double(i) * 0.5), value: pulse)
            }
            VStack(spacing: 14) {
                Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 64, weight: .bold)).foregroundStyle(.white)
                Text("Радар ДПС").font(.largeTitle.bold()).foregroundStyle(.white)
            }
        }
        .onAppear { pulse = true }
    }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var m

    var body: some View {
        @Bindable var m = m
        TabView(selection: $m.tab) {
            Tab("Радар", systemImage: "dot.radiowaves.left.and.right", value: AppTab.map) { MapScreen() }
            Tab("Помощь", systemImage: "sos", value: AppTab.help) { HelpTab() }
                .badge(m.help.open.count + m.help.activeCount)
            Tab("Чаты", systemImage: "bubble.left.and.bubble.right.fill", value: AppTab.chats) { ChatsTab() }
                .badge(m.chats.unread)
            Tab("Профиль", systemImage: "person.crop.circle.fill", value: AppTab.me) { ProfileTab() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .onChange(of: m.tab) { Haptic.select() }
    }
}

struct ToastView: View {
    @Environment(AppModel.self) private var m
    var body: some View {
        if let t = m.toast {
            HStack(spacing: 10) {
                if let i = t.icon { Image(systemName: i).font(.title3).foregroundStyle(Color.radar) }
                Text(t.text).font(.subheadline.weight(.medium)).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                ForEach(t.actions) { a in
                    Button(a.label) { a.run(); withAnimation { m.toast = nil } }
                        .buttonStyle(.glassProminent).controlSize(.small)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .transition(.move(edge: .top).combined(with: .opacity))
            .id(t.id)
            .onTapGesture { withAnimation { m.toast = nil } }
            .gesture(DragGesture().onEnded { if $0.translation.height < -10 { withAnimation { m.toast = nil } } })
        }
    }
}

struct ServerView: View {
    @Environment(AppModel.self) private var m
    @State private var addr = Server.address
    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            IconTile(icon: "server.rack", color: .radar, size: 84)
            Text("Адрес сервера").font(.title.bold())
            Text("Укажите адрес вашего Радара — тот же, что открывается в Telegram как мини‑приложение. Например: radar.example.workers.dev")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            TextField("radar.example.workers.dev", text: $addr)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                .padding(16).glassEffect(.regular, in: .rect(cornerRadius: 18))
            Button {
                Server.address = addr
                Task { await m.boot() }
            } label: { Text("Продолжить").frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.glassProminent).controlSize(.large)
                .disabled(addr.trimmed.isEmpty)
            Spacer()
        }
        .padding(24)
        .background(Image("Wall").resizable().scaledToFill().opacity(0.25).ignoresSafeArea())
    }
}

struct LoginView: View {
    @Environment(AppModel.self) private var m
    @State private var editServer = false
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            ZStack {
                Circle().fill(Color.radar.gradient).frame(width: 110, height: 110)
                Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 50, weight: .bold)).foregroundStyle(.white)
            }
            Text("Радар ДПС").font(.largeTitle.bold())
            Text("Посты ДПС, камеры и помощь на дороге от водителей вашего города")
                .font(.headline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 12) {
                Label("Предупреждение о ДПС и камерах голосом", systemImage: "speaker.wave.2.fill")
                Label("Маршрут в объезд постов", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                Label("Авторация — рация водителей рядом", systemImage: "antenna.radiowaves.left.and.right")
                Label("Помощь на дороге и звонки", systemImage: "sos")
            }
            .font(.subheadline).padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            Spacer()
            if m.loginCode != nil {
                HStack(spacing: 10) { ProgressView(); Text("Подтвердите вход в Telegram и вернитесь сюда") }
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button { Task { await m.startLogin() } } label: {
                HStack { Image(systemName: "paperplane.fill"); Text(m.loginCode == nil ? "Войти через Telegram" : "Открыть Telegram ещё раз") }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent).controlSize(.large).disabled(m.loginBusy)
            Button("Адрес сервера: \(Server.address.isEmpty ? "не указан" : Server.address.replacingOccurrences(of: "https://", with: ""))") { editServer = true }
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(24)
        .sheet(isPresented: $editServer) { ServerView().presentationDetents([.medium, .large]) }
    }
}

struct JoinView: View {
    @Environment(AppModel.self) private var m
    let link: String?
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            IconTile(icon: "person.3.fill", color: .radar, size: 90)
            Text("Вступите в группу").font(.title.bold())
            Text("Радар работает только для участников группы водителей. Подпишитесь на группу, затем вернитесь и нажмите «Проверить».")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Spacer()
            if let link {
                Button { m.openTelegram(link: link) } label: { Label("Открыть группу", systemImage: "paperplane.fill").frame(maxWidth: .infinity).padding(.vertical, 6) }
                    .buttonStyle(.glassProminent).controlSize(.large)
            }
            Button { Task { await m.refreshMe() } } label: { Text("Проверить").frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.glass).controlSize(.large)
            Button("Выйти", role: .destructive) { m.logout() }.font(.footnote)
        }
        .padding(24)
    }
}

struct DocsView: View {
    @Environment(AppModel.self) private var m
    @State private var terms = false
    @State private var consent = false
    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            IconTile(icon: "doc.text.fill", color: .radar, size: 84)
            Text("Документы").font(.title.bold())
            Text("Перед началом работы примите пользовательское соглашение и согласие на обработку персональных данных.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                Toggle(isOn: $terms) { Text("Принимаю **Пользовательское соглашение**") }.padding(14)
                Divider()
                Toggle(isOn: $consent) { Text("Даю **согласие на обработку данных**") }.padding(14)
            }
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            HStack(spacing: 16) {
                Button("Соглашение") { openURL(Server.address + "/terms") }
                Button("Политика") { openURL(Server.address + "/privacy") }
                Button("Согласие") { openURL(Server.address + "/consent") }
            }.font(.footnote)
            Spacer()
            Button { Task { await m.acceptDocs() } } label: { Text("Продолжить").frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.glassProminent).controlSize(.large).disabled(!(terms && consent))
        }
        .padding(24)
    }
}

struct FailedView: View {
    @Environment(AppModel.self) private var m
    let message: String
    var body: some View {
        ContentUnavailableView {
            Label("Радар недоступен", systemImage: "wifi.exclamationmark")
        } description: { Text(message) } actions: {
            Button("Повторить") { Task { await m.boot() } }.buttonStyle(.glassProminent)
            Button("Сменить сервер") { m.phase = .server }.buttonStyle(.glass)
            Button("Войти заново") { m.logout() }
        }
    }
}
