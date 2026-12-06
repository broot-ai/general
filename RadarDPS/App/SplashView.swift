import SwiftUI

@MainActor
@Observable
final class SplashState {
    static let shared = SplashState()
    var done = false
}

struct SplashView: View {
    @State private var start = Date()
    @State private var state = SplashState.shared
    @State private var caption = "Ищем посты рядом…"
    @Environment(\.accessibilityReduceMotion) private var reduce

    private func ease(_ t: Double, _ delay: Double, _ dur: Double) -> Double {
        if reduce { return 1 }
        let x = min(1, max(0, (t - delay) / dur))
        return 1 - pow(1 - x, 3)
    }

    private func pop(_ t: Double, _ delay: Double, _ dur: Double) -> Double {
        if reduce { return 1 }
        let x = min(1, max(0, (t - delay) / dur))
        let c1 = 1.56, c3 = c1 + 1
        return 1 + c3 * pow(x - 1, 3) + c1 * pow(x - 1, 2)
    }

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSince(start)
            GeometryReader { geo in
                ZStack(alignment: .top) {
                    LinearGradient(colors: [Color(hex: 0xF41A24), Color(hex: 0xDC000F)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                    VStack(spacing: 0) {
                        radar(t).frame(width: 280, height: 280).padding(.top, max(geo.size.height * 0.24 - geo.safeAreaInsets.top, 24))
                        VStack(spacing: 10) {
                            Text("Радар ДПС").font(.system(size: 36, weight: .heavy)).tracking(-0.5)
                                .opacity(ease(t, 1.05, 0.7)).offset(y: 18 * (1 - ease(t, 1.05, 0.7)))
                            Text("Народная карта постов").font(.system(size: 16, weight: .medium)).foregroundStyle(.white.opacity(0.88))
                                .opacity(ease(t, 1.25, 0.7)).offset(y: 18 * (1 - ease(t, 1.25, 0.7)))
                        }
                        .foregroundStyle(.white)
                        .padding(.top, 64)
                        Spacer()
                        VStack(spacing: 12) {
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.25))
                                Capsule().fill(.white).frame(width: 160 * (state.done ? 1 : 0.88 * ease(t, 1.55, 2.6)))
                                    .animation(.easeOut(duration: 0.3), value: state.done)
                            }
                            .frame(width: 160, height: 4)
                            Text(caption.uppercased()).font(.system(size: 13, weight: .bold)).tracking(1.5).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                        }
                        .opacity(ease(t, 1.45, 0.4))
                        .padding(.bottom, 96)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Радар ДПС загружается")
        .task {
            try? await Task.sleep(for: .seconds(2.4))
            if !state.done { caption = "Загружаем карту…" }
        }
    }

    @ViewBuilder private func radar(_ t: Double) -> some View {
        let loop = 2.4
        let waveT = t < 0.9 || reduce ? -1 : ((t - 0.9).truncatingRemainder(dividingBy: loop) / loop)
        let spin = t < 0.8 || reduce ? 0 : ((t - 0.8).truncatingRemainder(dividingBy: loop) / loop) * 360
        ZStack {
            if waveT >= 0 {
                let k = 1 - pow(1 - waveT, 2)
                Circle().stroke(.white.opacity(0.5), lineWidth: 2)
                    .scaleEffect(0.2 + 1.7 * k).opacity(0.55 * (1 - waveT))
            }
            Circle().strokeBorder(.white.opacity(0.42), lineWidth: 17)
                .scaleEffect(0.35 + 0.65 * ease(t, 0.55, 0.8)).opacity(ease(t, 0.55, 0.8))
            Circle().strokeBorder(.white.opacity(0.6), lineWidth: 16).frame(width: 172, height: 172)
                .scaleEffect(0.35 + 0.65 * ease(t, 0.35, 0.7)).opacity(ease(t, 0.35, 0.7))
            Circle()
                .fill(AngularGradient(stops: [.init(color: .white.opacity(0), location: 0), .init(color: .white.opacity(0.15), location: 25 / 360), .init(color: .white.opacity(0.95), location: 60 / 360), .init(color: .white.opacity(0), location: 60.5 / 360), .init(color: .white.opacity(0), location: 1)], center: .center, startAngle: .degrees(-90), endAngle: .degrees(270)))
                .rotationEffect(.degrees(spin))
                .opacity(ease(t, 0.8, 0.5))
            blip(t, delay: 1.17).position(x: 248 + 5.5, y: 200 + 5.5)
            blip(t, delay: 2.04).position(x: 61 + 5.5, y: 161 + 5.5)
            Circle().fill(.white).frame(width: 52, height: 52)
                .shadow(color: Color(red: 0.47, green: 0, blue: 0).opacity(0.35), radius: 10, y: 6)
                .scaleEffect(max(0, pop(t, 0.1, 0.6))).opacity(ease(t, 0.1, 0.3))
        }
        .frame(width: 280, height: 280)
    }

    @ViewBuilder private func blip(_ t: Double, delay: Double) -> some View {
        let loop = 2.4
        if t >= delay && !reduce {
            let p = (t - delay).truncatingRemainder(dividingBy: loop) / loop
            let scale = p < 0.03 ? 0.2 + 1.3 * (p / 0.03) : (p < 0.55 ? 1.5 - 0.5 * ((p - 0.03) / 0.52) : 1)
            let op = p < 0.03 ? p / 0.03 : (p < 0.55 ? 1 - (p - 0.03) / 0.52 : 0)
            Circle().fill(.white).frame(width: 11, height: 11)
                .shadow(color: .white.opacity(0.7), radius: 8)
                .scaleEffect(scale).opacity(op)
        }
    }
}
