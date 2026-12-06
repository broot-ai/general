import SwiftUI
import WidgetKit
import AppIntents

struct StatusEntry: TimelineEntry {
    let date: Date
    let snap: SharedStore.Snapshot
    let alertsOn: Bool
}

struct StatusView: View {
    let e: StatusEntry
    var forced: WidgetFamily? = nil
    @Environment(\.widgetFamily) private var envFamily
    private var family: WidgetFamily { forced ?? envFamily }

    private var fresh: Bool { Date().timeIntervalSince(e.snap.updated) < 3600 }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: e.alertsOn ? "dot.radiowaves.left.and.right" : "bell.slash")
                    if let f = e.snap.items.first, fresh { Text(distText(f.dist)).font(.system(size: 11, weight: .bold)).minimumScaleFactor(0.6) }
                    else { Text("\(e.snap.count)").font(.headline) }
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("Радар ДПС", systemImage: "dot.radiowaves.left.and.right").font(.headline).widgetAccentable()
                if let f = e.snap.items.first, fresh { Text("\(f.title) · \(distText(f.dist))") } else { Text(e.alertsOn ? "Рядом чисто" : "Оповещения выкл.") }
                Text("Отметок рядом: \(e.snap.count)").font(.caption)
            }
        case .accessoryInline:
            if let f = e.snap.items.first, fresh { Text("\(f.title) \(distText(f.dist))") } else { Text("Радар: \(e.snap.count) отметок") }
        case .systemLarge:
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    header
                    Spacer()
                    if let km = e.snap.tripKm {
                        VStack(alignment: .trailing, spacing: 2) {
                            Label("Поездка", systemImage: "car.fill").font(.caption.weight(.semibold))
                            Text(String(format: "%.1f км", km)).font(.title3.bold())
                            Text("\(Int(e.snap.tripMin ?? 0)) мин · ⚠️ \(e.snap.tripAlerts ?? 0)").font(.caption2)
                        }
                    }
                }
                if let w = e.snap.warning {
                    Label(w, systemImage: "exclamationmark.triangle.fill").font(.caption.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6).background(.white.opacity(0.18), in: .capsule)
                } else if let w = e.snap.weather {
                    Label(w, systemImage: "cloud.sun.fill").font(.caption.weight(.semibold))
                }
                Divider().overlay(.white.opacity(0.4))
                if e.snap.items.isEmpty || !fresh {
                    Spacer()
                    Text(fresh ? "Рядом отметок нет. Дорога чистая" : "Откройте Радар, чтобы обновить").font(.headline)
                    Spacer()
                } else {
                    ForEach(Array(e.snap.items.prefix(5).enumerated()), id: \.offset) { _, it in
                        HStack(spacing: 10) {
                            Image(systemName: it.icon).font(.subheadline.bold()).frame(width: 30, height: 30).background(Color(rgb: it.color), in: .circle)
                            Text(it.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(distText(it.dist)).font(.headline.monospacedDigit())
                        }
                    }
                    Spacer(minLength: 0)
                }
                if !e.snap.street.isEmpty { Label(e.snap.street, systemImage: "road.lanes").font(.caption).opacity(0.85) }
            }
            .foregroundStyle(.white)
        case .systemMedium:
            HStack(alignment: .top, spacing: 14) {
                header
                VStack(alignment: .leading, spacing: 6) {
                    if e.snap.items.isEmpty || !fresh {
                        Spacer()
                        Text(fresh ? "Рядом отметок нет" : "Откройте Радар, чтобы обновить").font(.subheadline.weight(.semibold))
                        Spacer()
                    } else {
                        ForEach(Array(e.snap.items.prefix(3).enumerated()), id: \.offset) { _, it in
                            HStack(spacing: 8) {
                                Image(systemName: it.icon).font(.caption.bold()).frame(width: 26, height: 26).background(Color(rgb: it.color), in: .circle)
                                Text(it.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Spacer(minLength: 0)
                                Text(distText(it.dist)).font(.subheadline.monospacedDigit().bold())
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .foregroundStyle(.white)
        default:
            VStack(alignment: .leading, spacing: 4) {
                header
                Spacer(minLength: 0)
                if let f = e.snap.items.first, fresh {
                    Label(f.title, systemImage: f.icon).font(.caption.weight(.semibold)).lineLimit(1)
                    Text(distText(f.dist)).font(.system(size: 26, weight: .heavy, design: .rounded))
                } else {
                    Text(e.alertsOn ? "Рядом чисто" : "Выключено").font(.headline)
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: "dot.radiowaves.left.and.right").font(.headline)
                Image(systemName: e.alertsOn ? "bell.fill" : "bell.slash.fill").font(.caption)
            }
            Text("\(e.snap.count)").font(.system(size: 30, weight: .heavy, design: .rounded)).contentTransition(.numericText())
            Text("отметок рядом").font(.caption2).opacity(0.85)
        }
    }
}

struct LockView: View {
    let s: RadarActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: s.icon).font(.title.bold()).foregroundStyle(.white)
                .frame(width: 58, height: 58).background(Color(rgb: s.color).gradient, in: .rect(cornerRadius: 18))
            VStack(alignment: .leading, spacing: 3) {
                Text(s.title).font(.headline).foregroundStyle(.white)
                Text(s.subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                HStack(spacing: 10) {
                    Label("\(s.speed) км/ч", systemImage: "speedometer")
                    if let l = s.limit { Label("\(l)", systemImage: "exclamationmark.octagon") }
                    Label("\(s.count)", systemImage: "mappin.and.ellipse")
                    if let h = s.heading { Label(h, systemImage: "location.north.line.fill") }
                    if let t = s.trip { Label(t, systemImage: "car.fill") }
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.85))
            }
            Spacer()
            if s.distance > 0 {
                VStack(alignment: .trailing) {
                    Text(distText(s.distance)).font(.system(size: 28, weight: .heavy, design: .rounded).monospacedDigit()).foregroundStyle(.white)
                        .contentTransition(.numericText(value: s.distance))
                    if let eta = s.eta { Text(eta, style: .time).font(.caption).foregroundStyle(.white.opacity(0.7)) }
                }
            }
        }
        .padding(16)
    }
}

