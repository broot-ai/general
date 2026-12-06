import Foundation
import SwiftUI
import AVFoundation
import Vision
import CoreML

protocol TrafficSignClassifier {
    func classify(_ pixelBuffer: CVPixelBuffer) async -> [(label: String, confidence: Float)]
}

enum SignModel {
    static let resourceName = "TrafficSigns"
    static func load() -> VNCoreMLModel? {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: "mlmodelc"),
              let ml = try? MLModel(contentsOf: url) else { return nil }
        return try? VNCoreMLModel(for: ml)
    }
}

final class CoreMLSignClassifier: TrafficSignClassifier {
    private let model: VNCoreMLModel
    init?() { guard let m = SignModel.load() else { return nil }; model = m }
    func classify(_ pb: CVPixelBuffer) async -> [(label: String, confidence: Float)] {
        let req = VNCoreMLRequest(model: model)
        req.imageCropAndScaleOption = .centerCrop
        try? VNImageRequestHandler(cvPixelBuffer: pb, orientation: .right).perform([req])
        return (req.results as? [VNClassificationObservation] ?? []).prefix(3).map { ($0.identifier, $0.confidence) }
    }
}

@MainActor
@Observable
final class SignScanner: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let shared = SignScanner()
    static let limits: Set<Int> = [5, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120, 130]

    var running = false
    var detected: Int?
    var detectedAt: Date?
    var candidate: (Int, Int)?
    var modelAvailable: Bool { SignModel.load() != nil }
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "radar.vision")
    private var busy = false
    private var lastFrame = Date.distantPast

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            Task { @MainActor in
                guard ok else { AppModel.shared.show("Разрешите камеру в Настройках, чтобы распознавать знаки", icon: "camera"); return }
                self.configure()
            }
        }
    }

    private func configure() {
        guard !running else { return }
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        guard let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: cam), session.canAddInput(input) else { session.commitConfiguration(); return }
        session.addInput(input)
        let out = AVCaptureVideoDataOutput()
        out.alwaysDiscardsLateVideoFrames = true
        out.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(out) { session.addOutput(out) }
        session.commitConfiguration()
        running = true
        let s = session
        queue.async { s.startRunning() }
    }

    func stop() {
        running = false
        let s = session
        queue.async { s.stopRunning() }
    }

    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = false
        req.minimumTextHeight = 0.04
        req.regionOfInterest = CGRect(x: 0.35, y: 0.25, width: 0.65, height: 0.75)
        try? VNImageRequestHandler(cvPixelBuffer: pb, orientation: .right).perform([req])
        let nums: [Int] = (req.results ?? []).compactMap { obs in
            guard let c = obs.topCandidates(1).first, c.confidence > 0.6 else { return nil }
            let digits = c.string.filter(\.isNumber)
            guard digits.count == c.string.trimmingCharacters(in: .whitespaces).count, let v = Int(digits), SignScanner.limits.contains(v) else { return nil }
            let box = obs.boundingBox
            guard box.width / max(box.height, 0.001) < 2.2 else { return nil }
            return v
        }
        Task { @MainActor in self.consume(nums) }
        Thread.sleep(forTimeInterval: 0.25)
    }

    private func consume(_ nums: [Int]) {
        guard running, let v = nums.first else { return }
        if let c = candidate, c.0 == v {
            candidate = (v, c.1 + 1)
            if c.1 + 1 >= 3, detected != v {
                detected = v
                detectedAt = .now
                AppModel.shared.radar.limit = v
                HapticEngine.shared.play(.camera)
                VoiceEngine.shared.say("Знак: ограничение \(v)", priority: .normal)
            }
        } else {
            candidate = (v, 1)
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.layer_.session = session
        v.layer_.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ v: PreviewView, context: Context) {}
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var layer_: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

struct SignScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var sc = SignScanner.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if sc.running { CameraPreview(session: sc.session).ignoresSafeArea() }
            VStack {
                HStack {
                    Label("Распознавание знаков", systemImage: "camera.viewfinder").font(.headline).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 10).glassEffect(.regular, in: .capsule)
                    Spacer()
                    Button { sc.stop(); dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44) }
                        .buttonStyle(.plain).foregroundStyle(.white).glassEffect(.regular.interactive(), in: .circle)
                }
                Spacer()
                if let v = sc.detected {
                    ZStack {
                        Circle().fill(.white)
                        Circle().stroke(Color.red, lineWidth: 12).padding(6)
                        Text("\(v)").font(.system(size: 56, weight: .heavy, design: .rounded)).foregroundStyle(.black)
                    }
                    .frame(width: 140, height: 140)
                    .transition(.scale.combined(with: .opacity))
                }
                Text(sc.detected == nil ? "Закрепите телефон так, чтобы камера смотрела на дорогу. Знак ограничения скорости появится здесь, когда его увидят три кадра подряд." : "Ограничение обновлено на карте")
                    .font(.footnote.weight(.medium)).foregroundStyle(.white).multilineTextAlignment(.center)
                    .padding(14).glassEffect(.regular, in: .rect(cornerRadius: 20))
                if !sc.modelAvailable {
                    Text("Сейчас распознаются только цифры на знаках ограничения скорости. Для остальных знаков нужна модель TrafficSigns.mlmodel.")
                        .font(.caption2).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center).padding(.top, 4)
                }
            }
            .padding(16)
        }
        .animation(.spring(duration: 0.35), value: sc.detected)
        .onAppear { sc.start(); UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { sc.stop(); UIApplication.shared.isIdleTimerDisabled = AppModel.shared.radar.nav }
    }
}
