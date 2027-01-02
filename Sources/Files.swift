import AppKit
import ImageIO
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// What the notch can do with files. Originals are never changed, and nothing is overwritten.
enum Files {
    enum Action: String, CaseIterable, Identifiable {
        case airdrop = "AirDrop", zip = "Zip", jpg = "JPG", pdf = "PDF"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .airdrop: return "dot.radiowaves.left.and.right"
            case .zip: return "doc.zipper"
            case .jpg: return "photo"
            case .pdf: return "doc.richtext"
            }
        }
        var help: String {
            switch self {
            case .airdrop: return "Send with AirDrop"
            case .zip: return "Make one zip"
            case .jpg: return "Save JPG copies of the pictures"
            case .pdf: return "Save the pictures and PDFs as one PDF"
            }
        }
    }
    struct Trouble: LocalizedError { var errorDescription: String?; init(_ words: String) { errorDescription = words } }

    static func kind(_ url: URL) -> UTType? { (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: url.pathExtension) }
    static func picture(_ url: URL) -> Bool { kind(url).map { $0.conforms(to: .image) && !$0.conforms(to: .svg) } ?? false }
    static func works(_ action: Action, _ urls: [URL]) -> Bool {
        switch action {
        case .airdrop, .zip: return !urls.isEmpty
        case .jpg: return urls.contains { picture($0) && kind($0) != .jpeg }
        case .pdf: return urls.contains(where: picture) || urls.filter { kind($0) == .pdf }.count > 1
        }
    }

    /// "a.jpg", or "a 2.jpg" when that's taken.
    static func free(_ folder: URL, _ stem: String, _ ext: String) -> URL {
        var url = folder.appendingPathComponent("\(stem).\(ext)"), n = 2
        while FileManager.default.fileExists(atPath: url.path) { url = folder.appendingPathComponent("\(stem) \(n).\(ext)"); n += 1 }
        return url
    }
    /// Beside the original, or in Downloads when that folder can't be written to.
    static func home(_ url: URL) -> URL {
        let folder = url.deletingLastPathComponent()
        return FileManager.default.isWritableFile(atPath: folder.path) ? folder : FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }
    private static func stem(_ url: URL) -> String { url.hasDirectoryPath ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent }

    /// Writes next to the target first, so a half-made file never shows up under its real name.
    private static func finish(_ target: URL, _ make: (URL) throws -> Void) throws -> URL {
        let part = target.deletingLastPathComponent().appendingPathComponent(".pip-\(UUID().uuidString).\(target.pathExtension)")
        defer { try? FileManager.default.removeItem(at: part) }
        try make(part)
        try FileManager.default.moveItem(at: part, to: target)
        return target
    }

    static func jpg(_ url: URL) throws -> URL {
        try finish(free(home(url), stem(url), "jpg")) { part in
            guard let data = jpeg(url, 0) else { throw Trouble("Couldn't read \(url.lastPathComponent)") }
            try data.write(to: part)
        }
    }

    /// Full size when `most` is 0. Turned the right way up, on white where it was see-through, and without the place it was taken.
    static func jpeg(_ url: URL, _ most: Int) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let long = max(info[kCGImagePropertyPixelWidth] as? Int ?? 0, info[kCGImagePropertyPixelHeight] as? Int ?? 0)
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: most > 0 ? min(most, max(long, 1)) : max(long, 1)] as [CFString: Any]
        guard var image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        if ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) {
            guard let c = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); c.fill(all); c.draw(image, in: all)
            guard let flat = c.makeImage() else { return nil }
            image = flat
        }
        let out = NSMutableData()
        guard let to = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        var keep: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        if let exif = info[kCGImagePropertyExifDictionary] as? [CFString: Any], let taken = exif[kCGImagePropertyExifDateTimeOriginal] { keep[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifDateTimeOriginal: taken] }
        CGImageDestinationAddImage(to, image, keep as CFDictionary)
        return CGImageDestinationFinalize(to) ? out as Data : nil
    }

    /// Pictures and PDFs in the order they're held, as one file.
    static func pdf(_ urls: [URL]) throws -> URL {
        let usable = urls.filter { picture($0) || kind($0) == .pdf }
        guard let first = usable.first else { throw Trouble("Only pictures and PDFs can be made into a PDF") }
        let all = PDFDocument()
        for url in usable {
            try autoreleasepool {
                if kind(url) == .pdf {
                    guard let doc = PDFDocument(url: url), !doc.isLocked else { throw Trouble("Couldn't open \(url.lastPathComponent)") }
                    for i in 0..<doc.pageCount { if let page = doc.page(at: i)?.copy() as? PDFPage { all.insert(page, at: all.pageCount) } }
                } else {
                    guard let data = jpeg(url, 2600), let provider = CGDataProvider(data: data as CFData),
                          let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { throw Trouble("Couldn't read \(url.lastPathComponent)") }
                    // As tall as a sheet of paper, in the picture's own shape.
                    let scale = 792 / CGFloat(max(image.width, image.height))
                    var box = CGRect(x: 0, y: 0, width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                    let out = NSMutableData()
                    guard let to = CGDataConsumer(data: out), let c = CGContext(consumer: to, mediaBox: &box, nil) else { throw Trouble("Couldn't make the PDF") }
                    c.beginPDFPage(nil); c.draw(image, in: box); c.endPDFPage(); c.closePDF()
                    if let page = PDFDocument(data: out as Data)?.page(at: 0)?.copy() as? PDFPage { all.insert(page, at: all.pageCount) }
                }
            }
        }
        let name = usable.count == 1 ? stem(first) : "\(stem(first)) and \(usable.count - 1) more"
        return try finish(free(home(first), name, "pdf")) { if !all.write(to: $0) { throw Trouble("Couldn't save the PDF") } }
    }

    static func zip(_ urls: [URL]) throws -> URL {
        guard let first = urls.first else { throw Trouble("Nothing to zip") }
        let manager = FileManager.default, stage = manager.temporaryDirectory.appendingPathComponent("pip-zip-\(UUID().uuidString)")
        try manager.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: stage) }
        for url in urls {
            let ext = url.hasDirectoryPath ? "" : url.pathExtension
            try manager.copyItem(at: url, to: ext.isEmpty ? { var u = stage.appendingPathComponent(url.lastPathComponent), n = 2
                while manager.fileExists(atPath: u.path) { u = stage.appendingPathComponent("\(url.lastPathComponent) \(n)"); n += 1 }; return u }() : free(stage, stem(url), ext))
        }
        return try finish(free(home(first), urls.count == 1 ? stem(first) : "\(stem(first)) and \(urls.count - 1) more", "zip")) { part in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-c", "-k", "--norsrc", "--noextattr", "--noacl", stage.path, part.path]
            p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw Trouble("Couldn't make the zip") }
        }
    }
}

