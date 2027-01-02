import AppKit
import SwiftUI

/// Hears from Claude Code when it finishes or needs an answer. Its hooks run `Pip --agent-event`, which passes on only what's in `Event`.
final class Agents: ObservableObject {
    static let shared = Agents()
    static let channel = Notification.Name("local.shaunak.pip.agent")
    enum Kind: String { case done, needs, failed, gone }

    struct Event: Equatable {
        var session: String, kind: Kind, place: String, app: String
        var words: String {
            switch kind {
            case .needs: return "Claude needs you in \(place)"
            case .failed: return "Claude hit an error in \(place)"
            default: return "Claude finished in \(place)"
            }
        }
        var icon: String { kind == .needs ? "hand.raised.fill" : kind == .failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill" }
    }
    struct Waiting: Identifiable, Equatable { var event: Event, at: Date; var id: String { event.session } }

    @Published private(set) var waiting: [Waiting] = []   // Newest first, one for each session.
    var needy: Bool { waiting.contains { $0.event.kind == .needs } }

    func start() {
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(heard), name: Self.channel, object: nil, suspensionBehavior: .deliverImmediately)
        // Going to the app that Claude runs in counts as having seen it.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let app = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier else { return }
            self.seen(app)
        }
    }

    @objc private func heard(_ note: Notification) {
        guard Settings.shared.agents, let info = note.userInfo as? [String: String], let kind = info["kind"].flatMap(Kind.init) else { return }
        let event = Event(session: String((info["session"] ?? "").prefix(80)), kind: kind, place: String((info["place"] ?? "").prefix(60)), app: String((info["app"] ?? "").prefix(120)))
        take(event, front: NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "", Date())
    }

    /// `front` is the app being used. When that's where Claude runs, a quick word is enough.
    func take(_ event: Event, front: String, _ now: Date) {
        waiting.removeAll { $0.id == event.session || now.timeIntervalSince($0.at) > 3 * 3600 }
        guard event.kind != .gone else { return }
        let here = !event.app.isEmpty && front == event.app
        if !here { waiting = Array(([Waiting(event: event, at: now)] + waiting).prefix(6)) }
        Island.shared.say(event.icon, event.words, for: here ? 2.5 : event.kind == .needs ? 8 : 5)
    }
    func seen(_ app: String) { if waiting.contains(where: { $0.event.app == app }) { waiting.removeAll { $0.event.app == app } } }
    func clear() { waiting = [] }
    func dismiss(_ id: String) { waiting.removeAll { $0.id == id } }

    func open(_ item: Waiting) {
        dismiss(item.id)
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.event.app) { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }

    /// Turns a hook's JSON into an event, or nil when there's nothing to say.
    static func read(_ data: Data, _ env: [String: String]) -> Event? {
        // Something else running Claude once in the background, not a conversation.
        guard env["CLAUDE_CODE_ENTRYPOINT"] != "sdk-cli", let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = all["hook_event_name"] as? String, all["agent_id"] == nil else { return nil }
        let kind: Kind
        switch name {
        case "Stop":
            // It's only resting until its own helpers report back.
            let busy = (all["background_tasks"] as? [[String: Any]] ?? []).contains { ["subagent", "workflow", "teammate"].contains($0["type"] as? String ?? "") && $0["status"] as? String == "running" }
            if busy { return nil }
            kind = .done
        case "StopFailure": kind = .failed
        case "Notification":
            guard ["permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input"].contains(all["notification_type"] as? String ?? "") else { return nil }
            kind = .needs
        case "UserPromptSubmit", "SessionEnd", "Interrupt": kind = .gone
        default: return nil
        }
        let folder = all["cwd"] as? String ?? ""
        let place = folder.contains("com.raycast.agents") ? "Raycast" : folder == NSHomeDirectory() ? "your home folder" : (folder as NSString).lastPathComponent
        return Event(session: all["session_id"] as? String ?? "", kind: kind, place: place.isEmpty ? "a folder" : place, app: env["__CFBundleIdentifier"] ?? "")
    }

    /// The `--agent-event` side. Never prints, because Claude would read it.
    static func pass() -> Never {
        if let event = read(FileHandle.standardInput.readDataToEndOfFile(), ProcessInfo.processInfo.environment) {
            DistributedNotificationCenter.default().postNotificationName(channel, object: nil, userInfo: ["session": event.session, "kind": event.kind.rawValue, "place": event.place, "app": event.app], deliverImmediately: true)
        }
        exit(0)
    }
}

/// One waiting Claude, on the home page.
struct AgentRow: View {
    let item: Agents.Waiting
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.event.icon).font(.system(size: 12)).foregroundColor(item.event.kind == .done ? Color(red: 0.45, green: 0.88, blue: 0.72) : Color(red: 1, green: 0.72, blue: 0.3))
            Text(item.event.words).font(.system(size: 12, weight: .medium)).lineLimit(1)
            Spacer(minLength: 0)
            if !item.event.app.isEmpty {
                Button { Agents.shared.open(item) } label: {
                    Text("Open").font(.system(size: 11.5, weight: .medium)).padding(.horizontal, 11).frame(height: 22).background(Capsule().fill(Color.white.opacity(0.16)))
                }
                .buttonStyle(Press())
            }
            Button { Agents.shared.dismiss(item.id) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundColor(.white.opacity(0.75)).frame(width: 20, height: 22) }
                .buttonStyle(Press()).help("Dismiss").accessibilityLabel("Dismiss")
        }
        .frame(height: 26)
    }
}
