import Foundation
import CoreHaptics
import AVFoundation
import UIKit

enum HapticKind { case far, near, close, camera, overspeed, ok, report, message, accident, danger, tripStart, tripEnd }

@MainActor
final class HapticEngine {
    static let shared = HapticEngine()
    private var engine: CHHapticEngine?
    private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    private func ready() -> CHHapticEngine? {
        guard supported else { return nil }
        if engine == nil {
            engine = try? CHHapticEngine()
            engine?.playsHapticsOnly = true
            engine?.isAutoShutdownEnabled = true
            engine?.resetHandler = { [weak self] in Task { @MainActor in try? self?.engine?.start() } }
        }
        try? engine?.start()
        return engine
    }

    private func tap(_ t: Double, _ i: Float, _ s: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: [.init(parameterID: .hapticIntensity, value: i), .init(parameterID: .hapticSharpness, value: s)], relativeTime: t)
    }
    private func buzz(_ t: Double, _ d: Double, _ i: Float, _ s: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: [.init(parameterID: .hapticIntensity, value: i), .init(parameterID: .hapticSharpness, value: s)], relativeTime: t, duration: d)
    }

    private func events(_ k: HapticKind) -> [CHHapticEvent] {
        switch k {
        case .far: return [tap(0, 0.6, 0.4), tap(0.18, 0.6, 0.4)]
        case .near: return [tap(0, 0.85, 0.6), tap(0.14, 0.85, 0.6), tap(0.28, 0.85, 0.6)]
        case .close: return [buzz(0, 0.35, 1, 0.8), tap(0.45, 1, 1), buzz(0.6, 0.35, 1, 0.8)]
        case .camera: return [tap(0, 0.7, 0.9), buzz(0.1, 0.25, 0.5, 0.3)]
        case .overspeed: return (0..<4).map { tap(Double($0) * 0.12, 1, 1) }
        case .ok: return [tap(0, 0.5, 0.5), tap(0.1, 0.8, 0.8)]
        case .report: return [buzz(0, 0.15, 0.8, 0.5), tap(0.2, 1, 0.9)]
        case .message: return [tap(0, 0.45, 0.3)]
        case .accident: return [buzz(0, 0.5, 1, 0.2), tap(0.6, 1, 1), tap(0.75, 1, 1)]
        case .danger: return [tap(0, 1, 0.9), buzz(0.12, 0.2, 0.7, 0.9), tap(0.4, 1, 0.9), buzz(0.52, 0.2, 0.7, 0.9)]
        case .tripStart: return [buzz(0, 0.25, 0.3, 0.1), buzz(0.25, 0.2, 0.6, 0.3), tap(0.5, 0.9, 0.6)]
        case .tripEnd: return [tap(0, 0.9, 0.6), buzz(0.12, 0.3, 0.5, 0.2), buzz(0.42, 0.3, 0.25, 0.1)]
        }
    }

    @discardableResult
    func play(_ k: HapticKind) -> Bool {
        guard AppSettings.shared.vibro, let e = ready() else { return false }
        do {
            let p = try CHHapticPattern(events: events(k), parameters: [])
            try e.makePlayer(with: p).start(atTime: CHHapticTimeImmediate)
            return true
        } catch { return false }
    }
}

enum VoicePriority: Int, Comparable {
    case low = 0, normal = 1, high = 2, critical = 3
    static func < (a: VoicePriority, b: VoicePriority) -> Bool { a.rawValue < b.rawValue }
}