/// Runs an action on the held files and keeps what it made.
final class Workbench: ObservableObject {
    static let shared = Workbench()
    @Published private(set) var busy = false
    @Published var said: String?
    @Published private(set) var made: [URL] = []
    @Published var picked: Set<UUID> = []

    /// The ones clicked, or all of them.
    var chosen: [URL] { Island.shared.shelf.filter { picked.isEmpty || picked.contains($0.id) }.compactMap(\.url) }

    func reset() { said = nil; made = []; picked = [] }

    func run(_ action: Files.Action) {
        let urls = chosen
        guard !busy, Files.works(action, urls) else { return }
        said = nil; made = []
        if action == .airdrop {
            guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else { said = "AirDrop isn't available right now"; return }
            NSApp.activate(ignoringOtherApps: true)
            service.perform(withItems: urls)
            return
        }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            var new: [URL] = [], trouble: String?
            do {
                switch action {
                case .zip: new = [try Files.zip(urls)]
                case .pdf: new = [try Files.pdf(urls)]
                default:
                    for url in urls where Files.picture(url) && Files.kind(url) != .jpeg {
                        do { new.append(try autoreleasepool { try Files.jpg(url) }) } catch { trouble = error.localizedDescription }
                    }
                }
            } catch { trouble = error.localizedDescription }
            DispatchQueue.main.async {
                self.busy = false
                self.made = new
                new.forEach(Island.shared.hold)
                // What was made is picked next, ready to send or drag out.
                if !new.isEmpty { self.picked = Set(Island.shared.shelf.filter { item in item.url.map { u in new.contains { $0.standardizedFileURL == u.standardizedFileURL } } ?? false }.map(\.id)) }
                let words = new.isEmpty ? nil : new.count == 1 ? "Saved \(new[0].lastPathComponent)" : "Saved \(new.count) JPGs"
                self.said = [words, trouble].compactMap { $0 }.joined(separator: ". ")
                if !Island.shared.open, let said = self.said { Island.shared.say(trouble == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", said, for: 4) }
            }
        }
    }
}

/// The notch's page of held files.
struct ShelfView: View {
    @ObservedObject var island = Island.shared
    @ObservedObject var bench = Workbench.shared
    var still = false   // Scroll views don't draw in `--check`.

