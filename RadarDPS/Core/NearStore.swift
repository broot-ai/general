import Foundation
import SwiftUI
import AVFoundation
import CoreLocation

struct NearKind: Identifiable, Hashable {
    let id: String
    let name: String
    let icon: String
    let color: Color
    static let quick: [NearKind] = [
        NearKind(id: "dps", name: "ДПС", icon: "light.beacon.max.fill", color: Color(hex: 0xFF3B30)),
        NearKind(id: "jam", name: "Пробка", icon: "car.2.fill", color: Color(hex: 0xFF9500)),
        NearKind(id: "crash", name: "ДТП", icon: "car.side.rear.and.collision.and.car.side.front", color: Color(hex: 0xAF52DE)),
        NearKind(id: "danger", name: "Опасность", icon: "exclamationmark.triangle.fill", color: Color(hex: 0xFFCC00)),
        NearKind(id: "ice", name: "Гололёд", icon: "snowflake", color: Color(hex: 0x32ADE6)),
        NearKind(id: "ask", name: "Что впереди?", icon: "questionmark.bubble.fill", color: Color(hex: 0x007AFF)),
        NearKind(id: "ok", name: "Всё чисто", icon: "checkmark.seal.fill", color: Color(hex: 0x34C759)),
    ]
    static let all: [String: NearKind] = Dictionary(uniqueKeysWithValues: (quick + [
        NearKind(id: "voice", name: "Голосовое", icon: "waveform", color: Color(hex: 0xF41A24)),
        NearKind(id: "text", name: "Сообщение", icon: "text.bubble.fill", color: Color(hex: 0x8E8E93)),
    ]).map { ($0.id, $0) })
    static func of(_ k: String) -> NearKind { all[k] ?? all["text"]! }
}