@MainActor
final class VoiceEngine: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = VoiceEngine()
    private let synth = AVSpeechSynthesizer()
    private var current: VoicePriority = .low
    private var queue: [(String, VoicePriority, HapticKind?)] = []
    private var recent: [String: Date] = [:]

    var volume: Double {
        get { UserDefaults.standard.object(forKey: "voice.volume") as? Double ?? 1.0 }
        set { UserDefaults.standard.set(newValue, forKey: "voice.volume") }
    }

    override init() {
        super.init()
        synth.delegate = self
        synth.usesApplicationAudioSession = true
    }

    static var milena: AVSpeechSynthesisVoice? {
        let ru = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ru") }
        return ru.filter { $0.name.localizedCaseInsensitiveContains("Milena") || $0.name.localizedCaseInsensitiveContains("Милена") }
            .max { $0.quality.rawValue < $1.quality.rawValue }
    }

    private func voice() -> AVSpeechSynthesisVoice? {
        let id = AppSettings.shared.voiceId
        if !id.isEmpty, let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        return VoiceEngine.milena ?? Speech.russianVoices.first ?? AVSpeechSynthesisVoice(language: "ru-RU")
    }

    func say(_ text: String, priority: VoicePriority = .normal, haptic: HapticKind? = nil, force: Bool = false) {
        guard !text.isEmpty, force || (AppSettings.shared.voice && SharedStore.voiceOn && !Speech.shared.muted && SharedStore.alertsOn) else {
            if let haptic { HapticEngine.shared.play(haptic) }
            return
        }
        if !force, let t = recent[text], Date().timeIntervalSince(t) < 9 { return }
        recent[text] = Date()
        if synth.isSpeaking {
            if priority > current {
                queue.removeAll { $0.1 < priority }
                synth.stopSpeaking(at: .word)
                queue.insert((text, priority, haptic), at: 0)
                return
            }
            if priority == .low { return }
            queue.append((text, priority, haptic))
            queue.sort { $0.1 > $1.1 }
            return
        }
        speak(text, priority, haptic)
    }

    private func speak(_ text: String, _ p: VoicePriority, _ h: HapticKind?) {
        let s = AVAudioSession.sharedInstance()
        let opts: AVAudioSession.CategoryOptions = p >= .high ? [.duckOthers] : [.duckOthers, .interruptSpokenAudioAndMixWithOthers]
        if s.category != .playAndRecord { try? s.setCategory(.playback, mode: .voicePrompt, options: opts) }
        try? s.setActive(true)
        current = p
        let u = AVSpeechUtterance(string: text)
        u.voice = voice()
        u.rate = Float(AppSettings.shared.voiceRate)
        u.volume = Float(max(0.1, min(1, volume)))
        u.preUtteranceDelay = 0.05
        if let h { HapticEngine.shared.play(h) }
        synth.speak(u)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.next() } }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) { Task { @MainActor in self.next() } }

    private func next() {
        if !queue.isEmpty {
            let n = queue.removeFirst()
            speak(n.0, n.1, n.2)
            return
        }
        current = .low
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !self.synth.isSpeaking, self.queue.isEmpty, AVAudioSession.sharedInstance().category != .playAndRecord {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    func stop() { queue.removeAll(); synth.stopSpeaking(at: .immediate) }
}

enum MilenaPhrases {
    private static var turn = 0

    static func alert(_ name: String, dist: Double, close: Bool, speed: Double, confirms: Int) -> String {
        turn += 1
        let d = Fmt.distVoice(dist)
        if close {
            let v = [name + " совсем рядом.", "Внимание, " + name.lowercased(prefix: name) + " прямо впереди.", name + " рядом, проверьте скорость."]
            return v[turn % v.count] + (speed > 70 ? " Сбавьте скорость." : "")
        }
        let sure = confirms >= 3 ? " Подтвердили несколько водителей." : ""
        let v = ["Впереди " + name.lowercased(prefix: name) + ", через " + d + ".", "Через " + d + " " + name.lowercased(prefix: name) + ".", name + " через " + d + "."]
        return v[turn % v.count] + sure
    }
}

extension String {
    func lowercased(prefix: String) -> String {
        guard let f = first, !(prefix.count > 1 && prefix.prefix(2).uppercased() == prefix.prefix(2)) else { return self }
        return f.lowercased() + dropFirst()
    }
}
