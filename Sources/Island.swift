import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ServiceManagement

struct ShelfItem: Identifiable {
    let id = UUID()
    let name: String
    let icon: NSImage
    let bookmark: Data
    /// A bookmark still finds the file after it's moved or renamed.
    var url: URL? { var old = false; return try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &old) }
}

final class Island: ObservableObject {
    static let shared = Island()
    enum Page { case home, tasks, shelf, clips, downloads, settings }
    struct Notice: Equatable { var icon: String; var text: String }

    @Published var open = false
    @Published var page = Page.home
    @Published var notice: Notice?
    @Published var ends: Date?
    @Published var now = Date()
    @Published var shelf: [ShelfItem] = []
    @Published var targeted = false
    @Published var glow = false
    @Published var typing = false   // The tasks page has the keyboard. Set through `IslandWindow.type`.
    private var hush: DispatchWorkItem?
    private var clock: Timer?

    func say(_ icon: String, _ text: String, for seconds: Double = 2.6) {
        hush?.cancel()
        notice = Notice(icon: icon, text: text)
        let work = DispatchWorkItem { [weak self] in self?.notice = nil }
        hush = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func countdown(_ minutes: Int) {
        now = Date()
        ends = now.addingTimeInterval(Double(minutes) * 60)
        clock?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, let ends = self.ends else { return }
            self.now = Date()
            if self.now >= ends {
                self.cancel()
                NSSound(named: "Glass")?.play()
                self.say("bell.fill", "Time's up", for: 7)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        clock = t
    }
    func cancel() { ends = nil; clock?.invalidate(); clock = nil }
    var remaining: String {
        let s = max(0, Int((ends?.timeIntervalSince(now) ?? 0).rounded(.up)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    func hold(_ url: URL) {
        guard !shelf.contains(where: { $0.url == url }), let data = try? url.bookmarkData() else { return }
        shelf.append(ShelfItem(name: url.lastPathComponent, icon: NSWorkspace.shared.icon(forFile: url.path), bookmark: data))
    }
}

/// Square where it meets the top of the screen, round at the bottom, with small flares like the real notch.
struct NotchShape: Shape {
    var flare: CGFloat, round: CGFloat
    var open = false   // Leaves out the edge along the top of the screen.
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(flare, round) } set { flare = newValue.first; round = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX - flare, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + flare), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - round))
        p.addQuadCurve(to: CGPoint(x: r.minX + round, y: r.maxY), control: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - round, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY - round), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + flare))
        p.addQuadCurve(to: CGPoint(x: r.maxX + flare, y: r.minY), control: CGPoint(x: r.maxX, y: r.minY))
        if !open { p.closeSubpath() }
        return p
    }
}

struct Dial: View {
    let used: Double, size: CGFloat, line: CGFloat
    var color: Color {
        used >= 80 ? Color(red: 1, green: 0.42, blue: 0.42) : used >= 50 ? Color(red: 1, green: 0.76, blue: 0.3) : Color(red: 0.35, green: 0.87, blue: 0.68)
    }
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.16), lineWidth: line)
            Circle().trim(from: 0, to: used / 100).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

struct MiniRing: View {
    let row: Usage.Row
    var body: some View {
        HStack(spacing: 7) {
            Dial(used: row.used, size: 22, line: 3.5)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 3) {
                    Text("\(Int(row.used))%").font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(row.id).font(.system(size: 10)).foregroundColor(.white.opacity(0.75))
                }
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(row.countdown(context.date)).font(.system(size: 9.5)).foregroundColor(.white.opacity(0.75))
                }
            }
        }
        .fixedSize()
        .help("Claude \(row.id) limit used")
    }
}

