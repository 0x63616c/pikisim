import Observation
import SwiftUI

@Observable
final class TodoStore {
    struct Item: Identifiable, Hashable {
        let id: String
        var title: String
        var done: Bool
    }

    var items: [Item] = [
        Item(id: "1", title: "Run on Linux CI without Mac", done: true),
        Item(id: "2", title: "Launch 10 parallel agent sims", done: false),
        Item(id: "3", title: "Verify iPhone Duo layout", done: false),
    ]

    func add(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        items.append(Item(id: "\(items.count + 1)", title: trimmed, done: false))
    }

    func toggle(id: String) {
        if let idx = items.firstIndex(where: { $0.id == id }) {
            items[idx].done.toggle()
        }
    }
}

@main
struct TodoApp: App {
    @State private var store = TodoStore()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                TodoListView(store: store)
            }
        }
    }
}

struct TodoListView: View {
    let store: TodoStore
    @State private var draft = ""
    @State private var showSummary = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Tasks")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                Spacer()
                Button("Summary") {
                    showSummary = true
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("summary-btn")
            }

            HStack(spacing: 8) {
                TextField("New task...", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("new-task-field")
                Button("Add") {
                    store.add(draft)
                    draft = ""
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("add-task-btn")
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(store.items) { item in
                        HStack(spacing: 12) {
                            Toggle(item.title, isOn: Binding(
                                get: { item.done },
                                set: { _ in store.toggle(id: item.id) }
                            ))
                            .accessibilityIdentifier("todo-toggle-\(item.id)")
                        }
                        .padding(12)
                        .background(Color.secondary.opacity(0.1))
                        .cornerRadius(12)
                    }
                }
            }

            Spacer()
        }
        .padding(20)
        .navigationTitle("Tasks")
        .sheet(isPresented: $showSummary) {
            VStack(spacing: 16) {
                Text("Progress")
                    .font(.title2)
                    .fontWeight(.bold)
                let doneCount = store.items.filter(\.done).count
                Text("\(doneCount) of \(store.items.count) completed")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("summary-count")
                Button("Done") {
                    showSummary = false
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("close-summary-btn")
            }
            .padding(24)
        }
    }
}
