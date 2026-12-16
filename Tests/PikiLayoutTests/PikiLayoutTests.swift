import XCTest
import PikiProtocol
import PikiRuntime
import PikiSwiftUI

final class PikiLayoutTests: XCTestCase {

    private func makeTestDevice(width: Double = 300, height: Double = 400) -> DeviceProfile {
        DeviceProfile(
            id: "test-device",
            name: "Test Device",
            width: width,
            height: height,
            scale: 2.0,
            safeArea: .zero,
            cornerRadius: 0,
            hasDynamicIsland: false
        )
    }

    private func findById(_ id: String, in tree: SemanticTree) -> SemanticNode? {
        func walk(_ node: SemanticNode) -> SemanticNode? {
            if node.identifier == id { return node }
            for child in node.children {
                if let found = walk(child) { return found }
            }
            return nil
        }
        return walk(tree.root)
    }

    private func assertRect(
        _ actual: PikiRect?,
        expected: PikiRect,
        accuracy: Double = 0.01,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard let actual else {
            XCTFail("Expected rect \(expected) but node was nil", file: file, line: line)
            return
        }
        XCTAssertEqual(actual.x, expected.x, accuracy: accuracy, "x mismatch", file: file, line: line)
        XCTAssertEqual(actual.y, expected.y, accuracy: accuracy, "y mismatch", file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: accuracy, "width mismatch", file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: accuracy, "height mismatch", file: file, line: line)
    }

    // MARK: - VStack