/// Light that runs down both sides of the notch and meets at the bottom.
struct Glow: View {
    let shape: NotchShape
    @State private var run: CGFloat = 0
    @State private var bright = 1.0
    var body: some View {
        let green = Color(red: 0.36, green: 0.95, blue: 0.62)
        ZStack {
            ForEach([9.0, 3.0, 0.0], id: \.self) { blur in
                let line = StrokeStyle(lineWidth: blur == 0 ? 1.5 : 4, lineCap: .round)
                ZStack {
                    shape.trim(from: 0, to: run / 2).stroke(green, style: line)
                    shape.trim(from: 1 - run / 2, to: 1).stroke(green, style: line)
                }
                .blur(radius: blur).opacity(blur == 0 ? 1 : 0.8)
            }
        }
        .opacity(bright)
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) { run = 1 }
            withAnimation(.easeInOut(duration: 0.55).delay(0.8).repeatCount(3, autoreverses: true)) { bright = 0.45 }
        }
    }
}

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.88 : 1).opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct IslandView: View {
    static var posed: [Widget]?   // For `--check`.
    static let most = CGSize(width: 470, height: 430)
    /// The home page grows with its widgets.
    static func openSize(_ notch: CGSize) -> CGSize {
        switch Island.shared.page {
        case .tasks: return CGSize(width: most.width, height: 246)
        case .home:
            let rows = Widget.now, open = Tasks.shared.open.count
            let tall = rows.reduce(0) { $0 + Widget.height($1, tasks: open) } + CGFloat(max(0, rows.count - 1)) * Widget.gap(rows.count)
            return CGSize(width: most.width, height: min(most.height, max(206, notch.height + 28 + tall)))
        default: return CGSize(width: most.width, height: 206)
        }
    }
    let notch: CGSize
    var still = false
    @ObservedObject var island = Island.shared
    @ObservedObject var music = Music.shared
    @ObservedObject var usage = Usage.shared
    @ObservedObject var settings = Settings.shared
    @ObservedObject var filed = Filed.shared
    @ObservedObject var agenda = Agenda.shared
    @ObservedObject var tasks = Tasks.shared
    @ObservedObject var outside = Outside.shared
    @State private var paused = SorterLink.flag("paused", false)
    @State private var naming = SorterLink.flag("naming", true)
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    private var compact: Bool { usage.main != nil || music.playing || island.ends != nil || !island.shelf.isEmpty }
    private var size: CGSize {
        if island.open { return Self.openSize(notch) }
        if island.notice != nil { return CGSize(width: max(notch.width + 100, 330), height: notch.height + 36) }
        return CGSize(width: notch.width + (compact ? 2 * wing : 0), height: notch.height)
    }
    private var wing: CGFloat { island.ends != nil ? 52 : 44 }

    var body: some View {
        let busy = island.open || island.notice != nil, glassy = settings.glass && Glass.ready && !still
        let shape = NotchShape(flare: busy ? 9 : compact ? 5 : 0, round: island.open ? 28 : busy ? 18 : 10)
        ZStack(alignment: .top) {
            // At rest it stays black, to match the real notch.
            if glassy, busy { GlassBack(size: size, round: shape.round, notch: notch.height).transition(.opacity) }
            shape.fill(Color.black).opacity(glassy && busy ? 0 : 1)
                .shadow(color: .black.opacity(island.open ? 0.4 : 0), radius: 10, y: 4)
            if island.glow { Glow(shape: NotchShape(flare: shape.flare, round: shape.round, open: true)) }
            Group {
                if island.open { expanded.transition(.opacity) }
                else if let notice = island.notice { peek(notice).transition(.opacity) }
                else if compact { wings.transition(.opacity) }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipped()
        }
        .frame(width: size.width, height: size.height)
        .onDrop(of: [.fileURL], isTargeted: $island.targeted) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { island.hold(url); island.page = .shelf } }
                }
            }
            return true
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(still ? nil : .spring(response: 0.36, dampingFraction: 0.8), value: size)
        .animation(still ? nil : .easeOut(duration: 0.18), value: island.page)
        .foregroundColor(.white)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func cover(_ side: CGFloat) -> some View {
        Group {
            if let art = music.art { Image(nsImage: art).resizable().aspectRatio(contentMode: .fill) }
            else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note").font(.system(size: side * 0.4)).foregroundColor(.white.opacity(0.7))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.2, style: .continuous))
    }

    private var wings: some View {
        HStack {
            Group {
                if music.playing { cover(21) }
                else if island.ends != nil { Image(systemName: "timer") }
                else if !island.shelf.isEmpty { Image(systemName: "tray.fill") }
                else if let row = usage.main { Dial(used: row.used, size: 15, line: 3) }
            }
            .frame(width: wing)
            Spacer()
            Group {
                if island.ends != nil { Text(island.remaining) }
                else if let row = usage.main { Text("\(Int(row.used))%") }
                else if !island.shelf.isEmpty { Text("\(island.shelf.count)") }
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
            .frame(width: wing)
        }
        .font(.system(size: 13))
        .frame(height: notch.height)
    }

    private func peek(_ notice: Island.Notice) -> some View {
        HStack(spacing: 8) {
            Image(systemName: notice.icon).foregroundColor(Color(red: 0.45, green: 0.88, blue: 0.72))
            Text(notice.text).lineLimit(1).minimumScaleFactor(0.8)
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 16)
        .frame(height: 30)
        .padding(.top, notch.height)
    }

    private var expanded: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                tab("house.fill", .home, "Home")
                tab("checklist", .tasks, "Tasks")
                tab("tray.fill", .shelf, "Held files")
                tab("doc.on.clipboard.fill", .clips, "Clipboard history")
                tab("arrow.down.circle.fill", .downloads, "Downloads")
                Spacer()
                tab("gearshape.fill", .settings, "Settings")
            }
            .padding(.horizontal, 14)
            .frame(height: notch.height)
            Group {
                switch island.page {
                case .home: home
                case .tasks: TasksView(still: still).padding(.horizontal, -8).padding(.bottom, -4)
                case .shelf: shelf
                case .clips: ClipsView(still: still).padding(.horizontal, -8).padding(.bottom, -6)
                case .downloads: downloads
                case .settings: options
                }
            }
            .padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func tab(_ icon: String, _ page: Island.Page, _ name: String) -> some View {
        Button { IslandWindow.shared.type(false); island.page = page } label: {
            Image(systemName: icon).font(.system(size: 12))
                .foregroundColor(.white.opacity(island.page == page ? 1 : 0.5))
                .frame(width: 30, height: 24)
                .background(Capsule().fill(Color.white.opacity(island.page == page ? 0.16 : 0)))
        }
        .buttonStyle(Press()).help(name).accessibilityLabel(name)
    }

    private func upcoming(_ event: Agenda.Event) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "calendar").font(.system(size: 12)).foregroundColor(.white.opacity(0.75))
            Text(event.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
            TimelineView(.periodic(from: .now, by: 15)) { context in
                Text(event.countdown(context.date)).font(.system(size: 12)).foregroundColor(.white.opacity(0.75)).fixedSize()
            }
            Spacer(minLength: 0)
            if let call = event.call { pill("Join") { NSWorkspace.shared.open(call) } }
        }
        .frame(height: 24)
    }

    private var home: some View {
        let rows = Widget.now
        return VStack(spacing: Widget.gap(rows.count)) {
            if rows.isEmpty {
                Text("Choose what shows here from Pip's menu bar button, under Notch.").font(.system(size: 12)).foregroundColor(.white.opacity(0.7))
            }
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 14) {
                    ForEach(row) { kind in
                        widget(kind)
                        if kind != row.last || row == [kind] && Widget.height(row, tasks: 0) == 36 { Spacer(minLength: 0) }
                    }
                }
                .frame(height: Widget.height(row, tasks: tasks.open.count))
            }
        }
    }

    @ViewBuilder private func widget(_ kind: Widget) -> some View {
        switch kind {
        case .event: if let event = agenda.next { upcoming(event) }
        case .music: song
        case .usage: limits
        case .timer: clock
        case .tasks: VStack(spacing: 0) { ForEach(tasks.open.prefix(3)) { TaskRow(item: $0, compact: true) } }
        case .date, .weather, .battery: SmallWidget(kind: kind)
        }
    }

    private var song: some View {
        HStack(spacing: 14) {
            if let track = music.track {
                cover(66)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(track.artist).font(.system(size: 12)).foregroundColor(.white.opacity(0.75)).lineLimit(1)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.16))
                                Capsule().fill(Color.white.opacity(0.85))
                                    .frame(width: g.size.width * (track.duration > 0 ? track.elapsed(context.date) / track.duration : 0))
                            }
                        }
                        .frame(height: 4)
                    }
                    .padding(.top, 6)
                }
                HStack(spacing: 8) {
                    control("backward.fill", 14, .previous, "Previous song")
                    control(track.playing ? "pause.fill" : "play.fill", 21, .toggle, track.playing ? "Pause" : "Play")
                    control("forward.fill", 14, .next, "Next song")
                }
            } else {
                cover(66)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Nothing playing").font(.system(size: 15, weight: .semibold))
                    Text("Play something and it shows up here.").font(.system(size: 12)).foregroundColor(.white.opacity(0.75))
                }
                Spacer()
                control("play.fill", 21, .toggle, "Play")
            }
        }
    }

    private var limits: some View {
        HStack(spacing: 14) {
            if usage.rows.isEmpty { Text("No Claude reading yet").font(.system(size: 11)).foregroundColor(.white.opacity(0.75)) }
            ForEach(usage.rows) { MiniRing(row: $0) }
            Button { usage.refresh() } label: {
                Group {
                    if usage.asking { ProgressView().controlSize(.small).scaleEffect(0.6) }
                    else { Image(systemName: "arrow.clockwise") }
                }
                .font(.system(size: 11, weight: .semibold)).foregroundColor(.white.opacity(0.7)).frame(width: 24, height: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(Press()).disabled(usage.asking).help("Check Claude usage now").accessibilityLabel("Refresh Claude usage")
        }
    }

    private var clock: some View {
        HStack(spacing: 14) {
            if island.ends != nil {
                Text(island.remaining).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                Button { island.cancel() } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundColor(.white.opacity(0.75)) }
                    .buttonStyle(Press()).help("Stop timer").accessibilityLabel("Stop timer")
            } else {
                HStack(spacing: 5) {
                    Image(systemName: "timer").font(.system(size: 12)).foregroundColor(.white.opacity(0.75))
                    ForEach([5, 25], id: \.self) { minutes in
                        Button { island.countdown(minutes) } label: {
                            Text("\(minutes)").font(.system(size: 12, weight: .semibold, design: .rounded))
                                .frame(width: 30, height: 26).background(Capsule().fill(Color.white.opacity(0.14)))
                        }
                        .buttonStyle(Press()).help("\(minutes) minute timer").accessibilityLabel("\(minutes) minute timer")
                    }
                }
            }
        }
    }

    private func control(_ icon: String, _ size: CGFloat, _ command: Music.Command, _ name: String) -> some View {
        Button { music.send(command) } label: { Image(systemName: icon).font(.system(size: size)).frame(width: 32, height: 36) }
            .buttonStyle(Press()).help(name).accessibilityLabel(name)
    }

    private var shelf: some View {
        Group {
            if island.shelf.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 24))
                    Text("Drop files here, then drag them out anywhere").font(.system(size: 12))
                }
                .foregroundColor(.white.opacity(0.7))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.white.opacity(island.targeted ? 0.8 : 0.25), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
            } else {
                HStack(spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(island.shelf) { item in
                                VStack(spacing: 4) {
                                    Image(nsImage: item.icon).resizable().frame(width: 52, height: 52)
                                    Text(item.name).font(.system(size: 10)).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
                                }
                                .frame(width: 76)
                                .contentShape(Rectangle())
                                .onDrag { item.url.map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider() }
                                .onTapGesture(count: 2) { if let url = item.url { NSWorkspace.shared.open(url) } }
                                .help(item.name)
                            }
                        }
                    }
                    Button { island.shelf = [] } label: {
                        Text("Clear").font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 28)
                            .background(Capsule().fill(Color.white.opacity(0.14)))
                    }
                    .buttonStyle(Press()).help("Lets go of these. The files stay where they are.")
                }
            }
        }
    }

    private var downloads: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !SorterLink.running {
                Text("Downloads Sorter isn't running.").font(.system(size: 13))
                pill("Open it") { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Downloads Sorter.app")) }
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    if filed.recent.isEmpty { Text("Nothing filed yet").font(.system(size: 12)).foregroundColor(.white.opacity(0.75)) }
                    ForEach(filed.recent, id: \.self) { path in
                        Button {
                            let url = path.hasPrefix("/") ? URL(fileURLWithPath: path)
                                : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/\(path)")
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        } label: {
                            HStack(spacing: 6) {
                                Text((path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 4)
                                Text(((path as NSString).deletingLastPathComponent as NSString).lastPathComponent)
                                    .foregroundColor(.white.opacity(0.75)).fixedSize()
                            }
                            .font(.system(size: 12))
                        }
                        .buttonStyle(Press()).help("Show in Finder")
                    }
                }
                HStack(spacing: 26) {
                    toggle("Sort downloads", Binding(get: { !paused }, set: { paused = !$0; SorterLink.send($0 ? "resume" : "pause") }))
                    toggle("Name screenshots", Binding(get: { naming }, set: { naming = $0; SorterLink.send($0 ? "names-on" : "names-off") }))
                }
                HStack(spacing: 8) {
                    pill("Undo last") { SorterLink.send("undo") }
                    pill("Sort now") { SorterLink.send("sort") }
                    Spacer()
                    pill("Open Downloads") { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { paused = SorterLink.flag("paused", false); naming = SorterLink.flag("naming", true) }
    }

    private func pill(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 26)
                .background(Capsule().fill(Color.white.opacity(0.14)))
        }
        .buttonStyle(Press())
    }

    private var options: some View {
        VStack(spacing: 9) {
            HStack(alignment: .top, spacing: 26) {
                VStack(spacing: 9) {
                    toggle("Live wallpaper", $settings.wallpaper)
                    toggle("Lid sound (piano)", $settings.piano)
                }
                VStack(spacing: 9) {
                    toggle("Hand gestures", $settings.gestures)
                    HStack(spacing: 6) {
                        Text("Try").font(.system(size: 13))
                        Spacer()
                        pill("Opening") { Opening.shared.play() }.disabled(!settings.wallpaper)
                        pill("Piano") { Lid.shared.preview() }.disabled(!settings.piano)
                    }.frame(height: 17)
                }
            }
            Text("Gestures: hold up your palm to pause, swipe to skip. The camera is on while music plays.")
                .font(.system(size: 10.5)).foregroundColor(.white.opacity(0.75)).frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                toggle("Open at login", Binding(get: { atLogin }, set: { wanted in
                    if wanted { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                    atLogin = SMAppService.mainApp.status == .enabled
                })).frame(width: 200)
                Spacer()
                Button { NSApp.terminate(nil) } label: {
                    Text("Quit Pip").font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 26)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }
                .buttonStyle(Press())
            }
        }
    }

    private func toggle(_ name: String, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(name).font(.system(size: 13))
            Spacer()
            Toggle(name, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.mini)
        }
    }
}

