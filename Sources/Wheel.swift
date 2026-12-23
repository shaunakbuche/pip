import AppKit
import SwiftUI

/// A panel that can take the keyboard without bringing Pip to the front.
final class KeyPanel: NSPanel {
    var typed: ((NSEvent) -> Bool)?
    init(_ size: CGSize, level: NSWindow.Level) {
        super.init(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ event: NSEvent) { if event.type == .keyDown, typed?(event) == true { return }; super.sendEvent(event) }
    override func constrainFrameRect(_ rect: NSRect, to screen: NSScreen?) -> NSRect { rect }
}

/// Apps in a circle around the pointer. Hold Option and Shift, point at one and let go.
/// Or tap both: the wheel stays, for a click, the arrows or a letter.
final class Wheel: ObservableObject {
    static let shared = Wheel()
    struct App: Identifiable, Equatable { let id: String, name: String, url: URL, icon: NSImage, running: Bool }
    static let radius: CGFloat = 112, size: CGFloat = 330, limit = 12
    static let first = ["com.apple.finder", "com.google.Chrome", "com.apple.MobileSMS", "com.spotify.client", "com.anthropic.claudefordesktop",
                        "com.raycast.agents", "com.kakao.KakaoTalkMac", "com.apple.Notes"]

    @Published private(set) var apps: [App] = []
    @Published var picked: Int?
    @Published private(set) var shown = false
    private var panel: KeyPanel?
    private var timer: Timer?, outside: Any?
    private var heldSince: Double?, spent = false, sticky = false, opened = 0.0
    private var center = CGPoint.zero

    func start() {
        guard timer == nil else { return }
        // Asking which modifiers are down needs no permission, unlike watching the keyboard.
        let t = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.01
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func stop() { timer?.invalidate(); timer = nil; close() }

    private func tick() {
        let flags = CGEventSource.flagsState(.combinedSessionState).intersection([.maskAlternate, .maskShift, .maskCommand, .maskControl])
        let both = flags == [.maskAlternate, .maskShift], now = CACurrentMediaTime()
        let typedAgo = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        if shown {
            point()
            if sticky { return }
            // A key means a shortcut or a special letter was wanted, not the wheel.
            if both, typedAgo < now - opened { close(); spent = true; return }
            if !both {
                if picked != nil { launch() } else if now - opened < 0.35 { stick() } else { close() }
            }
            return
        }
        guard both else { heldSince = nil; spent = false; return }
        if heldSince == nil { heldSince = now }
        guard !spent, let since = heldSince, now - since >= 0.12 else { return }
        spent = true
        if typedAgo > now - since { open() }
    }

    static func list() -> [App] {
        let s = Settings.shared, live = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let up = Set(live.compactMap(\.bundleIdentifier))
        let ids = s.wheelRunning ? live.sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }.compactMap(\.bundleIdentifier) : s.wheelApps
        return ids.prefix(limit).compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return App(id: id, name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""), url: url,
                       icon: NSWorkspace.shared.icon(forFile: url.path), running: up.contains(id))
        }
    }

    func open() {
        apps = Self.list()
        guard !apps.isEmpty else { return }
        let p = NSEvent.mouseLocation, half = Self.size / 2
        guard let area = (NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main)?.frame else { return }
        // Whole wheel on screen, even from a corner.
        center = CGPoint(x: min(max(p.x, area.minX + half - 18), area.maxX - half + 18), y: min(max(p.y, area.minY + half - 18), area.maxY - half + 18))
        let panel = self.panel ?? {
            let new = KeyPanel(CGSize(width: Self.size, height: Self.size), level: .popUpMenu)
            new.contentView = FirstClickHost(rootView: WheelView())
            new.typed = { [weak self] in self?.key($0) ?? false }
            return new
        }()
        self.panel = panel
        panel.setFrame(CGRect(x: center.x - half, y: center.y - half, width: Self.size, height: Self.size), display: true)
        picked = nil
        sticky = false
        opened = CACurrentMediaTime()
        panel.orderFrontRegardless()
        shown = true
    }

    private func stick() {
        sticky = true
        panel?.makeKeyAndOrderFront(nil)
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() }
    }

    func close() {
        guard shown else { return }
        shown = false
        if let outside { NSEvent.removeMonitor(outside) }
        outside = nil
        sticky = false
        let old = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { if !self.shown { old?.orderOut(nil) } }
    }

    func launch() {
        let app = picked.flatMap { apps.indices.contains($0) ? apps[$0] : nil }
        close()
        guard let app else { return }
        let c = NSWorkspace.OpenConfiguration()
        c.activates = true
        NSWorkspace.shared.openApplication(at: app.url, configuration: c)
    }

    /// The app in this direction, with the first at the top and the rest clockwise. The middle picks nothing.
    static func slot(_ dx: CGFloat, _ dy: CGFloat, of count: Int) -> Int? {
        guard count > 0, hypot(dx, dy) > 34 else { return nil }
        let turn = atan2(dx, dy) / (2 * .pi)
        return Int(((turn + 1) * CGFloat(count)).rounded()) % count
    }

    private var lastPointer = CGPoint.zero
    private func point() {
        let p = NSEvent.mouseLocation
        // The arrows keep their choice until the pointer moves.
        guard p != lastPointer else { return }
        lastPointer = p
        let new = Self.slot(p.x - center.x, p.y - center.y, of: apps.count)
        if new != picked { picked = new }
    }

    private func key(_ e: NSEvent) -> Bool {
        let n = apps.count
        switch e.keyCode {
        case 53: close()
        case 36, 76, 49: launch()
        case 124, 125, 48: picked = ((picked ?? -1) + 1) % n
        case 123, 126: picked = ((picked ?? n) + n - 1) % n
        default:
            guard let letter = e.charactersIgnoringModifiers?.lowercased().first, letter.isLetter || letter.isNumber else { return true }
            let from = (picked ?? -1) + 1
            if let next = (0..<n).map({ ($0 + from) % n }).first(where: { apps[$0].name.lowercased().first == letter }) { picked = next }
        }
        return true
    }

    // For `--check`.
    func pose(_ apps: [App], _ picked: Int?) { self.apps = apps; self.picked = picked; shown = true }
}