struct IslandLeading: View {
    let s: RadarActivityAttributes.ContentState
    var body: some View {
        Image(systemName: s.icon).font(.title2.bold()).foregroundStyle(.white)
            .frame(width: 46, height: 46).background(Color(rgb: s.color).gradient, in: .rect(cornerRadius: 14))
    }
}

struct IslandTrailing: View {
    let s: RadarActivityAttributes.ContentState
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(s.distance > 0 ? distText(s.distance) : "\(s.speed)").font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(s.urgent ? Color(rgb: s.color) : .white)
                .contentTransition(.numericText(value: s.distance))
            Text(s.distance > 0 ? "до точки" : "км/ч").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct IslandCenter: View {
    let s: RadarActivityAttributes.ContentState
    var body: some View {
        VStack(spacing: 1) {
            Text(s.title).font(.headline).lineLimit(1)
            Text(s.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct IslandBottom: View {
    let s: RadarActivityAttributes.ContentState
    var body: some View {
        HStack(spacing: 10) {
            Label("\(s.speed) км/ч", systemImage: "speedometer").foregroundStyle(s.limit.map { s.speed > $0 + 5 } == true ? .red : .white)
            if let l = s.limit { Label("огр. \(l)", systemImage: "exclamationmark.octagon") }
            if let h = s.heading { Label(h, systemImage: "location.north.line.fill") }
            Image(systemName: s.voice == false ? "speaker.slash.fill" : "speaker.wave.2.fill").accessibilityLabel(s.voice == false ? "Голос выключен" : "Голос включён")
            Spacer()
            Label("\(s.count)", systemImage: "mappin.and.ellipse")
            Button(intent: ReportDPSIntent()) { Label("ДПС", systemImage: "plus") }.tint(Color(rgb: 0xF41A24))
        }
        .font(.caption.weight(.semibold))
    }
}

struct IslandCompactLeading: View {
    let s: RadarActivityAttributes.ContentState
    var body: some View { Image(systemName: s.icon).foregroundStyle(Color(rgb: s.color)) }
}

struct IslandCompactTrailing: View {
    let s: RadarActivityAttributes.ContentState
    var body: some View {
        Text(s.distance > 0 ? distText(s.distance) : "\(s.speed)").font(.caption.monospacedDigit().bold()).foregroundStyle(s.urgent ? Color(rgb: s.color) : .white)
    }
}

extension RadarActivityAttributes.ContentState {
    static let sampleAlert = RadarActivityAttributes.ContentState(mode: "alert", title: "ДПС", subtitle: "пр. Ленина, 45 · подтвердили 4", icon: "light.beacon.max.fill", color: 0xFF3B30, distance: 640, speed: 58, limit: 60, street: "проспект Ленина", count: 7, urgent: false, eta: .now.addingTimeInterval(40))
    static let sampleUrgent = RadarActivityAttributes.ContentState(mode: "alert", title: "Камера рядом", subtitle: "Ограничение 60 км/ч", icon: "camera.fill", color: 0x5856D6, distance: 180, speed: 67, limit: 60, street: "проспект Ленина", count: 7, urgent: true, eta: .now.addingTimeInterval(10))
    static let sampleDrive = RadarActivityAttributes.ContentState(mode: "drive", title: "Радар активен", subtitle: "Ближайшее: ДПС · 1,9 км", icon: "dot.radiowaves.left.and.right", color: 0xF41A24, distance: 0, speed: 54, limit: 60, street: "проспект Ленина", count: 7, urgent: false, eta: nil)
}
