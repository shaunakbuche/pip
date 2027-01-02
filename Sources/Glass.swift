import AppKit
import SwiftUI

/// Apple's Liquid Glass. It's looked up by name so Pip still builds with older tools and runs on macOS 13 to 15, where the notch stays black.
struct Glass: NSViewRepresentable {
    private static let type = NSClassFromString("NSGlassEffectView") as? NSView.Type
    static var ready: Bool { type != nil }
    var round: CGFloat

    func makeNSView(context: Context) -> NSView {
        guard let type = Self.type else { return NSView() }
        let view = type.init(frame: .zero)
        if view.responds(to: Selector(("setStyle:"))) { view.setValue(1, forKey: "style") }   // The clear one, which bends light at its edges.
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {
        if view.responds(to: Selector(("setCornerRadius:"))) { view.setValue(round, forKey: "cornerRadius") }
    }
}

/// Black where it meets the real notch, then clearing to glass. The top runs off the screen so only the bottom corners show.
struct GlassBack: View {
    let size: CGSize, round: CGFloat, notch: CGFloat
    private let over: CGFloat = 40

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: round, style: .continuous), tall = size.height + over
        ZStack {
            Glass(round: round)
            shape.fill(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: (over + notch * 0.6) / tall),
                                              .init(color: .black.opacity(0.56), location: min(0.96, (over + notch + 34) / tall)), .init(color: .black.opacity(0.5), location: 1)],
                                      startPoint: .top, endPoint: .bottom))
            shape.strokeBorder(LinearGradient(stops: [.init(color: .clear, location: (over + notch * 0.6) / tall), .init(color: .white.opacity(0.16), location: 0.7), .init(color: .white.opacity(0.42), location: 1)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .frame(width: size.width, height: tall)
        .offset(y: -over)
        .frame(width: size.width, height: size.height, alignment: .top)
    }
}
