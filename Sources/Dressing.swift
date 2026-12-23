import AppKit
import Combine

/// Draws the brass plaque under the frame.
final class Dressing {
    static let shared = Dressing()
    static let size = CGSize(width: 2940, height: 1912)
    private var bag = Set<AnyCancellable>()
    private var drawn = ""

    func start() {
        let s = Settings.shared
        Publishers.MergeMany(s.$plaque.map { _ in }.eraseToAnyPublisher(),
                             s.$untilName.map { _ in }.eraseToAnyPublisher(), s.$untilDate.map { _ in }.eraseToAnyPublisher(),
                             Music.shared.$track.map { $0?.title }.removeDuplicates().map { _ in }.eraseToAnyPublisher())
            .debounce(for: .seconds(0.4), scheduler: RunLoop.main).sink { [weak self] in self?.update() }.store(in: &bag)
    }

    /// Draws again only when the words change.
    func update() {
        let s = Settings.shared, words = Self.words(s.plaque, Painting.shared.name, Music.shared.track, s.untilName, s.untilDate, Date())
        let key = "\(words)"
        guard s.wallpaper, key != drawn else { return }
        drawn = key
        DispatchQueue.global(qos: .userInitiated).async {
            let texture = words.isEmpty ? nil : Self.picture(words).flatMap(Painting.shared.texture(of:))
            DispatchQueue.main.async {
                guard self.drawn == key else { return }
                Painting.shared.dressing = texture
                Wallpaper.shared.refresh()
            }
        }
    }

