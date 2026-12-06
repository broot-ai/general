import Foundation
import CoreLocation
import UIKit
import AVFoundation
import AudioToolbox

enum Geo {
    static func dist(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let R = 6371000.0, r = Double.pi / 180
        let dLa = (b.latitude - a.latitude) * r, dLo = (b.longitude - a.longitude) * r
        let x = pow(sin(dLa / 2), 2) + cos(a.latitude * r) * cos(b.latitude * r) * pow(sin(dLo / 2), 2)
        return 2 * R * asin(min(1, sqrt(x)))
    }
    static func bearing(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let r = Double.pi / 180
        let y = sin((b.longitude - a.longitude) * r) * cos(b.latitude * r)
        let x = cos(a.latitude * r) * sin(b.latitude * r) - sin(a.latitude * r) * cos(b.latitude * r) * cos((b.longitude - a.longitude) * r)
        return (atan2(y, x) / r + 360).truncatingRemainder(dividingBy: 360)
    }
    static func angDiff(_ a: Double, _ b: Double) -> Double {
        abs(((a - b + 540).truncatingRemainder(dividingBy: 360)) - 180)
    }
    static func offset(_ c: CLLocationCoordinate2D, meters: Double, bearing: Double) -> CLLocationCoordinate2D {
        let r = Double.pi / 180
        let dLat = meters * cos(bearing * r) / 111_320
        let dLon = meters * sin(bearing * r) / (111_320 * cos(c.latitude * r))
        return .init(latitude: c.latitude + dLat, longitude: c.longitude + dLon)
    }
}

enum Fmt {
    static func dist(_ m: Double) -> String {
        m < 1000 ? "\(max(10, Int((m / 10).rounded()) * 10)) м" : String(format: "%.1f км", m / 1000).replacingOccurrences(of: ".", with: ",")
    }
    static func distLong(_ m: Double) -> String { dist(m) }
    static func distVoice(_ m: Double) -> String {
        if m < 1000 { return "\(max(50, Int((m / 50).rounded()) * 50)) метров" }
        let km = (m / 100).rounded() / 10
        if km == km.rounded() { let k = Int(km); return "\(k) " + plural(k, "километр", "километра", "километров") }
        return String(format: "%.1f", km).replacingOccurrences(of: ".", with: ",") + " километра"
    }
    static func radius(_ m: Int) -> String { m >= 1000 ? (m % 1000 == 0 ? "\(m / 1000) км" : String(format: "%.1f км", Double(m) / 1000)) : "\(m) м" }
    static func time(_ s: Double) -> String {
        let m = Int((s / 60).rounded())
        if m < 60 { return "\(max(1, m)) мин" }
        return "\(m / 60) ч \(m % 60) мин"
    }
    static func minutes(_ s: Double?) -> String { guard let s else { return "—" }; return time(s) }
    static func hhmm(_ d: Date) -> String { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d) }
    static func ago(_ ts: Int?) -> String {
        guard let ts else { return "" }
        let sec = max(0, Int(Date().timeIntervalSince1970) - ts)
        let m = sec / 60
        if m < 1 { return "только что" }
        if m < 60 { return "\(m) мин назад" }
        if m < 1440 { return "\(m / 60) ч \(m % 60) мин назад" }
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "d MMM, HH:mm"
        return f.string(from: Date(timeIntervalSince1970: TimeInterval(ts)))
    }
    static func clock(_ ts: Int) -> String { hhmm(Date(timeIntervalSince1970: TimeInterval(ts))) }
    static func dayLabel(_ ts: Int) -> String {
        let d = Date(timeIntervalSince1970: TimeInterval(ts))
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Сегодня" }
        if cal.isDateInYesterday(d) { return "Вчера" }
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "d MMMM"
        return f.string(from: d)
    }
    static func sec(_ s: Double) -> String { let v = max(0, Int(s.rounded())); return "\(v / 60):" + String(format: "%02d", v % 60) }
    static func plural(_ n: Int, _ a: String, _ b: String, _ c: String) -> String {
        let m = n % 10, h = n % 100
        return m == 1 && h != 11 ? a : (m >= 2 && m <= 4 && (h < 12 || h > 14)) ? b : c
    }
}

enum Plate {
    static let lat2cyr: [Character: Character] = ["A": "А", "B": "В", "E": "Е", "K": "К", "M": "М", "H": "Н", "O": "О", "P": "Р", "C": "С", "T": "Т", "Y": "У", "X": "Х"]
    static func norm(_ s: String) -> String {
        String(s.uppercased().compactMap { c -> Character? in
            if let m = lat2cyr[c] { return m }
            if c.isNumber || ("А"..."Я").contains(String(c)) || c == "Ё" { return c }
            return nil
        }.prefix(12))
    }
    static func split(_ p: String) -> (String, String) {
        let s = norm(p)
        if s.count >= 8, let r = s.range(of: "\\d{2,3}$", options: .regularExpression) {
            return (String(s[s.startIndex..<r.lowerBound]), String(s[r]))
        }
        return (s, "")
    }
}

