import XCTest
import Observation
import PikiProtocol
import PikiRuntime
import PikiSwiftUI
import PikiUIKit
import PikiSystemShims

// MARK: - Exact CounterApp View (matching Examples/CounterApp/Sources/CounterApp.swift)

private struct TestCounterContentView: View {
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

private struct TestCounterApp: App {
    var body: some Scene {
        WindowGroup {
            TestCounterContentView()
        }
    }
}

// MARK: - Exact TodoApp View & @Observable Model (matching Examples/TodoApp/Sources/TodoApp.swift)

@Observable
private final class TestTodoStore {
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

private struct TestTodoListView: View {
    let store: TestTodoStore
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

private struct TestTodoApp: App {
    @State private var store = TestTodoStore()

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                TestTodoListView(store: store)
            }
        }
    }
}

// MARK: - Tier 2 Runtime Tests

final class PikiRuntimeTests: XCTestCase {

    // MARK: - CounterApp End-to-End In-Process

    func testCounterAppInteractions() throws {
        let host = pikiMakeAppHost(TestCounterApp.self)

        XCTAssertTrue(host.describe().formatCompact().contains("Tapped 0 times"))

        try host.tap(ref: "increment-btn")
        try host.tap(ref: "increment-btn")
        XCTAssertTrue(host.describe().formatCompact().contains("Tapped 2 times"))

        try host.tap(ref: "decrement-btn")
        XCTAssertTrue(host.describe().formatCompact().contains("Tapped 1 times"))

        try host.tap(ref: "reset-btn")
        XCTAssertTrue(host.describe().formatCompact().contains("Tapped 0 times"))
    }

    // MARK: - @State Snapshot Save & Restore into Brand-New ViewHost

    func testStateSnapshotAndRestoreIntoFreshHost() throws {
        let host1 = pikiMakeAppHost(TestCounterApp.self)
        try host1.tap(ref: "increment-btn")
        try host1.tap(ref: "increment-btn")
        try host1.tap(ref: "increment-btn")
        XCTAssertTrue(host1.describe().formatCompact().contains("Tapped 3 times"))

        // Save snapshot and roundtrip through JSON just like PIKI_STATE_SNAPSHOT
        let snapshot = host1.snapshotState()
        XCTAssertFalse(snapshot.entries.isEmpty)
        let jsonData = try JSONEncoder().encode(snapshot)
        let decodedSnapshot = try JSONDecoder().decode(StateSnapshot.self, from: jsonData)

        // Mount into a brand-new ViewHost with a brand-new StateStore
        let host2 = pikiMakeAppHost(TestCounterApp.self)
        XCTAssertTrue(host2.describe().formatCompact().contains("Tapped 0 times"))

        host2.restoreState(decodedSnapshot)
        XCTAssertTrue(host2.describe().formatCompact().contains("Tapped 3 times"))

        // Verify further mutations continue from restored state
        try host2.tap(ref: "increment-btn")
        XCTAssertTrue(host2.describe().formatCompact().contains("Tapped 4 times"))
    }

    // MARK: - TodoApp with @Observable, TextField, Toggle, and Sheet

    func testTodoAppObservableTypingToggleAndSheet() throws {
        let host = pikiMakeAppHost(TestTodoApp.self)

        let initialCompact = host.describe().formatCompact()
        XCTAssertTrue(initialCompact.contains("Run on Linux CI without Mac"))
        XCTAssertTrue(initialCompact.contains("Launch 10 parallel agent sims"))

        // Type into new-task-field and tap add-task-btn
        try host.type(ref: "new-task-field", text: "Ship Piki v1")
        try host.tap(ref: "add-task-btn")

        let afterAdd = host.describe().formatCompact()
        XCTAssertTrue(afterAdd.contains("Ship Piki v1"), "New task should appear via @Observable re-render:\n\(afterAdd)")

        // Toggle item 2 (so 2 of 4 are now completed: item 1 + item 2)
        try host.tap(ref: "todo-toggle-2")
        let afterToggle = host.describe()
        let toggleNode = findNode(identifier: "todo-toggle-2", in: afterToggle)
        XCTAssertEqual(toggleNode?.value, "on")

        // Open Summary sheet
        try host.tap(ref: "summary-btn")
        let withSheet = host.describe().formatCompact()
        XCTAssertTrue(withSheet.contains("2 of 4 completed"), "Summary sheet should show 2 of 4 completed:\n\(withSheet)")

        // Dismiss Summary sheet via Done button
        try host.tap(ref: "close-summary-btn")
        let afterDismiss = host.describe().formatCompact()
        XCTAssertFalse(afterDismiss.contains("2 of 4 completed"), "Sheet should be dismissed:\n\(afterDismiss)")
    }

