import AppKit
import EventKit
import ImageIO
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Draws every state to PNGs and tests the logic, without opening a window or making a sound.
@MainActor func check(_ folder: String) {
    let lid = Lid()
    print("lid turns", [100, 95, 90, 84, 60, 30, 5, 30, 60, 100, 102, 99, 103].map { lid.turn(Double($0)) })
    for (i, shown) in [0, 0.12, 0.25, 0.4, 0.55, 0.7, 0.85, 0.97, 1].enumerated() {
        if let image = Painting.shared.still(shown) { savePNG(image, folder + "/opening-\(i).png") } else { print("FAIL painting"); break }
    }
    if let image = Painting.shared.still(1, 2940, 1912) { savePNG(image, folder + "/wall.png") }
    // Every picture and both kinds of weather.
    func turn(_ name: String, _ art: NSImage? = nil) {
        Painting.shared.swap(name, art)
    }
    for (name, kind) in [("dawn", Sky.Fall.none), ("day", .rain), ("sunset", .none), ("night", .snow), ("night", .rain)] {
        turn(name)
        Painting.shared.air = (kind, 0.8)
        if let image = Painting.shared.still(1, 2940, 1912) { savePNG(image, folder + "/pic-\(name)-\(kind).png") }
        if name != "night", let image = Painting.shared.still(0.4) { savePNG(image, folder + "/half-\(name).png") }
    }
    Painting.shared.air = (.none, 0)
    if let art = option("--art").flatMap(NSImage.init(contentsOfFile:)) {
        turn("album", art)
        if let image = Painting.shared.still(1) { savePNG(image, folder + "/pic-album.png") }
        if let image = Painting.shared.still(0.4) { savePNG(image, folder + "/half-album.png") }
    }
    // The whole desktop moving, with a stand-in picture instead of the real screen.
    if let image = option("--desktop").flatMap(NSImage.init(contentsOfFile:))?.cgImage(forProposedRect: nil, context: nil, hints: nil), let desktop = Painting.shared.texture(of: image) {
        for shown in [0.3, 0.7, 1] { if let image = Painting.shared.still(shown, desktop: desktop) { savePNG(image, folder + "/desktop-\(Int(shown * 100)).png") } }
    }
    print("name", Painting.shared.name)

    // The day, the weather, the words and the calls.
    let midnight = Calendar.current.startOfDay(for: Date()), rise = midnight.addingTimeInterval(7.3 * 3600), set = midnight.addingTimeInterval(16.55 * 3600)
    print("phases", [1, 6.5, 6.8, 9, 9.5, 12, 15.2, 15.5, 17, 17.5, 23].map { "\($0) " + Sky.phase(midnight.addingTimeInterval($0 * 3600), rise, set) })
    print("weather", [0, 3, 61, 65, 73, 95].map { "\(Sky.fall($0))" })
    let words = Lyrics.parse("[00:01.50] One\n[00:04.00] Two\n[00:06.00]\n[ar: x]\n[01:02.25] Three")
    print("lyrics", words.count, [0, 2, 5, 7, 63].map { Lyrics.current(words, $0) }, Lyrics.plain("Help! - Remastered 2009"), Lyrics.plain("Stay (feat. Someone)"), Lyrics.plain("Yes / No"))
    print("links", ["Room 4\nhttps://us02web.zoom.us/j/123?pwd=ab", "https://meet.google.com/abc-defg-hij", "https://example.com/zoom.us/j/1", "https://zoom.us.evil.com/j/1"].map { Agenda.link(in: $0)?.absoluteString ?? "none" })
    let voice = Theremin.Voice()
    voice.pitch = 440; voice.loud = 1
    let wave = (0..<44100).map { _ in voice.next(44100) }
    let crossings = zip(wave[22050...], wave[22051...]).filter { $0 < 0 && $1 >= 0 }.count
    print("lid notes", [35, 60, 90, 130].map { Theremin.pitch($0).rounded() }, "peak", wave.map(abs).max()!, "pitch", crossings * 2)
    print("power", Charger.state(), "calendar", EKEventStore.authorizationStatus(for: .event).rawValue, "screen", CGPreflightScreenCaptureAccess())
    print("menu bar", MenuStrip.windows().filter { $0.layer == 24 || $0.layer == 25 }.map { "\($0.layer) \($0.frame)" })
    var shown = 0.0, frames = 0
    while shown < 0.9995, frames < 600 { shown = Opening.next(shown, 1, 1 / 60); frames += 1 }
    print("opening takes", Double(frames) / 60, "s; stands", [0, 12, 30, 45, 60, 78, 110].map { (Opening.stand($0) * 100).rounded() / 100 })
    print("opening starts", Opening.starts(from: 100, to: 60), Opening.starts(from: 30, to: 55), "stays away", Opening.starts(from: 67, to: 60), Opening.starts(from: 90, to: 110))
    let everything = ImageRenderer(content: EverythingView {}.background(Color(red: 0.93, green: 0.94, blue: 0.95)).environment(\.colorScheme, .light)); everything.scale = 2
    if let image = everything.cgImage { savePNG(image, folder + "/everything.png") }
    let more = ImageRenderer(content: EverythingView(tab: 1) {}.background(Color(red: 0.93, green: 0.94, blue: 0.95)).environment(\.colorScheme, .light)); more.scale = 2
    if let image = more.cgImage { savePNG(image, folder + "/extras.png") }
    if let wall = Painting.shared.still(1, 2940, 1912)?.cropping(to: CGRect(x: 0, y: 0, width: 2940, height: 66)) {
        Lyrics.shared.line = "Is this the real life? Is this just fantasy?"
        Agenda.shared.next = .init(title: "AP Calculus review", start: Date().addingTimeInterval(700), end: Date().addingTimeInterval(4000), call: URL(string: "https://zoom.us/j/1"))
        let strip = ImageRenderer(content: StripView(wall: wall, scale: 2, room: 545, height: 33).frame(width: 1144, height: 33)); strip.scale = 2
        if let image = strip.cgImage { savePNG(image, folder + "/strip.png") }
        Agenda.shared.next = nil
    }
    print("usage", Usage.fetch().map { "\($0.id) \($0.used) \($0.countdown(Date()))" })
    print("lid", Lid.shared.open(), Lid.shared.read() ?? -1)

    func good(_ name: String, _ ok: Bool, _ note: Any = "") { print(ok ? "ok  " : "FAIL", name, note) }
    // The wall's dressing, the moon and the drums.
    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
    good("full moons", [date(2024, 1, 25, 18), date(2025, 1, 13, 22), date(2026, 3, 3, 12)].allSatisfy { abs(Moon.phase($0) - 0.5) < 0.03 }, Moon.phase(Date()))
    good("new moon", { let p = Moon.phase(date(2024, 4, 8, 18)); return p < 0.03 || p > 0.97 }())
    let now = Date(), soon = Calendar.current.date(byAdding: .day, value: 12, to: now)!
    good("plaque", Dressing.words("countdown", "night", nil, "winter break", soon, now) == ["12 days until winter break"]
         && Dressing.words("countdown", "night", nil, "break", now, now) == ["break is today"] && Dressing.words("countdown", "night", nil, "break", now.addingTimeInterval(-3 * 86400), now)[0] == "Fishermen at Sea"
         && Dressing.words("off", "night", nil, "", now, now).isEmpty)
    var hits = 0
    var sound = (0..<48000 * 10).map { i -> Float in
        let t = Double(i) / 48000, k = t.truncatingRemainder(dividingBy: 0.5)   // 120 beats a minute, with a held chord on top.
        let round = 2 * Double.pi, kick: Double = 0.7 * sin(round * 60 * k) * exp(-k * 18)
        let chord: Double = 0.12 * sin(round * 440 * t), bass: Double = 0.05 * sin(round * 82 * t)
        return Float(kick + chord + bass)
    }
    func listen(_ s: [Float]) -> Int { var d = Drums(), n = 0; stride(from: 0, to: s.count, by: 960).forEach { i in s[i..<min(i + 960, s.count)].withUnsafeBufferPointer { if d.hear($0, rate: 48000) != nil { n += 1 } } }; return n }
    hits = listen(sound); good("drums at 120", (18...21).contains(hits), hits)
    sound = (0..<48000 * 10).map { (i: Int) -> Float in let t = Double(i) / 48000; return Float(0.3 * sin(2 * Double.pi * 82 * t)) }; good("a held note isn't a beat", listen(sound) <= 1, listen(sound))
    Painting.shared.swap("night", nil)
    for (name, words, beat, moon) in [("dressed", ["Fishermen at Sea", "J. M. W. Turner, 1796"], 0.0, 0.5), ("crescent", ["12 days until winter break"], 1.0, 0.12), ("half-moon", ["Song title", "Artist"], 0.0, 0.75)] {
        Painting.shared.dressing = Dressing.picture(words).flatMap(Painting.shared.texture(of:))
        Painting.shared.pretend = (beat, moon)
        if let image = Painting.shared.still(1, 2940, 1912) { savePNG(image, folder + "/\(name).png") }
    }
    if let image = Painting.shared.still(0.55) { savePNG(image, folder + "/dressed-half.png") }
    Painting.shared.pretend = nil; Painting.shared.dressing = nil

    // Throwing and the wheel.
    let area = CGRect(x: 0, y: 0, width: 1470, height: 923)
    good("throws", Throw.landing(.init(dx: -2500, dy: 200), in: area) == CGRect(x: 0, y: 0, width: 735, height: 923) && Throw.landing(.init(dx: 100, dy: 3000), in: area) == area
         && Throw.landing(.init(dx: 2000, dy: 2000), in: area) == CGRect(x: 735, y: 461.5, width: 735, height: 461.5) && Throw.landing(.init(dx: 700, dy: 0), in: area) == nil && Throw.landing(.init(dx: 0, dy: -3000), in: area) == nil)
    good("wheel slots", Wheel.slot(0, 100, of: 8) == 0 && Wheel.slot(100, 0, of: 8) == 2 && Wheel.slot(0, -100, of: 8) == 4 && Wheel.slot(-100, 0, of: 8) == 6 && Wheel.slot(-30, 100, of: 8) == 0 && Wheel.slot(5, 5, of: 8) == nil)
    let apps = Wheel.list()
    print("wheel apps", apps.map(\.name))
    Wheel.shared.pose(apps, 3)
    let ring = ImageRenderer(content: WheelView().background(Color(red: 0.45, green: 0.62, blue: 0.80))); ring.scale = 2
    if let image = ring.cgImage { savePNG(image, folder + "/wheel.png") }
    Ask.shared.pose("Why is the sky blue?", "Air scatters short wavelengths of sunlight far more than long ones, so blue light reaches your eyes from every direction while red mostly passes straight through.")
    let plate = ImageRenderer(content: AskView(still: true).background(Color(white: 0.8))); plate.scale = 2
    if let image = plate.cgImage { savePNG(image, folder + "/ask.png") }
    let third = ImageRenderer(content: EverythingView(tab: 2) {}.background(Color(red: 0.93, green: 0.94, blue: 0.95)).environment(\.colorScheme, .light)); third.scale = 2
    if let image = third.cgImage { savePNG(image, folder + "/wheel-tab.png") }

    // Tasks, in a file of their own so the real list isn't touched.
    let list = URL(fileURLWithPath: folder + "/tasks-\(UUID().uuidString).json"), jobs = Tasks(list)
    jobs.add("  one\n task "); jobs.add("two"); jobs.add("   "); jobs.add("three")
    good("tasks added", jobs.all.map(\.title) == ["one task", "two", "three"])
    jobs.toggle(jobs.all[0].id)
    good("ticked goes last", jobs.sorted.map(\.title) == ["two", "three", "one task"] && Tasks(list).sorted == jobs.sorted)
    jobs.clearDone(); jobs.remove(jobs.all[0].id)
    good("tasks saved", Tasks(list).all.map(\.title) == ["three"])
    try? Data("broken".utf8).write(to: list)
    good("a broken file is set aside", Tasks(list).all.isEmpty && !FileManager.default.fileExists(atPath: list.path))

    // Claude's hooks.
    func hook(_ json: String, _ env: [String: String] = ["__CFBundleIdentifier": "com.apple.Terminal"]) -> Agents.Event? { Agents.read(Data(json.utf8), env) }
    good("finished", hook(#"{"hook_event_name":"Stop","session_id":"a","cwd":"/Users/x/Code/site","background_tasks":[{"type":"shell","status":"running"}]}"#) == .init(session: "a", kind: .done, place: "site", app: "com.apple.Terminal"))
    good("still has helpers out", hook(#"{"hook_event_name":"Stop","session_id":"a","cwd":"/x","background_tasks":[{"type":"subagent","status":"running"}]}"#) == nil)
    good("needs an answer", hook(#"{"hook_event_name":"Notification","notification_type":"permission_prompt","session_id":"a","cwd":"/x/y"}"#)?.kind == .needs && hook(#"{"hook_event_name":"Notification","notification_type":"idle_prompt"}"#) == nil)
    good("background runs are quiet", hook(#"{"hook_event_name":"Stop","session_id":"a"}"#, ["CLAUDE_CODE_ENTRYPOINT": "sdk-cli"]) == nil && hook("not json") == nil)
    let desk = Agents()
    desk.take(.init(session: "a", kind: .needs, place: "site", app: "term"), front: "other", now); desk.take(.init(session: "b", kind: .done, place: "app", app: "code"), front: "other", now)
    good("waits until seen", desk.waiting.map(\.id) == ["b", "a"] && desk.needy)
    desk.take(.init(session: "a", kind: .done, place: "site", app: "term"), front: "other", now); desk.seen("code")
    good("one line a session", desk.waiting.map(\.id) == ["a"] && !desk.needy)
    desk.take(.init(session: "a", kind: .gone, place: "", app: ""), front: "", now); desk.take(.init(session: "c", kind: .done, place: "x", app: "term"), front: "term", now)
    good("nothing left behind", desk.waiting.isEmpty); Island.shared.notice = nil

    // Files, in a folder of their own.
    let bin = URL(fileURLWithPath: folder + "/files-\(UUID().uuidString)"); try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    func make(_ name: String, _ type: UTType, _ clear: Bool, _ turn: Int = 1) -> URL {
        let c = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: (clear ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
        if !clear { c.setFillColor(CGColor(red: 0.9, green: 0.4, blue: 0.1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 400, height: 200)) }
        let url = bin.appendingPathComponent(name), to = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(to, c.makeImage()!, [kCGImagePropertyOrientation: turn, kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 34.1, kCGImagePropertyGPSLatitudeRef: "N"] as [CFString: Any]] as [CFString: Any] as CFDictionary)
        CGImageDestinationFinalize(to); return url
    }
    func facts(_ url: URL) -> [CFString: Any] { CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:] }
    do {
        let heic = make("IMG_1.heic", .heic, false, 6), png = make("clear.png", .png, true), before = try Data(contentsOf: heic)
        let one = try Files.jpg(heic), two = try Files.jpg(heic), flat = try Files.jpg(png)
        good("heic to jpg, right way up", one.lastPathComponent == "IMG_1.jpg" && facts(one)[kCGImagePropertyPixelWidth] as? Int == 200 && facts(one)[kCGImagePropertyPixelHeight] as? Int == 400)
        good("place left out", facts(heic)[kCGImagePropertyGPSDictionary] != nil && facts(one)[kCGImagePropertyGPSDictionary] == nil)
        good("never overwrites", try two.lastPathComponent == "IMG_1 2.jpg" && Data(contentsOf: heic) == before)
        good("see-through turns white", NSBitmapImageRep(data: try Data(contentsOf: flat))?.colorAt(x: 10, y: 10)?.usingColorSpace(.sRGB).map { $0.redComponent > 0.98 && $0.blueComponent > 0.98 } == true)
        let book = try Files.pdf([heic, png]), longer = try Files.pdf([book, png])
        good("one pdf from many", PDFDocument(url: book)?.pageCount == 2 && PDFDocument(url: longer)?.pageCount == 3 && PDFDocument(url: book)?.page(at: 0).map { $0.bounds(for: .mediaBox).height > $0.bounds(for: .mediaBox).width } == true, book.lastPathComponent)
        let sub = bin.appendingPathComponent("sub"); try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true); try Data("x".utf8).write(to: sub.appendingPathComponent("clear.png"))
        let zip = try Files.zip([png, sub.appendingPathComponent("clear.png"), sub]), p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo"); p.arguments = ["-1", zip.path]; p.standardOutput = pipe; try p.run()
        let names = Set(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init))
        good("zip keeps both of the same name", names.isSuperset(of: ["clear.png", "clear 2.png", "sub/clear.png"]) && !names.contains { $0.contains("__MACOSX") }, names.sorted())
        good("only what fits", Files.works(.jpg, [heic]) && !Files.works(.jpg, [one]) && !Files.works(.pdf, [zip]) && !Files.works(.pdf, [book]) && Files.works(.pdf, [book, longer]))
        good("nothing half-made", try FileManager.default.contentsOfDirectory(atPath: bin.path).allSatisfy { !$0.hasPrefix(".pip-") })
        try? FileManager.default.removeItem(at: bin)
    } catch { good("files", false, error) }

    // Widgets and layouts.
    good("widgets share rows", Widget.rows([.event, .music, .usage, .timer], { _ in true }) == [[.event], [.music], [.usage, .timer]]
         && Widget.rows([.date, .weather, .battery, .usage], { $0 != .weather }) == [[.date, .battery], [.usage]] && Widget.rows([.tasks], { _ in false }).isEmpty)
    good("widgets fit", { let worst = Widget.rows([.usage, .event, .timer, .music, .date, .tasks, .battery, .weather], { _ in true })
        return 32 + 28 + worst.reduce(0) { $0 + Widget.height($1, tasks: 9) } + CGFloat(worst.count - 1) * 10 <= IslandView.most.height }())
    good("layouts fill the screen", (Layout.first + Layout.more.map(\.1)).allSatisfy { l in
        let r = l.zones.map { Layout.place($0, in: area) }
        return r.reduce(0) { $0 + $1.width * $1.height } == area.width * area.height && r.allSatisfy { area.contains($0) }
    })
    let half = Layout((1, 1), (1, 2))
    good("top right is top right", half.zone(at: CGPoint(x: 0.8, y: 0.2)) == 1 && Layout.place(half.zones[1], in: area).minY > 400 && Layout.place(half.zones[1], in: area).minX == 735)
    let door = Zones.rect(2, CGSize(width: 179, height: 32), in: CGRect(x: 0, y: 0, width: 1470, height: 956))
    good("picks the zone under the pointer", Zones.pick(CGPoint(x: 735 - 47 + 20, y: door.minY + 40), Array(Layout.first.prefix(2)), door) == .init(layout: 0, zone: 1)
         && Zones.pick(CGPoint(x: 735, y: door.minY + 40), Array(Layout.first.prefix(2)), door) == nil)
    good("layouts survive saving", (try? JSONDecoder().decode([Layout].self, from: JSONEncoder().encode(Layout.first))) == Layout.first)
    Zones.shared.pose(.init(layout: 4, zone: 1))
    let drop = ImageRenderer(content: ZonesView(still: true).frame(width: 560, height: 150).background(Color(red: 0.45, green: 0.62, blue: 0.80))); drop.scale = 2
    if let image = drop.cgImage { savePNG(image, folder + "/layouts.png") }
    Zones.shared.pose(nil)
    for (tab, name) in [(3, "notch-tab"), (4, "windows-tab")] {
        let r = ImageRenderer(content: EverythingView(tab: tab) {}.background(Color(red: 0.93, green: 0.94, blue: 0.95)).environment(\.colorScheme, .light)); r.scale = 2
        if let image = r.cgImage { savePNG(image, folder + "/\(name).png") }
    }

    // The keyboard.
    good("key rows", [18, 12, 0, 6, 123, 49, 36, 51].map { Keys.slot($0, down: true) } == Array(0...7) && [0, 49, 36, 51].map { Keys.slot($0, down: false) } == Array(8...11))
    good("modifiers", Keys.modifier(56, .maskShift, []) == true && Keys.modifier(56, [], [56]) == false && Keys.modifier(60, .maskShift, [56, 60]) == false && Keys.modifier(63, .maskSecondaryFn, []) == nil)
    for (kind, _) in Keys.kinds {
        let all = KeySounds.read(kind), peaks = all.map { $0.map { b in (0..<Int(b.frameLength)).map { abs(b.floatChannelData![0][$0]) }.max() ?? 0 }.max() ?? 0 }
        good("\(kind) switches", all.count == 12 && all.allSatisfy { $0.count == 3 } && peaks.allSatisfy { (0.05...0.9).contains($0) }, peaks)
    }

    // The clipboard, on a private one so the real one isn't touched.
    let board = NSPasteboard(name: .init("pip.check.\(UUID().uuidString)")), clips = Clips(board)
    func put(_ words: String, _ extra: [String] = []) {
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(words, forType: .string)
        extra.forEach { item.setData(Data(), forType: .init($0)) }
        board.writeObjects([item]); clips.look()
    }
    func expect(_ name: String, _ good: Bool) { print(good ? "ok  " : "FAIL", name) }
    put("one"); put("https://example.com/a?b=c"); put("two\n  lines")
    expect("newest first", clips.all.map(\.title) == ["two lines", "https://example.com/a?b=c", "one"] && clips.all[1].kind == .link)
    put("hunter2", ["org.nspasteboard.ConcealedType"]); put("gone soon", ["org.nspasteboard.TransientType"])
    expect("passwords skipped", clips.all.count == 3)
    expect("vault apps skipped", { board.clearContents(); board.setString("x", forType: .string)
        return Clips.read(board, from: "com.1password.1password", named: "") == nil && Clips.read(board, from: "com.apple.Passwords", named: "") == nil && Clips.read(board, from: "com.apple.Notes", named: "") != nil }())
    clips.look(); put("one"); expect("copying again moves up", clips.all.first?.title == "one" && clips.all.filter { $0.title == "one" }.count == 1)
    let lines = clips.all.first { $0.title == "two lines" }!
    clips.copy(lines); clips.look()
    expect("comes back whole", board.string(forType: .string) == "two\n  lines" && clips.all.first?.id == lines.id && clips.all.count == 4)
    board.clearContents(); board.writeObjects([URL(fileURLWithPath: "/Applications/Raycast.app") as NSURL, URL(fileURLWithPath: "/Applications/Spotify.app") as NSURL]); clips.look()
    expect("files", clips.all.first?.kind == .files && clips.all.first?.title == "Raycast.app and 1 more")
    board.clearContents(); board.writeObjects([NSWorkspace.shared.icon(forFile: "/Applications/Raycast.app")]); clips.look()
    expect("picture", clips.all.first?.kind == .image && clips.all.first?.picture != nil)
    let photo = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { NSColor.orange.setFill(); $0.fill(); return true }
    board.clearContents(); board.writeObjects([photo]); clips.look()
    expect("photo", clips.all.first?.kind == .image); print(clips.all.first?.title ?? "")
    let picture = clips.all[0]
    clips.copy(picture); expect("picture comes back", NSImage(pasteboard: board) != nil)
    put("A much longer piece of copied text that runs on past the end of the row so it has to be cut off somewhere")
    let page = clips.all
    for i in 1...30 { put("item \(i)") }
    expect("stops at 20", clips.all.count == 20 && clips.all.first?.title == "item 30")
    clips.clear(); expect("clears", clips.all.isEmpty)
    board.releaseGlobally()

    // Gestures.
    func run(_ name: String, _ want: [Gesture], _ sights: [(Double, Double, Bool)?]) {
        var logic = GestureLogic(), got: [Gesture] = []
        for (i, s) in sights.enumerated() {
            let t = 100 + Double(i) * 0.1
            if let g = logic.feed(s.map { .init(t: t, x: $0.0, y: $0.1, open: $0.2) }, at: t) { got.append(g) }
        }
        print(got == want ? "ok  " : "FAIL", name, got)
    }
    let gone = [(Double, Double, Bool)?](repeating: nil, count: 6)
    run("still palm", [.palm], (0..<30).map { _ in (0.5, 0.5, true) })
    run("fist", [], (0..<30).map { _ in (0.5, 0.5, false) })
    run("palm twice", [.palm, .palm], (0..<12).map { _ in (0.5, 0.5, true) } + gone + (0..<12).map { _ in (0.5, 0.5, true) })
    run("swipe to user's right", [.right], (0..<6).map { (0.8 - Double($0) * 0.12, 0.5, true) } + gone)
    run("swipe to user's left", [.left], (0..<6).map { (0.2 + Double($0) * 0.12, 0.5, true) } + gone)
    run("slow drift", [], (0..<30).map { (0.2 + Double($0) * 0.02, 0.5, true) })
    print(Filed.message("Images/Screenshots/a.png", added: 1), "|", Filed.message("x", added: 3))

    // Island pages.
    let notch = CGSize(width: 179, height: 32), island = Island.shared
    func shot(_ name: String) {
        let view = IslandView(notch: notch, still: true).frame(width: 510, height: 454).background(Color(red: 0.45, green: 0.62, blue: 0.80))
        let r = ImageRenderer(content: view); r.scale = 2
        if let image = r.cgImage { savePNG(image, folder + "/island-\(name).png") }
    }
    Usage.shared.rows = [.init(id: "5-hour", used: 30), .init(id: "Weekly", used: 54), .init(id: "Fable", used: 88, reset: Date().addingTimeInterval(61_000))]
    Usage.shared.rows[0].reset = Date().addingTimeInterval(9000); Usage.shared.rows[1].reset = Date().addingTimeInterval(61_000)
    Usage.shared.updated = Date()
    Filed.shared.recent = ["Images/Screenshots/Screenshot 2026-12-22 6.00 PM - A long name for a file here.png", "Installers/Something.dmg"]
    island.notice = .init(icon: "tray.and.arrow.down.fill", text: "Filed in Screenshots"); shot("notice"); island.notice = nil
    island.open = true; shot("empty")
    Music.shared.track = .init(app: "Spotify", title: "A Fairly Long Song Title That Needs Trimming", artist: "Some Artist", playing: true, duration: 200, position: 80, at: Date())
    shot("home"); Agenda.shared.next = .init(title: "AP Calculus review", start: Date().addingTimeInterval(700), end: Date().addingTimeInterval(4000), call: URL(string: "https://zoom.us/j/1")); shot("event"); Agenda.shared.next = nil; island.page = .tasks; shot("tasks-empty")
    Tasks.shared.show([.init(title: "Finish the Gattaca sources page"), .init(title: "Email Coach about Saturday, and ask whether the bus leaves from school or the rink"), .init(title: "Return library books"), .init(title: "Renew passport", done: Date())])
    shot("tasks"); island.page = .home; shot("home-tasks")
    Agenda.shared.next = .init(title: "AP Calculus review", start: Date().addingTimeInterval(700), end: Date().addingTimeInterval(4000), call: URL(string: "https://zoom.us/j/1"))
    Outside.shared.degrees = 41; Outside.shared.code = 61
    let chosen = Settings.shared.widgets
    IslandView.posed = Widget.allCases; shot("home-all"); IslandView.posed = [.date, .battery, .music]; shot("home-few"); IslandView.posed = []; shot("home-none"); IslandView.posed = nil
    good("checking leaves settings alone", Settings.shared.widgets == chosen)
    Agenda.shared.next = nil; Tasks.shared.show([]); island.page = .settings; shot("settings"); island.page = .downloads; shot("downloads"); island.page = .clips; shot("clips-empty"); Clips.shared.show(page); shot("clips"); Clips.shared.clear(); island.page = .shelf; shot("shelf")
    ["/Applications/Spotify.app", "/Applications/Raycast.app"].forEach { island.hold(URL(fileURLWithPath: $0)) }; shot("held")
    Workbench.shared.picked = [island.shelf[0].id]; shot("held-picked"); Workbench.shared.reset()
    Agents.shared.take(.init(session: "b", kind: .done, place: "laplace-next", app: "com.apple.Terminal"), front: "", Date()); Agents.shared.take(.init(session: "a", kind: .needs, place: "Pip App", app: "com.apple.Terminal"), front: "", Date())
    island.page = .home; island.notice = nil; shot("agents"); island.open = false; shot("agents-closed"); Agents.shared.clear(); island.open = true
    island.shelf = []; island.open = false; shot("playing"); Music.shared.track = nil; shot("idle"); island.countdown(25); shot("timer"); island.cancel()
}