final class FirstClickHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Opens the island when the pointer rests on the notch or drags a file near it.
final class IslandWindow {
    static let shared = IslandWindow()
    private var panel: GlassPanel?
    private var monitors: [Any] = []
    private var dwell: DispatchWorkItem?
    private var watch: Timer?
    private var awaySince: Date?
    private var dragCount = 0
    private var notchRect = NSRect.zero

    func start() {
        guard let screen = NSScreen.home else { return }
        let notch = screen.notch
        let width = IslandView.most.width + 40, height = IslandView.most.height + 24
        let frame = NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height, width: width, height: height)
        notchRect = NSRect(x: screen.frame.midX - notch.width / 2, y: screen.frame.maxY - notch.height, width: notch.width, height: notch.height + 1)
        if let panel { panel.setFrame(frame, display: true); return }
        let panel = GlassPanel(frame: frame, level: .init(Int(CGWindowLevelForKey(.mainMenuWindow)) + 3),
                               behavior: [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle])
        panel.ignoresMouseEvents = true
        panel.contentView = FirstClickHost(rootView: IslandView(notch: notch))
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        self.panel = panel
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in self?.type(false) }
        dragCount = NSPasteboard(name: .drag).changeCount
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] in self?.pointer($0) }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] in self?.pointer($0); return $0 }) { monitors.append(m) }
    }

    private func pointer(_ event: NSEvent) {
        guard !Island.shared.open else { return }
        let spot = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown: dragCount = NSPasteboard(name: .drag).changeCount
        case .leftMouseDragged:
            guard notchRect.insetBy(dx: -70, dy: -50).contains(spot) else { return }
            let board = NSPasteboard(name: .drag)
            if board.changeCount != dragCount, board.types?.contains(.fileURL) == true { Island.shared.page = .shelf; show() }
        default:
            if notchRect.contains(spot) {
                guard dwell == nil else { return }
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.dwell = nil
                    if self.notchRect.contains(NSEvent.mouseLocation) { Island.shared.page = .home; self.show() }
                }
                dwell = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
            } else { dwell?.cancel(); dwell = nil }
        }
    }

    func show() {
        guard let panel, !Island.shared.open else { return }
        Island.shared.open = true
        panel.ignoresMouseEvents = false
        awaySince = nil
        Usage.shared.poll(olderThan: 30)
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(t, forMode: .common)
        watch = t
    }

    func pose(_ page: Island.Page?) { Island.shared.page = page ?? .home; Island.shared.open = page != nil }   // For `--tour`.

    /// Takes the keyboard for the tasks page, or gives it back to the app that had it.
    func type(_ wanted: Bool) {
        guard let panel, wanted != Island.shared.typing else { return }
        Island.shared.typing = wanted
        let had = panel.isKeyWindow
        panel.takesKeys = wanted
        if wanted { panel.makeKey() } else if had { panel.orderOut(nil); panel.orderFrontRegardless() }
    }

    private func check() {
        guard let panel else { return }
        let size = IslandView.openSize(CGSize(width: notchRect.width, height: notchRect.height - 1))
        let area = NSRect(x: panel.frame.midX - size.width / 2 - 8, y: panel.frame.maxY - size.height - 12, width: size.width + 16, height: size.height + 24)
        let inside = area.contains(NSEvent.mouseLocation), held = NSEvent.pressedMouseButtons != 0
        // The window is taller than what's drawn, so clicks below that go to whatever is underneath.
        if !held { panel.ignoresMouseEvents = !inside }
        if inside || held || Island.shared.typing { awaySince = nil; return }
        if awaySince == nil { awaySince = Date() }
        if Date().timeIntervalSince(awaySince!) > 0.35 {
            watch?.invalidate(); watch = nil
            Island.shared.open = false
            panel.ignoresMouseEvents = true
        }
    }
}