struct WheelView: View {
    @ObservedObject var wheel = Wheel.shared
    var body: some View {
        let n = max(wheel.apps.count, 1), icon: CGFloat = n > 10 ? 42 : 50
        ZStack {
            ZStack {
                Circle().fill(Color.black.opacity(0.84))
                Circle().strokeBorder(Color.white.opacity(0.13), lineWidth: 1)
                if let i = wheel.picked { Wedge(middle: Double(i) / Double(n), width: 1 / Double(n)).fill(Color.white.opacity(0.15)) }
                Circle().fill(Color.black).frame(width: 92, height: 92).overlay(Circle().strokeBorder(Color.white.opacity(0.13), lineWidth: 1))
            }
            .frame(width: 302, height: 302)
            .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
            ForEach(Array(wheel.apps.enumerated()), id: \.element.id) { i, app in
                let a = 2 * Double.pi * Double(i) / Double(n), r = wheel.shown ? Wheel.radius - 12 + 10 : 40
                VStack(spacing: 3) {
                    Image(nsImage: app.icon).resizable().frame(width: icon, height: icon)
                    Circle().fill(Color.white.opacity(app.running ? 0.75 : 0)).frame(width: 4, height: 4)
                }
                .scaleEffect(wheel.picked == i ? 1.2 : 1)
                .offset(x: sin(a) * r, y: -cos(a) * r + 3)
                .animation(.spring(response: 0.22, dampingFraction: 0.7), value: wheel.picked)
                .accessibilityLabel(app.name)
            }
            Text(wheel.picked.flatMap { wheel.apps.indices.contains($0) ? wheel.apps[$0].name : nil } ?? "")
                .font(.system(size: 13, weight: .semibold)).foregroundColor(.white).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
                .frame(width: 78)
        }
        .frame(width: Wheel.size, height: Wheel.size)
        .scaleEffect(wheel.shown ? 1 : 0.86)
        .opacity(wheel.shown ? 1 : 0)
        .animation(wheel.shown ? .spring(response: 0.24, dampingFraction: 0.78) : .easeOut(duration: 0.13), value: wheel.shown)
        .contentShape(Circle())
        .onTapGesture { wheel.picked == nil ? wheel.close() : wheel.launch() }
    }
}

struct Wedge: Shape {
    var middle: Double, width: Double   // In turns, clockwise from the top.
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), from = Angle(radians: 2 * .pi * (middle - width / 2 - 0.25)), to = Angle(radians: 2 * .pi * (middle + width / 2 - 0.25))
        var p = Path()
        p.addArc(center: c, radius: r.width / 2 - 1, startAngle: from, endAngle: to, clockwise: false)
        p.addArc(center: c, radius: 46, startAngle: to, endAngle: from, clockwise: true)
        p.closeSubpath()
        return p
    }
}
