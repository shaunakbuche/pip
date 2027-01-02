import AppKit
import ApplicationServices

/// Watches windows being dragged, for the layouts by the notch and for throwing.
/// Flick a window while dragging it and it glides on: left or right for half the screen, up for all of it, a corner for a quarter.
final class Throw {
    static let shared = Throw()
    private struct Held { var window: CGWindowID, pid: pid_t, frame: CGRect, moved = false }
    private var held: Held?
    private var trail: [(t: Double, p: CGPoint)] = []
    private var monitors: [Any] = []
    private var asked = false
    private let queue = DispatchQueue(label: "pip.throw", qos: .userInteractive)

    func start() {
        guard monitors.isEmpty else { return }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp], handler: { [weak self] in self?.mouse($0) }) { monitors.append(m) }
    }
    func stop() { monitors.forEach(NSEvent.removeMonitor); monitors = []; held = nil; Zones.shared.begin() }

    private func mouse(_ e: NSEvent) {
        let p = NSEvent.mouseLocation
        switch e.type {
        case .leftMouseDown:
            trail = []
            held = Self.window(at: p)
            Zones.shared.begin()
        case .leftMouseDragged:
            guard held != nil else { return }
            trail.append((e.timestamp, p))
            trail.removeAll { e.timestamp - $0.t > 0.09 }
            if Settings.shared.zoning { Zones.shared.drag(p) { self.moving() } }
        default:
            guard let h = held else { return }
            held = nil
            if let target = Zones.shared.drop() {
                if let now = Self.frame(of: h.window), allowed("Allow Pip under Accessibility to place windows") { glide(h.pid, from: now, to: Self.flip(target)) }
                return
            }
            guard Settings.shared.throwing, let first = trail.first, let last = trail.last, last.t - first.t > 0.015, e.timestamp - last.t < 0.06,
                  let now = Self.frame(of: h.window), now.size == h.frame.size, hypot(now.minX - h.frame.minX, now.minY - h.frame.minY) > 12,
                  let screen = NSScreen.screens.first(where: { $0.frame.contains(p) }) else { return }
            // At the very edge macOS does its own tiling.
            guard screen.frame.insetBy(dx: 3, dy: 3).contains(p) else { return }
            let dt = last.t - first.t, speed = CGVector(dx: (last.p.x - first.p.x) / dt, dy: (last.p.y - first.p.y) / dt)
            guard let target = Self.landing(speed, in: screen.visibleFrame) else { return }
            guard allowed("Allow Pip under Accessibility to throw windows") else { return }
            glide(h.pid, from: now, to: Self.flip(target))
        }
    }

    private func allowed(_ request: String) -> Bool {
        if AXIsProcessTrusted() { return true }
        Island.shared.say("hand.draw.fill", request, for: 6)
        if !asked { asked = true; AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary) }
        return false
    }

    /// Whether the held window itself is following the pointer, and not a selection or a file inside it.
    private func moving() -> Bool {
        guard let h = held else { return false }
        if h.moved { return true }
        guard let now = Self.frame(of: h.window), now.size == h.frame.size, hypot(now.minX - h.frame.minX, now.minY - h.frame.minY) > 12 else { return false }
        held?.moved = true
        return true
    }

    /// Where a window flying this fast (points a second, up is positive) comes to rest.
    static func landing(_ v: CGVector, in area: CGRect) -> CGRect? {
        let speed = hypot(v.dx, v.dy)
        guard speed > 1300 else { return nil }
        let x = v.dx / speed, y = v.dy / speed, w = area.width / 2, h = area.height / 2
        if abs(x) > 0.86 { return CGRect(x: x < 0 ? area.minX : area.minX + w, y: area.minY, width: w, height: area.height) }
        if y > 0.86 { return area }
        if y < -0.86 { return nil }
        return CGRect(x: x < 0 ? area.minX : area.minX + w, y: y > 0 ? area.minY + h : area.minY, width: w, height: h)
    }

    /// Between AppKit's bottom-left and the window server's top-left.
    static func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - r.maxY, width: r.width, height: r.height) }

    private static func window(at p: CGPoint) -> Held? {
        let spot = flip(CGRect(x: p.x, y: p.y, width: 0, height: 0)).origin
        for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [] {
            guard w[kCGWindowLayer as String] as? Int == 0, let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b), f.contains(spot),
                  let id = w[kCGWindowNumber as String] as? CGWindowID, let pid = w[kCGWindowOwnerPID as String] as? pid_t else { continue }
            return Held(window: id, pid: pid, frame: f)
        }
        return nil
    }

    private static func frame(of id: CGWindowID) -> CGRect? {
        ((CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first?[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    private func glide(_ pid: pid_t, from: CGRect, to: CGRect) {
        queue.async {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.3)
            var all: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &all) == .success, let windows = all as? [AXUIElement],
                  let window = windows.first(where: { Self.read($0).map { abs($0.minX - from.minX) < 4 && abs($0.minY - from.minY) < 4 } ?? false }) else { return }
            let began = CACurrentMediaTime(), length = 0.28
            while true {
                let t = min(1, (CACurrentMediaTime() - began) / length), k = 1 - pow(1 - t, 3)
                Self.put(window, CGRect(x: from.minX + (to.minX - from.minX) * k, y: from.minY + (to.minY - from.minY) * k,
                                        width: from.width + (to.width - from.width) * k, height: from.height + (to.height - from.height) * k))
                if t >= 1 { break }
                usleep(8000)
            }
            // Some windows won't shrink that far. Keep those against their edge.
            Self.put(window, to)
            if let got = Self.read(window), got.width > to.width + 2, to.minX > from.minX || to.minX > 0 {
                Self.put(window, CGRect(origin: CGPoint(x: max(0, to.maxX - got.width), y: to.minY), size: got.size))
            }
        }
    }

    private static func read(_ w: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?, origin = CGPoint.zero, size = CGSize.zero
        guard AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &p) == .success, AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &s) == .success,
              let p, let s, AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private static func put(_ w: AXUIElement, _ r: CGRect) {
        var origin = r.origin, size = r.size
        if let v = AXValueCreate(.cgPoint, &origin) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) }
        if let v = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, v) }
    }
}
