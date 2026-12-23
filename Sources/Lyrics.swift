import AppKit
import Combine

/// Finds the timed words of the song that's playing on lrclib.net and keeps up with it.
final class Lyrics: ObservableObject {
    static let shared = Lyrics()
    struct Line: Equatable { var at: Double; var words: String }
    @Published var line = ""
    private var lines: [Line] = []
    private var song = ""
    private var bag = Set<AnyCancellable>()
    private var timer: Timer?

    func start() {
        Music.shared.$track.combineLatest(Settings.shared.$lyrics).receive(on: DispatchQueue.main).sink { [weak self] track, on in
            self?.follow(on ? track : nil)
        }.store(in: &bag)
    }

    private func follow(_ track: Music.Track?) {
        let key = track.map { $0.title + "|" + $0.artist } ?? ""
        if key != song {
            song = key
            lines = []
            line = ""
            if let track { find(track) { [weak self] found in if self?.song == key { self?.lines = found; self?.pace() } } }
        }
        pace()
    }

    private func pace() {
        let run = Music.shared.playing && !lines.isEmpty
        if run, timer == nil {
            let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.tick() }
            t.tolerance = 0.05
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !run {
            timer?.invalidate()
            timer = nil
            line = ""
        }
    }

    private func tick() {
        guard let track = Music.shared.track else { return }
        let new = Self.current(lines, track.elapsed(Date()) + 0.25)
        if new != line { line = new }
    }

    static func current(_ lines: [Line], _ time: Double) -> String { lines.last { $0.at <= time }?.words ?? "" }

    static func parse(_ text: String) -> [Line] {
        text.components(separatedBy: .newlines).compactMap { row in
            guard row.hasPrefix("["), let end = row.firstIndex(of: "]") else { return nil }
            let time = row[row.index(after: row.startIndex)..<end].split(separator: ":")
            guard time.count == 2, let m = Double(time[0]), let s = Double(time[1]) else { return nil }
            return Line(at: m * 60 + s, words: row[row.index(after: end)...].trimmingCharacters(in: .whitespaces))
        }
    }

    /// "Song - Remastered 2011" and "Song (feat. Someone)" are filed under "Song".
    static func plain(_ title: String) -> String {
        var t = title
        if let r = t.range(of: " - ") { t = String(t[..<r.lowerBound]) }
        if let r = t.range(of: #"\s*[\(\[](feat|ft|with|remaster).*"#, options: [.regularExpression, .caseInsensitive]) { t = String(t[..<r.lowerBound]) }
        return t
    }

    func find(_ track: Music.Track, _ done: @escaping ([Line]) -> Void) {
        func ask(_ path: String, _ query: [String: String], _ then: @escaping (Any?) -> Void) {
            var c = URLComponents(string: "https://lrclib.net/api/" + path)!
            c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            // Spelled-out plus signs, which the server would otherwise read as spaces.
            c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            var request = URLRequest(url: c.url!, timeoutInterval: 15)
            request.setValue("Pip (personal Mac app)", forHTTPHeaderField: "User-Agent")
            URLSession.shared.dataTask(with: request) { data, _, _ in
                let found = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
                DispatchQueue.main.async { then(found) }
            }.resume()
        }
        let artist = track.artist.components(separatedBy: ", ")[0]
        ask("get", ["track_name": track.title, "artist_name": artist, "duration": String(Int(track.duration.rounded()))]) { found in
            if let words = (found as? [String: Any])?["syncedLyrics"] as? String { return done(Self.parse(words)) }
            ask("search", ["track_name": Self.plain(track.title), "artist_name": artist]) { found in
                let near = (found as? [[String: Any]] ?? []).first {
                    $0["syncedLyrics"] is String && abs(($0["duration"] as? Double ?? 0) - track.duration) < 4
                }
                done(Self.parse(near?["syncedLyrics"] as? String ?? ""))
            }
        }
    }
}
