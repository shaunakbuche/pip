import AVFoundation
import AppKit
import IOKit.hid

/// Reads the lid's angle. Opening the lid plays the start of Für Elise, closing it fades the music out.
final class Lid {
    static let shared = Lid()
    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var timer: Timer?
    private var low = 0.0, high = 0.0   // Turning points since the last start or stop.
    private var player: AVAudioPlayer?
    private(set) var playing = false
    var running: Bool { timer != nil }

    func open() -> Bool {
        if device != nil { return true }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(m, ["DeviceUsagePage": 0x20, "DeviceUsage": 0x8A] as CFDictionary)
        IOHIDManagerOpen(m, 0)
        guard let found = (IOHIDManagerCopyDevices(m) as? Set<IOHIDDevice>)?.first,
              IOHIDDeviceOpen(found, 0) == kIOReturnSuccess else { return false }
        manager = m
        device = found
        return true
    }

    func read() -> Double? {
        guard let device else { return nil }
        var bytes = [UInt8](repeating: 0, count: 8)
        var count = bytes.count
        guard IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 1, &bytes, &count) == kIOReturnSuccess, count >= 3 else { return nil }
        return Double(UInt16(bytes[1]) | UInt16(bytes[2]) << 8)
    }

    func start() {
        guard timer == nil, open(), let now = read() else { return }
        low = now
        high = now
        let t = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.03
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        hush()
    }

    private func tick() {
        guard let angle = read() else { return }
        if Theremin.shared.on { low = angle; high = angle; return }
        Opening.shared.lid(angle)
        switch turn(angle) {
        case 1: if Settings.shared.piano { play() }
        case -1: hush()
        default: break
        }
    }

    /// 1 once the lid has opened by 15 degrees from its lowest point, -1 once it has closed by 15 from its highest.
    func turn(_ angle: Double) -> Int {
        low = min(low, angle)
        high = max(high, angle)
        if angle - low >= 15 { low = angle; high = angle; return 1 }
        if high - angle >= 15 { low = angle; high = angle; return -1 }
        return 0
    }

    func play() {
        if let player, player.isPlaying, playing { return }
        guard let song = Bundle.main.url(forResource: "piano", withExtension: "m4a"), let new = try? AVAudioPlayer(contentsOf: song) else { return }
        player?.stop()
        new.volume = 0.6
        new.play()
        player = new
        playing = true
    }

    func hush() {
        guard let player, playing else { return }
        playing = false
        player.setVolume(0, fadeDuration: 0.6)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { player.stop() }
    }

    func preview() { if player?.isPlaying == true, playing { hush() } else { play() } }
}