@MainActor
@Observable
final class NearStore: NSObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    var msgs: [NearMsg] = []
    var drivers = 0
    var open = false
    var loaded = false
    var road = ""
    var recording = false
    var recStart: Date?
    var level: Float = 0
    var playing: Int?
    var progress: Double = 0
    var ether: Bool { didSet { UserDefaults.standard.set(ether, forKey: "near.ether") } }
    var replyTo: NearMsg?
    var unheard = 0

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var queue: [NearMsg] = []
    private var heard: Set<Int>
    private var loadAt = Date.distantPast
    private var meter: Task<Void, Never>?
    private var recURL: URL { FileManager.default.temporaryDirectory.appendingPathComponent("ptt.m4a") }

    override init() {
        ether = UserDefaults.standard.object(forKey: "near.ether") as? Bool ?? true
        heard = Set((UserDefaults.standard.array(forKey: "near.heard") as? [Int]) ?? [])
        super.init()
    }

    private var settings: AppSettings { .shared }

    func tick() {
        let interval: Double = open ? 5 : 15
        if Date().timeIntervalSince(loadAt) > interval { loadAt = Date(); Task { await load() } }
    }

    func load() async {
        guard let f = LocationService.shared.fix ?? AppModel.shared.radar.mapCenter.map({ Fix(coord: $0, speed: 0, course: 0, acc: 0, time: Date()) }) else { return }
        var q: [String: String?] = ["lat": String(format: "%.5f", f.coord.latitude), "lon": String(format: "%.5f", f.coord.longitude), "r": String(settings.nearRadius)]
        if f.speed > 2 { q["h"] = String(Int(f.course)) }
        if !road.isEmpty { q["road"] = road }
        guard let r: NearResp = try? await API.shared.get("/api/near", q) else { return }
        let first = !loaded
        loaded = true
        drivers = r.drivers ?? 0
        let fresh = r.msgs.filter { m in !msgs.contains { $0.id == m.id } && m.mine != true }
        withAnimation(.snappy) { msgs = r.msgs }
        if first { for m in r.msgs { heard.insert(m.id) }; saveHeard(); return }
        for m in fresh.reversed() where !heard.contains(m.id) {
            if settings.nearOnlyRoad, m.same == false { heard.insert(m.id); continue }
            announce(m)
        }
        unheard = r.msgs.filter { !heard.contains($0.id) && $0.mine != true }.count
    }

    var visible: [NearMsg] { settings.nearOnlyRoad ? msgs.filter { $0.same != false || $0.mine == true } : msgs }

    private func saveHeard() { UserDefaults.standard.set(Array(heard.suffix(400)), forKey: "near.heard") }

    private func announce(_ m: NearMsg) {
        let k = NearKind.of(m.k)
        if m.k == "voice" {
            if ether && !recording { queue.append(m); playNext() }
            else { Haptic.light(); Tones.shared.radio("tail") }
            AppModel.shared.notify(title: "📻 Авторация", body: "\(m.name ?? "Водитель"): голосовое \(m.dur ?? 1) с", id: "near-\(m.id)")
            return
        }
        heard.insert(m.id)
        saveHeard()
        Tones.shared.radio("tail")
        Haptic.light()
        let where_ = m.d.map { " · " + Fmt.dist($0) + (m.rel == "ahead" ? " впереди" : m.rel == "behind" ? " позади" : "") } ?? ""
        let text = (m.t ?? "").isEmpty ? k.name : (m.k == "text" ? (m.t ?? "") : k.name + ": " + (m.t ?? ""))
        if !open { AppModel.shared.show("📻 " + text + where_, icon: k.icon, actions: [Toast.Action(label: "Открыть") { AppModel.shared.near.open = true }], seconds: 6) }
        if settings.voice { Speech.shared.say("Авторация. " + text) }
        AppModel.shared.notify(title: "📻 Авторация", body: text + where_, id: "near-\(m.id)")
    }

    func send(kind: String, text: String = "") async -> Bool {
        guard let f = LocationService.shared.fix else { AppModel.shared.show("Жду геопозицию…"); return false }
        var b: [String: Any] = ["lat": f.coord.latitude, "lon": f.coord.longitude, "h": f.course, "kind": kind, "text": text.trimmed, "road": road]
        if let r = replyTo { b["reply"] = r.id }
        do {
            let r: NearSendResp = try await API.shared.post("/api/near", b)
            if let m = r.msg { heard.insert(m.id); withAnimation(.snappy) { msgs.insert(m, at: 0) } }
            replyTo = nil
            Haptic.ok()
            Tones.shared.radio("end")
            Achievements.shared.add(.ether)
            return true
        } catch { Haptic.err(); AppModel.shared.show(error.localizedDescription); return false }
    }

    func thanks(_ m: NearMsg) async {
        guard m.mine != true, m.my != true else { return }
        if let r: ThanksResp = try? await API.shared.post("/api/near/\(m.id)/thanks"), let i = msgs.firstIndex(where: { $0.id == m.id }) {
            msgs[i].th = r.th
            msgs[i].my = true
            Haptic.select()
        }
    }

    func remove(_ m: NearMsg) async {
        do {
            let _: OK = try await API.shared.post("/api/near/\(m.id)/delete")
            withAnimation { msgs.removeAll { $0.id == m.id } }
        } catch { AppModel.shared.show(error.localizedDescription) }
    }

    func startRecording() {
        guard !recording else { return }
        AVAudioApplication.requestRecordPermission { ok in
            Task { @MainActor in
                guard ok else { AppModel.shared.show("Разрешите микрофон в Настройках"); return }
                self.beginRec()
            }
        }
    }

    private func beginRec() {
        stopPlayback()
        Audio.activate(record: true)
        Tones.shared.radio("start")
        Haptic.medium()
        let s: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 22050, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32000, AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue]
        try? FileManager.default.removeItem(at: recURL)
        guard let r = try? AVAudioRecorder(url: recURL, settings: s) else { AppModel.shared.show("Не удалось включить микрофон"); return }
        r.isMeteringEnabled = true
        r.delegate = self
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { r.record(forDuration: 60) }
        recorder = r
        recording = true
        recStart = Date()
        meter = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                guard let self, let r = self.recorder else { return }
                r.updateMeters()
                self.level = max(0, min(1, (r.averagePower(forChannel: 0) + 50) / 50))
            }
        }
    }

    func stopRecording(send: Bool) async {
        guard recording, let r = recorder else { return }
        let dur = r.currentTime
        r.stop()
        meter?.cancel()
        recording = false
        recorder = nil
        level = 0
        Audio.activate()
        guard send else { Tones.shared.radio("tail"); return }
        guard dur >= 0.6, let data = try? Data(contentsOf: recURL), !data.isEmpty else { AppModel.shared.show("Слишком коротко — удерживайте кнопку"); Haptic.warn(); return }
        guard let f = LocationService.shared.fix else { AppModel.shared.show("Жду геопозицию…"); return }
        Tones.shared.radio("end")
        var fields = ["lat": String(f.coord.latitude), "lon": String(f.coord.longitude), "h": String(Int(f.course)), "dur": String(Int(dur.rounded())), "road": road, "kind": "voice"]
        if let rp = replyTo { fields["reply"] = String(rp.id) }
        do {
            let res: NearSendResp = try await API.shared.upload("/api/near/voice", fields: fields, file: data, field: "audio", filename: "voice.m4a", mime: "audio/mp4")
            if let m = res.msg { heard.insert(m.id); withAnimation(.snappy) { msgs.insert(m, at: 0) } }
            replyTo = nil
            Haptic.ok()
            Achievements.shared.add(.ether)
        } catch { Haptic.err(); AppModel.shared.show(error.localizedDescription) }
    }

    func play(_ m: NearMsg) {
        if playing == m.id { stopPlayback(); return }
        queue.removeAll { $0.id == m.id }
        queue.insert(m, at: 0)
        stopPlayback(keepQueue: true)
        playNext()
    }

    private func playNext() {
        guard playing == nil, !recording, !queue.isEmpty else { return }
        let m = queue.removeFirst()
        guard let fid = m.f, let u = API.shared.fileURL(fid) else { playNext(); return }
        playing = m.id
        progress = 0
        heard.insert(m.id)
        saveHeard()
        unheard = max(0, unheard - 1)
        Task {
            do {
                let d = try await API.shared.download(u)
                Audio.activate()
                Tones.shared.radio("start")
                try? await Task.sleep(for: .milliseconds(180))
                let p = try AVAudioPlayer(data: d)
                p.delegate = self
                p.volume = 1
                player = p
                p.play()
                while let pl = player, pl.isPlaying, playing == m.id {
                    progress = pl.duration > 0 ? pl.currentTime / pl.duration : 0
                    try? await Task.sleep(for: .milliseconds(100))
                }
            } catch {
                if playing == m.id { playing = nil; AppModel.shared.show("Не удалось воспроизвести голосовое"); playNext() }
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully: Bool) {
        Task { @MainActor in
            self.playing = nil
            self.progress = 0
            self.player = nil
            Tones.shared.radio("end")
            if self.queue.isEmpty { Audio.release() } else { self.playNext() }
        }
    }

    func stopPlayback(keepQueue: Bool = false) {
        player?.stop()
        player = nil
        playing = nil
        progress = 0
        if !keepQueue { queue.removeAll() }
    }
}
