import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Control-Option-A brings up the plaque, over whatever's open. Claude's answer is engraved on it.
final class Ask: ObservableObject {
    static let shared = Ask()
    @Published var question = ""
    @Published private(set) var asked = ""
    @Published private(set) var answer = ""
    @Published private(set) var thinking = false
    @Published private(set) var shown = false
    private var panel: KeyPanel?
    private var hotKey: EventHotKeyRef?, handler: EventHandlerRef?
    private var process: Process?
    private var outside: Any?
    private var past: [(String, String)] = []
    static let size = CGSize(width: 620, height: 360)

    func start() {
        guard hotKey == nil else { return }
        if handler == nil {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in DispatchQueue.main.async { Ask.shared.toggle() }; return noErr }, 1, &kind, nil, &handler)
        }
        RegisterEventHotKey(UInt32(kVK_ANSI_A), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x50697041, id: 1), GetApplicationEventTarget(), 0, &hotKey)
    }
    func stop() { if let hotKey { UnregisterEventHotKey(hotKey) }; hotKey = nil; close() }

    func toggle() { shown ? close() : open() }

    func open() {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let panel = self.panel ?? {
            let new = KeyPanel(Self.size, level: .floating)
            new.contentView = FirstClickHost(rootView: AskView())
            new.typed = { [weak self] e in if e.keyCode == 53 { self?.close(); return true }; return false }
            return new
        }()
        self.panel = panel
        // Right over the plaque on the wall.
        let middle = screen.frame.maxY - screen.frame.height * 1540 / 1912
        panel.setFrame(CGRect(x: screen.frame.midX - Self.size.width / 2, y: max(screen.frame.minY, middle - Self.size.height / 2), width: Self.size.width, height: Self.size.height), display: true)
        question = ""
        asked = ""
        answer = ""
        past = []
        panel.makeKeyAndOrderFront(nil)
        shown = true
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() }
    }

    func close() {
        guard shown else { return }
        shown = false
        process?.terminate()
        process = nil
        thinking = false
        if let outside { NSEvent.removeMonitor(outside) }
        outside = nil
        let old = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if !self.shown { old?.orderOut(nil) } }
    }

    func send() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !thinking else { return }
        question = ""
        asked = text
        answer = ""
        thinking = true
        let earlier = past.suffix(3).map { "Earlier question: \($0.0)\nEarlier answer: \($0.1)\n\n" }.joined()
        let scene = Dressing.words("title", Painting.shared.name, Music.shared.track, "", Date(), Date()).joined(separator: ", ")
        process = Self.run(earlier + text, scene) { [weak self] said in
            guard let self, self.shown, self.asked == text else { return }
            self.thinking = false
            self.process = nil
            self.answer = said ?? "No answer came. Check the internet and your Claude limit, then ask again."
            if let said { self.past.append((text, said)) }
        }
    }

    /// Runs Claude Code once with no tools, no files and nothing saved.
    static func run(_ text: String, _ scene: String, _ done: @escaping (String?) -> Void) -> Process? {
        let home = NSHomeDirectory()
        guard let claude = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"].first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { done(nil); return nil }
        let folder = URL(fileURLWithPath: "\(home)/Library/Caches/local.shaunak.pip")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let process = Process(), into = Pipe(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: claude)
        process.arguments = ["-p", "--model", "haiku", "--tools", "", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "", "--system-prompt",
                             "Your answer is engraved on a small brass plaque under a framed picture (\(scene)). Answer the question directly and correctly in plain text, at most 45 words, with no markdown, lists or preamble. Mention the picture only if asked about it. Say so if you don't know."]
        process.currentDirectoryURL = folder
        process.environment = ["HOME": home, "USER": NSUserName(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardInput = into
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { done(nil); return nil }
        DispatchQueue.global(qos: .userInitiated).async {
            into.fileHandleForWriting.write(Data(text.utf8))
            try? into.fileHandleForWriting.close()
            let stop = DispatchWorkItem { process.terminate() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: stop)
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            stop.cancel()
            let said = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async { done(process.terminationStatus == 0 && !said.isEmpty ? said : nil) }
        }
        return process
    }

    // For `--check`.
    func pose(_ asked: String, _ answer: String) { self.asked = asked; self.answer = answer; shown = true }
}

struct AskView: View {
    @ObservedObject var ask = Ask.shared
    var still = false   // Text fields don't draw in `--check`.
    @FocusState private var typing: Bool
    private let ink = Color(red: 0.065, green: 0.04, blue: 0.015)

    var body: some View {
        VStack(spacing: 9) {
            if !ask.asked.isEmpty {
                Text(ask.asked).font(.custom("Baskerville-Italic", size: 14)).foregroundColor(ink.opacity(0.85)).lineLimit(2)
                if ask.thinking {
                    TimelineView(.periodic(from: .now, by: 0.35)) { c in
                        Text(String(repeating: "· ", count: Int(c.date.timeIntervalSinceReferenceDate / 0.35) % 3 + 1)).font(.custom("Baskerville-SemiBold", size: 20)).foregroundColor(ink)
                    }.frame(height: 22)
                } else {
                    Text(ask.answer).font(.custom("Baskerville-SemiBold", size: 17)).foregroundColor(ink).lineSpacing(2).multilineTextAlignment(.center)
                        .shadow(color: Color(red: 0.95, green: 0.82, blue: 0.56).opacity(0.5), radius: 0, y: 0.8)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                Rectangle().fill(ink.opacity(0.3)).frame(height: 1).padding(.horizontal, 60)
            }
            ZStack {
                if ask.question.isEmpty { Text(ask.asked.isEmpty ? "Ask the painting" : "Ask another").foregroundColor(ink.opacity(0.62)) }
                if !still {
                    TextField("", text: $ask.question).textFieldStyle(.plain).multilineTextAlignment(.center).foregroundColor(ink)
                        .focused($typing).onSubmit { ask.send() }.accessibilityLabel("Ask the painting")
                }
            }
            .font(.custom("Baskerville-SemiBold", size: ask.asked.isEmpty ? 18 : 15))
        }
        .padding(.vertical, 15).padding(.horizontal, 46)
        .frame(width: ask.asked.isEmpty ? 330 : 500)
        .background(Brass())
        .frame(width: Ask.size.width, height: Ask.size.height)
        .scaleEffect(ask.shown ? 1 : 0.94).opacity(ask.shown ? 1 : 0)
        .animation(still ? nil : .spring(response: 0.3, dampingFraction: 0.85), value: ask.shown)
        .animation(still ? nil : .spring(response: 0.32, dampingFraction: 0.88), value: ask.answer)
        .animation(still ? nil : .spring(response: 0.32, dampingFraction: 0.88), value: ask.asked)
        .onChange(of: ask.shown) { if $0 { typing = true } }
        .onAppear { typing = true }
    }
}

struct Brass: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        shape.fill(LinearGradient(stops: [.init(color: Color(red: 0.62, green: 0.49, blue: 0.28), location: 0), .init(color: Color(red: 0.47, green: 0.36, blue: 0.19), location: 0.42),
                                          .init(color: Color(red: 0.55, green: 0.43, blue: 0.235), location: 0.6), .init(color: Color(red: 0.36, green: 0.265, blue: 0.135), location: 1)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color(red: 0.92, green: 0.78, blue: 0.5).opacity(0.7), Color.black.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
            .overlay(HStack { screw; Spacer(); screw }.padding(.horizontal, 10))
            .shadow(color: .black.opacity(0.65), radius: 14, x: 2, y: 8)
    }
    private var screw: some View {
        ZStack {
            Circle().fill(Color(red: 0.17, green: 0.12, blue: 0.055)).frame(width: 9, height: 9)
            Circle().fill(Color(red: 0.6, green: 0.47, blue: 0.27)).frame(width: 7.5, height: 7.5)
            Rectangle().fill(Color(red: 0.12, green: 0.08, blue: 0.03)).frame(width: 6, height: 1).rotationEffect(.degrees(-32))
        }
    }
}