    func testDirectObservableModelMutationMarksHostDirty() {
        let store = TestTodoStore()
        let host = pikiMakeViewHost(appName: "ObservableTest") {
            TestTodoListView(store: store)
        }

        XCTAssertFalse(host.describe().formatCompact().contains("External push task"))
        store.add("External push task")
        // Without calling tap/type, describe() must see the host was marked dirty by withObservationTracking
        XCTAssertTrue(host.describe().formatCompact().contains("External push task"))
    }

    // MARK: - UnixSocketServer + UnixSocketClient Roundtrip

    func testUnixSocketRPCRoundtrip() throws {
        let host = pikiMakeAppHost(TestCounterApp.self)
        let sockPath = "/tmp/piki-test-\(UUID().uuidString.prefix(8)).sock"
        let server = UnixSocketServer(socketPath: sockPath) { req in
            host.handle(req)
        }
        try server.start()
        defer { server.stop() }

        let client = UnixSocketClient(socketPath: sockPath)

        // 1. Ping
        let pingResp = try client.send(.ping)
        XCTAssertTrue(pingResp.ok)
        if case .pong(_, let appName, _) = pingResp.payload {
            XCTAssertEqual(appName, "TestCounterApp")
        } else {
            XCTFail("Expected .pong payload")
        }

        // 2. Describe
        let desc1 = try client.send(.describe)
        XCTAssertTrue(desc1.ok)
        if case .tree(let tree) = desc1.payload {
            XCTAssertTrue(tree.formatCompact().contains("Tapped 0 times"))
        } else {
            XCTFail("Expected .tree payload")
        }

        // 3. Tap via RPC
        let tapResp = try client.send(.tap(ref: "increment-btn", x: nil, y: nil))
        XCTAssertTrue(tapResp.ok)

        let desc2 = try client.send(.describe)
        if case .tree(let tree) = desc2.payload {
            XCTAssertTrue(tree.formatCompact().contains("Tapped 1 times"))
        } else {
            XCTFail("Expected .tree payload after tap")
        }

        // 4. DisplayList via RPC
        let dlResp = try client.send(.displayList)
        XCTAssertTrue(dlResp.ok)
        if case .displayList(let dl) = dlResp.payload {
            XCTAssertFalse(dl.commands.isEmpty)
            XCTAssertNotNil(dl.lastTap)
        } else {
            XCTFail("Expected .displayList payload")
        }

        // 5. Device appearance via RPC
        let darkResp = try client.send(.device(.setAppearance(.dark)))
        XCTAssertTrue(darkResp.ok)
        if case .deviceState(let st) = darkResp.payload {
            XCTAssertEqual(st.colorScheme, .dark)
        } else {
            XCTFail("Expected .deviceState payload")
        }

        // 6. Snapshot & Restore via RPC
        let snapResp = try client.send(.snapshotState)
        guard case .stateSnapshot(let snap) = snapResp.payload else {
            XCTFail("Expected .stateSnapshot payload")
            return
        }
        _ = try client.send(.tap(ref: "reset-btn", x: nil, y: nil))
        let restoreResp = try client.send(.restoreState(snap))
        XCTAssertTrue(restoreResp.ok)
        let desc3 = try client.send(.describe)
        if case .tree(let tree) = desc3.payload {
            XCTAssertTrue(tree.formatCompact().contains("Tapped 1 times"))
        }
    }

