import AppKit
import AVFoundation
import Combine
import ServiceManagement
import SwiftUI
import Vision

final class Delegate: NSObject, NSApplicationDelegate {
    private var bag = Set<AnyCancellable>()
    private var timer: Timer?

    func applicationDidFinishLaunching(_ note: Notification) {
        IslandWindow.shared.start()
        Music.shared.start()
        Everything.shared.start()
        // Pip replaced the usage tracker that opened at login, so it does too. The switch is in settings.
        if !UserDefaults.standard.bool(forKey: "registered") {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "registered")
        }
        Usage.shared.start()
        Filed.shared.poll()
        let s = Settings.shared
        s.$wallpaper.sink { $0 ? Wallpaper.shared.start() : Wallpaper.shared.stop() }.store(in: &bag)
        s.$piano.sink { if !$0 { Lid.shared.hush() } }.store(in: &bag)
        // The piano and the wallpaper's opening both follow the lid.
        s.$piano.combineLatest(s.$wallpaper).map { $0 || $1 }.removeDuplicates()
            .sink { $0 ? Lid.shared.start() : Lid.shared.stop() }.store(in: &bag)
        Opening.shared.start()
        if arguments.contains("--opening") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Opening.shared.play() } }
        s.$gestures.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { $0 ? Hands.shared.ask() : Hands.shared.update() }.store(in: &bag)
        Music.shared.$track.receive(on: DispatchQueue.main).sink { _ in Hands.shared.update() }.store(in: &bag)
        if arguments.contains("--charge") { DispatchQueue.main.asyncAfter(deadline: .now() + 6) { Charger.shared.celebrate(Charger.state().percent) } }
        Sky.shared.start()
        Dressing.shared.start()
        s.$throwing.combineLatest(s.$zoning).map { $0 || $1 }.removeDuplicates().sink { $0 ? Throw.shared.start() : Throw.shared.stop() }.store(in: &bag)
        s.$wheel.removeDuplicates().sink { $0 ? Wheel.shared.start() : Wheel.shared.stop() }.store(in: &bag)
        s.$asking.removeDuplicates().sink { $0 ? Ask.shared.start() : Ask.shared.stop() }.store(in: &bag)
        s.$dictate.removeDuplicates().sink { $0 ? Dictation.shared.start() : Dictation.shared.stop() }.store(in: &bag)
        if arguments.contains("--wheel") { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { Wheel.shared.open() } }
        if arguments.contains("--ask") { DispatchQueue.main.asyncAfter(deadline: .now() + 6) { Ask.shared.open(); Ask.shared.question = "Why is the sky blue?"; Ask.shared.send() } }
        Keys.shared.start()
        Lyrics.shared.start()
        Agenda.shared.start()
        Agents.shared.start()
        s.$agents.sink { if !$0 { Agents.shared.clear() } }.store(in: &bag)
        MenuStrip.shared.start()
        Charger.shared.start()
        s.$clips.removeDuplicates().sink { $0 ? Clips.shared.start() : Clips.shared.stop() }.store(in: &bag)
        if arguments.contains("--clips") {   // Says how many clips were readable, never what they are.
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                let rule = NSPasteboard.general.responds(to: Selector(("accessBehavior"))) ? NSPasteboard.general.value(forKey: "accessBehavior") ?? "none" : "none"
                print("clips", Clips.shared.all.count, "types on clipboard", NSPasteboard.general.types?.count ?? 0, "access", rule); fflush(stdout)
            }
        }
        // One question at a time: calendar, then location, then the screen.
        Sky.shared.settled = { if s.desktop || s.beat, s.wallpaper, !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Agenda.shared.ask { Sky.shared.ask() } }
        let t = Timer(timeInterval: 3, repeats: true) { _ in
            Usage.shared.poll(); Filed.shared.poll(); Hands.shared.update()
            Sky.shared.poll(); Beat.shared.update(); Agenda.shared.poll(); MenuStrip.shared.update()
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            IslandWindow.shared.start()
            if s.wallpaper { Wallpaper.shared.stop(); Wallpaper.shared.start() }
            MenuStrip.shared.rebuild()
        }
    }
}

let arguments = CommandLine.arguments
if arguments.contains("--agent-event") { Agents.pass() }   // First, so Claude never waits on the rest of Pip.
func option(_ name: String) -> String? {
    arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
}

if let folder = option("--check") {
    Task { @MainActor in check(folder); exit(0) }
    RunLoop.main.run()
}
if let path = option("--hand") {
    let found = Hands.shared.sight(VNImageRequestHandler(url: URL(fileURLWithPath: path)), 0)
    print(path, found.map { "x \($0.x) y \($0.y) open \($0.open)" } ?? "no hand"); exit(0)
}

if let song = option("--lyrics")?.components(separatedBy: "|"), song.count == 3 {
    Lyrics.shared.find(.init(app: "", title: song[0], artist: song[1], playing: true, duration: Double(song[2]) ?? 0, position: 0, at: Date())) {
        print(song[0], $0.count, "timed lines, first at", $0.first?.at ?? -1); exit(0)
    }
    RunLoop.main.run()
}

// Shows the real notch pages for a few seconds each, because glass doesn't draw in `--check`. Nothing is saved.
if arguments.contains("--tour") {
    NSApplication.shared.setActivationPolicy(.accessory)
    IslandWindow.shared.start()
    Music.shared.track = .init(app: "Spotify", title: "A Song", artist: "Some Artist", playing: true, duration: 200, position: 80, at: Date())
    Usage.shared.rows = [.init(id: "5-hour", used: 30), .init(id: "Weekly", used: 54)]
    Usage.shared.updated = Date()
    Tasks.shared.show([.init(title: "Finish the sources page"), .init(title: "Return library books"), .init(title: "Renew passport", done: Date())])
    let stops: [() -> Void] = [{ IslandWindow.shared.pose(.home) }, { IslandWindow.shared.pose(.tasks) }, { IslandWindow.shared.pose(nil); Island.shared.say("calendar", "AP Calculus review in 5 min", for: 1.5) },
                               { Zones.shared.demo(.init(layout: 4, zone: 1)) }, { exit(0) }]
    for (i, stop) in stops.enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + Double(i) * 1.6, execute: stop) }
    NSApplication.shared.run()
}

// Only one Pip at a time.
if let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 { exit(0) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = Delegate()
app.delegate = delegate
app.run()
