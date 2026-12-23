import AVFoundation
import AppKit

/// Turns the lid into an instrument: tilt it to slide the note, stop and it fades.
final class Theremin: ObservableObject {
    static let shared = Theremin()
    @Published var on = false { didSet { if on != oldValue { on ? start() : stop() } } }

    /// Shared with the audio thread, which only reads the two goals.
    final class Voice {
        var pitch = 220.0, loud = 0.0
        private var nowPitch = 220.0, nowLoud = 0.0, phase = 0.0, wobble = 0.0
        func next(_ rate: Double) -> Float {
            nowPitch += (pitch - nowPitch) * (18 / rate)
            nowLoud += (loud - nowLoud) * ((loud > nowLoud ? 14 : 3.5) / rate)
            wobble += 5.4 / rate
            if wobble > 1 { wobble -= 1 }
            phase += nowPitch * (1 + 0.006 * sin(2 * .pi * wobble)) / rate
            if phase > 1 { phase -= 1 }
            let a = 2 * Double.pi * phase
            return Float((sin(a) + 0.32 * sin(2 * a) + 0.12 * sin(3 * a)) * nowLoud * 0.22)
        }
    }

    private let voice = Voice()
    private var engine: AVAudioEngine?
    private var timer: Timer?
    private var eased = 100.0, last = 100.0, movedAt = 0.0, soundedAt = 0.0

    /// Slides freely but leans towards the notes of A minor pentatonic, so it's hard to play a wrong one.
    static func pitch(_ angle: Double) -> Double {
        let notes = [0, 3, 5, 7, 10, 12, 15, 17, 19, 22, 24, 27, 29].map(Double.init)
        let raw = min(1, max(0, (angle - 35) / 95)) * 29
        let near = notes.min { abs($0 - raw) < abs($1 - raw) }!
        return 220 * pow(2, (raw + (near - raw) * 0.75) / 12)
    }

    private func start() {
        guard Lid.shared.open(), let angle = Lid.shared.read() else { on = false; return }
        Lid.shared.hush()
        eased = angle
        last = angle
        movedAt = 0
        soundedAt = CACurrentMediaTime()
        voice.loud = 0
        let engine = AVAudioEngine(), voice = voice
        let rate = max(engine.outputNode.outputFormat(forBus: 0).sampleRate, 44100)
        let source = AVAudioSourceNode(format: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!) { _, _, count, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            for i in 0..<Int(count) {
                let sample = voice.next(rate)
                for b in buffers { b.mData?.assumingMemoryBound(to: Float.self)[i] = sample }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: nil)
        guard (try? engine.start()) != nil else { on = false; return }
        self.engine = engine
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        Island.shared.say("music.quarternote.3", "Tilt the screen to play", for: 4)
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        voice.loud = 0
        let old = engine
        engine = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { old?.stop() }
    }

    private func tick() {
        guard let angle = Lid.shared.read() else { return }
        let now = CACurrentMediaTime()
        if angle != last { last = angle; movedAt = now; soundedAt = now }
        eased += (angle - eased) * 0.12
        voice.pitch = Self.pitch(eased)
        voice.loud = now - movedAt < 0.7 ? 1 : 0
        // Puts itself away once forgotten.
        if now - soundedAt > 120 { on = false }
    }
}
