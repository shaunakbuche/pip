import AppKit
import SwiftUI

/// A way to split the screen: columns from left to right, each cut into equal rows.
struct Layout: Codable, Identifiable, Equatable {
    struct Column: Codable, Equatable { var width: Double, rows: Int }
    var id = UUID()
    var columns: [Column]
    init(_ columns: (Double, Int)...) { self.columns = columns.map { Column(width: $0.0, rows: $0.1) } }

    init(copying other: Layout) { columns = other.columns }

    static let limit = 6
    static let first: [Layout] = [.init((1, 1), (1, 1)), .init((2, 1), (1, 1)), .init((1, 1), (2, 1)), .init((1, 1), (1, 1), (1, 1)), .init((1, 1), (1, 2))]
    static let more: [(String, Layout)] = [
        ("Halves", .init((1, 1), (1, 1))), ("Wide left", .init((2, 1), (1, 1))), ("Wide right", .init((1, 1), (2, 1))), ("Thirds", .init((1, 1), (1, 1), (1, 1))),
        ("Half and two quarters", .init((1, 1), (1, 2))), ("Quarters", .init((1, 2), (1, 2))), ("Wide middle", .init((1, 1), (2, 1), (1, 1))), ("Top and bottom", .init((1, 2))), ("Whole screen", .init((1, 1))),
    ]

    /// Every zone as a share of the screen, measured from the top left.
    var zones: [CGRect] {
        let total = columns.reduce(0) { $0 + $1.width }
        var x = 0.0, all: [CGRect] = []
        for column in columns where total > 0 {
            let w = column.width / total, h = 1 / Double(max(1, column.rows))
            for row in 0..<max(1, column.rows) { all.append(CGRect(x: x, y: Double(row) * h, width: w, height: h)) }
            x += w
        }
        return all
    }
    func zone(at p: CGPoint) -> Int? { zones.firstIndex { $0.contains(p) } }

    /// A zone on a real screen, in AppKit's coordinates, with edges that meet exactly.
    static func place(_ zone: CGRect, in area: CGRect) -> CGRect {
        let left = (area.minX + zone.minX * area.width).rounded(), right = (area.minX + zone.maxX * area.width).rounded()
        let top = (area.maxY - zone.minY * area.height).rounded(), bottom = (area.maxY - zone.maxY * area.height).rounded()
        return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }
}

/// Drag a window up to the notch and layouts drop down. Let go over a part of one and the window goes there.
final class Zones: ObservableObject {
    static let shared = Zones()
    struct Pick: Equatable { var layout: Int, zone: Int }
    static let tile = CGSize(width: 84, height: 54), space: CGFloat = 10, edge: CGFloat = 16

    @Published private(set) var shown = false
    @Published private(set) var pick: Pick?
    @Published private(set) var notch = CGSize(width: 180, height: 26)
    @Published private(set) var ghost: CGRect?   // Inside the ghost's window, from its top left.
    private var panel: GlassPanel?, shade: GlassPanel?
    private var screen: NSScreen?
    private var armed = false
    private var waiting: DispatchWorkItem?

