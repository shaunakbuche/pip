import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One menu bar button for all the things that used to have their own icon.
final class Everything: NSObject, NSPopoverDelegate {
    static let shared = Everything()
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var before: NSRunningApplication?

    func start() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "everything"
        item.button?.image = NSImage(systemSymbolName: "square.grid.2x2.fill", accessibilityDescription: "Everything")
        item.button?.toolTip = "Everything"
        item.button?.target = self
        item.button?.action = #selector(toggle)
        self.item = item
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: EverythingView { [weak self] in self?.popover.performClose(nil) })
    }

    @objc private func toggle() {
        guard let button = item?.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        // Typing in here needs Pip in front. The last app comes back afterwards.
        before = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}

extension Everything {
    func popoverDidClose(_ note: Notification) {
        if NSApp.isActive, let before, before != .current { before.activate(options: []) }
        before = nil
    }
}

struct EverythingView: View {
    let close: () -> Void
    @ObservedObject private var settings = Settings.shared

    init(tab: Int = 0, close: @escaping () -> Void) { self.close = close; _tab = State(initialValue: tab) }

    private struct Control: Identifiable { let id: String, icon: String, link: String }
    private let controls: [Control] = [
        .init(id: "Wi-Fi", icon: "wifi", link: "x-apple.systempreferences:com.apple.wifi-settings-extension"),
        .init(id: "Bluetooth", icon: "dot.radiowaves.left.and.right", link: "x-apple.systempreferences:com.apple.BluetoothSettings"),
        .init(id: "Sound", icon: "speaker.wave.2.fill", link: "x-apple.systempreferences:com.apple.Sound-Settings.extension"),
        .init(id: "Focus", icon: "moon.fill", link: "x-apple.systempreferences:com.apple.Focus-Settings.extension"),
        .init(id: "Displays", icon: "display", link: "x-apple.systempreferences:com.apple.Displays-Settings.extension"),
        .init(id: "Keyboard", icon: "keyboard", link: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"),
        .init(id: "Spotlight", icon: "magnifyingglass", link: "file:///System/Library/CoreServices/Spotlight.app"),
        .init(id: "Menu Bar", icon: "menubar.rectangle", link: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension"),
    ]

    private struct Program: Identifiable { let id: String, url: URL }
    private let programs: [Program] = [
        ("Raycast", "com.raycast.macos"), ("Claude", "com.anthropic.claudefordesktop"), ("Chrome", "com.google.Chrome"),
        ("Creative Cloud", "com.adobe.acc.AdobeCreativeCloud"), ("Spotify", "com.spotify.client"),
    ].compactMap { name, id in NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { Program(id: name, url: $0) } }
        + [("Cluely", "Cluely (New)"), ("KakaoTalk", "KakaoTalk"), ("X-VPN", "X-VPN"), ("Zoom", "zoom.us"), ("DisplayLink", "DisplayLink Manager")]
        .compactMap { name, file in
            let url = URL(fileURLWithPath: "/Applications/\(file).app")
            return FileManager.default.fileExists(atPath: url.path) ? Program(id: name, url: url) : nil
        }

    private let columns = Array(repeating: GridItem(.fixed(72), spacing: 6), count: 4)

    @ObservedObject private var theremin = Theremin.shared
    @ObservedObject private var keys = Keys.shared
    @State private var tab: Int
    @State private var making = false
    @State private var left = 60.0
    @State private var leftRows = 1
    @State private var rightRows = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Show", selection: $tab) { Text("Open").tag(0); Text("Extras").tag(1); Text("Notch").tag(3); Text("Windows").tag(4); Text("Wheel").tag(2) }.pickerStyle(.segmented).labelsHidden()
            switch tab { case 1: switches; case 2: wheel; case 3: notch; case 4: windows; default: launcher }
        }
        .padding(14)
        .frame(width: 334)
        .fixedSize()
    }

