import AppKit
import SwiftUI

/// The switches on the island's settings page and in the menu bar button's Extras tab.
final class Settings: ObservableObject {
    static let shared = Settings()
    @Published var wallpaper: Bool { didSet { save(wallpaper, "wallpaper") } }
    @Published var piano: Bool { didSet { save(piano, "piano") } }
    @Published var gestures: Bool { didSet { save(gestures, "gestures") } }
    @Published var tidy: Bool { didSet { save(tidy, "tidy") } }
    @Published var painting: String { didSet { save(painting, "painting") } }   // "auto" or a scene's name.
    @Published var weather: String { didSet { save(weather, "weather") } }      // "real", "off", "rain" or "snow".
    @Published var album: Bool { didSet { save(album, "album") } }
    @Published var lyrics: Bool { didSet { save(lyrics, "lyrics") } }
    @Published var agenda: Bool { didSet { save(agenda, "agenda") } }
    @Published var desktop: Bool { didSet { save(desktop, "desktop") } }
    @Published var clips: Bool { didSet { save(clips, "clips") } }
    @Published var beat: Bool { didSet { save(beat, "beat") } }
    @Published var moon: Bool { didSet { save(moon, "moon") } }
    @Published var plaque: String { didSet { save(plaque, "plaque") } }   // "title", "countdown" or "off".
    @Published var untilName: String { didSet { save(untilName, "untilName") } }
    @Published var throwing: Bool { didSet { save(throwing, "throwing") } }
    @Published var dictate: Bool { didSet { save(dictate, "dictate") } }
    @Published var asking: Bool { didSet { save(asking, "asking") } }
    @Published var wheel: Bool { didSet { save(wheel, "wheel") } }
    @Published var wheelRunning: Bool { didSet { save(wheelRunning, "wheelRunning") } }
    @Published var untilDate: Date { didSet { save(untilDate, "untilDate") } }
    @Published var glass: Bool { didSet { save(glass, "glass") } }
    @Published var agents: Bool { didSet { save(agents, "agents") } }
    @Published var zoning: Bool { didSet { save(zoning, "zoning") } }
    @Published var widgets: [String] { didSet { save(widgets, "widgets") } }   // The home page's, from the top.
    @Published var layouts: [Layout] { didSet { if let data = try? JSONEncoder().encode(layouts) { save(data, "layouts") } } }
    @Published var wheelApps: [String] { didSet { save(wheelApps, "wheelApps") } }   // Bundle ids, clockwise from the top.

    private func save(_ value: Any, _ key: String) { UserDefaults.standard.set(value, forKey: key) }

    private init() {
        let d = UserDefaults.standard
        // Gestures start off: they keep the camera and its green light on.
        d.register(defaults: ["wallpaper": true, "piano": true, "gestures": false, "tidy": true, "painting": "auto", "weather": "real",
                              "album": true, "lyrics": true, "agenda": true, "desktop": true, "clips": true,
                              "beat": true, "moon": true, "plaque": "title", "untilName": "", "throwing": true, "dictate": true, "asking": true, "wheel": true, "wheelRunning": false,
                              "glass": true, "zoning": true, "agents": true])
        wallpaper = d.bool(forKey: "wallpaper")
        piano = d.bool(forKey: "piano")
        gestures = d.bool(forKey: "gestures")
        tidy = d.bool(forKey: "tidy")
        painting = d.string(forKey: "painting") ?? "auto"
        weather = d.string(forKey: "weather") ?? "real"
        album = d.bool(forKey: "album")
        lyrics = d.bool(forKey: "lyrics")
        agenda = d.bool(forKey: "agenda")
        desktop = d.bool(forKey: "desktop")
        clips = d.bool(forKey: "clips")
        beat = d.bool(forKey: "beat")
        moon = d.bool(forKey: "moon")
        plaque = d.string(forKey: "plaque") ?? "title"
        untilName = d.string(forKey: "untilName") ?? ""
        throwing = d.bool(forKey: "throwing")
        dictate = d.bool(forKey: "dictate")
        asking = d.bool(forKey: "asking")
        wheel = d.bool(forKey: "wheel")
        wheelRunning = d.bool(forKey: "wheelRunning")
        glass = d.bool(forKey: "glass")
        zoning = d.bool(forKey: "zoning")
        agents = d.bool(forKey: "agents")
        widgets = d.stringArray(forKey: "widgets") ?? Widget.first.map(\.rawValue)
        layouts = d.data(forKey: "layouts").flatMap { try? JSONDecoder().decode([Layout].self, from: $0) } ?? Layout.first
        untilDate = d.object(forKey: "untilDate") as? Date ?? Date().addingTimeInterval(7 * 86400)
        wheelApps = d.stringArray(forKey: "wheelApps") ?? Wheel.first
    }
}

/// A window that may sit over the menu bar and only takes the keyboard while `takesKeys` is on.
final class GlassPanel: NSPanel {
    var takesKeys = false
    init(frame: NSRect, level: NSWindow.Level, behavior: NSWindow.CollectionBehavior) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        self.level = level
        collectionBehavior = behavior
    }
    override var canBecomeKey: Bool { takesKeys }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }
}

extension NSScreen {
    /// The built-in display if it's on, otherwise the main one.
    static var home: NSScreen? { screens.first { $0.safeAreaInsets.top > 0 } ?? screens.first }
    var notch: NSSize {
        if safeAreaInsets.top > 0, let l = auxiliaryTopLeftArea, let r = auxiliaryTopRightArea {
            return NSSize(width: r.minX - l.maxX, height: safeAreaInsets.top)
        }
        return NSSize(width: 180, height: 26)
    }
}

func savePNG(_ image: CGImage, _ path: String) {
    let rep = NSBitmapImageRep(cgImage: image)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