@MainActor
enum Haptic {
    static func light() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func medium() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func heavy() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
    static func select() { UISelectionFeedbackGenerator().selectionChanged() }
    static func ok() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warn() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    static func err() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    static func vibrate(times: Int = 1) {
        guard AppSettings.shared.vibro else { return }
        for i in 0..<times {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.45) { AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) }
        }
    }
}

@MainActor
final class Tones {
    static let shared = Tones()
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private var ready = false

    private func setup() {
        guard !ready else { return }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try? engine.start()
        ready = true
    }

    func play(_ notes: [(Double, Double)], gap: Double = 0.03, volume: Float = 0.35, square: Bool = false) {
        Audio.activate()
        setup()
        if !engine.isRunning { try? engine.start() }
        let sr = format.sampleRate
        var total = 0
        for n in notes { total += Int((n.1 + gap) * sr) }
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total)) else { return }
        buf.frameLength = AVAudioFrameCount(total)
        let data = buf.floatChannelData![0]
        var i = 0
        for (f, dur) in notes {
            let n = Int(dur * sr)
            for k in 0..<n {
                let t = Double(k) / sr
                let env = min(1, Double(k) / (0.008 * sr)) * min(1, Double(n - k) / (0.03 * sr))
                var v = sin(2 * .pi * f * t)
                if square { v = v >= 0 ? 0.6 : -0.6 }
                data[i] = Float(v * env) * volume
                i += 1
            }
            let g = Int(gap * sr)
            for _ in 0..<g { data[i] = 0; i += 1 }
        }
        player.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    func chime(_ kind: String = "") {
        guard AppSettings.shared.sound else { return }
        switch kind {
        case "close": play([(1318, 0.12), (1568, 0.12), (2093, 0.22)])
        case "cam": play([(988, 0.12), (1318, 0.18)])
        case "ok": play([(880, 0.08), (1175, 0.12)])
        default: play([(784, 0.12), (1046, 0.18)])
        }
    }
    func beep(_ times: Int = 1, freq: Double = 1320) {
        guard AppSettings.shared.sound else { return }
        play(Array(repeating: (freq, 0.12), count: times), gap: 0.08)
    }
    func radio(_ kind: String) {
        switch kind {
        case "start": play([(1250, 0.07)], square: true)
        case "end": play([(900, 0.06), (1350, 0.08)], square: true)
        default: play([(1500, 0.05), (1100, 0.06)], square: true)
        }
    }
}

enum Audio {
    static func activate(record: Bool = false) {
        let s = AVAudioSession.sharedInstance()
        if record {
            try? s.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
        } else if s.category != .playAndRecord {
            try? s.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        }
        try? s.setActive(true)
    }
    static func release() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

@MainActor
final class Speech: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speech()
    private let synth = AVSpeechSynthesizer()
    private var last = ("", Date.distantPast)
    var muted = false

    override init() { super.init(); synth.delegate = self }

    static var russianVoices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ru") }
            .sorted { ($0.quality.rawValue, $0.name) > ($1.quality.rawValue, $1.name) }
    }

    func voice() -> AVSpeechSynthesisVoice? {
        let id = AppSettings.shared.voiceId
        if !id.isEmpty, let v = AVSpeechSynthesisVoice(identifier: id) { return v }
        return VoiceEngine.milena ?? Speech.russianVoices.first ?? AVSpeechSynthesisVoice(language: "ru-RU")
    }

    func say(_ text: String, force: Bool = false) {
        guard !text.isEmpty, force || (AppSettings.shared.voice && !muted) else { return }
        if !force && text == last.0 && Date().timeIntervalSince(last.1) < 9 { return }
        if !force { last = (text, Date()); VoiceEngine.shared.say(text, priority: .normal); return }
        last = (text, Date())
        Audio.activate()
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        let u = AVSpeechUtterance(string: text)
        u.voice = voice()
        u.rate = Float(AppSettings.shared.voiceRate)
        u.pitchMultiplier = 1.0
        u.preUtteranceDelay = 0.05
        synth.speak(u)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension Int {
    var date: Date { Date(timeIntervalSince1970: TimeInterval(self)) }
}

func nowS() -> Int { Int(Date().timeIntervalSince1970) }
