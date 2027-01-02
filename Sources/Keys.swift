import AppKit
import AVFoundation

/// Makes typing sound like a mechanical keyboard, with recordings of real switches.
/// It only works out which kind of key moved. What you type is never kept or sent.
final class Keys: ObservableObject {
    static let shared = Keys()
    static let kinds = [("clicky", "Clicky"), ("creamy", "Creamy"), ("deep", "Deep")]
    @Published var on: Bool { didSet { UserDefaults.standard.set(on, forKey: "keys"); if on != oldValue { on ? start() : stop() } } }
    @Published var kind: String { didSet { UserDefaults.standard.set(kind, forKey: "keysKind"); if kind != oldValue { sounds.load(kind); sounds.sample() } } }
    @Published var volume: Double { didSet { UserDefaults.standard.set(volume, forKey: "keysVolume"); sounds.set(volume) } }

    private let sounds = KeySounds()
    private var tap: CFMachPort?
    private var retry: Timer?
    private var held = Set<Int>()   // Modifiers that are down. Only the tap's thread touches it.

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: ["keys": true, "keysKind": "clicky", "keysVolume": 0.6])
        on = d.bool(forKey: "keys")
        let saved = d.string(forKey: "keysKind") ?? "clicky"
        kind = Self.kinds.contains { $0.0 == saved } ? saved : "clicky"
        volume = d.double(forKey: "keysVolume")
    }

    func start() {
        guard on else { return }
        sounds.load(kind)
        sounds.set(volume)
        if !CGPreflightListenEventAccess() { CGRequestListenEventAccess() }
        retry?.invalidate()
        retry = nil
        guard !listen() else { return }
        // Input Monitoring isn't allowed yet. Keep checking until it is.
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] timer in
            guard let self, self.on, !self.listen() else { timer.invalidate(); return }
        }
        RunLoop.main.add(t, forMode: .common)
        retry = t
    }

    private func stop() {
        retry?.invalidate()
        retry = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        sounds.rest()
    }

    func sample() { sounds.sample() }

    /// Has its own thread, so a busy wallpaper can't make the clicks late.
    private func listen() -> Bool {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
            return true
        }
        guard CGPreflightListenEventAccess() else { return false }
        let kinds: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        let mask = kinds.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, refcon in
            if let refcon { Unmanaged<Keys>.fromOpaque(refcon).takeUnretainedValue().heard(type, event) }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return false }
        tap = port
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.name = "Pip keys"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    private func heard(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // macOS switches slow taps off. `stop` does too, and that one should stay off.
            DispatchQueue.main.async { if self.on, let tap = self.tap { CGEvent.tapEnable(tap: tap, enable: true) } }
            return
        }
        // Dictation pastes by pressing Command-V. That shouldn't click.
        guard event.getIntegerValueField(.eventSourceUnixProcessID) != Int64(getpid()) else { return }
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        switch type {
        case .keyDown: if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { sounds.play(Self.slot(code, down: true)) }
        case .keyUp: sounds.play(Self.slot(code, down: false))
        case .flagsChanged:
            guard let down = Self.modifier(code, event.flags, held) else { return }
            if down { held.insert(code) } else { held.remove(code) }
            sounds.play(Self.slot(code, down: down))
        default: break
        }
    }

    /// Whether a modifier went down or up. Nil for Fn, which is silent because it's held to dictate.
    static func modifier(_ code: Int, _ flags: CGEventFlags, _ held: Set<Int>) -> Bool? {
        let flag: CGEventFlags
        switch code {
        case 54, 55: flag = .maskCommand
        case 56, 60: flag = .maskShift
        case 58, 61: flag = .maskAlternate
        case 59, 62: flag = .maskControl
        case 57: return true   // Caps Lock only reports that it changed.
        default: return nil
        }
        return flags.contains(flag) && !held.contains(code)
    }

    /// Where a key's sound sits in the recording: five rows, Space, Return and Delete going down, then the four coming up.
    static func slot(_ code: Int, down: Bool) -> Int {
        switch code {
        case 49: return down ? 5 : 9
        case 36, 76: return down ? 6 : 10
        case 51, 117: return down ? 7 : 11
        default: break
        }
        guard down else { return 8 }
        switch code {
        case 18...29, 50, 53, 96...101, 103, 109, 111, 118, 120, 122: return 0
        case 12...17, 30...35, 42, 48: return 1
        case 0...5, 37...41, 57: return 2
        case 6...9, 11, 43...47, 56, 60: return 3
        default: return 4
        }
    }
}

