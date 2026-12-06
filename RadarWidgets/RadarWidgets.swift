import WidgetKit
import SwiftUI
import ActivityKit
import AppIntents

@main
struct RadarWidgetBundle: WidgetBundle {
    var body: some Widget {
        RadarStatusWidget()
        RadarLiveActivity()
        AlertsControl()
        ReportControl()
        OpenControl()
    }
}

struct StatusEntry: TimelineEntry {
    let date: Date
    let snap: SharedStore.Snapshot
    let alertsOn: Bool
}

struct StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry { StatusEntry(date: .now, snap: .sample, alertsOn: true) }
    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : StatusEntry(date: .now, snap: SharedStore.snapshot, alertsOn: SharedStore.alertsOn))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        let e = StatusEntry(date: .now, snap: SharedStore.snapshot, alertsOn: SharedStore.alertsOn)
        completion(Timeline(entries: [e], policy: .after(.now.addingTimeInterval(900))))
    }
}

struct RadarStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RadarStatus", provider: StatusProvider()) { e in
            StatusView(e: e)
                .containerBackground(for: .widget) { LinearGradient(colors: [Color(rgb: 0xF41A24), Color(rgb: 0x9E0610)], startPoint: .topLeading, endPoint: .bottomTrailing) }
                .widgetURL(URL(string: "radardps://open"))
        }
        .configurationDisplayName("Радар ДПС")
        .description("Ближайшие посты ДПС, камеры и состояние Радара")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct StatusView: View {
    let e: StatusEntry
    @Environment(\.widgetFamily) private var family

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

struct RadarLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RadarActivityAttributes.self) { ctx in
            LockView(s: ctx.state)
                .activityBackgroundTint(ctx.state.urgent ? Color(rgb: ctx.state.color).opacity(0.35) : Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "radardps://open"))
        } dynamicIsland: { ctx in
            let s = ctx.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: s.icon).font(.title2.bold()).foregroundStyle(.white)
                        .frame(width: 46, height: 46).background(Color(rgb: s.color).gradient, in: .rect(cornerRadius: 14))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(s.distance > 0 ? distText(s.distance) : "\(s.speed)").font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(s.urgent ? Color(rgb: s.color) : .white)
                            .contentTransition(.numericText(value: s.distance))
                        Text(s.distance > 0 ? "до точки" : "км/ч").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 1) {
                        Text(s.title).font(.headline).lineLimit(1)
                        Text(s.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        Label("\(s.speed) км/ч", systemImage: "speedometer").foregroundStyle(s.limit.map { s.speed > $0 + 5 } == true ? .red : .white)
                        if let l = s.limit { Label("огр. \(l)", systemImage: "exclamationmark.octagon") }
                        Spacer()
                        Label("\(s.count)", systemImage: "mappin.and.ellipse")
                        Button(intent: ReportDPSIntent()) { Label("ДПС", systemImage: "plus") }.tint(Color(rgb: 0xF41A24))
                    }
                    .font(.caption.weight(.semibold))
                }
            } compactLeading: {
                Image(systemName: s.icon).foregroundStyle(Color(rgb: s.color))
            } compactTrailing: {
                Text(s.distance > 0 ? distText(s.distance) : "\(s.speed)").font(.caption.monospacedDigit().bold()).foregroundStyle(s.urgent ? Color(rgb: s.color) : .white)
            } minimal: {
                Image(systemName: s.icon).foregroundStyle(Color(rgb: s.color))
            }
            .keylineTint(Color(rgb: s.color))
            .widgetURL(URL(string: "radardps://open"))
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

struct AlertsValue: ControlValueProvider {
    var previewValue: Bool { true }
    func currentValue() async throws -> Bool { SharedStore.alertsOn }
}

struct AlertsControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ru.radardps.app.alerts", provider: AlertsValue()) { on in
            ControlWidgetToggle("Оповещения ДПС", isOn: on, action: ToggleAlertsIntent()) { isOn in
                Label(isOn ? "Включены" : "Выключены", systemImage: isOn ? "dot.radiowaves.left.and.right" : "bell.slash")
            }
            .tint(Color(rgb: 0xF41A24))
        }
        .displayName("Оповещения Радара")
        .description("Включить или выключить предупреждения о ДПС")
    }
}

struct ReportControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ru.radardps.app.report") {
            ControlWidgetButton(action: ReportDPSIntent()) { Label("Тут ДПС", systemImage: "light.beacon.max.fill") }
        }
        .displayName("Отметить ДПС")
        .description("Быстрая отметка ДПС в вашей точке")
    }
}

struct OpenControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ru.radardps.app.open") {
            ControlWidgetButton(action: OpenRadarIntent()) { Label("Радар ДПС", systemImage: "map.fill") }
        }
        .displayName("Открыть Радар")
    }
}
