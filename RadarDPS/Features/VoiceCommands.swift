import Foundation
import Speech
import AVFoundation
import SwiftUI

@MainActor
@Observable
final class VoiceCommands {
    static let shared = VoiceCommands()

    var listening = false
    var heard = ""
    var level: Float = 0

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ru-RU"))
    private let audio = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var stopTimer: Task<Void, Never>?

    func toggle() { listening ? stop(run: true) : start() }

    func start() {
        guard !listening else { return }
        SFSpeechRecognizer.requestAuthorization { st in
            Task { @MainActor in
                guard st == .authorized else { AppModel.shared.show("Разрешите распознавание речи в Настройках", icon: "mic.slash"); return }
                AVAudioApplication.requestRecordPermission { ok in
                    Task { @MainActor in
                        guard ok else { AppModel.shared.show("Разрешите микрофон в Настройках", icon: "mic.slash"); return }
                        self.begin()
                    }
                }
            }
        }
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable else { AppModel.shared.show("Распознавание речи сейчас недоступно"); return }
        VoiceEngine.shared.stop()
        AppModel.shared.near.stopPlayback()
        Audio.activate(record: true)
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.contextualStrings = ["ДПС", "камера", "авария", "ДТП", "что впереди", "выключи голос", "включи голос", "начать поездку", "закончить поездку", "Авторация"]
        request = req
        let input = audio.inputNode
        let fmt = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak req] buf, _ in
            req?.append(buf)
            let n = Int(buf.frameLength)
            guard n > 0, let ch = buf.floatChannelData?[0] else { return }
            var sum: Float = 0
            for i in 0..<n { sum += ch[i] * ch[i] }
            let lv = min(1, sqrt(sum / Float(n)) * 8)
            Task { @MainActor in VoiceCommands.shared.level = lv }
        }
        audio.prepare()
        do { try audio.start() } catch { AppModel.shared.show("Не удалось включить микрофон"); return }
        listening = true
        heard = ""
        Tones.shared.radio("start")
        HapticEngine.shared.play(.message)
        task = recognizer.recognitionTask(with: req) { [weak self] res, err in
            let text = res?.bestTranscription.formattedString ?? ""
            let final = res?.isFinal ?? false
            Task { @MainActor in
                guard let self else { return }
                if !text.isEmpty { self.heard = text; self.armStop() }
                if final || err != nil { self.stop(run: true) }
            }
        }
        armStop(first: true)
    }

    private func armStop(first: Bool = false) {
        stopTimer?.cancel()
        stopTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(first ? 6 : 1.4))
            guard !Task.isCancelled else { return }
            self?.stop(run: true)
        }
    }

    func stop(run: Bool) {
        guard listening else { return }
        listening = false
        stopTimer?.cancel()
        audio.stop()
        audio.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        level = 0
        Audio.activate()
        if run { execute(heard) }
    }

    func execute(_ raw: String) {
        let t = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { Tones.shared.radio("tail"); return }
        let m = AppModel.shared
        func has(_ w: String...) -> Bool { w.contains { t.contains($0) } }
        if has("выключи голос", "без голоса", "замолчи", "тише") {
            AppSettings.shared.voice = false; m.show("Голос выключен", icon: "speaker.slash.fill"); HapticEngine.shared.play(.ok)
        } else if has("включи голос", "говори") {
            AppSettings.shared.voice = true; VoiceEngine.shared.say("Голос включён", force: true)
        } else if has("что впереди", "что рядом", "есть ли дпс", "обстановк") {
            VoiceEngine.shared.say(Self.nearestText(), priority: .high, force: true)
        } else if has("авари", "дтп", "столкнов") {
            Task { await m.radar.report(type: "accident") }; VoiceEngine.shared.say("Отмечаю ДТП", force: true)
        } else if has("камер") {
            Task { await m.radar.report(type: "camera") }; VoiceEngine.shared.say("Отмечаю камеру", force: true)
        } else if has("ремонт", "дорожные работ") {
            Task { await m.radar.report(type: "roadwork") }; VoiceEngine.shared.say("Отмечаю дорожные работы", force: true)
        } else if has("пост") {
            Task { await m.radar.report(type: "post") }; VoiceEngine.shared.say("Отмечаю пост", force: true)
        } else if has("дпс", "гаи", "гибдд", "полици", "гайц", "менты", "радар") {
            Task { await m.radar.report(type: "dps") }; VoiceEngine.shared.say("Отмечаю ДПС", force: true)
        } else if has("начать поездку", "поехали", "начни поездку") {
            TripManager.shared.begin()
        } else if has("законч", "заверш", "стоп поездк") {
            if m.radar.nav { m.radar.stopNav() }; TripManager.shared.finish()
        } else if has("авторац", "рация", "эфир") {
            m.tab = .map; m.near.open = true
        } else {
            let q = raw.replacingOccurrences(of: "^(найди|поехали в|поехали на|маршрут до|едем в|едем на)\\s+", with: "", options: [.regularExpression, .caseInsensitive])
            m.tab = .map
            m.radar.pendingQuery = q
            m.radar.showSearch = true
        }
    }

    static func nearestText() -> String {
        let r = AppModel.shared.radar
        guard let f = r.cur else { return "Жду геопозицию." }
        let near = r.reports.map { ($0, Geo.dist(f.coord, $0.coord)) }.filter { $0.1 < 10000 }.sorted { $0.1 < $1.1 }
        guard !near.isEmpty else { return "В радиусе десяти километров отметок нет. Дорога чистая." }
        let first = near.prefix(3).map { "\($0.0.kind.name) через \(Fmt.distVoice($0.1))" }.joined(separator: ", ")
        return "Рядом отметок: \(near.count). \(first)."
    }
}

struct VoiceCommandOverlay: View {
    @State private var vc = VoiceCommands.shared
    var body: some View {
        if vc.listening {
            VStack(spacing: 14) {
                Image(systemName: "waveform").font(.system(size: 38, weight: .bold)).foregroundStyle(Color.radar)
                    .symbolEffect(.variableColor.iterative, isActive: true)
                    .scaleEffect(1 + CGFloat(vc.level) * 0.4)
                Text(vc.heard.isEmpty ? "Говорите: «ДПС», «Что впереди», «Найди АЗС»…" : vc.heard)
                    .font(.headline).multilineTextAlignment(.center).lineLimit(3)
                Button("Готово") { vc.stop(run: true) }.buttonStyle(.glassProminent)
            }
            .padding(24)
            .frame(maxWidth: 340)
            .glassEffect(.regular, in: .rect(cornerRadius: 32))
            .transition(.scale.combined(with: .opacity))
            .accessibilityAddTraits(.isModal)
        }
    }
}
