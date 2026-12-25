import AppKit

/// Claude limits, asked from Claude Code's own `/usage` command every two minutes. No model call and no cost.
final class Usage: ObservableObject {
    static let shared = Usage()
    struct Row: Identifiable, Equatable {
        var id: String
        var used: Double
        var reset: Date?
        func countdown(_ now: Date) -> String {
            guard let reset else { return id }
            let m = Int((reset.timeIntervalSince(now) / 60).rounded(.up))
            return m <= 0 ? "resetting" : m < 60 ? "\(m)m left" : m < 1440 ? "\(m / 60)h \(m % 60)m left" : "\(m / 1440)d \(m % 1440 / 60)h left"
        }
    }
    @Published var rows: [Row] = []
    @Published var updated = Date.distantPast
    private var asked = Date.distantPast
    @Published private(set) var asking = false
    private var activity: NSObjectProtocol?

    var fresh: Bool { Date().timeIntervalSince(updated) < 600 }
    var main: Row? { fresh ? rows.first { $0.id == "5-hour" } : nil }

    func start() {
        // Keeps App Nap from stretching the timer.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Keeping Claude usage current")
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { self?.ask() }
        }
        ask()
    }

    /// Asks Claude for the limits right now, for the refresh button. Ignored while a check is already running.
    func refresh() { ask() }

    func poll(olderThan seconds: Double = 115) {
        let failed = asked > updated
        if Date().timeIntervalSince(asked) >= (failed ? 45 : seconds) { ask() }
    }

    private func ask() {
        guard !asking else { return }
        asking = true
        asked = Date()
        DispatchQueue.global(qos: .utility).async {
            let rows = Usage.fetch()
            DispatchQueue.main.async {
                self.asking = false
                if !rows.isEmpty { self.rows = rows; self.updated = Date() }
            }
        }
    }

    static func fetch() -> [Row] {
        let home = NSHomeDirectory()
        guard let claude = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return [] }
        let folder = URL(fileURLWithPath: "\(home)/Library/Caches/local.shaunak.pip")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: claude)
        process.arguments = ["-p", "/usage", "--output-format", "json", "--no-session-persistence",
                             "--strict-mcp-config", "--setting-sources", ""]
        process.currentDirectoryURL = folder
        process.environment = ["HOME": home, "USER": NSUserName(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return [] }
        let stop = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: stop)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        stop.cancel()
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let text = json["result"] as? String else { return [] }
        return parse(text)
    }

    static func parse(_ text: String) -> [Row] {
        guard let pattern = try? NSRegularExpression(pattern: #"^Current (session|week \(([^)]*)\)): (\d+)% used(?:.*resets (.+?) \(([^)]+)\))?"#,
                                                     options: .anchorsMatchLines) else { return [] }
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            func part(_ i: Int) -> String { Range(match.range(at: i), in: text).map { String(text[$0]) } ?? "" }
            guard let used = Double(part(3)) else { return nil }
            return Row(id: part(1) == "session" ? "5-hour" : part(2) == "all models" ? "Weekly" : part(2),
                       used: used, reset: date(part(4), zone: part(5)))
        }
    }

    static func date(_ text: String, zone: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: zone) ?? .current
        formatter.amSymbol = "am"
        formatter.pmSymbol = "pm"
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = formatter.timeZone
        formatter.defaultDate = calendar.date(from: calendar.dateComponents([.year], from: Date()))
        for format in ["MMM d 'at' h:mma", "MMM d 'at' ha"] {
            formatter.dateFormat = format
            guard let parsed = formatter.date(from: text) else { continue }
            return parsed < Date().addingTimeInterval(-2 * 86_400) ? calendar.date(byAdding: .year, value: 1, to: parsed) : parsed
        }
        return nil
    }
}

/// Talks to Downloads Sorter, which has no menu bar icon of its own any more.
enum SorterLink {
    static let id = "local.shaunak.downloads-sorter"
    static func send(_ command: String) {
        DistributedNotificationCenter.default().postNotificationName(.init("\(id).command"), object: command, userInfo: nil, deliverImmediately: true)
    }
    static func flag(_ key: String, _ standard: Bool) -> Bool {
        CFPreferencesAppSynchronize(id as CFString)
        return CFPreferencesCopyAppValue(key as CFString, id as CFString) as? Bool ?? standard
    }
    static var running: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }
}

/// Notices when Downloads Sorter files something.
final class Filed: ObservableObject {
    static let shared = Filed()
    private let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Downloads Sorter/moves.json")
    private var stamp: Date?
    private var count: Int?
    @Published var recent: [String] = []   // Newest first, relative to Downloads.

    func poll() {
        let changed = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]) as? Date
        guard let changed, changed != stamp else { return }
        stamp = changed
        guard let data = try? Data(contentsOf: file),
              let moves = try? JSONSerialization.jsonObject(with: data) as? [[String: String]] else { return }
        defer { count = moves.count }
        recent = moves.suffix(2).reversed().compactMap { $0["to"] }
        guard let count, moves.count > count, let to = moves.last?["to"] else { return }
        Island.shared.say("tray.and.arrow.down.fill", Filed.message(to, added: moves.count - count))
    }

    static func message(_ to: String, added: Int) -> String {
        let folder = ((to as NSString).deletingLastPathComponent as NSString).lastPathComponent
        return added > 1 ? "Filed \(added) downloads" : "Filed in \(folder)"
    }
}
