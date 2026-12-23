import AppKit
import EventKit

/// The next thing in Apple Calendar, with its video call link.
final class Agenda: ObservableObject {
    static let shared = Agenda()
    struct Event: Equatable {
        var title: String, start: Date, end: Date, call: URL?
        func countdown(_ now: Date) -> String {
            let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
            return minutes <= 0 ? "now" : minutes < 60 ? "in \(minutes) min" : "at " + start.formatted(date: .omitted, time: .shortened)
        }
    }
    @Published var next: Event?
    private let store = EKEventStore()
    private var looked = Date.distantPast
    private var told: Date?
    private var granted: Bool { EKEventStore.authorizationStatus(for: .event) == .authorized }

    /// `then` runs once the calendar question has been answered.
    func ask(_ then: @escaping () -> Void) {
        guard EKEventStore.authorizationStatus(for: .event) == .notDetermined else { return then() }
        store.requestAccess(to: .event) { _, _ in DispatchQueue.main.async { self.looked = .distantPast; then() } }
    }

    func start() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.looked = .distantPast }
    }

    func poll() {
        guard Settings.shared.agenda, granted else { if next != nil { next = nil }; return }
        let now = Date()
        if now.timeIntervalSince(looked) > 60 {
            looked = now
            let span = store.predicateForEvents(withStart: now.addingTimeInterval(-600), end: now.addingTimeInterval(12 * 3600), calendars: nil)
            let new = store.events(matching: span)
                .filter { e in !e.isAllDay && e.status != .canceled && e.endDate > now && e.startDate > now.addingTimeInterval(-600)
                    && !(e.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined } }
                .min { $0.startDate < $1.startDate }
                .map { Event(title: $0.title ?? "Event", start: $0.startDate, end: $0.endDate,
                             call: Self.link(in: [$0.url?.absoluteString, $0.location, $0.notes].compactMap { $0 }.joined(separator: "\n"))) }
            if new != next { next = new }
        }
        if let next, told != next.start, (0...300).contains(next.start.timeIntervalSince(now)) {
            told = next.start
            Island.shared.say("calendar", "\(next.title) \(next.countdown(now))", for: 6)
        }
    }

    static func link(in text: String) -> URL? {
        let calls = #"https://([a-z0-9-]+\.)*(zoom\.us/(j|my|w)/|meet\.google\.com/|teams\.microsoft\.com/|teams\.live\.com/|webex\.com/)[^\s<>"]+"#
        return text.range(of: calls, options: [.regularExpression, .caseInsensitive]).flatMap { URL(string: String(text[$0])) }
    }
}
