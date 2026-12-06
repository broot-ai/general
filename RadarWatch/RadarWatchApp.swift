import SwiftUI
import WatchConnectivity
import WatchKit

@MainActor
@Observable
final class WatchModel: NSObject, WCSessionDelegate {
    static let shared = WatchModel()
    var ctx: [String: Any] = [:]
    var flash: (title: String, dist: Double, icon: String)?

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        ctx = WCSession.default.receivedApplicationContext
    }

    func send(_ action: String, _ value: Bool? = nil) {
        var m: [String: Any] = ["action": action]
        if let value { m["value"] = value }
        WKInterfaceDevice.current().play(.click)
        WCSession.default.sendMessage(m, replyHandler: { _ in Task { @MainActor in WKInterfaceDevice.current().play(.success) } }, errorHandler: { _ in Task { @MainActor in WKInterfaceDevice.current().play(.failure) } })
    }

    nonisolated func session(_ s: WCSession, activationDidCompleteWith st: WCSessionActivationState, error: Error?) {}
    nonisolated func session(_ s: WCSession, didReceiveApplicationContext c: [String: Any]) {
        let copy = c
        Task { @MainActor in self.ctx = copy }
    }
    nonisolated func session(_ s: WCSession, didReceiveMessage m: [String: Any]) {
        let title = m["title"] as? String ?? "ДПС", dist = m["dist"] as? Double ?? 0, icon = m["icon"] as? String ?? "exclamationmark.triangle.fill", close = m["close"] as? Bool ?? false
        Task { @MainActor in
            self.flash = (title, dist, icon)
            WKInterfaceDevice.current().play(close ? .notification : .directionUp)
            if close { try? await Task.sleep(for: .milliseconds(450)); WKInterfaceDevice.current().play(.notification) }
            try? await Task.sleep(for: .seconds(8))
            self.flash = nil
        }
    }
}

func wDist(_ m: Double) -> String { m < 1000 ? "\(max(10, Int((m / 10).rounded()) * 10)) м" : String(format: "%.1f км", m / 1000).replacingOccurrences(of: ".", with: ",") }

@main
struct RadarWatchApp: App {
    @State private var m = WatchModel.shared
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                TabView {
                    StatusPage()
                    ActionsPage()
                }
                .tabViewStyle(.verticalPage)
            }
            .environment(m)
            .onAppear { m.start() }
        }
    }
}

struct StatusPage: View {
    @Environment(WatchModel.self) private var m
    var body: some View {
        let c = m.ctx
        VStack(spacing: 6) {
            if let f = m.flash {
                Image(systemName: f.icon).font(.system(size: 34, weight: .bold)).foregroundStyle(.red)
                Text(f.title).font(.headline)
                Text(wDist(f.dist)).font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(.red)
            } else if let t = (c["alert"] as? String) ?? (c["near"] as? String), let d = c["dist"] as? Double {
                Image(systemName: c["icon"] as? String ?? "light.beacon.max.fill").font(.title2).foregroundStyle(c["alert"] != nil ? .red : .orange)
                Text(t).font(.headline).lineLimit(1)
                Text(wDist(d)).font(.system(size: 30, weight: .heavy, design: .rounded))
            } else {
                Image(systemName: "dot.radiowaves.left.and.right").font(.title).foregroundStyle(.red)
                Text(c.isEmpty ? "Откройте Радар на iPhone" : "Рядом чисто").font(.headline).multilineTextAlignment(.center)
            }
            HStack(spacing: 10) {
                Label("\(c["speed"] as? Int ?? 0)", systemImage: "speedometer")
                if let l = c["limit"] as? Int { Label("\(l)", systemImage: "exclamationmark.octagon") }
                Label("\(c["count"] as? Int ?? 0)", systemImage: "mappin")
            }
            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            if c["trip"] as? Bool == true { Text(String(format: "Поездка · %.1f км", c["km"] as? Double ?? 0)).font(.caption2).foregroundStyle(.green) }
        }
        .navigationTitle("Радар")
    }
}

struct ActionsPage: View {
    @Environment(WatchModel.self) private var m
    var body: some View {
        let c = m.ctx
        ScrollView {
            VStack(spacing: 8) {
                Button { m.send("dps") } label: { Label("Тут ДПС", systemImage: "light.beacon.max.fill").frame(maxWidth: .infinity) }.tint(.red)
                Button { m.send("accident") } label: { Label("ДТП", systemImage: "car.side.rear.and.collision.and.car.side.front").frame(maxWidth: .infinity) }.tint(.purple)
                Button { m.send("trip") } label: { Label(c["trip"] as? Bool == true ? "Закончить поездку" : "Начать поездку", systemImage: "car.fill").frame(maxWidth: .infinity) }
                Toggle("Оповещения", isOn: Binding(get: { c["alertsOn"] as? Bool ?? true }, set: { m.send("alerts", $0); m.ctx["alertsOn"] = $0 }))
                Toggle("Голос", isOn: Binding(get: { c["voice"] as? Bool ?? true }, set: { m.send("voice", $0); m.ctx["voice"] = $0 }))
            }
        }
        .navigationTitle("Действия")
    }
}