    // MARK: - NavigationStack, TabView, Lifecycle & Stores

    func testNavigationStackPushAndBack() throws {
        struct NavDemo: View {
            var body: some View {
                NavigationStack {
                    VStack {
                        NavigationLink("Go Detail") {
                            Text("Detail Screen")
                                .navigationTitle("Detail")
                        }
                        .accessibilityIdentifier("go-detail")
                    }
                    .navigationTitle("Home")
                }
            }
        }

        let host = pikiMakeViewHost { NavDemo() }
        XCTAssertTrue(host.describe().formatCompact().contains("Home"))
        XCTAssertFalse(host.describe().formatCompact().contains("Detail Screen"))

        try host.tap(ref: "go-detail")
        XCTAssertTrue(host.describe().formatCompact().contains("Detail Screen"))

        host.back()
        XCTAssertFalse(host.describe().formatCompact().contains("Detail Screen"))
        XCTAssertTrue(host.describe().formatCompact().contains("Home"))
    }

    func testRuntimeStoresAndSandbox() {
        let logStore = PikiLogStore()
        let e1 = logStore.append(subsystem: "com.piki", category: "ui", level: "info", message: "Booted")
        let e2 = logStore.append(subsystem: "com.piki", category: "ui", level: "debug", message: "Rendered")
        XCTAssertEqual(logStore.entries().count, 2)
        XCTAssertEqual(logStore.entries(sinceId: e1.id), [e2])

        let netStore = PikiNetworkStore()
        let n1 = netStore.record(method: "GET", url: "https://example.com", statusCode: 200, durationMs: 12.5)
        XCTAssertEqual(netStore.entries().count, 1)
        XCTAssertEqual(netStore.entries(sinceId: n1.id).count, 0)

        let devStore = PikiDeviceStateStore()
        final class Flag: @unchecked Sendable { var called = false }
        let flag = Flag()
        let listenerId = devStore.addChangeListener { state in
            if state.isOffline { flag.called = true }
        }
        devStore.setOffline(true)
        XCTAssertTrue(flag.called)
        devStore.removeChangeListener(listenerId)

        let tempSandbox = NSTemporaryDirectory() + "piki-sandbox-test-\(UUID().uuidString)"
        let sandbox = PikiSandbox(rootDir: tempSandbox)
        defer { try? FileManager.default.removeItem(atPath: tempSandbox) }
        sandbox.userDefaultsSet(Data("hello".utf8), forKey: "greeting")
        XCTAssertEqual(sandbox.userDefaultsGet("greeting"), Data("hello".utf8))
        sandbox.keychainSet(Data("secret".utf8), service: "auth", account: "user1")
        XCTAssertEqual(sandbox.keychainGet(service: "auth", account: "user1"), Data("secret".utf8))
    }

    func testTabViewSwitchingAndAlertAndKeys() throws {
        struct TabAlertDemo: View {
            @State private var selectedTab = 0
            @State private var input = ""
            @State private var submitted = ""
            @State private var showAlert = false
            @State private var confirmed = false

            var body: some View {
                TabView(selection: $selectedTab) {
                    VStack(spacing: 12) {
                        Text("First Tab")
                        TextField("Enter", text: $input)
                            .onSubmit { submitted = input }
                            .accessibilityIdentifier("field")
                        Text("Submitted: \(submitted)")
                        Button("Open Alert") { showAlert = true }
                            .accessibilityIdentifier("open-alert")
                        if confirmed {
                            Text("Confirmed!")
                        }
                    }
                    .tabItem { Label("Home", systemImage: "house") }
                    .tag(0)

                    VStack {
                        Text("Second Tab")
                    }
                    .tabItem { Label("Settings", systemImage: "gear") }
                    .tag(1)
                }
                .alert("Delete?", isPresented: $showAlert) {
                    Button("Confirm", role: .destructive) { confirmed = true }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Are you sure?")
                }
            }
        }

        let host = pikiMakeViewHost { TabAlertDemo() }
        XCTAssertTrue(host.describe().formatCompact().contains("First Tab"))

        // Type + backspace + enter
        try host.type(ref: "field", text: "Hellox")
        host.key(name: "backspace")
        host.key(name: "enter")
        XCTAssertTrue(host.describe().formatCompact().contains("Submitted: Hello"))

        // Open Alert & tap Confirm button via ref
        try host.tap(ref: "open-alert")
        let alertTree = host.describe()
        XCTAssertTrue(alertTree.formatCompact().contains("Delete?"))
        let confirmNode = findNode(label: "Confirm", in: alertTree)
        XCTAssertNotNil(confirmNode)
        try host.tap(ref: confirmNode!.ref)
        XCTAssertTrue(host.describe().formatCompact().contains("Confirmed!"))

        // Switch to Settings tab
        let settingsTab = findNode(label: "Settings", in: host.describe())
        XCTAssertNotNil(settingsTab)
        try host.tap(ref: settingsTab!.ref)
        let afterSwitch = host.describe().formatCompact()
        XCTAssertTrue(afterSwitch.contains("Second Tab"))
        XCTAssertFalse(afterSwitch.contains("First Tab"))
    }

