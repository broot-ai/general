import SwiftUI
import WidgetKit

struct WidgetGallery: View {
    let mode: String

    private let entry = StatusEntry(date: .now, snap: .sample, alertsOn: true)
    private var red: LinearGradient { LinearGradient(colors: [Color(rgb: 0xF41A24), Color(rgb: 0x9E0610)], startPoint: .topLeading, endPoint: .bottomTrailing) }

    var body: some View {
        ZStack(alignment: .top) {
            Image("Wall").resizable().scaledToFill().ignoresSafeArea()
            LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.1), .black.opacity(0.45)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            content
        }
        .statusBarHidden(mode.hasPrefix("w-island"))
    }

    @ViewBuilder private var content: some View {
        switch mode {
        case "w-small":
            VStack(spacing: 26) {
                Spacer().frame(height: 70)
                HStack(spacing: 22) {
                    homeWidget(.systemSmall).frame(width: 170, height: 170)
                    homeWidget(.systemSmall, alertsOn: false).frame(width: 170, height: 170)
                }
                caption("Малый виджет: ближайшая отметка и сколько их рядом")
                Spacer()
            }
        case "w-medium":
            VStack(spacing: 26) {
                Spacer().frame(height: 70)
                homeWidget(.systemMedium).frame(width: 364, height: 170)
                caption("Средний виджет: три ближайших предупреждения")
                Spacer()
            }
        case "w-lock":
            VStack(spacing: 10) {
                Spacer().frame(height: 60)
                Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide)).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.9))
                Text("9:41").font(.system(size: 96, weight: .bold, design: .rounded)).foregroundStyle(.white)
                HStack(spacing: 14) {
                    StatusView(e: entry, forced: .accessoryCircular).frame(width: 72, height: 72).background(.ultraThinMaterial, in: .circle).foregroundStyle(.white)
                    StatusView(e: entry, forced: .accessoryRectangular).frame(width: 170, height: 72, alignment: .leading).padding(.horizontal, 10)
                        .background(.ultraThinMaterial, in: .rect(cornerRadius: 16)).foregroundStyle(.white)
                }
                Spacer()
                LockView(s: .sampleAlert)
                    .background(.black.opacity(0.6), in: .rect(cornerRadius: 24))
                    .padding(.horizontal, 12)
                caption("Экран блокировки: виджеты и Live Activity во время поездки")
                Spacer().frame(height: 60)
            }
        case "w-island-compact":
            VStack(spacing: 22) {
                island(width: 250, height: 37, radius: 19) {
                    HStack {
                        IslandCompactLeading(s: .sampleAlert).font(.system(size: 15, weight: .bold))
                        Spacer()
                        IslandCompactTrailing(s: .sampleAlert).font(.system(size: 15, weight: .bold))
                    }
                    .padding(.horizontal, 14)
                }
                Spacer().frame(height: 120)
                caption("Dynamic Island в свёрнутом виде: тип отметки и расстояние")
                Spacer()
            }
        case "w-island-expanded", "w-island-urgent":
            let s: RadarActivityAttributes.ContentState = mode == "w-island-urgent" ? .sampleUrgent : .sampleAlert
            VStack(spacing: 22) {
                island(width: 372, height: 178, radius: 46) {
                    VStack(spacing: 12) {
                        HStack(alignment: .top) {
                            IslandLeading(s: s)
                            Spacer()
                            IslandCenter(s: s).foregroundStyle(.white).padding(.top, 4)
                            Spacer()
                            IslandTrailing(s: s)
                        }
                        IslandBottom(s: s).foregroundStyle(.white)
                    }
                    .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
                }
                .overlay { if s.urgent { RoundedRectangle(cornerRadius: 46).stroke(Color(rgb: s.color), lineWidth: 2).frame(width: 372, height: 178) } }
                Spacer().frame(height: 60)
                caption(s.urgent ? "Срочное предупреждение: островок раскрывается сам со звуком" : "Dynamic Island раскрыт: подробности и кнопка «+ ДПС»")
                Spacer()
            }
        default:
            VStack(spacing: 18) {
                Spacer().frame(height: 80)
                VStack(spacing: 18) {
                    control("dot.radiowaves.left.and.right", "Оповещения ДПС", "Включены", on: true, wide: true)
                    HStack(spacing: 18) {
                        control("light.beacon.max.fill", "Тут ДПС", nil, on: false, wide: false)
                        control("map.fill", "Радар ДПС", nil, on: false, wide: false)
                    }
                    control("bell.slash", "Оповещения ДПС", "Выключены", on: false, wide: true)
                }
                caption("Кнопки Радара в Пункте управления")
                Spacer()
            }
        }
    }

    private func homeWidget(_ f: WidgetFamily, alertsOn: Bool = true) -> some View {
        StatusView(e: StatusEntry(date: .now, snap: alertsOn ? .sample : .empty, alertsOn: alertsOn), forced: f)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(red, in: .rect(cornerRadius: 24))
            .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
    }

    private func island<C: View>(width: CGFloat, height: CGFloat, radius: CGFloat, @ViewBuilder _ c: () -> C) -> some View {
        c()
            .frame(width: width, height: height)
            .background(.black, in: .rect(cornerRadius: radius))
            .environment(\.colorScheme, .dark)
            .padding(.top, 11)
    }

    private func control(_ icon: String, _ title: String, _ sub: String?, on: Bool, wide: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 22, weight: .semibold))
                .foregroundStyle(on ? .white : .white)
                .frame(width: 56, height: 56)
                .background(on ? Color(rgb: 0xF41A24) : Color.white.opacity(0.18), in: .circle)
            if wide {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.subheadline.bold())
                    if let sub { Text(sub).font(.caption) }
                }
                .foregroundStyle(.white)
                Spacer(minLength: 0)
            }
        }
        .padding(wide ? 10 : 0)
        .frame(width: wide ? 318 : 150, height: wide ? 76 : 150)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: wide ? 38 : 40))
        .overlay(alignment: .bottom) { if !wide { Text(title).font(.caption.bold()).foregroundStyle(.white).padding(.bottom, 14) } }
    }

    private func caption(_ t: String) -> some View {
        Text(t).font(.footnote.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 10).background(.black.opacity(0.45), in: .capsule)
    }
}
