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
        VoiceControl()
        TripControl()
    }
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
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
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
                DynamicIslandExpandedRegion(.leading) { IslandLeading(s: s) }
                DynamicIslandExpandedRegion(.trailing) { IslandTrailing(s: s) }
                DynamicIslandExpandedRegion(.center) { IslandCenter(s: s) }
                DynamicIslandExpandedRegion(.bottom) { IslandBottom(s: s) }
            } compactLeading: {
                IslandCompactLeading(s: s)
            } compactTrailing: {
                IslandCompactTrailing(s: s)
            } minimal: {
                Image(systemName: s.icon).foregroundStyle(Color(rgb: s.color))
            }
            .keylineTint(Color(rgb: s.color))
            .widgetURL(URL(string: "radardps://open"))
        }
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

struct VoiceValue: ControlValueProvider {
    var previewValue: Bool { true }
    func currentValue() async throws -> Bool { SharedStore.voiceOn }
}

struct VoiceControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ru.radardps.app.voice", provider: VoiceValue()) { on in
            ControlWidgetToggle("Голос Милены", isOn: on, action: VoiceAlertsIntent()) { isOn in
                Label(isOn ? "Говорит" : "Молчит", systemImage: isOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
            }
            .tint(Color(rgb: 0xF41A24))
        }
        .displayName("Голос Радара")
    }
}

struct TripControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ru.radardps.app.trip") {
            ControlWidgetButton(action: StartTripIntent()) { Label("Начать поездку", systemImage: "car.fill") }
        }
        .displayName("Начать поездку")
    }
}
