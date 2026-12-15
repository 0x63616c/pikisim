import SwiftUI

@main
struct CounterApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var count = 0

    var body: some View {
        VStack(spacing: 20) {
            Text("Piki Counter")
                .font(.title)
                .fontWeight(.bold)

            Text("Tapped \(count) times")
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("counter-label")

            HStack(spacing: 12) {
                Button("Decrement") {
                    count -= 1
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("decrement-btn")

                Button("Increment") {
                    count += 1
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("increment-btn")
            }

            Button("Reset") {
                count = 0
            }
            .foregroundStyle(.red)
            .accessibilityIdentifier("reset-btn")
        }
        .padding(24)
    }
}
