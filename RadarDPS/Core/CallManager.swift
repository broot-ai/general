import Foundation
import SwiftUI
import AVFoundation
import WebRTC

enum CallError: Error { case noPC, sdp }

final class CallRTC: NSObject, RTCPeerConnectionDelegate {
    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory()
    }()

    private var pc: RTCPeerConnection?
    private var audioTrack: RTCAudioTrack?
    var onState: ((RTCIceConnectionState) -> Void)?

    init(ice: [RTCIceServer]) {
        super.init()
        let cfg = RTCConfiguration()
        cfg.iceServers = ice
        cfg.sdpSemantics = .unifiedPlan
        cfg.continualGatheringPolicy = .gatherOnce
        cfg.bundlePolicy = .maxBundle
        let cons = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: ["DtlsSrtpKeyAgreement": kRTCMediaConstraintsValueTrue])
        pc = Self.factory.peerConnection(with: cfg, constraints: cons, delegate: self)
        let src = Self.factory.audioSource(with: RTCMediaConstraints(mandatoryConstraints: ["googEchoCancellation": "true", "googNoiseSuppression": "true", "googAutoGainControl": "true"], optionalConstraints: nil))
        let a = Self.factory.audioTrack(with: src, trackId: "a0")
        pc?.add(a, streamIds: ["s0"])
        audioTrack = a
    }

    func setMuted(_ m: Bool) { audioTrack?.isEnabled = !m }

    private var media: RTCMediaConstraints {
        RTCMediaConstraints(mandatoryConstraints: ["OfferToReceiveAudio": "true", "OfferToReceiveVideo": "false"], optionalConstraints: nil)
    }

    func makeOffer() async throws -> String {
        guard let pc else { throw CallError.noPC }
        let sdp: RTCSessionDescription = try await withCheckedThrowingContinuation { c in
            pc.offer(for: media) { s, e in if let s { c.resume(returning: s) } else { c.resume(throwing: e ?? CallError.sdp) } }
        }
        try await setLocal(sdp)
        return try await gathered()
    }

    func accept(offer: String) async throws -> String {
        guard let pc else { throw CallError.noPC }
        try await setRemote(RTCSessionDescription(type: .offer, sdp: offer))
        let sdp: RTCSessionDescription = try await withCheckedThrowingContinuation { c in
            pc.answer(for: media) { s, e in if let s { c.resume(returning: s) } else { c.resume(throwing: e ?? CallError.sdp) } }
        }
        try await setLocal(sdp)
        return try await gathered()
    }

    func setAnswer(_ sdp: String) async throws {
        try await setRemote(RTCSessionDescription(type: .answer, sdp: sdp))
    }

    private func setLocal(_ d: RTCSessionDescription) async throws {
        guard let pc else { throw CallError.noPC }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            pc.setLocalDescription(d) { e in if let e { c.resume(throwing: e) } else { c.resume() } }
        }
    }

    private func setRemote(_ d: RTCSessionDescription) async throws {
        guard let pc else { throw CallError.noPC }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            pc.setRemoteDescription(d) { e in if let e { c.resume(throwing: e) } else { c.resume() } }
        }
    }

    private func gathered() async throws -> String {
        for _ in 0..<40 {
            if pc?.iceGatheringState == .complete { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let s = pc?.localDescription?.sdp else { throw CallError.sdp }
        return s
    }

    func close() { pc?.close(); pc = nil }

    func peerConnection(_ p: RTCPeerConnection, didChange s: RTCSignalingState) {}
    func peerConnection(_ p: RTCPeerConnection, didAdd s: RTCMediaStream) {}
    func peerConnection(_ p: RTCPeerConnection, didRemove s: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ p: RTCPeerConnection) {}
    func peerConnection(_ p: RTCPeerConnection, didChange s: RTCIceConnectionState) { onState?(s) }
    func peerConnection(_ p: RTCPeerConnection, didChange s: RTCIceGatheringState) {}
    func peerConnection(_ p: RTCPeerConnection, didGenerate c: RTCIceCandidate) {}
    func peerConnection(_ p: RTCPeerConnection, didRemove c: [RTCIceCandidate]) {}
    func peerConnection(_ p: RTCPeerConnection, didOpen d: RTCDataChannel) {}
}

@MainActor
@Observable
final class CallManager {
    static let shared = CallManager()

    enum State: Equatable { case idle, ringingIn, calling, connecting, active, ended(String) }

    var state: State = .idle
    var call: CallInfo?
    var peerName = ""
    var helpId: Int?
    var muted = false { didSet { rtc?.setMuted(muted) } }
    var speaker = true { didSet { route() } }
    var startedAt: Date?
    var shown = false

    private var rtc: CallRTC?
    private var poll: Task<Void, Never>?
    private var watch: Task<Void, Never>?
    private var ringTask: Task<Void, Never>?
    private var ignored = Set<Int>()

    func startPolling() {
        poll?.cancel()
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self, self.state == .idle else { continue }
                await self.checkIncoming()
            }
        }
    }

    private func checkIncoming() async {
        guard let r: CallResp = try? await API.shared.get("/api/calls/incoming"), let c = r.call, c.status == "ringing", !ignored.contains(c.id), state == .idle else { return }
        incoming(c)
    }

    private func incoming(_ c: CallInfo) {
        call = c
        helpId = c.help
        peerName = c.peer?.name ?? "Водитель"
        state = .ringingIn
        shown = true
        ring()
        AppModel.shared.notify(title: "📞 Входящий звонок", body: peerName + " · по заявке о помощи", id: "call-\(c.id)")
        watchCall()
    }

    private func ring() {
        ringTask?.cancel()
        ringTask = Task {
            while !Task.isCancelled, state == .ringingIn || state == .calling {
                if state == .ringingIn { Haptic.vibrate(times: 1); Tones.shared.play([(880, 0.35), (660, 0.35)], gap: 0.05, volume: 0.25) }
                else { Tones.shared.play([(440, 0.8)], volume: 0.12) }
                try? await Task.sleep(for: .seconds(state == .ringingIn ? 2 : 3))
            }
        }
    }

    private func iceServers() async -> [RTCIceServer] {
        guard let r: IceResp = try? await API.shared.get("/api/calls/ice") else { return [RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])] }
        return r.iceServers.map { RTCIceServer(urlStrings: $0.urls.list, username: $0.username, credential: $0.credential) }
    }

    private func configureAudio() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP, .defaultToSpeaker])
        try? s.setActive(true)
        route()
    }

    private func route() {
        try? AVAudioSession.sharedInstance().overrideOutputAudioPort(speaker ? .speaker : .none)
    }

    func call(helpId: Int) {
        guard state == .idle || isEnded else { AppModel.shared.show("Уже идёт звонок"); return }
        if Demo.on { self.helpId = helpId; peerName = "Алексей"; state = .active; startedAt = Date(); shown = true; return }
        AVAudioApplication.requestRecordPermission { ok in
            Task { @MainActor in
                guard ok else { AppModel.shared.show("Разрешите микрофон в Настройках"); return }
                await self.dial(helpId)
            }
        }
    }

    private var isEnded: Bool { if case .ended = state { return true }; return false }

    private func dial(_ hid: Int) async {
        helpId = hid
        let h = AppModel.shared.help.current?.id == hid ? AppModel.shared.help.current : AppModel.shared.help.mine.first { $0.id == hid }
        peerName = (h?.isOwn == true ? h?.helper?.name : h?.owner?.name) ?? "Водитель"
        state = .calling
        shown = true
        muted = false
        speaker = false
        configureAudio()
        ring()
        let rtc = CallRTC(ice: await iceServers())
        bind(rtc)
        self.rtc = rtc
        do {
            let offer = try await rtc.makeOffer()
            let r: CallResp = try await API.shared.post("/api/calls", ["help": hid, "offer": offer])
            call = r.call
            if let n = r.call?.peer?.name { peerName = n }
            watchCall()
        } catch let e as APIError {
            if e.code == "incoming", let raw = e.raw["call"], let d = try? JSONSerialization.data(withJSONObject: raw), let c = try? JSONDecoder().decode(CallInfo.self, from: d) {
                cleanupRTC()
                incoming(c)
                return
            }
            finish(e.message)
        } catch { finish("Не удалось позвонить") }
    }

    private func bind(_ rtc: CallRTC) {
        rtc.onState = { [weak self] s in
            Task { @MainActor in
                guard let self else { return }
                switch s {
                case .connected, .completed:
                    if self.state != .active { self.state = .active; self.startedAt = Date(); Haptic.ok(); self.ringTask?.cancel(); self.route() }
                case .failed: self.end(reason: "Связь прервалась")
                default: break
                }
            }
        }
    }

    func answer() async {
        guard let c = call, let offer = c.offer else { return }
        ringTask?.cancel()
        state = .connecting
        muted = false
        speaker = false
        configureAudio()
        let rtc = CallRTC(ice: await iceServers())
        bind(rtc)
        self.rtc = rtc
        do {
            let ans = try await rtc.accept(offer: offer)
            let r: CallResp = try await API.shared.post("/api/calls/\(c.id)/answer", ["answer": ans])
            call = r.call
        } catch { finish((error as? APIError)?.message ?? "Не удалось ответить") }
    }

    func decline() async {
        guard let c = call else { reset(); return }
        ignored.insert(c.id)
        let _: CallResp? = try? await API.shared.post("/api/calls/\(c.id)/decline")
        finish("Звонок отклонён")
    }

    func end(reason: String = "Звонок завершён") {
        if let c = call { Task { let _: CallResp? = try? await API.shared.post("/api/calls/\(c.id)/end") } }
        finish(reason)
    }

    private func watchCall() {
        watch?.cancel()
        watch = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard let self, let c = self.call else { return }
                guard let r: CallResp = try? await API.shared.get("/api/calls/\(c.id)"), let n = r.call else { continue }
                if n.status == "active", self.state == .calling, let a = n.answer, let rtc = self.rtc {
                    self.state = .connecting
                    self.ringTask?.cancel()
                    try? await rtc.setAnswer(a)
                }
                switch n.status {
                case "declined": self.finish("Собеседник отклонил звонок"); return
                case "missed": self.finish(self.state == .ringingIn ? "Пропущенный звонок" : "Не отвечает"); return
                case "ended": self.finish("Звонок завершён"); return
                default: break
                }
            }
        }
    }

    private func cleanupRTC() { rtc?.close(); rtc = nil }

    private func finish(_ reason: String) {
        ringTask?.cancel()
        watch?.cancel()
        cleanupRTC()
        if let c = call { ignored.insert(c.id) }
        state = .ended(reason)
        Tones.shared.play([(480, 0.2), (480, 0.2)], gap: 0.15, volume: 0.2)
        Task {
            try? await Task.sleep(for: .seconds(2))
            if case .ended = self.state { self.reset() }
        }
    }

    private func reset() {
        state = .idle
        call = nil
        startedAt = nil
        shown = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func openLink(_ id: Int) async {
        guard let r: CallResp = try? await API.shared.get("/api/calls/\(id)"), let c = r.call else { return }
        if c.status == "ringing", c.outgoing != true { incoming(c) }
        else if let h = c.help { call(helpId: h) }
    }

    func demoIncoming() { call = CallInfo(id: 1, help: 7, status: "ringing", peer: CallPeer(id: 2, name: "Алексей")); peerName = "Алексей"; state = .ringingIn; shown = true }
}