    func testLifecycleOnAppearOnDisappearAndOnChange() throws {
        final class Log: @unchecked Sendable {
            var events: [String] = []
        }
        let log = Log()

        struct LifecycleView: View {
            let log: Log
            @State private var showChild = true
            @State private var count = 0

            var body: some View {
                VStack {
                    if showChild {
                        Text("Child \(count)")
                            .onAppear { log.events.append("appear") }
                            .onDisappear { log.events.append("disappear") }
                            .onChange(of: count) { oldVal, newVal in
                                log.events.append("change:\(oldVal)->\(newVal)")
                            }
                    }
                    Button("Inc") { count += 1 }.accessibilityIdentifier("inc")
                    Button("Toggle") { showChild.toggle() }.accessibilityIdentifier("toggle")
                }
            }
        }

        let host = pikiMakeViewHost { LifecycleView(log: log) }
        _ = host.describe()
        XCTAssertEqual(log.events, ["appear"])

        try host.tap(ref: "inc")
        XCTAssertEqual(log.events, ["appear", "change:0->1"])

        try host.tap(ref: "toggle")
        XCTAssertEqual(log.events, ["appear", "change:0->1", "disappear"])

        try host.tap(ref: "toggle")
        XCTAssertEqual(log.events, ["appear", "change:0->1", "disappear", "appear"])
    }

    func testDisplayListIncludesDeviceChrome() {
        let host = pikiMakeAppHost(TestCounterApp.self, device: .iPhone16Pro, includeDeviceChrome: true)
        let dl = host.displayList()
        let hasStatusBarTime = dl.commands.contains { cmd in
            if case .text(_, let text, _, _, _, _, _, _, _) = cmd {
                return text == "9:41"
            }
            return false
        }
        XCTAssertTrue(hasStatusBarTime, "DisplayList should include iOS status bar '9:41'")
    }

