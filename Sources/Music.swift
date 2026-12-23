import AppKit

/// Follows Spotify and Apple Music through the notices they broadcast, and controls them with AppleScript.
final class Music: NSObject, ObservableObject {
    static let shared = Music()
    struct Track: Equatable {
        var app: String
        var title: String
        var artist: String
        var playing: Bool
        var duration: Double
        var position: Double
        var at: Date
        func elapsed(_ now: Date) -> Double {
            min(duration, max(0, position + (playing ? now.timeIntervalSince(at) : 0)))
        }
    }
    @Published var track: Track?
    @Published var art: NSImage?
    private(set) var lastPlayed = Date.distantPast
    private var artKey = ""
    private let queue = DispatchQueue(label: "pip.music", qos: .userInitiated)
    var playing: Bool { track?.playing == true }

    func start() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(spotify), name: .init("com.spotify.client.PlaybackStateChanged"),
                           object: nil, suspensionBehavior: .deliverImmediately)
        center.addObserver(self, selector: #selector(apple), name: .init("com.apple.Music.playerInfo"),
                           object: nil, suspensionBehavior: .deliverImmediately)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(quit),
                                                          name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        refresh()
    }

    static func running(_ app: String) -> Bool {
        let id = app == "Spotify" ? "com.spotify.client" : "com.apple.Music"
        return !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
    }

    @objc private func spotify(_ note: Notification) { take(note, "Spotify", "Duration") }
    @objc private func apple(_ note: Notification) { take(note, "Music", "Total Time") }
    @objc private func quit(_ note: Notification) {
        if let track, !Music.running(track.app) { set(nil) }
    }

    private func take(_ note: Notification, _ app: String, _ durationKey: String) {
        guard let info = note.userInfo, let state = info["Player State"] as? String else { return }
        guard state != "Stopped", let title = info["Name"] as? String else { if track?.app == app { set(nil) }; return }
        // Don't let a paused player replace one that's playing.
        if state != "Playing", let track, track.playing, track.app != app { return }
        let new = Track(app: app, title: title, artist: info["Artist"] as? String ?? "", playing: state == "Playing",
                        duration: ((info[durationKey] as? NSNumber)?.doubleValue ?? 0) / 1000,
                        position: (info["Playback Position"] as? NSNumber)?.doubleValue ?? 0, at: Date())
        set(new)
    }

    private func set(_ new: Track?) {
        if playing || new?.playing == true { lastPlayed = Date() }
        track = new
        let key = new.map { "\($0.app)|\($0.title)|\($0.artist)" } ?? ""
        guard key != artKey else { return }
        artKey = key
        art = nil
        guard let new, new.app == "Spotify" else { return }
        run("tell application \"Spotify\" to get artwork url of current track") { [weak self] text in
            guard let text, let url = URL(string: text), url.scheme == "https" else { return }
            URLSession.shared.dataTask(with: url) { data, _, _ in
                guard let data, let image = NSImage(data: data) else { return }
                DispatchQueue.main.async { if self?.artKey == key { self?.art = image } }
            }.resume()
        }
    }

    /// Asks Spotify what's on, for when Pip starts mid-song.
    func refresh() {
        guard Music.running("Spotify") else { return }
        run("""
        tell application "Spotify"
        set t to current track
        return (player state as string) & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (duration of t) & linefeed & (player position)
        end tell
        """) { [weak self] text in
            guard let self, let parts = text?.components(separatedBy: "\n"), parts.count == 5, parts[0] != "stopped" else { return }
            self.set(Track(app: "Spotify", title: parts[1], artist: parts[2], playing: parts[0] == "playing",
                           duration: (Double(parts[3]) ?? 0) / 1000, position: Double(parts[4]) ?? 0, at: Date()))
        }
    }

    enum Command: String { case toggle = "playpause", next = "next track", previous = "previous track" }
    func send(_ command: Command) {
        guard let app = track?.app ?? ["Spotify", "Music"].first(where: Music.running) else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Spotify.app"))
            return
        }
        guard Music.running(app) else { return }
        run("tell application \"\(app)\" to \(command.rawValue)") { _ in }
    }

    private func run(_ source: String, _ done: @escaping (String?) -> Void) {
        queue.async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", source]
            let out = Pipe(), err = Pipe()
            process.standardOutput = out
            process.standardError = err
            guard (try? process.run()) != nil else { return }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let problem = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
            DispatchQueue.main.async {
                if problem.contains("-1743") {
                    Island.shared.say("lock.fill", "Allow Pip under Privacy & Security > Automation")
                }
                done(process.terminationStatus == 0 ? text : nil)
            }
        }
    }
}
