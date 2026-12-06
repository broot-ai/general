import SwiftUI

struct CallView: View {
    @State private var c = CallManager.shared

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x1C1C1E), Color(hex: 0x3A0A0E)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer().frame(height: 50)
                Avatar(id: c.call?.peer?.id, name: c.peerName.isEmpty ? "В" : c.peerName, size: 120)
                    .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 6).scaleEffect(c.state == .ringingIn || c.state == .calling ? 1.15 : 1).opacity(c.state == .ringingIn || c.state == .calling ? 0.6 : 0).animation(.easeInOut(duration: 0.9).repeatForever(), value: c.state))
                Text(c.peerName).font(.largeTitle.bold()).foregroundStyle(.white)
                status.font(.headline).foregroundStyle(.white.opacity(0.75))
                Text("Звонок через Радар · номер скрыт").font(.footnote).foregroundStyle(.white.opacity(0.5))
                Spacer()
                controls
                Spacer().frame(height: 30)
            }
            .padding(24)
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var status: some View {
        switch c.state {
        case .ringingIn: Text("Входящий звонок…")
        case .calling: Text("Вызов…")
        case .connecting: Text("Соединение…")
        case .active:
            TimelineView(.periodic(from: .now, by: 1)) { _ in Text(Fmt.sec(Date().timeIntervalSince(c.startedAt ?? Date()))).monospacedDigit() }
        case .ended(let r): Text(r)
        case .idle: Text("")
        }
    }

    @ViewBuilder private var controls: some View {
        if c.state == .ringingIn {
            HStack(spacing: 70) {
                round("phone.down.fill", .red, "Отклонить") { Task { await c.decline() } }
                round("phone.fill", .green, "Ответить") { Task { await c.answer() } }
            }
        } else {
            GlassEffectContainer(spacing: 24) {
                HStack(spacing: 28) {
                    toggle(c.muted ? "mic.slash.fill" : "mic.fill", "Микрофон", c.muted) { c.muted.toggle() }
                    toggle(c.speaker ? "speaker.wave.3.fill" : "speaker.fill", "Динамик", c.speaker) { c.speaker.toggle() }
                    if let h = c.helpId {
                        toggle("bubble.left.fill", "Чат", false) { c.shown = false; AppModel.shared.tab = .chats; AppModel.shared.openRoom = "h\(h)" }
                    }
                }
            }
            round("phone.down.fill", .red, "Завершить") { c.end() }.padding(.top, 20)
        }
    }

    private func round(_ icon: String, _ color: Color, _ label: String, _ a: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Button { Haptic.medium(); a() } label: { Image(systemName: icon).font(.system(size: 30, weight: .bold)).foregroundStyle(.white).frame(width: 76, height: 76) }
                .buttonStyle(.plain).glassEffect(.regular.tint(color.opacity(0.95)).interactive(), in: .circle)
            Text(label).font(.footnote).foregroundStyle(.white.opacity(0.8))
        }
    }

    private func toggle(_ icon: String, _ label: String, _ on: Bool, _ a: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Button { Haptic.light(); a() } label: { Image(systemName: icon).font(.system(size: 24, weight: .semibold)).foregroundStyle(on ? .black : .white).frame(width: 66, height: 66) }
                .buttonStyle(.plain).glassEffect(on ? .regular.tint(.white).interactive() : .regular.interactive(), in: .circle)
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.8))
        }
    }
}