    func testDevicePresetsOrientationAndIPhoneDuo() throws {
        // Verify all 8 presets and friendly Duo aliases
        XCTAssertEqual(DeviceProfile.allPresets.count, 8)
        XCTAssertEqual(DeviceProfile.named("iphone-18-pro")?.scale, 3.0)
        XCTAssertEqual(DeviceProfile.named("iphone-17-pro")?.scale, 3.0)
        XCTAssertEqual(DeviceProfile.named("iphone-duo"), .iPhoneDuoOutside)
        XCTAssertEqual(DeviceProfile.named("duo"), .iPhoneDuoOutside)
        XCTAssertEqual(DeviceProfile.named("duo-outside"), .iPhoneDuoOutside)
        XCTAssertEqual(DeviceProfile.named("duo-inside"), .iPhoneDuoInside)

        // Verify iPhone Duo Outside & Inside metadata, scale, vertical bar & size classes
        XCTAssertEqual(DeviceProfile.iPhone16.scale, 3.0)
        XCTAssertEqual(DeviceProfile.iPhone16Pro.scale, 3.0)

        let duoOut = DeviceProfile.iPhoneDuoOutside
        XCTAssertEqual(duoOut.width, 466)
        XCTAssertEqual(duoOut.height, 678)
        XCTAssertEqual(duoOut.scale, 3.0)
        XCTAssertTrue(duoOut.isFoldable)
        XCTAssertEqual(duoOut.foldMode, "outside")
        XCTAssertEqual(duoOut.hingeEdge, "leading")
        XCTAssertTrue(duoOut.usesVerticalBar)
        XCTAssertFalse(duoOut.isRegularHorizontalSizeClass)
        XCTAssertEqual(duoOut.safeArea.trailing, 84)

        let duoIn = DeviceProfile.iPhoneDuoInside
        XCTAssertEqual(duoIn.width, 951)
        XCTAssertEqual(duoIn.height, 669)
        XCTAssertEqual(duoIn.scale, 3.0)
        XCTAssertTrue(duoIn.isFoldable)
        XCTAssertEqual(duoIn.foldMode, "inside")
        XCTAssertEqual(duoIn.hingeEdge, "center")
        XCTAssertFalse(duoIn.hasDynamicIsland)
        XCTAssertTrue(duoIn.usesVerticalBar)
        XCTAssertTrue(duoIn.isRegularHorizontalSizeClass)

        // Verify oriented(for:) for portrait-native and landscape-native devices
        let phoneLandscape = DeviceProfile.iPhone16Pro.oriented(for: .landscape)
        XCTAssertEqual(phoneLandscape.width, 874)
        XCTAssertEqual(phoneLandscape.height, 402)
        XCTAssertEqual(phoneLandscape.safeArea, PikiEdgeInsets(top: 20, leading: 59, bottom: 21, trailing: 59))

        let duoInLandscape = duoIn.oriented(for: .landscape)
        XCTAssertEqual(duoInLandscape.width, 951)
        XCTAssertEqual(duoInLandscape.height, 669)
        XCTAssertTrue(duoInLandscape.usesVerticalBar)

        let duoInPortrait = duoIn.oriented(for: .portrait)
        XCTAssertEqual(duoInPortrait.width, 669)
        XCTAssertEqual(duoInPortrait.height, 951)
        XCTAssertFalse(duoInPortrait.usesVerticalBar)
        XCTAssertTrue(duoInPortrait.isRegularHorizontalSizeClass)
        XCTAssertEqual(duoInPortrait.safeArea, PikiEdgeInsets(top: 24, leading: 0, bottom: 21, trailing: 0))

        // Backward-compatible DeviceState Codable decoding when orientation is omitted
        let legacyJSON = #"{"isOffline":false,"colorScheme":"dark","deviceId":"iphone-16-pro","injectedPhotos":[],"pendingPushes":[]}"#
        let decodedLegacy = try JSONDecoder().decode(DeviceState.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.orientation, .portrait)
        XCTAssertEqual(decodedLegacy.colorScheme, .dark)

        // Store effectiveDeviceProfile & default orientation on device switch
        let store = PikiDeviceStateStore()
        XCTAssertTrue(store.setDevice("iphone-duo-inside"))
        XCTAssertEqual(store.orientation, .landscape)
        XCTAssertEqual(store.effectiveDeviceProfile.width, 951)
        XCTAssertEqual(store.effectiveDeviceProfile.height, 669)

        _ = store.setOrientation(.portrait)
        XCTAssertEqual(store.effectiveDeviceProfile.width, 669)
        XCTAssertEqual(store.effectiveDeviceProfile.height, 951)

        XCTAssertTrue(store.setDevice("iphone-duo-outside"))
        XCTAssertEqual(store.orientation, .portrait)
        XCTAssertEqual(store.effectiveDeviceProfile.width, 466)
        XCTAssertEqual(store.effectiveDeviceProfile.height, 678)

        // ViewHost orientation & Duo RPC updates DisplayList & SemanticTree dimensions
        let host = pikiMakeAppHost(TestCounterApp.self, device: .iPhone16Pro, includeDeviceChrome: true)
        XCTAssertEqual(host.displayList().width, 402)
        XCTAssertEqual(host.displayList().height, 874)

        let landscapeResp = host.handle(.device(.setOrientation(.landscape)))
        XCTAssertTrue(landscapeResp.ok)
        if case .deviceState(let st) = landscapeResp.payload {
            XCTAssertEqual(st.orientation, .landscape)
        } else {
            XCTFail("Expected .deviceState payload for setOrientation(.landscape)")
        }
        let dlLandscape = host.displayList()
        XCTAssertEqual(dlLandscape.width, 874)
        XCTAssertEqual(dlLandscape.height, 402)
        XCTAssertEqual(host.describe().device.width, 874)
        XCTAssertEqual(host.describe().device.height, 402)

        // Unfold to iPhone Duo Inside -> auto-landscape 951x669
        let unfoldResp = host.handle(.device(.setDevice("iphone-duo-inside")))
        XCTAssertTrue(unfoldResp.ok)
        if case .deviceState(let st) = unfoldResp.payload {
            XCTAssertEqual(st.deviceId, "iphone-duo-inside")
            XCTAssertEqual(st.orientation, .landscape)
        } else {
            XCTFail("Expected .deviceState payload for setDevice(iphone-duo-inside)")
        }
        XCTAssertEqual(host.displayList().width, 951)
        XCTAssertEqual(host.displayList().height, 669)

        // Rotate Duo Inside to portrait -> 669x951
        _ = host.handle(.device(.setOrientation(.portrait)))
        XCTAssertEqual(host.displayList().width, 669)
        XCTAssertEqual(host.displayList().height, 951)

        // Fold to iPhone Duo Outside -> auto-portrait 466x678
        let foldResp = host.handle(.device(.setDevice("iphone-duo-outside")))
        XCTAssertTrue(foldResp.ok)
        if case .deviceState(let st) = foldResp.payload {
            XCTAssertEqual(st.deviceId, "iphone-duo-outside")
            XCTAssertEqual(st.orientation, .portrait)
        } else {
            XCTFail("Expected .deviceState payload for setDevice(iphone-duo-outside)")
        }
        XCTAssertEqual(host.displayList().width, 466)
        XCTAssertEqual(host.displayList().height, 678)
    }