/// Plays the clicks. Everything happens on one queue, so typing never waits for it.
final class KeySounds {
    static let slots = 12, length = 8820   // Each recording is 12 sounds, 0.2 s apart at 44.1 kHz.
    private let queue = DispatchQueue(label: "pip.keys", qos: .userInteractive)
    private var sounds: [[AVAudioPCMBuffer]] = []
    private var engine: AVAudioEngine?
    private var voices: [AVAudioPlayerNode] = []
    private var next = 0, loud: Float = 0.6, played = Date.distantPast
    private var nap: DispatchSourceTimer?

    func load(_ kind: String) { queue.async { self.sounds = Self.read(kind) } }
    func set(_ volume: Double) { queue.async { self.loud = Float(volume) } }
    func rest() { queue.async { self.sleep() } }
    func play(_ slot: Int) { queue.async { self.strike(slot) } }

    /// A few keys in a row, for the settings.
    func sample() {
        for (i, slot) in [1, 8, 2, 8, 3, 8, 5, 9].enumerated() { queue.asyncAfter(deadline: .now() + 0.08 * Double(i)) { self.strike(slot) } }
    }

    /// Every sound at three slightly different pitches, so the same key twice doesn't sound like a machine.
    static func read(_ kind: String) -> [[AVAudioPCMBuffer]] {
        guard let url = Bundle.main.url(forResource: "keys-\(kind)", withExtension: "wav"), let file = try? AVAudioFile(forReading: url),
              file.length == AVAudioFramePosition(slots * length), let all = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: all)) != nil, let from = all.floatChannelData?[0] else { return [] }
        return (0..<slots).map { slot in
            [0.97, 1, 1.03].compactMap { speed in
                let count = Int(Double(length - 1) / speed)
                guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(count)), let to = buffer.floatChannelData?[0] else { return nil }
                for i in 0..<count {
                    let at = Double(i) * speed, k = min(Int(at), length - 2), part = Float(at - Double(k))
                    to[i] = from[slot * length + k] * (1 - part) + from[slot * length + k + 1] * part
                }
                buffer.frameLength = AVAudioFrameCount(count)
                return buffer
            }
        }
    }

    private func strike(_ slot: Int) {
        guard loud > 0, sounds.indices.contains(slot), let buffer = sounds[slot].randomElement(), wake(buffer.format) else { return }
        played = Date()
        let voice = voices[next]
        next = (next + 1) % voices.count
        voice.volume = loud * .random(in: 0.85...1)
        voice.scheduleBuffer(buffer, at: nil, options: .interrupts)
        voice.play()
    }

    private func wake(_ format: AVAudioFormat) -> Bool {
        if engine?.isRunning == true { return true }   // It stops by itself when headphones come or go.
        sleep()
        let new = AVAudioEngine()
        voices = (0..<10).map { _ in AVAudioPlayerNode() }
        for voice in voices { new.attach(voice); new.connect(voice, to: new.mainMixerNode, format: format) }
        guard (try? new.start()) != nil else { voices = []; return false }
        engine = new
        // Rests after half a minute without typing. An open sound output uses battery and keeps the Mac awake.
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 10, repeating: 10, leeway: .seconds(2))
        t.setEventHandler { [weak self] in if let self, Date().timeIntervalSince(self.played) > 30 { self.sleep() } }
        t.resume()
        nap = t
        return true
    }

    private func sleep() {
        nap?.cancel()
        nap = nil
        engine?.stop()
        engine = nil
        voices = []
    }
}
