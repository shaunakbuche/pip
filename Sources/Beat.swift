import AVFoundation
import AppKit
import ScreenCaptureKit

/// Hears the drums, so the light on the wall can move with them.
struct Drums {
    private var a = 0.0, b = 0.0, sum = 0.0, n = 0, slow = 0.0, last = [0.0, 0.0, 0.0], since = 9.0
    /// Takes a stretch of sound and returns how hard the last beat in it hit, or nothing.
    mutating func hear(_ samples: UnsafeBufferPointer<Float>, rate: Double) -> Double? {
        let k = 1 - exp(-2 * .pi * 120 / rate), hop = Int(rate / 100)
        var hit: Double?
        for s in samples {
            a += (Double(s) - a) * k
            b += (a - b) * k
            sum += b * b
            n += 1
            guard n >= hop else { continue }
            let now = (sum / Double(n)).squareRoot()
            sum = 0; n = 0
            since += 0.01
            if now > 0.004, now > slow * 1.35, now > last.min()! * 1.6, since > 0.24 {   // A sudden rise, not a held bass note.
                hit = min(1, 0.45 + 0.4 * (now / max(slow, 0.004) - 1.35))
                since = 0
            }
            last = [last[1], last[2], now]
            slow += (now - slow) * 0.012
        }
        return hit
    }
}

/// Listens to the music app only, and only while the wall is in view. Nothing is kept.
/// macOS counts this as screen recording and shows its purple dot.
final class Beat: NSObject, SCStreamOutput, SCStreamDelegate {
    static let shared = Beat()
    private var stream: SCStream?
    private var starting = false
    private var drums = Drums()
    private var struck = 0.0, strength = 0.0
    private let queue = DispatchQueue(label: "pip.beat", qos: .userInteractive)

    var on: Bool { stream != nil }
    /// 1 right on a strong beat, falling to 0.
    var light: Double {
        guard stream != nil else { return 0 }
        let t = CACurrentMediaTime() - struck
        return t < 1.2 ? strength * exp(-t * 5.5) : 0
    }

    func update() {
        let s = Settings.shared, app = Music.shared.track?.app
        let want = s.beat && s.wallpaper && Music.shared.playing && Wallpaper.shared.seen && CGPreflightScreenCaptureAccess()
        if want, stream == nil, !starting, let app { start(app == "Spotify" ? "com.spotify.client" : "com.apple.Music") }
        if !want, stream != nil { stop() }
    }

    private func start(_ id: String) {
        starting = true
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: false) { content, _ in
            DispatchQueue.main.async {
                guard let content, let display = content.displays.first, let app = content.applications.first(where: { $0.bundleIdentifier == id }) else { self.starting = false; return }
                let c = SCStreamConfiguration()
                c.capturesAudio = true
                c.sampleRate = 48000
                c.channelCount = 1
                c.width = 2
                c.height = 2
                c.minimumFrameInterval = CMTime(value: 5, timescale: 1)
                let new = SCStream(filter: SCContentFilter(display: display, including: [app], exceptingWindows: []), configuration: c, delegate: self)
                try? new.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.queue)
                try? new.addStreamOutput(self, type: .audio, sampleHandlerQueue: self.queue)
                new.startCapture { error in
                    DispatchQueue.main.async {
                        self.starting = false
                        if error == nil { self.drums = Drums(); self.stream = new; Wallpaper.shared.refresh() }
                    }
                }
            }
        }
    }

    private func stop() {
        stream?.stopCapture { _ in }
        stream = nil
        Wallpaper.shared.refresh()
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { DispatchQueue.main.async { self.stream = nil; Wallpaper.shared.refresh() } }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, buffer.isValid else { return }
        try? buffer.withAudioBufferList { list, _ in
            guard let first = list.first, let data = first.mData else { return }
            let samples = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: Int(first.mDataByteSize) / 4)
            if let hit = drums.hear(samples, rate: 48000) { strength = hit; struck = CACurrentMediaTime() }
        }
    }
}