    func testLabelTargetingErrorHintsAndLogClear() throws {
        struct LabelTapCounter: View {
            @State private var count = 0
            var body: some View {
                VStack {
                    Text("Tapped \(count) times")
                    Button("Increment") { count += 1 }
                        .accessibilityIdentifier("inc-btn")
                }
            }
        }
        let host = pikiMakeViewHost { LabelTapCounter() }
        _ = host.describe()

        // Tap by visible label (case-insensitive)
        try host.tap(ref: "increment")
        XCTAssertTrue(host.describe().formatCompact().contains("Tapped 1 times"))

        // Missing target includes available interactive elements hint
        XCTAssertThrowsError(try host.tap(ref: "@e999")) { err in
            let msg = err.localizedDescription
            XCTAssertTrue(msg.contains("Available interactive elements:"), msg)
            XCTAssertTrue(msg.contains("Increment"), msg)
        }

        // Clear logs and network entries via RPC
        PikiLogStore.shared.append(subsystem: "test", category: "cli", level: "info", message: "hello")
        XCTAssertFalse(PikiLogStore.shared.entries().isEmpty)
        let clearLogsResp = host.handle(.clearLogs)
        XCTAssertTrue(clearLogsResp.ok)
        XCTAssertTrue(PikiLogStore.shared.entries().isEmpty)

        PikiNetworkStore.shared.record(method: "GET", url: "https://example.com", statusCode: 200, durationMs: 5)
        XCTAssertFalse(PikiNetworkStore.shared.entries().isEmpty)
        let clearNetResp = host.handle(.clearNetwork)
        XCTAssertTrue(clearNetResp.ok)
        XCTAssertTrue(PikiNetworkStore.shared.entries().isEmpty)
    }

