import Foundation
import SwiftUI

struct RoadWarning: Equatable {
    var title: String
    var detail: String
    var icon: String
    var color: Color
    var level: Int
}

@MainActor
@Observable
final class WeatherRoad {
    static let shared = WeatherRoad()
    private var said: String?
    private var saidAt = Date.distantPast

    static func summary(_ w: WeatherResp) -> String {
        let t = w.t.map { "\($0 > 0 ? "+" : "")\($0)°" } ?? ""
        return [t, describe(w.code ?? 0)].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func describe(_ c: Int) -> String {
        switch c {
        case 0: return "ясно"
        case 1, 2: return "переменная облачность"
        case 3: return "пасмурно"
        case 45, 48: return "туман"
        case 51...55: return "морось"
        case 56, 57: return "ледяная морось"
        case 61...63: return "дождь"
        case 65: return "сильный дождь"
        case 66, 67: return "ледяной дождь"
        case 71...73: return "снег"
        case 75: return "сильный снегопад"
        case 77: return "снежная крупа"
        case 80...82: return "ливень"
        case 85, 86: return "снегопад"
        case 95...99: return "гроза"
        default: return ""
        }
    }

    var warning: RoadWarning? {
        guard let w = AppModel.shared.radar.weather, let code = w.code else { return nil }
        let t = w.t ?? 10
        switch code {
        case 56, 57, 66, 67:
            return RoadWarning(title: "Ледяной дождь", detail: "Очень скользко, держите дистанцию", icon: "cloud.sleet.fill", color: .cyan, level: 3)
        case 75, 86:
            return RoadWarning(title: "Сильный снегопад", detail: "Плохая видимость и заносы", icon: "cloud.snow.fill", color: .blue, level: 3)
        case 71...73, 77, 85:
            return RoadWarning(title: "Снег", detail: t > -3 ? "Возможна каша и гололёд" : "Скользкая дорога", icon: "snowflake", color: .blue, level: 2)
        case 45, 48:
            return RoadWarning(title: "Туман", detail: "Видимость снижена, включите ПТФ", icon: "cloud.fog.fill", color: .gray, level: 2)
        case 65, 82:
            return RoadWarning(title: "Сильный ливень", detail: "Риск аквапланирования", icon: "cloud.heavyrain.fill", color: .indigo, level: 2)
        case 95...99:
            return RoadWarning(title: "Гроза", detail: "Сильный дождь и ветер", icon: "cloud.bolt.rain.fill", color: .purple, level: 2)
        case 51...63, 80, 81 where t <= 2 && t >= -4:
            return RoadWarning(title: "Риск гололёда", detail: "Осадки при температуре около нуля", icon: "thermometer.snowflake", color: .cyan, level: 3)
        default:
            if t <= 1 && t >= -3 { return RoadWarning(title: "Возможен гололёд", detail: "Температура около нуля", icon: "thermometer.snowflake", color: .cyan, level: 1) }
            if (w.wind ?? 0) >= 15 { return RoadWarning(title: "Сильный ветер", detail: "Будьте осторожны на мостах и открытых участках", icon: "wind", color: .teal, level: 1) }
            return nil
        }
    }

    func announce(force: Bool = false) {
        guard let w = warning, w.level >= 2 || force else { return }
        guard force || said != w.title || Date().timeIntervalSince(saidAt) > 3600 else { return }
        said = w.title
        saidAt = .now
        HapticEngine.shared.play(.danger)
        VoiceEngine.shared.say("Внимание, \(w.title.lowercased()). \(w.detail).", priority: .normal)
    }
}

struct RoadWarningChip: View {
    let w: RoadWarning
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: w.icon).symbolRenderingMode(.multicolor).font(.subheadline.weight(.semibold))
            VStack(alignment: .leading, spacing: 0) {
                Text(w.title).font(.subheadline.weight(.semibold))
                Text(w.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .glassEffect(.regular.tint(w.color.opacity(0.22)), in: .capsule)
        .accessibilityElement(children: .combine)
    }
}