    func testVStackSpacingAndAlignment() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 200, height: 200),
            includeDeviceChrome: false
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Color.red.frame(width: 100, height: 40).accessibilityIdentifier("a")
                Color.green.frame(width: 60, height: 30).accessibilityIdentifier("b")
                Color.blue.frame(width: 80, height: 20).accessibilityIdentifier("c")
            }
            .frame(width: 200, height: 200, alignment: .topLeading)
        }

        let tree = host.describe()
        // Total VStack height = 40 + 10 + 30 + 10 + 20 = 110, width = 100
        // Placed at topLeading of (0,0,200,200) -> VStack frame is (0, 0, 100, 110)
        assertRect(findById("a", in: tree)?.frame, expected: PikiRect(x: 0, y: 0, width: 100, height: 40))
        assertRect(findById("b", in: tree)?.frame, expected: PikiRect(x: 0, y: 50, width: 60, height: 30))
        assertRect(findById("c", in: tree)?.frame, expected: PikiRect(x: 0, y: 90, width: 80, height: 20))
    }

    func testVStackTrailingAlignment() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 200, height: 200),
            includeDeviceChrome: false
        ) {
            VStack(alignment: .trailing, spacing: 8) {
                Color.red.frame(width: 100, height: 40).accessibilityIdentifier("a")
                Color.blue.frame(width: 40, height: 20).accessibilityIdentifier("b")
            }
            .frame(width: 200, height: 200, alignment: .topLeading)
        }

        let tree = host.describe()
        // VStack width = 100, height = 68 -> a at x=0, b right-aligned at x=60
        assertRect(findById("a", in: tree)?.frame, expected: PikiRect(x: 0, y: 0, width: 100, height: 40))
        assertRect(findById("b", in: tree)?.frame, expected: PikiRect(x: 60, y: 48, width: 40, height: 20))
    }

    // MARK: - HStack

    func testHStackSpacingAndAlignment() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 300, height: 100),
            includeDeviceChrome: false
        ) {
            HStack(alignment: .bottom, spacing: 12) {
                Color.red.frame(width: 50, height: 60).accessibilityIdentifier("left")
                Color.blue.frame(width: 40, height: 20).accessibilityIdentifier("right")
            }
            .frame(width: 300, height: 100, alignment: .topLeading)
        }

        let tree = host.describe()
        // HStack size = (50 + 12 + 40 = 102, height = 60) at (0,0)
        // Bottom aligned: left y=0 (h=60), right y=40 (h=20)
        assertRect(findById("left", in: tree)?.frame, expected: PikiRect(x: 0, y: 0, width: 50, height: 60))
        assertRect(findById("right", in: tree)?.frame, expected: PikiRect(x: 62, y: 40, width: 40, height: 20))
    }

    // MARK: - Spacer Distribution

    func testVStackSpacerFlexDistribution() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 200, height: 300),
            includeDeviceChrome: false
        ) {
            VStack(spacing: 10) {
                Color.red.frame(width: 100, height: 40).accessibilityIdentifier("top")
                Spacer()
                Color.blue.frame(width: 100, height: 60).accessibilityIdentifier("bottom")
            }
            .frame(width: 200, height: 300)
        }

        let tree = host.describe()
        // Total height = 300, total spacing = 20 (3 children), fixed = 40 + 60 = 100, Spacer = 180
        // top: y = 0..40, spacer: y = 50..230, bottom: y = 240..300
        // VStack centered horizontally in 200 (stack width = 100 -> x = 50)
        assertRect(findById("top", in: tree)?.frame, expected: PikiRect(x: 50, y: 0, width: 100, height: 40))
        assertRect(findById("bottom", in: tree)?.frame, expected: PikiRect(x: 50, y: 240, width: 100, height: 60))
    }

    func testHStackTwoSpacersEqualDistribution() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 300, height: 100),
            includeDeviceChrome: false
        ) {
            HStack(spacing: 0) {
                Spacer()
                Color.red.frame(width: 100, height: 40).accessibilityIdentifier("mid")
                Spacer()
            }
            .frame(width: 300, height: 100)
        }

        let tree = host.describe()
        // Remaining width = 200 split evenly -> 100 left, 100 mid, 100 right
        // Centered vertically in 100 -> y = 30
        assertRect(findById("mid", in: tree)?.frame, expected: PikiRect(x: 100, y: 30, width: 100, height: 40))
    }

    // MARK: - ZStack

    func testZStackAlignments() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 200, height: 200),
            includeDeviceChrome: false
        ) {
            ZStack(alignment: .bottomTrailing) {
                Color.gray.frame(width: 200, height: 200).accessibilityIdentifier("bg")
                Color.red.frame(width: 50, height: 30).accessibilityIdentifier("badge")
            }
        }

        let tree = host.describe()
        assertRect(findById("bg", in: tree)?.frame, expected: PikiRect(x: 0, y: 0, width: 200, height: 200))
        assertRect(findById("badge", in: tree)?.frame, expected: PikiRect(x: 150, y: 170, width: 50, height: 30))
    }

    // MARK: - Padding & Frame

    func testPaddingAndFixedFrame() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 200, height: 200),
            includeDeviceChrome: false
        ) {
            Color.blue
                .accessibilityIdentifier("inner")
                .padding(EdgeInsets(top: 10, leading: 20, bottom: 30, trailing: 40))
                .frame(width: 200, height: 200)
        }

        let tree = host.describe()
        // Inner width = 200 - 20 - 40 = 140, height = 200 - 10 - 30 = 160
        assertRect(findById("inner", in: tree)?.frame, expected: PikiRect(x: 20, y: 10, width: 140, height: 160))
    }

    func testFlexibleMaxWidthFrame() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 300, height: 200),
            includeDeviceChrome: false
        ) {
            Color.green
                .frame(width: 80, height: 40)
                .accessibilityIdentifier("child")
                .frame(maxWidth: .infinity, alignment: .trailing)
                .frame(width: 300, height: 200, alignment: .top)
        }

        let tree = host.describe()
        // Outer maxWidth:.infinity expands to 300, child(80x40) aligned trailing -> x=220, y=0
        assertRect(findById("child", in: tree)?.frame, expected: PikiRect(x: 220, y: 0, width: 80, height: 40))
    }

    // MARK: - GeometryReader

    func testGeometryReaderMeasuresContainerAndPositionsTopLeading() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 320, height: 200),
            includeDeviceChrome: false
        ) {
            GeometryReader { proxy in
                Color.purple
                    .frame(width: proxy.size.width / 2, height: proxy.size.height / 4)
                    .accessibilityIdentifier("quarter")
            }
            .frame(width: 320, height: 200)
        }

        let tree = host.describe()
        assertRect(findById("quarter", in: tree)?.frame, expected: PikiRect(x: 0, y: 0, width: 160, height: 50))
    }

    // MARK: - ScrollView Clipping & Scrolling

    func testScrollViewClippingAndScrollOffsetClamping() throws {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 200, height: 150),
            includeDeviceChrome: false
        ) {
            ScrollView {
                VStack(spacing: 0) {
                    Color.red.frame(width: 200, height: 100).accessibilityIdentifier("row0")
                    Color.green.frame(width: 200, height: 100).accessibilityIdentifier("row1")
                    Color.blue.frame(width: 200, height: 100).accessibilityIdentifier("row2")
                    Color.orange.frame(width: 200, height: 100).accessibilityIdentifier("row3")
                }
            }
            .accessibilityIdentifier("scroller")
            .frame(width: 200, height: 150)
        }

        let initial = host.describe()
        assertRect(findById("scroller", in: initial)?.frame, expected: PikiRect(x: 0, y: 0, width: 200, height: 150))
        assertRect(findById("row0", in: initial)?.frame, expected: PikiRect(x: 0, y: 0, width: 200, height: 100))
        assertRect(findById("row2", in: initial)?.frame, expected: PikiRect(x: 0, y: 200, width: 200, height: 100))

        // Verify DisplayList emits pushClip for ScrollView viewport
        let dl = host.displayList()
        let hasClip = dl.commands.contains { cmd in
            if case .pushClip(let rect, _) = cmd {
                return rect == PikiRect(x: 0, y: 0, width: 200, height: 150)
            }
            return false
        }
        XCTAssertTrue(hasClip, "ScrollView must emit pushClip matching its viewport frame")

        // Scroll down by 120pt -> row0 moves to y = -120, row2 moves to y = 80
        try host.scroll(ref: "scroller", dx: 0, dy: 120)
        let scrolled = host.describe()
        assertRect(findById("row0", in: scrolled)?.frame, expected: PikiRect(x: 0, y: -120, width: 200, height: 100))
        assertRect(findById("row2", in: scrolled)?.frame, expected: PikiRect(x: 0, y: 80, width: 200, height: 100))

        // Scroll past end (content height = 400, viewport = 150 -> max offset = 250)
        try host.scroll(ref: "scroller", dx: 0, dy: 999)
        let clamped = host.describe()
        assertRect(findById("row0", in: clamped)?.frame, expected: PikiRect(x: 0, y: -250, width: 200, height: 100))
        assertRect(findById("row3", in: clamped)?.frame, expected: PikiRect(x: 0, y: 50, width: 200, height: 100))
    }

    func testContainerRelativeFrameCentersInsideScrollView() {
        let host = pikiMakeViewHost(
            device: DeviceProfile(
                id: "test", name: "Test", width: 300, height: 600,
                safeArea: .zero, cornerRadius: 0, hasDynamicIsland: false
            ),
            includeDeviceChrome: false
        ) {
            ScrollView {
                ZStack {
                    Color.clear.containerRelativeFrame(.vertical)
                    Color.blue.frame(width: 100, height: 100).accessibilityIdentifier("centered-box")
                }
            }
            .contentMargins(.vertical, 20, for: .scrollContent)
        }

        let tree = host.describe()
        // Viewport = 600, vertical margins = 20 top + 20 bottom -> inner container = 560, box height = 100
        // Centered y = 20 + (560 - 100) / 2 = 250
        assertRect(findById("centered-box", in: tree)?.frame, expected: PikiRect(x: 100, y: 250, width: 100, height: 100))
    }

    func testViewThatFitsSelectsFittingCandidate() {
        let host = pikiMakeViewHost(
            device: DeviceProfile(
                id: "test", name: "Test", width: 200, height: 200,
                safeArea: .zero, cornerRadius: 0, hasDynamicIsland: false
            ),
            includeDeviceChrome: false
        ) {
            ViewThatFits(in: .horizontal) {
                Color.red.frame(width: 280, height: 40).accessibilityIdentifier("too-wide")
                Color.green.frame(width: 120, height: 60).accessibilityIdentifier("fits-well")
            }
        }

        let tree = host.describe()
        XCTAssertNil(findById("too-wide", in: tree))
        XCTAssertNotNil(findById("fits-well", in: tree))
    }

    func testLazyVGridPlacesMultiColumnItems() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 210, height: 400),
            includeDeviceChrome: false
        ) {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                spacing: 12
            ) {
                Color.red.frame(height: 50).accessibilityIdentifier("c0")
                Color.green.frame(height: 50).accessibilityIdentifier("c1")
                Color.blue.frame(height: 50).accessibilityIdentifier("c2")
            }
            .frame(width: 210, height: 400, alignment: .top)
        }

        let tree = host.describe()
        assertRect(findById("c0", in: tree)?.frame, expected: PikiRect(x: 0, y: 0, width: 100, height: 50))
        assertRect(findById("c1", in: tree)?.frame, expected: PikiRect(x: 110, y: 0, width: 100, height: 50))
        assertRect(findById("c2", in: tree)?.frame, expected: PikiRect(x: 0, y: 62, width: 100, height: 50))
    }

    func testAspectRatioComputesHeightFromWidth() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 300, height: 600),
            includeDeviceChrome: false
        ) {
            Color.clear
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .accessibilityIdentifier("card")
                .frame(width: 300, height: 600, alignment: .top)
        }

        let tree = host.describe()
        assertRect(findById("card", in: tree)?.frame, expected: PikiRect(x: 0, y: 0, width: 300, height: 400))
    }

    func testFixedSizePreventsDividerFromStretchingVertically() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 300, height: 400),
            includeDeviceChrome: false
        ) {
            HStack(spacing: 8) {
                Color.red.frame(width: 40, height: 30)
                Divider().accessibilityIdentifier("sep")
                Color.blue.frame(width: 40, height: 30)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 300, height: 400, alignment: .top)
        }

        let tree = host.describe()
        let sepFrame = findById("sep", in: tree)?.frame
        XCTAssertNotNil(sepFrame)
        XCTAssertLessThanOrEqual(sepFrame?.height ?? 999, 32.0)
    }

    func testCustomSwiftUILayoutRunsSizeThatFitsAndPlaceSubviews() {
        struct SplitRowLayout: Layout {
            func sizeThatFits(proposal: PikiSwiftUI.ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
                CGSize(width: proposal.width ?? 200, height: 44)
            }
            func placeSubviews(in bounds: CGRect, proposal: PikiSwiftUI.ProposedViewSize, subviews: Subviews, cache: inout ()) {
                guard subviews.count == 2 else { return }
                subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
                subviews[1].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
            }
        }

        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 300, height: 200),
            includeDeviceChrome: false
        ) {
            SplitRowLayout {
                Color.red.frame(width: 80, height: 20).accessibilityIdentifier("left")
                Color.green.frame(width: 50, height: 30).accessibilityIdentifier("right")
            }
            .frame(width: 300, height: 200, alignment: .top)
        }

        let tree = host.describe()
        assertRect(findById("left", in: tree)?.frame, expected: PikiRect(x: 0, y: 12, width: 80, height: 20))
        assertRect(findById("right", in: tree)?.frame, expected: PikiRect(x: 250, y: 7, width: 50, height: 30))
    }

    func testPreferenceKeyBubblesToOnPreferenceChange() {
        struct FlagKey: PreferenceKey {
            static let defaultValue = false
            static func reduce(value: inout Bool, nextValue: () -> Bool) {
                value = value || nextValue()
            }
        }
        struct HostView: View {
            @State private var received = false
            var body: some View {
                VStack {
                    Text(received ? "FLAG_ON" : "FLAG_OFF").accessibilityIdentifier("status")
                    Color.clear.preference(key: FlagKey.self, value: true)
                }
                .onPreferenceChange(FlagKey.self) { received = $0 }
            }
        }

        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 200, height: 200),
            includeDeviceChrome: false
        ) {
            HostView()
        }
        _ = host.describe()
        let second = host.describe()
        XCTAssertEqual(findById("status", in: second)?.label, "FLAG_ON")
    }

    func testSafeAreaInsetLetsBackgroundIgnoreSafeAreaBleedToScreenEdge() {
        let host = pikiMakeViewHost(
            device: .iPhone17Pro,
            includeDeviceChrome: true
        ) {
            VStack {
                Text("Screen Content")
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                Color.red
                    .ignoresSafeArea()
                    .accessibilityIdentifier("full_bg")
            }
            .safeAreaInset(edge: .bottom) {
                Color.black
                    .frame(height: 64)
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("floating_bar")
            }
        }

        let tree = host.describe()
        let bgFrame = findById("full_bg", in: tree)?.frame
        let barFrame = findById("floating_bar", in: tree)?.frame
        XCTAssertNotNil(bgFrame)
        XCTAssertNotNil(barFrame)
        assertRect(bgFrame, expected: PikiRect(x: 0, y: 0, width: 402, height: 874), accuracy: 1.5)
        XCTAssertEqual(barFrame?.maxY ?? 0, 840, accuracy: 1.5)
    }

    func testPlainAndCustomButtonStyleAddZeroImplicitPadding() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 300, height: 100),
            includeDeviceChrome: false
        ) {
            HStack(spacing: 8) {
                Button(action: {}) {
                    Color.red.frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("btn1")

                Button(action: {}) {
                    Color.blue.frame(width: 50, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("btn2")
            }
            .frame(width: 300, height: 100, alignment: .topLeading)
        }

        let tree = host.describe()
        let f1 = findById("btn1", in: tree)?.frame
        let f2 = findById("btn2", in: tree)?.frame
        assertRect(f1, expected: PikiRect(x: 0, y: 0, width: 40, height: 40), accuracy: 0.5)
        assertRect(f2, expected: PikiRect(x: 48, y: 0, width: 50, height: 40), accuracy: 0.5)
    }

    func testTabViewSafeAreaInsetFloatsWithoutShrinkingTabContent() {
        let host = pikiMakeViewHost(
            device: .iPhone17Pro,
            includeDeviceChrome: true
        ) {
            TabView {
                VStack {
                    Text("Vault Content")
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomTrailing) {
                    Color.green
                        .frame(width: 44, height: 44)
                        .accessibilityIdentifier("fab")
                        .padding(.trailing, 16)
                        .padding(.bottom, 16 + 72)
                }
                .toolbarVisibility(.hidden, for: .tabBar)
                .tabItem { Text("Vault") }
            }
            .safeAreaInset(edge: .bottom) {
                Color.black
                    .frame(height: 64)
                    .accessibilityIdentifier("floating_tab_bar")
                    .padding(.bottom, 8)
            }
        }

        let tree = host.describe()
        let fab = findById("fab", in: tree)?.frame
        let bar = findById("floating_tab_bar", in: tree)?.frame
        XCTAssertNotNil(fab)
        XCTAssertNotNil(bar)
        // Floating bar pill sits 8pt above the bottom of safe area (maxY = 840 - 8 = 832)
        XCTAssertEqual(bar?.maxY ?? 0, 832, accuracy: 1.5)
        // FAB sits 16pt above the 72pt floating bar (maxY = 840 - 72 - 16 = 752), NOT double-lifted!
        XCTAssertEqual(fab?.maxY ?? 0, 752, accuracy: 1.5)
        XCTAssertEqual(fab?.maxX ?? 0, 402 - 16, accuracy: 1.5)
    }

    func testOffsetShiftsRenderedFrameWithoutChangingMeasuredSize() {
        let host = pikiMakeViewHost(
            device: makeTestDevice(width: 200, height: 200),
            includeDeviceChrome: false
        ) {
            ZStack(alignment: .topLeading) {
                Color.blue
                Color.red
                    .frame(width: 60, height: 40)
                    .offset(x: 30, y: 50)
                    .accessibilityIdentifier("shifted")
            }
            .frame(width: 200, height: 200)
        }

        let tree = host.describe()
        assertRect(findById("shifted", in: tree)?.frame, expected: PikiRect(x: 30, y: 50, width: 60, height: 40), accuracy: 0.5)
    }

    func testPresentationDetentsAndBackgroundSizeFittedBottomSheet() {
        struct FittedSheetDemo: View {
            @State private var presented = true
            @State private var measuredHeight: CGFloat = 0

            var body: some View {
                Text("Main")
                    .sheet(isPresented: $presented) {
                        VStack(spacing: 12) {
                            Text("Action One").frame(height: 48)
                            Text("Action Two").frame(height: 48)
                        }
                        .padding(16)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeight = $0 }
                        .presentationDetents([measuredHeight > 0 ? .height(measuredHeight) : .medium])
                        .presentationDragIndicator(.visible)
                        .presentationBackground(Color.red)
                    }
            }
        }

        let host = pikiMakeViewHost(
            device: .iPhone17Pro,
            includeDeviceChrome: true
        ) {
            FittedSheetDemo()
        }

        let dl = host.displayList()
        // Sheet card should be filled with red (.presentationBackground) and fitted to ~140 + 34 + 14 ≈ 188pt height
        let redFill = dl.commands.compactMap { cmd -> PikiRect? in
            if case .fillRect(let rect, let color, _) = cmd, color.r > 0.8 && color.g < 0.3 {
                return rect
            }
            return nil
        }.first
        XCTAssertNotNil(redFill)
        // Floating partial sheet is inset 10pt from left/right/bottom with fitted height (~140 + 24 = 164pt)
        XCTAssertEqual(redFill?.minX ?? 0, 10, accuracy: 1.5)
        XCTAssertEqual(redFill?.maxY ?? 0, 864, accuracy: 1.5)
        XCTAssertLessThan(redFill?.height ?? 999, 200)
        XCTAssertGreaterThan(redFill?.height ?? 0, 130)
    }

    func testHStackWrapsFlexibleTextBesideFixedButton() {
        let host = pikiMakeViewHost(
            device: .iPhone17Pro,
            includeDeviceChrome: false
        ) {
            HStack(spacing: 12) {
                Text("Know when friends comment, send a friend request, or when we have news to share.")
                    .font(.system(size: 15))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Turn on") {}
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            .padding(16)
        }

        let tree = host.describe()
        func findNode(_ node: SemanticNode, where pred: (SemanticNode) -> Bool) -> SemanticNode? {
            if pred(node) { return node }
            for c in node.children {
                if let hit = findNode(c, where: pred) { return hit }
            }
            return nil
        }
        let textNode = findNode(tree.root) { $0.role == .text && ($0.label ?? "").contains("Know when") }
        let btnNode = findNode(tree.root) { $0.role == .button && $0.label == "Turn on" }
        XCTAssertNotNil(textNode)
        XCTAssertNotNil(btnNode)
        // Both text and button must remain strictly inside the 402pt viewport (16pt padding each side)
        XCTAssertGreaterThanOrEqual(textNode!.frame.minX, 15.0)
        XCTAssertLessThanOrEqual(btnNode!.frame.maxX, 387.0)
        XCTAssertLessThan(textNode!.frame.maxX, btnNode!.frame.minX + 1.0)
        // Wrapped text must grow taller than a single line
        XCTAssertGreaterThan(textNode!.frame.height, 26.0)
    }

    func testNavigationStack54ptBarAnd12ptToolbarSpacing() {
        let host = pikiMakeViewHost(
            device: .iPhone17Pro,
            includeDeviceChrome: true
        ) {
            NavigationStack {
                Color.clear
                    .frame(width: 100, height: 100)
                    .accessibilityIdentifier("body-box")
                    .navigationTitle("Title")
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("A") {}
                                .buttonStyle(.plain)
                                .frame(width: 44, height: 44)
                                .accessibilityIdentifier("btn-a")
                        }
                        ToolbarItem(placement: .topBarLeading) {
                            Button("B") {}
                                .buttonStyle(.plain)
                                .frame(width: 44, height: 44)
                                .accessibilityIdentifier("btn-b")
                        }
                    }
            }
        }
        let tree = host.describe()
        func findById(_ node: SemanticNode, _ id: String) -> SemanticNode? {
            if node.identifier == id { return node }
            for c in node.children {
                if let hit = findById(c, id) { return hit }
            }
            return nil
        }
        let btnA = findById(tree.root, "btn-a")
        let btnB = findById(tree.root, "btn-b")
        XCTAssertNotNil(btnA)
        XCTAssertNotNil(btnB)
        // 16pt leading margin, 44pt button width, 12pt toolbar spacing -> B starts at 16 + 44 + 12 = 72
        XCTAssertEqual(btnA!.frame.minX, 16.0, accuracy: 1.0)
        XCTAssertEqual(btnB!.frame.minX, 72.0, accuracy: 1.0)
        XCTAssertEqual(LayoutEngine.navBarHeight, 54.0)
    }

    func testIPhoneDuoSizeClassAndVerticalBarLayout() {
        struct TraitProbeView: View {
            @Environment(\.horizontalSizeClass) var hClass
            @Environment(\.toolbarVerticalEdge) var barEdge
            var body: some View {
                Text("\(hClass == .regular ? "reg" : "cmp")-\(barEdge == .trailing ? "trailing" : "none")")
                    .accessibilityIdentifier("trait-label")
            }
        }

        let hostOut = pikiMakeViewHost(device: .iPhoneDuoOutside, includeDeviceChrome: true) {
            TraitProbeView()
        }
        XCTAssertTrue(hostOut.describe().formatCompact().contains("cmp-trailing"))

        let hostIn = pikiMakeViewHost(device: .iPhoneDuoInside, includeDeviceChrome: true) {
            TraitProbeView()
        }
        XCTAssertTrue(hostIn.describe().formatCompact().contains("reg-trailing"))

        let host17 = pikiMakeViewHost(device: .iPhone17Pro, includeDeviceChrome: true) {
            TraitProbeView()
        }
        XCTAssertTrue(host17.describe().formatCompact().contains("cmp-none"))
    }
}