    /// One or two lines, or none.
    static func words(_ mode: String, _ scene: String, _ track: Music.Track?, _ name: String, _ date: Date, _ now: Date) -> [String] {
        if mode == "off" { return [] }
        if mode == "countdown", !name.trimmingCharacters(in: .whitespaces).isEmpty {
            let c = Calendar.current, days = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: date)).day ?? -1
            if days == 0 { return ["\(name) is today"] }
            if days > 0 { return ["\(days) \(days == 1 ? "day" : "days") until \(name)"] }
        }
        switch scene {
        case "album": return track.map { [$0.title, $0.artist].filter { !$0.isEmpty } } ?? []
        case "dawn": return ["Impression, Sunrise", "Claude Monet, 1872"]
        case "day": return ["Breezing Up", "Winslow Homer, 1876"]
        case "sunset": return ["The Fighting Temeraire", "J. M. W. Turner, 1839"]
        default: return ["Fishermen at Sea", "J. M. W. Turner, 1796"]
        }
    }

    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state ^ (state >> 29) }
    }

    static func picture(_ words: [String]) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.translateBy(x: 0, y: size.height)
        c.scaleBy(x: 1, y: -1)   // From the top left, like the wall.
        if !words.isEmpty { plaque(c, words) }
        return c.makeImage()
    }

    private static func plaque(_ c: CGContext, _ words: [String]) {
        func set(_ text: String, _ size: Double, _ spacing: Double, _ color: NSColor) -> CTLine {
            let font = NSFont(name: "Baskerville-SemiBold", size: size) ?? .systemFont(ofSize: size, weight: .semibold)
            let short = text.count > 46 ? text.prefix(45).trimmingCharacters(in: .whitespaces) + "…" : text
            return CTLineCreateWithAttributedString(NSAttributedString(string: short, attributes: [.font: font, .kern: spacing, .foregroundColor: color]))
        }
        let sizes = words.count > 1 ? [31.0, 22.0] : [33.0]
        let wide = zip(words, sizes).map { CTLineGetTypographicBounds(set($0, $1, 1.2, .black), nil, nil, nil) }.max() ?? 0
        let w = max(380, wide + 130), h = words.count > 1 ? 104.0 : 80.0
        let plate = CGRect(x: 1470 - w / 2, y: 1540 - h / 2, width: w, height: h)
        let shape = CGPath(roundedRect: plate, cornerWidth: 6, cornerHeight: 6, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 5, height: -13), blur: 20, color: CGColor(gray: 0, alpha: 0.95))
        c.addPath(shape); c.setFillColor(CGColor(red: 0.3, green: 0.22, blue: 0.11, alpha: 1)); c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(shape); c.clip()
        let brass = [CGColor(red: 0.54, green: 0.42, blue: 0.235, alpha: 1), CGColor(red: 0.40, green: 0.30, blue: 0.155, alpha: 1),
                     CGColor(red: 0.47, green: 0.36, blue: 0.19, alpha: 1), CGColor(red: 0.27, green: 0.195, blue: 0.10, alpha: 1)]
        if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: brass as CFArray, locations: [0, 0.4, 0.58, 1]) {
            c.drawLinearGradient(g, start: CGPoint(x: plate.minX, y: plate.minY), end: CGPoint(x: plate.minX + w * 0.25, y: plate.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // Brushed grain and old spots.
        var dice = Dice(state: 41)
        for _ in 0..<520 {
            let x = Double.random(in: plate.minX...plate.maxX, using: &dice), y = Double.random(in: plate.minY...plate.maxY, using: &dice)
            c.setFillColor(CGColor(gray: Bool.random(using: &dice) ? 1 : 0, alpha: Double.random(in: 0.015...0.06, using: &dice)))
            c.fill(CGRect(x: x, y: y, width: Double.random(in: 10...110, using: &dice), height: 1))
        }
        for _ in 0..<46 {
            let r = Double.random(in: 1...4.5, using: &dice)
            c.setFillColor(CGColor(red: 0.08, green: 0.055, blue: 0.02, alpha: Double.random(in: 0.08...0.3, using: &dice)))
            c.fillEllipse(in: CGRect(x: Double.random(in: plate.minX...plate.maxX, using: &dice), y: Double.random(in: plate.minY...plate.maxY, using: &dice), width: r, height: r))
        }
        c.setLineWidth(3)
        c.setStrokeColor(CGColor(red: 0.86, green: 0.72, blue: 0.46, alpha: 0.55)); c.stroke(plate.offsetBy(dx: 1.5, dy: 1.5).insetBy(dx: -1, dy: -1))
        c.setStrokeColor(CGColor(red: 0.06, green: 0.04, blue: 0.02, alpha: 0.6)); c.stroke(plate.offsetBy(dx: -1.5, dy: -1.5).insetBy(dx: -1, dy: -1))
        c.restoreGState()
        for x in [plate.minX + 26, plate.maxX - 26] {
            let r = CGRect(x: x - 7, y: 1540 - 7, width: 14, height: 14)
            c.setFillColor(CGColor(red: 0.17, green: 0.12, blue: 0.055, alpha: 1)); c.fillEllipse(in: r.insetBy(dx: -1.5, dy: -1.5))
            c.setFillColor(CGColor(red: 0.56, green: 0.44, blue: 0.25, alpha: 1)); c.fillEllipse(in: r)
            c.setStrokeColor(CGColor(red: 0.12, green: 0.08, blue: 0.03, alpha: 1)); c.setLineWidth(2)
            c.move(to: CGPoint(x: x - 4.5, y: 1540 + 3)); c.addLine(to: CGPoint(x: x + 4.5, y: 1540 - 3)); c.strokePath()
        }
        var y = words.count > 1 ? 1534.0 : 1551.0
        for (text, size) in zip(words, sizes) {
            for (color, drop) in [(NSColor(srgbRed: 0.88, green: 0.75, blue: 0.5, alpha: 0.5), 1.8), (NSColor(srgbRed: 0.065, green: 0.04, blue: 0.015, alpha: 1), 0)] {
                let line = set(text, size, 1.2, color)
                c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
                c.textPosition = CGPoint(x: 1470 - CTLineGetTypographicBounds(line, nil, nil, nil) / 2, y: y + drop)
                CTLineDraw(line, c)
            }
            y += 33
        }
    }
}

/// Where tonight's moon is in its month: 0 new, 0.25 first quarter, 0.5 full.
enum Moon {
    static func phase(_ now: Date) -> Double {
        let days = now.timeIntervalSince1970 / 86400 - 10962.76   // Since the new moon of 6 January 2000.
        let turns = days / 29.530588853
        return turns - turns.rounded(.down)
    }
}