    @MainActor
    func testUIViewRepresentableMountsInWindowAndFiresVerticalBarEdgeTraits() async {
        final class TraitSpyView: PikiUIKit.UIView {
            var observedEdges: [PikiUIKit.UIVerticalBarEdge] = []
            var hadWindowOnDidMove = false

            override init(frame: CGRect) {
                super.init(frame: frame)
                registerForTraitChanges(PikiUIKit.UITraitCollection.systemTraitsAffectingVerticalBarEdge) { (v: TraitSpyView, _) in
                    if v.window != nil {
                        v.observedEdges.append(v.traitCollection.verticalBarEdge)
                    }
                }
            }

            required init?(coder: NSCoder) { nil }

            override func didMoveToWindow() {
                super.didMoveToWindow()
                hadWindowOnDidMove = (window != nil)
                if window != nil {
                    observedEdges.append(traitCollection.verticalBarEdge)
                }
            }
        }

        final class Box: @unchecked Sendable {
            var spy: TraitSpyView?
        }

        struct ProbeRep: UIViewRepresentable {
            let box: Box
            func makeUIView(context: Context) -> TraitSpyView {
                MainActor.assumeIsolated {
                    let v = TraitSpyView(frame: .zero)
                    box.spy = v
                    return v
                }
            }
            func updateUIView(_ uiView: TraitSpyView, context: Context) {}
        }

        let box = Box()
        let host = pikiMakeViewHost(appName: "DuoProbe", device: .iPhone17Pro) {
            ProbeRep(box: box)
        }
        _ = host.describe()
        XCTAssertNotNil(box.spy)
        XCTAssertTrue(box.spy?.hadWindowOnDidMove == true, "UIViewRepresentable must mount inside a non-nil UIWindow")
        XCTAssertEqual(box.spy?.observedEdges.last, .unspecified)

        // Switch live to iPhone Duo Outside -> trait observer must fire with .trailing
        _ = host.handle(.device(.setDevice("iphone-duo-outside")))
        _ = host.describe()
        XCTAssertEqual(box.spy?.observedEdges.last, .trailing)

        // Verify UNUserNotificationCenter defaults to .notDetermined (matching fresh iOS install)
        let settings = await PikiSystemShims.UNUserNotificationCenter.current().notificationSettings()
        XCTAssertEqual(settings.authorizationStatus, .notDetermined)
    }

    func testTabViewVerticalBarExtractsCustomAssetIcons() {
        struct CustomTabApp: View {
            @State private var selected = 0
            var body: some View {
                TabView(selection: $selected) {
                    Tab(value: 0) {
                        Text("Feed")
                    } label: {
                        Label { Text("Feed") } icon: { Image("feedIcon") }
                    }
                    Tab("Settings", systemImage: "gearshape", value: 1) {
                        Text("Settings")
                    }
                }
            }
        }

        let host = pikiMakeViewHost(appName: "CustomTabs", device: .iPhoneDuoOutside) {
            CustomTabApp()
        }
        let dl = host.displayList()
        let imageAssets = dl.commands.compactMap { cmd -> String? in
            if case .image(_, let assetName, _, _, _) = cmd { return assetName }
            return nil
        }
        XCTAssertTrue(imageAssets.contains("feedIcon"), "Custom asset icon in Tab label must emit .image command; got \(imageAssets)")
        XCTAssertTrue(imageAssets.contains("sf:gearshape"), "SF Symbol in Tab label must emit sf: command; got \(imageAssets)")
    }

    // MARK: - Helpers

    private func findNode(identifier: String, in tree: SemanticTree) -> SemanticNode? {
        func walk(_ node: SemanticNode) -> SemanticNode? {
            if node.identifier == identifier { return node }
            for child in node.children {
                if let f = walk(child) { return f }
            }
            return nil
        }
        return walk(tree.root)
    }

    private func findNode(label: String, in tree: SemanticTree) -> SemanticNode? {
        func walk(_ node: SemanticNode) -> SemanticNode? {
            if node.label == label { return node }
            for child in node.children {
                if let f = walk(child) { return f }
            }
            return nil
        }
        return walk(tree.root)
    }
}