    static func size(_ count: Int, _ notch: CGSize) -> CGSize {
        CGSize(width: max(notch.width + 40, CGFloat(count) * (tile.width + space) - space + 2 * edge), height: notch.height + 10 + tile.height + edge)
    }
    static func rect(_ count: Int, _ notch: CGSize, in frame: CGRect) -> CGRect {
        let size = size(count, notch)
        return CGRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height, width: size.width, height: size.height)
    }
    static func pick(_ p: CGPoint, _ layouts: [Layout], _ rect: CGRect) -> Pick? {
        let wide = CGFloat(layouts.count) * (tile.width + space) - space, left = rect.midX - wide / 2
        for (i, layout) in layouts.enumerated() {
            let box = CGRect(x: left + CGFloat(i) * (tile.width + space), y: rect.minY + edge, width: tile.width, height: tile.height)
            guard box.contains(p), let zone = layout.zone(at: CGPoint(x: (p.x - box.minX) / box.width, y: (box.maxY - p.y) / box.height)) else { continue }
            return Pick(layout: i, zone: zone)
        }
        return nil
    }

    func begin() { armed = false; hide() }

    /// `moving` says whether a window is really being dragged. It's only asked near the notch, because it takes a little time.
    func drag(_ p: CGPoint, moving: () -> Bool) {
        let layouts = Settings.shared.layouts
        guard !layouts.isEmpty, let screen = NSScreen.screens.first(where: { $0.frame.contains(p) }) else { return }
        let rect = Self.rect(layouts.count, screen.notch, in: screen.frame)
        if shown {
            guard screen == self.screen, rect.insetBy(dx: -36, dy: -30).contains(p) else { hide(); armed = true; return }
            choose(Self.pick(p, layouts, rect), layouts, screen)
            return
        }
        let door = CGRect(x: rect.minX - 20, y: screen.frame.maxY - 82, width: rect.width + 40, height: 83)
        // A window whose title bar is already up here has to come down a little first, so moving it sideways doesn't bring this up.
        guard door.contains(p) else { armed = true; waiting?.cancel(); waiting = nil; return }
        guard armed, waiting == nil, moving() else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.waiting = nil
            if door.contains(NSEvent.mouseLocation), NSEvent.pressedMouseButtons & 1 == 1 { self.show(screen, rect) }
        }
        waiting = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    /// Where the window should go, if it was let go over a zone.
    func drop() -> CGRect? {
        defer { hide() }
        guard shown, let pick, let screen, Settings.shared.layouts.indices.contains(pick.layout) else { return nil }
        let zones = Settings.shared.layouts[pick.layout].zones
        return zones.indices.contains(pick.zone) ? Layout.place(zones[pick.zone], in: screen.visibleFrame) : nil
    }

    private func choose(_ new: Pick?, _ layouts: [Layout], _ screen: NSScreen) {
        guard new != pick else { return }
        pick = new
        ghost = new.map { pick in
            let r = Layout.place(layouts[pick.layout].zones[pick.zone], in: screen.visibleFrame)
            return CGRect(x: r.minX - screen.frame.minX, y: screen.frame.maxY - r.maxY, width: r.width, height: r.height)
        }
    }

    private func show(_ screen: NSScreen, _ rect: CGRect) {
        let space: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        if panel == nil {
            let top = GlassPanel(frame: rect, level: .init(Int(CGWindowLevelForKey(.mainMenuWindow)) + 4), behavior: space)
            top.ignoresMouseEvents = true
            top.contentView = NSHostingView(rootView: ZonesView())
            let under = GlassPanel(frame: screen.frame, level: .floating, behavior: space)
            under.ignoresMouseEvents = true
            under.contentView = NSHostingView(rootView: GhostView())
            panel = top; shade = under
        }
        self.screen = screen
        notch = screen.notch
        pick = nil
        ghost = nil
        panel?.setFrame(rect.insetBy(dx: -24, dy: 0).union(rect.offsetBy(dx: 0, dy: -24)), display: true)
        shade?.setFrame(screen.frame, display: true)
        shade?.orderFrontRegardless()
        panel?.orderFrontRegardless()
        DispatchQueue.main.async { self.shown = true }
    }

    private func hide() {
        waiting?.cancel(); waiting = nil
        guard shown else { return }
        shown = false; pick = nil; ghost = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, !self.shown else { return }
            self.panel?.orderOut(nil); self.shade?.orderOut(nil)
        }
    }

    func demo(_ pick: Pick) {   // For `--tour`.
        guard let screen = NSScreen.home else { return }
        let layouts = Settings.shared.layouts
        show(screen, Self.rect(layouts.count, screen.notch, in: screen.frame))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if layouts.indices.contains(pick.layout), layouts[pick.layout].zones.indices.contains(pick.zone) { self.choose(pick, layouts, screen) } }
    }
    func pose(_ pick: Pick?) { shown = pick != nil; self.pick = pick }   // For `--check`.
}

/// A small drawing of a layout.
struct LayoutPicture: View {
    let layout: Layout
    var size = Zones.tile, picked: Int?
    var ink = Color.white

    var body: some View {
        let gap: CGFloat = size.width > 50 ? 3 : 1.5
        ZStack(alignment: .topLeading) {
            ForEach(Array(layout.zones.enumerated()), id: \.offset) { i, zone in
                RoundedRectangle(cornerRadius: size.width > 50 ? 6 : 2.5, style: .continuous)
                    .fill(ink.opacity(picked == i ? 0.95 : 0.26))
                    .frame(width: max(1, zone.width * size.width - gap), height: max(1, zone.height * size.height - gap))
                    .offset(x: zone.minX * size.width + gap / 2, y: zone.minY * size.height + gap / 2)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

struct ZonesView: View {
    @ObservedObject var zones = Zones.shared
    @ObservedObject var settings = Settings.shared
    var still = false

    var body: some View {
        let full = Zones.size(settings.layouts.count, zones.notch), size = zones.shown ? full : zones.notch
        ZStack(alignment: .top) {
            if settings.glass, Glass.ready, !still { GlassBack(size: size, round: zones.shown ? 24 : 10, notch: zones.notch.height) }
            else { NotchShape(flare: zones.shown ? 9 : 0, round: zones.shown ? 24 : 10).fill(Color.black) }
            HStack(spacing: Zones.space) {
                ForEach(Array(settings.layouts.enumerated()), id: \.element.id) { i, layout in
                    LayoutPicture(layout: layout, picked: zones.pick?.layout == i ? zones.pick?.zone : nil)
                }
            }
            .padding(.top, zones.notch.height + 10)
            .frame(width: full.width)
            .frame(width: size.width, height: size.height, alignment: .top).clipped()
            .opacity(zones.shown ? 1 : 0)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(zones.shown ? 1 : 0)
        .animation(still ? nil : .spring(response: 0.28, dampingFraction: 0.86), value: zones.shown)
        .animation(still ? nil : .easeOut(duration: 0.1), value: zones.pick)
        .environment(\.colorScheme, .dark)
    }
}

/// Shows where the window will land.
struct GhostView: View {
    @ObservedObject var zones = Zones.shared
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let r = zones.ghost {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.2))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.65), lineWidth: 2))
                    .shadow(color: .black.opacity(0.35), radius: 14)
                    .frame(width: max(0, r.width - 12), height: max(0, r.height - 12)).offset(x: r.minX + 6, y: r.minY + 6)
                    .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.9), value: zones.ghost)
    }
}
