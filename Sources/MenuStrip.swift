import AppKit
import Combine
import SwiftUI

/// Hides the app's menus under a strip of the wall until the pointer goes up there.
/// The strip also carries the next event and the song's words.
final class MenuStrip: NSObject {
    static let shared = MenuStrip()
    private struct Strip { let screen: NSScreen, window: NSWindow, height: CGFloat }
    private var strips: [Strip] = []
    private var bag = Set<AnyCancellable>()
    private var watch: Timer?
    private var awaySince: Date?
    private var revealed = false
    private static let apple: CGFloat = 44   // The Apple menu stays visible.

    func start() {
        Settings.shared.$tidy.combineLatest(Settings.shared.$wallpaper).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuild() }.store(in: &bag)
        let w = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            w.addObserver(self, selector: #selector(update), name: name, object: nil)
        }
        // Menus opened from the keyboard.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(tracking), name: .init("com.apple.HIToolbox.beginMenuTrackingNotification"),
                                                            object: nil, suspensionBehavior: .deliverImmediately)
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] _ in self?.pointer() }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] in self?.pointer(); return $0 }
    }

    /// Draws the strips again, for new settings or screens.
    func rebuild() {
        strips.forEach { $0.window.orderOut(nil) }
        strips = []
        watch?.invalidate(); watch = nil
        revealed = false
        guard Settings.shared.tidy, Settings.shared.wallpaper, Painting.shared.ready else { return }
        for screen in NSScreen.screens {
            let height = max(screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top)
            let scale = screen.backingScaleFactor, w = Int(screen.frame.width * scale), h = Int(screen.frame.height * scale)
            guard height > 10, let wall = Painting.shared.still(1, w, h),
                  let top = wall.cropping(to: CGRect(x: 0, y: 0, width: CGFloat(w), height: height * scale)) else { continue }
            let window = GlassPanel(frame: screen.frame, level: .init(Int(CGWindowLevelForKey(.mainMenuWindow)) + 2),
                                    behavior: [.canJoinAllSpaces, .stationary, .ignoresCycle])
            window.ignoresMouseEvents = true
            // Words stop short of the notch and the island's wing.
            let room = screen.frame.width / 2 - (screen.safeAreaInsets.top > 0 ? screen.notch.width / 2 + 56 : 60) - Self.apple
            window.contentView = NSHostingView(rootView: StripView(wall: top, scale: scale, room: room, height: height))
            strips.append(Strip(screen: screen, window: window, height: height))
        }
        update()
    }

    /// Fits each strip between the Apple menu and the first icon, and steps aside when there's no menu bar.
    @objc func update() {
        guard !strips.isEmpty else { return }
        let all = Self.windows(), first = NSScreen.screens.first?.frame.maxY ?? 0
        for s in strips {
            let f = s.screen.frame, top = first - f.maxY
            func here(_ w: (layer: Int, frame: CGRect)) -> Bool { abs(w.frame.minY - top) < 3 && w.frame.minX >= f.minX - 2 && w.frame.minX < f.maxX }
            let bar = all.contains { $0.layer == 24 && here($0) && $0.frame.width > f.width * 0.9 && $0.frame.height < 60 }
            guard bar else { s.window.orderOut(nil); continue }
            let icons = all.filter { $0.layer == 25 && here($0) && $0.frame.minX > f.midX && $0.frame.height < 60 }.map(\.frame.minX).min()
            let end = (icons ?? f.midX + f.width * 0.2) - 4
            let spot = NSRect(x: f.minX + Self.apple, y: f.maxY - s.height, width: end - f.minX - Self.apple, height: s.height)
            if s.window.frame != spot { s.window.setFrame(spot, display: true) }
            if !s.window.isVisible { s.window.alphaValue = revealed ? 0 : 1; s.window.orderFrontRegardless() }
        }
    }

    static func windows() -> [(layer: Int, frame: CGRect)] {
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w in
            guard let layer = w[kCGWindowLayer as String] as? Int, layer > 0, let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: b) else { return nil }
            return (layer, frame)
        }
    }

    /// A menu that hangs from the menu bar is open.
    private var menuOpen: Bool {
        let tops = strips.map { ((NSScreen.screens.first?.frame.maxY ?? 0) - $0.screen.frame.maxY, $0.height) }
        return Self.windows().contains { w in w.layer == 101 && tops.contains { w.frame.minY >= $0.0 + 5 && w.frame.minY <= $0.0 + $0.1 + 8 } }
    }

    private var pointerUp: Bool {
        let p = NSEvent.mouseLocation
        return strips.contains { s in
            guard s.window.isVisible, p.y >= s.screen.frame.maxY - s.height, p.y <= s.screen.frame.maxY + 1,
                  p.x >= s.screen.frame.minX, p.x <= s.window.frame.maxX else { return false }
            // The notch belongs to the island.
            return s.screen.safeAreaInsets.top == 0 || abs(p.x - s.screen.frame.midX) > s.screen.notch.width / 2 + 2
        }
    }

    private func pointer() { if !revealed, !strips.isEmpty, pointerUp { reveal() } }

    @objc private func tracking() {
        guard !revealed, !strips.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { if !self.revealed, self.menuOpen { self.reveal() } }
    }

    private func reveal() {
        revealed = true
        awaySince = nil
        fade(0, 0.12)
        watch?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(t, forMode: .common)
        watch = t
    }

    private func check() {
        if pointerUp || menuOpen { awaySince = nil; return }
        if awaySince == nil { awaySince = Date() }
        guard Date().timeIntervalSince(awaySince!) > 0.35 else { return }
        watch?.invalidate(); watch = nil
        revealed = false
        fade(1, 0.25)
    }

    private func fade(_ alpha: CGFloat, _ seconds: Double) {
        NSAnimationContext.runAnimationGroup { c in
            c.duration = seconds
            strips.forEach { $0.window.animator().alphaValue = alpha }
        }
    }
}

struct StripView: View {
    let wall: CGImage, scale: CGFloat, room: CGFloat, height: CGFloat
    @ObservedObject var lyrics = Lyrics.shared
    @ObservedObject var agenda = Agenda.shared

    var body: some View {
            HStack(spacing: 14) {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    if let e = agenda.next, e.start.timeIntervalSince(context.date) < 3600 {
                        HStack(spacing: 5) {
                            Image(systemName: "calendar").font(.system(size: 11))
                            Text(e.title).lineLimit(1).truncationMode(.tail).frame(maxWidth: 150).fixedSize(horizontal: true, vertical: false)
                            Text(e.countdown(context.date)).foregroundColor(.white.opacity(0.65)).fixedSize()
                        }
                    }
                }
                Spacer(minLength: 0)
                Text(lyrics.line).lineLimit(1).truncationMode(.tail).minimumScaleFactor(0.8)
                    .id(lyrics.line).transition(.opacity.combined(with: .offset(y: 5)))
            }
            .font(.system(size: 13, weight: .medium)).foregroundColor(.white.opacity(0.92))
            .animation(.easeOut(duration: 0.25), value: lyrics.line)
            .frame(width: room, height: height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(alignment: .topLeading) { Image(decorative: wall, scale: scale).offset(x: -44) }
            .clipped()
    }
}
