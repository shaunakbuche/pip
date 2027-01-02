import AppKit
import SwiftUI

/// What can sit on the notch's home page. Settings keeps the chosen ones in order.
enum Widget: String, CaseIterable, Identifiable {
    case event, music, usage, timer, tasks, date, weather, battery
    var id: String { rawValue }
    static let first: [Widget] = [.event, .music, .usage, .timer, .tasks]

    var title: String {
        switch self {
        case .event: return "Next calendar event"
        case .music: return "Music"
        case .usage: return "Claude usage"
        case .timer: return "Timer"
        case .tasks: return "Tasks"
        case .date: return "Date"
        case .weather: return "Weather"
        case .battery: return "Battery"
        }
    }
    var icon: String {
        switch self {
        case .event: return "calendar"
        case .music: return "music.note"
        case .usage: return "gauge"
        case .timer: return "timer"
        case .tasks: return "checklist"
        case .date: return "sun.max"
        case .weather: return "cloud.sun"
        case .battery: return "battery.100"
        }
    }

    /// Roughly how wide the small ones are. The rest take a whole row.
    private var width: CGFloat? {
        switch self {
        case .usage: return 300
        case .timer: return 90
        case .date: return 110
        case .weather: return 80
        case .battery: return 70
        default: return nil
        }
    }

    /// Small widgets next to each other share a row while they fit.
    static func rows(_ order: [Widget], _ shown: (Widget) -> Bool) -> [[Widget]] {
        var rows: [[Widget]] = [], room: CGFloat = 0
        for widget in order where shown(widget) {
            guard let width = widget.width else { rows.append([widget]); room = 0; continue }
            if room >= width + 28 { rows[rows.count - 1].append(widget); room -= width + 28 } else { rows.append([widget]); room = 426 - width }
        }
        return rows
    }
    static func height(_ row: [Widget], tasks: Int) -> CGFloat {
        switch row.first {
        case .event: return 24
        case .music: return 66
        case .tasks: return CGFloat(min(tasks, 3)) * 24
        default: return 36
        }
    }
    static func gap(_ rows: Int) -> CGFloat { rows < 3 ? 14 : 10 }

    /// The ones chosen in settings that have something to show right now.
    static var now: [[Widget]] {
        rows(IslandView.posed ?? Settings.shared.widgets.compactMap(Widget.init)) {
            switch $0 {
            case .event: return Agenda.shared.next != nil
            case .tasks: return !Tasks.shared.open.isEmpty
            case .weather: return Outside.shared.degrees != nil
            default: return true
            }
        }
    }
}

/// The weather right here, filled in by Sky.
final class Outside: ObservableObject {
    static let shared = Outside()
    @Published var degrees: Int?
    @Published var code = 0
    static var american: Bool { Locale.current.measurementSystem == .us }

    static func icon(_ code: Int) -> String {
        switch code {
        case 0, 1: return "sun.max.fill"
        case 2: return "cloud.sun.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}

/// An icon with a word or two beside it, for the date, weather and battery.
struct SmallWidget: View {
    let kind: Widget
    @ObservedObject private var outside = Outside.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 7) {
                switch kind {
                case .date: line("calendar", context.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                case .weather: line(Outside.icon(outside.code), outside.degrees.map { "\($0)°" } ?? "")
                default:
                    let power = Charger.state()
                    line(power.plugged ? "battery.100.bolt" : "battery.\([0, 25, 50, 75, 100].min { abs($0 - (power.percent ?? 100)) < abs($1 - (power.percent ?? 100)) }!)", power.percent.map { "\($0)%" } ?? "No battery")
                }
            }
            .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
    @ViewBuilder private func line(_ icon: String, _ words: String) -> some View {
        Image(systemName: icon).font(.system(size: 13)).foregroundColor(.white.opacity(0.7))
        Text(words).font(.system(size: 12.5, weight: .semibold, design: .rounded)).monospacedDigit()
    }
}
