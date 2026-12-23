import AVFoundation
import AppKit
import Vision

enum Gesture: Equatable { case palm, left, right }

/// Turns hand sightings into gestures. No camera code here, so it can be tested alone.
struct GestureLogic {
    struct Sight { var t: Double; var x: Double; var y: Double; var open: Bool }
    private var trail: [Sight] = []
    private var armed = true
    private var fired = -10.0
    private var last = -10.0

    /// `x` runs the way the camera sees it, so the user's right is a falling x.
    mutating func feed(_ sight: Sight?, at t: Double) -> Gesture? {
        guard let sight else {
            if t - last > 0.35 { trail = []; armed = true }
            return nil
        }
        last = t
        guard armed, t - fired > 1 else { return nil }
        trail.append(sight)
        trail.removeAll { t - $0.t > 0.75 }
        let recent = trail.filter { t - $0.t <= 0.5 }
        if let first = recent.first, recent.count >= 3, recent.filter(\.open).count * 3 >= recent.count * 2 {
            let dx = sight.x - first.x
            if abs(dx) > 0.28, abs(sight.y - first.y) < 0.2 { return fire(dx < 0 ? .right : .left, t) }
        }
        if let first = trail.first, t - first.t >= 0.6, trail.count >= 4, trail.allSatisfy(\.open) {
            let xs = trail.map(\.x), ys = trail.map(\.y)
            if xs.max()! - xs.min()! < 0.06, ys.max()! - ys.min()! < 0.06 { return fire(.palm, t) }
        }
        return nil
    }

    private mutating func fire(_ gesture: Gesture, _ t: Double) -> Gesture {
        fired = t
        armed = false   // The hand has to leave the picture before the next one.
        trail = []
        return gesture
    }
}

final class Hands: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let shared = Hands()
    private var session: AVCaptureSession?
    private let queue = DispatchQueue(label: "pip.hands", qos: .userInitiated)
    private var logic = GestureLogic()
    private var looked = 0.0
    private let request: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest()
        r.maximumHandCount = 1
        return r
    }()

    /// The camera only runs while music is playing, or for two minutes after it was paused.
    func update() {
        let wanted = Settings.shared.gestures && (Music.shared.playing || Date().timeIntervalSince(Music.shared.lastPlayed) < 120)
        if wanted, session == nil { begin() } else if !wanted, let session {
            self.session = nil
            queue.async { session.stopRunning() }
        }
    }

    func ask() {
        AVCaptureDevice.requestAccess(for: .video) { allowed in
            DispatchQueue.main.async {
                if allowed { self.update() } else {
                    Settings.shared.gestures = false
                    Island.shared.say("video.slash.fill", "Allow Pip under Privacy & Security > Camera")
                }
            }
        }
    }

    private func begin() {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified),
              let input = try? AVCaptureDeviceInput(device: camera) else { return }
        let session = AVCaptureSession()
        session.sessionPreset = .vga640x480
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        guard session.canAddInput(input), session.canAddOutput(output) else { return }
        session.addInput(input)
        session.addOutput(output)
        self.session = session
        queue.async { session.startRunning() }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let t = ProcessInfo.processInfo.systemUptime
        guard t - looked > 0.09 else { return }
        looked = t
        guard let gesture = logic.feed(sight(VNImageRequestHandler(cmSampleBuffer: buffer), t), at: t) else { return }
        DispatchQueue.main.async {
            switch gesture {
            case .palm:
                Island.shared.say("hand.raised.fill", Music.shared.playing ? "Paused" : "Playing")
                Music.shared.send(.toggle)
            case .left: Island.shared.say("forward.fill", "Next song"); Music.shared.send(.next)
            case .right: Island.shared.say("backward.fill", "Previous song"); Music.shared.send(.previous)
            }
        }
    }

    func sight(_ handler: VNImageRequestHandler, _ t: Double) -> GestureLogic.Sight? {
        try? handler.perform([request])
        guard let hand = request.results?.first, let points = try? hand.recognizedPoints(.all),
              let wrist = points[.wrist], wrist.confidence > 0.3,
              let knuckle = points[.middleMCP], knuckle.confidence > 0.3 else { return nil }
        func far(_ p: VNRecognizedPoint, _ q: VNRecognizedPoint) -> Double { hypot((p.x - q.x) * 4 / 3, p.y - q.y) }
        let size = far(wrist, knuckle)
        guard size > 0.09 else { return nil }   // Too far away to be meant for us.
        let fingers: [(VNHumanHandPoseObservation.JointName, VNHumanHandPoseObservation.JointName)] =
            [(.indexTip, .indexPIP), (.middleTip, .middlePIP), (.ringTip, .ringPIP), (.littleTip, .littlePIP)]
        let straight = fingers.filter { tip, middle in
            guard let a = points[tip], let b = points[middle], a.confidence > 0.3, b.confidence > 0.3 else { return false }
            return far(a, wrist) > far(b, wrist) * 1.15 && a.y > wrist.y
        }.count
        return .init(t: t, x: knuckle.x, y: knuckle.y, open: straight == 4)
    }
}