    var body: some View {
        if island.shelf.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down").font(.system(size: 24))
                Text("Drop files here to send, zip or convert them").font(.system(size: 12))
            }
            .foregroundColor(.white.opacity(0.75))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(island.targeted ? 0.8 : 0.25), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
        } else {
            VStack(spacing: 8) {
                Group { if still { items } else { ScrollView(.horizontal, showsIndicators: false) { items } } }.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    ForEach(Files.Action.allCases) { action in
                        let works = Files.works(action, bench.chosen) && !bench.busy
                        Button { bench.run(action) } label: {
                            HStack(spacing: 5) { Image(systemName: action.icon).font(.system(size: 11)); Text(action.rawValue) }
                                .font(.system(size: 12, weight: .medium)).padding(.horizontal, 11).frame(height: 27).background(Capsule().fill(Color.white.opacity(0.16)))
                        }
                        .buttonStyle(Press()).disabled(!works).opacity(works ? 1 : 0.4).help(action.help).accessibilityLabel(action.help)
                    }
                    Spacer(minLength: 0)
                    if bench.busy { ProgressView().controlSize(.small).scaleEffect(0.7) }
                    Button { island.shelf = []; bench.reset() } label: { Text("Clear").font(.system(size: 12, weight: .medium)).foregroundColor(.white.opacity(0.85)).padding(.horizontal, 6).frame(height: 27) }
                        .buttonStyle(Press()).help("Lets go of these. The files stay where they are.")
                }
                HStack(spacing: 8) {
                    Text(bench.busy ? "Working on it" : bench.said ?? (bench.picked.isEmpty ? "Uses all of them. Click files to pick just some." : "Using \(bench.picked.count) of \(island.shelf.count)"))
                        .lineLimit(1).truncationMode(.middle).foregroundColor(.white.opacity(0.75))
                    Spacer(minLength: 0)
                    if !bench.made.isEmpty { Button { NSWorkspace.shared.activateFileViewerSelecting(bench.made) } label: { Text("Show in Finder").foregroundColor(.white.opacity(0.9)) }.buttonStyle(Press()) }
                }
                .font(.system(size: 11)).frame(height: 14)
            }
        }
    }

    private var items: some View {
        HStack(spacing: 6) {
            ForEach(island.shelf) { item in
                let on = bench.picked.contains(item.id)
                VStack(spacing: 3) {
                    Image(nsImage: item.icon).resizable().frame(width: 46, height: 46)
                    Text(item.name).font(.system(size: 10)).lineLimit(1).truncationMode(.middle)
                }
                .padding(.horizontal, 4).frame(width: 80, height: 70)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(on ? 0.2 : 0)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(on ? 0.55 : 0)))
                .contentShape(Rectangle())
                .onDrag { item.url.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider() }
                .onTapGesture(count: 2) { if let url = item.url { NSWorkspace.shared.open(url) } }
                .onTapGesture { bench.said = nil; if on { bench.picked.remove(item.id) } else { bench.picked.insert(item.id) } }
                .help(item.name).accessibilityLabel(item.name).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}
