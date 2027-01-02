import AppKit
import SwiftUI

/// A short to-do list, kept in a file so it's still there after Pip quits.
final class Tasks: ObservableObject {
    static let shared = Tasks(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Pip/tasks.json"))
    struct Item: Codable, Identifiable, Equatable { var id = UUID(), title: String, done: Date? = nil }

    @Published private(set) var all: [Item] = []
    @Published var draft = ""
    private let file: URL?

    init(_ file: URL?) {
        self.file = file
        guard let file, let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode([Item].self, from: data) { all = saved }
        else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970))")) }
    }

    var open: [Item] { all.filter { $0.done == nil } }
    /// Open ones in the order they were added, then the ticked ones, newest first.
    var sorted: [Item] { open + all.filter { $0.done != nil }.sorted { $0.done! > $1.done! } }

    @discardableResult func add(_ text: String) -> Bool {
        let title = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !title.isEmpty else { return false }
        all.append(Item(title: String(title.prefix(300))))
        save()
        return true
    }
    func toggle(_ id: UUID) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        all[i].done = all[i].done == nil ? Date() : nil
        save()
    }
    func remove(_ id: UUID) { all.removeAll { $0.id == id }; save() }
    func show(_ items: [Item]) { all = items }   // For `--check`.
    func clearDone() { all.removeAll { $0.done != nil }; save() }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(all) else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        } catch { Island.shared.say("exclamationmark.triangle.fill", "Couldn't save your tasks", for: 5) }
    }
}

struct TaskRow: View {
    let item: Tasks.Item
    var compact = false
    @State private var inside = false

    var body: some View {
        HStack(spacing: 4) {
            Button { withAnimation(.easeOut(duration: 0.18)) { Tasks.shared.toggle(item.id) } } label: {
                HStack(spacing: 9) {
                    Image(systemName: item.done == nil ? "circle" : "checkmark.circle.fill").font(.system(size: 14))
                        .foregroundColor(item.done == nil ? .white.opacity(0.7) : Color(red: 0.45, green: 0.88, blue: 0.72))
                    Text(item.title).font(.system(size: 12.5)).lineLimit(1).strikethrough(item.done != nil)
                        .foregroundColor(.white.opacity(item.done == nil ? 1 : 0.6))
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(Press()).help(item.title).accessibilityLabel(item.title).accessibilityValue(item.done == nil ? "Not done" : "Done")
            if !compact {
                Button { Tasks.shared.remove(item.id) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundColor(.white.opacity(0.75)).frame(width: 20, height: 22) }
                    .buttonStyle(Press()).opacity(inside ? 1 : 0).help("Remove").accessibilityLabel("Remove \(item.title)")
            }
        }
        .padding(.leading, compact ? 0 : 6).frame(height: compact ? 24 : 27)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(inside && !compact ? 0.12 : 0)))
        .onHover { inside = $0 }
    }
}

/// The notch's tasks page.
struct TasksView: View {
    @ObservedObject var tasks = Tasks.shared
    @ObservedObject var island = Island.shared
    var still = false   // Scroll views and text fields don't draw in `--check`.
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 6) {
            field
            if tasks.all.isEmpty {
                Text("Nothing to do yet").font(.system(size: 12)).foregroundColor(.white.opacity(0.7)).frame(maxHeight: .infinity)
            } else if still { rows.frame(height: 110, alignment: .top).clipped() }
            else { ScrollView(showsIndicators: false) { rows } }
            if tasks.all.contains(where: { $0.done != nil }) {
                HStack {
                    Text("\(tasks.open.count) left").foregroundColor(.white.opacity(0.75))
                    Spacer()
                    Button { withAnimation(.easeOut(duration: 0.18)) { tasks.clearDone() } } label: { Text("Clear done").foregroundColor(.white.opacity(0.9)) }.buttonStyle(Press())
                }
                .font(.system(size: 11)).padding(.horizontal, 6)
            }
        }
    }

    private var rows: some View { VStack(spacing: 1) { ForEach(tasks.sorted) { TaskRow(item: $0) } } }

    private var field: some View {
        HStack(spacing: 9) {
            Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundColor(.white.opacity(0.7)).frame(width: 14)
            if island.typing, !still {
                TextField("Add a task", text: $tasks.draft).textFieldStyle(.plain).focused($typing)
                    .onSubmit {
                        if tasks.add(tasks.draft) { tasks.draft = ""; DispatchQueue.main.async { typing = true } } else { IslandWindow.shared.type(false) }
                    }
                    .onExitCommand { IslandWindow.shared.type(false) }
                    .onAppear { DispatchQueue.main.async { typing = true } }
            } else {
                Text(tasks.draft.isEmpty ? "Add a task" : tasks.draft).lineLimit(1).foregroundColor(.white.opacity(tasks.draft.isEmpty ? 0.65 : 1))
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 12.5)).padding(.horizontal, 9).frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.12)))
        .contentShape(Rectangle())
        .onTapGesture { IslandWindow.shared.type(true) }
        .accessibilityElement(children: island.typing ? .contain : .ignore).accessibilityLabel("Add a task").accessibilityAddTraits(.isButton)
    }
}