    private var launcher: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(controls) { control in
                    tile(control.id) {
                        Image(systemName: control.icon).font(.system(size: 16, weight: .medium))
                            .frame(width: 38, height: 38).background(Circle().fill(Color.primary.opacity(0.1)))
                    } action: { if let url = URL(string: control.link) { NSWorkspace.shared.open(url) } }
                }
            }
            Divider()
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(programs) { program in
                    tile(program.id) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: program.url.path)).resizable().frame(width: 38, height: 38)
                    } action: { NSWorkspace.shared.openApplication(at: program.url, configuration: .init()) }
                }
            }
        }
    }

    private var switches: some View {
        VStack(spacing: 10) {
            Group {
                row("Painting") {
                    Picker("Painting", selection: $settings.painting) {
                        Text("Changes with the day").tag("auto")
                        Divider()
                        Text("Monet, sunrise").tag("dawn")
                        Text("Homer, midday").tag("day")
                        Text("Turner, sunset").tag("sunset")
                        Text("Turner, night").tag("night")
                    }
                }
                row("Weather in it") {
                    Picker("Weather in it", selection: $settings.weather) {
                        Text("Same as outside").tag("real")
                        Divider()
                        Text("Rain").tag("rain")
                        Text("Snow").tag("snow")
                        Text("None").tag("off")
                    }
                }
                row("Plaque") {
                    Picker("Plaque", selection: $settings.plaque) {
                        Text("Title and painter").tag("title")
                        Text("Countdown").tag("countdown")
                        Text("None").tag("off")
                    }
                }
                if settings.plaque == "countdown" {
                    HStack(spacing: 6) {
                        Text("Days until").foregroundColor(.secondary)
                        TextField("winter break", text: $settings.untilName).textFieldStyle(.roundedBorder)
                        DatePicker("Date", selection: $settings.untilDate, displayedComponents: .date).labelsHidden().fixedSize()
                    }
                }
                flip("Album cover in the frame", $settings.album)
                flip("Light moves with the music", $settings.beat)
                flip("Tonight's real moon", $settings.moon)
            }
            Divider()
            Group {
                flip("Hide app menus", $settings.tidy).disabled(!settings.wallpaper)
                flip("Song lyrics by the notch", $settings.lyrics).disabled(!settings.tidy || !settings.wallpaper)
                flip("Next calendar event", $settings.agenda)
                flip("Clipboard history in the notch", $settings.clips)
            }
            Divider()
            Group {
                flip("Ask the painting (⌃⌥A)", $settings.asking)
                flip("Hold Fn to dictate", $settings.dictate)
                flip("Piano when the lid opens", $settings.piano)
                flip("Windows move with the lid", $settings.desktop)
                flip("Play the lid as an instrument", $theremin.on)
            }
            Divider()
            Group {
                flip("Mechanical keyboard sounds", $keys.on)
                if keys.on {
                    row("Switches") {
                        Picker("Switches", selection: $keys.kind) { ForEach(Keys.kinds, id: \.0) { Text($0.1).tag($0.0) } }
                    }
                    HStack {
                        Text("Key volume")
                        Spacer()
                        Slider(value: $keys.volume, in: 0.05...1) { Text("Key volume") } onEditingChanged: { if !$0 { keys.sample() } }
                            .labelsHidden().controlSize(.small).frame(width: 130)
                    }
                }
            }
        }
        .font(.system(size: 13))
    }

    private var notch: some View {
        VStack(alignment: .leading, spacing: 10) {
            if Glass.ready { flip("Liquid Glass", $settings.glass) }
            flip("Tell me when Claude is done or needs me", $settings.agents)
            Divider()
            Text("On the home page, from the top").foregroundColor(.secondary)
            ForEach(settings.widgets.compactMap(Widget.init)) { kind in
                HStack(spacing: 8) {
                    Image(systemName: kind.icon).frame(width: 20, height: 20)
                    Text(kind.title)
                    Spacer()
                    edit("arrow.up", "Move \(kind.title) up") { if let i = settings.widgets.firstIndex(of: kind.rawValue), i > 0 { settings.widgets.swapAt(i, i - 1) } }
                        .disabled(kind.rawValue == settings.widgets.first)
                    edit("xmark", "Remove \(kind.title)") { settings.widgets.removeAll { $0 == kind.rawValue } }
                }
            }
            let rest = Widget.allCases.filter { !settings.widgets.contains($0.rawValue) }
            if !rest.isEmpty {
                Menu("Add a widget") { ForEach(rest) { kind in Button(kind.title) { settings.widgets.append(kind.rawValue) } } }.controlSize(.small).fixedSize()
            }
            Text("Your next event and tasks only show when you have some.").font(.system(size: 11)).foregroundColor(.secondary)
        }
        .font(.system(size: 13))
    }

    private var made: Layout { Layout((left, leftRows), (100 - left, rightRows)) }

    private var windows: some View {
        VStack(alignment: .leading, spacing: 10) {
            flip("Throw windows to the edges", $settings.throwing)
            flip("Layouts by the notch", $settings.zoning)
            Text("Drag a window up to the notch and let go over a part of a layout.").font(.system(size: 11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            if settings.zoning {
                Divider()
                ForEach(settings.layouts) { layout in
                    HStack(spacing: 8) {
                        LayoutPicture(layout: layout, size: CGSize(width: 38, height: 24), ink: .primary)
                        Text(name(layout)).lineLimit(1)
                        Spacer()
                        edit("arrow.up", "Move earlier") { if let i = settings.layouts.firstIndex(of: layout), i > 0 { settings.layouts.swapAt(i, i - 1) } }
                            .disabled(layout == settings.layouts.first)
                        edit("xmark", "Remove") { settings.layouts.removeAll { $0.id == layout.id } }
                    }
                }
                let rest = Layout.more.filter { item in !settings.layouts.contains { $0.zones == item.1.zones } }
                Menu("Add a layout") {
                    ForEach(rest, id: \.0) { item in Button(item.0) { settings.layouts.append(Layout(copying: item.1)) } }
                    Divider()
                    Button("Make your own") { making = true }
                }
                .controlSize(.small).fixedSize().disabled(settings.layouts.count >= Layout.limit)
                if making, settings.layouts.count < Layout.limit {
                    HStack(alignment: .top, spacing: 12) {
                        LayoutPicture(layout: made, size: CGSize(width: 84, height: 54), ink: .primary)
                        VStack(alignment: .leading, spacing: 6) {
                            Slider(value: $left, in: 20...80, step: 5) { Text("Left width") }.labelsHidden().controlSize(.small).accessibilityLabel("Left width")
                            Stepper("Left rows: \(leftRows)", value: $leftRows, in: 1...3).controlSize(.small)
                            Stepper("Right rows: \(rightRows)", value: $rightRows, in: 1...3).controlSize(.small)
                            HStack {
                                Button("Add") { settings.layouts.append(made); making = false }
                                Button("Cancel") { making = false }
                            }.controlSize(.small)
                        }
                        .font(.system(size: 12))
                    }
                }
            }
        }
        .font(.system(size: 13))
    }

    private func name(_ layout: Layout) -> String {
        if let known = Layout.more.first(where: { $0.1.zones == layout.zones }) { return known.0 }
        let total = layout.columns.reduce(0) { $0 + $1.width }
        return layout.columns.map { "\(Int(($0.width / total * 100).rounded()))%" }.joined(separator: " and ")
    }

    private func edit(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 20) }
            .buttonStyle(Press()).help(name).accessibilityLabel(name)
    }

    private var wheel: some View {
        VStack(alignment: .leading, spacing: 10) {
            flip("App wheel (hold ⌥⇧)", $settings.wheel)
            row("Shows") {
                Picker("Shows", selection: $settings.wheelRunning) { Text("My apps").tag(false); Text("Running apps").tag(true) }
            }
            if !settings.wheelRunning {
                Divider()
                ForEach(settings.wheelApps, id: \.self) { id in
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                        HStack(spacing: 8) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20)
                            Text(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")).lineLimit(1)
                            Spacer()
                            Button { move(id) } label: { Image(systemName: "arrow.up").font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 20) }
                                .buttonStyle(Press()).disabled(id == settings.wheelApps.first).help("Move earlier")
                            Button { settings.wheelApps.removeAll { $0 == id } } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 20) }
                                .buttonStyle(Press()).help("Remove")
                        }
                    }
                }
                Button("Add an app") { add() }.controlSize(.small).disabled(settings.wheelApps.count >= Wheel.limit)
            }
        }
        .font(.system(size: 13))
    }

    private func move(_ id: String) {
        guard let i = settings.wheelApps.firstIndex(of: id), i > 0 else { return }
        settings.wheelApps.swapAt(i, i - 1)
    }

    private func add() {
        close()
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        let new = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }.filter { !settings.wheelApps.contains($0) }
        settings.wheelApps = Array((settings.wheelApps + new).prefix(Wheel.limit))
        Island.shared.say("circle.grid.cross.fill", "Added to the wheel")
    }

    private func row<Content: View>(_ name: String, @ViewBuilder _ content: () -> Content) -> some View {
        HStack { Text(name); Spacer(); content().labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize() }
    }

    private func flip(_ name: String, _ value: Binding<Bool>) -> some View {
        HStack { Text(name); Spacer(); Toggle(name, isOn: value).labelsHidden().toggleStyle(.switch).controlSize(.mini) }
    }

    private func tile<Icon: View>(_ name: String, @ViewBuilder icon: () -> Icon, action: @escaping () -> Void) -> some View {
        Button { close(); action() } label: {
            VStack(spacing: 4) {
                icon()
                Text(name).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(width: 72, height: 60)
        }
        .buttonStyle(Press()).accessibilityLabel(name)
    }
}
