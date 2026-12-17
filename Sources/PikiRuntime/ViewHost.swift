import Foundation
import Observation
import PikiProtocol
import PikiRaster

public enum ViewHostError: Error, LocalizedError, Sendable {
    case targetNotFound(String)
    case targetDisabled(String)
    case noTargetProvided
    case invalidDevice(String)

    public var errorDescription: String? {
        switch self {
        case .targetNotFound(let id): return "Target not found: \(id)"
        case .targetDisabled(let id): return "Target is disabled: \(id)"
        case .noTargetProvided: return "No target ref or coordinates provided"
        case .invalidDevice(let id): return "Unknown device profile: \(id)"
        }
    }
}

public final class ViewHost: @unchecked Sendable {
    public let simId: String
    public let appName: String
    public let stateStore: StateStore
    public let rasterizer: PikiRasterizer
    public var device: DeviceProfile
    public var orientation: OrientationMode
    public var colorScheme: ColorSchemeMode
    public var includeDeviceChrome: Bool

    public private(set) var revision: Int = 0
    public private(set) var lastTap: TapIndicator?

    private let lock = NSRecursiveLock()
    private var baseDevice: DeviceProfile
    private let rootBuilder: () -> RenderNode
    private var isDirty: Bool = true
    private var currentContentRoot: RenderNode?
    private var currentPresentations: [RenderNode] = []
    private var currentSemanticTree: SemanticTree?
    private var currentDisplayList: DisplayList?
    private var refToNode: [String: RenderNode] = [:]
    private var refToAlertButton: [String: (alertNode: RenderNode, index: Int)] = [:]
    private var refToNavBack: [String: RenderNode] = [:]
    private var refToTabButton: [String: (tabNode: RenderNode, index: Int)] = [:]

    // Interactive state across renders
    private var focusedPath: String?
    private var scrollOffsets: [String: PikiPoint] = [:]
    private var navStacks: [String: [PikiNavEntry]] = [:]

    // Lifecycle tracking
    private var appearedPaths: Set<String> = []
    private var disappearCallbacks: [String: () -> Void] = [:]
    private var activeTasks: [String: (idKey: String, task: Task<Void, Never>)] = [:]
    private var onChangePreviousValues: [String: Any] = [:]
    private var geometryPreviousValues: [String: Any] = [:]
    private var renderPassDepth: Int = 0

    public func checkGeometryChange<T: Equatable>(
        key: String,
        newValue: T,
        action: (_ oldValue: T, _ newValue: T) -> Void
    ) {
        if let prev = geometryPreviousValues[key] as? T {
            if prev != newValue {
                geometryPreviousValues[key] = newValue
                action(prev, newValue)
            }
        } else {
            geometryPreviousValues[key] = newValue
            action(newValue, newValue)
        }
    }

    // Optional device store sync
    private var deviceStoreListenerId: UUID?
    private let syncDeviceStore: Bool

    // Optional shutdown callback (used by PikiRuntimeHost)
    public var onShutdownRequested: (@Sendable () -> Void)?

    public init(
        simId: String = "sim-local",
        appName: String = "App",
        device: DeviceProfile = .iPhone16Pro,
        colorScheme: ColorSchemeMode = .light,
        includeDeviceChrome: Bool = true,
        syncDeviceStore: Bool = false,
        resourceDirs: [String] = [],
        stateStore: StateStore = StateStore(),
        rootBuilder: @escaping () -> RenderNode
    ) {
        self.simId = simId
        self.appName = appName
        self.baseDevice = DeviceProfile.named(device.id) ?? device
        self.orientation = device.defaultOrientation
        self.device = device
        self.colorScheme = colorScheme
        self.includeDeviceChrome = includeDeviceChrome
        self.syncDeviceStore = syncDeviceStore
        self.rasterizer = PikiRasterizer(resourceDirs: resourceDirs)
        self.stateStore = stateStore
        self.rootBuilder = rootBuilder

        self.stateStore.onMutate = { [weak self] in
            self?.markDirty()
        }

        if syncDeviceStore {
            let current = PikiDeviceStateStore.shared.currentState()
            self.colorScheme = current.colorScheme
            self.orientation = current.orientation
            if let profile = DeviceProfile.named(current.deviceId) {
                self.baseDevice = profile
                self.device = profile.oriented(for: current.orientation)
            }
            self.deviceStoreListenerId = PikiDeviceStateStore.shared.addChangeListener { [weak self] newState in
                guard let self else { return }
                self.lock.lock()
                self.colorScheme = newState.colorScheme
                self.orientation = newState.orientation
                if let profile = DeviceProfile.named(newState.deviceId) {
                    self.baseDevice = profile
                    self.device = profile.oriented(for: newState.orientation)
                }
                self.isDirty = true
                self.lock.unlock()
            }
        }
    }

    deinit {
        if let id = deviceStoreListenerId {
            PikiDeviceStateStore.shared.removeChangeListener(id)
        }
        for (_, entry) in activeTasks {
            entry.task.cancel()
        }
    }

    // MARK: - Dirty Marking & Render Loop

    public func markDirty() {
        lock.lock()
        isDirty = true
        lock.unlock()
    }

    public func renderIfNeeded() {
        lock.lock()
        let needs = isDirty || currentContentRoot == nil
        lock.unlock()
        if needs {
            render()
        }
    }

    @discardableResult
    public func render() -> SemanticTree {
        lock.lock()
        defer { lock.unlock() }

        let context = RenderContext(
            stateStore: stateStore,
            host: self,
            device: device,
            colorScheme: colorScheme
        )

        // Evaluate root view tree with Observation tracking so @Observable models auto-dirty the host
        let builtRoot: RenderNode = withObservationTracking {
            RenderContext.$current.withValue(context) {
                self.rootBuilder()
            }
        } onChange: { [weak self] in
            self?.markDirty()
        }

        let engine = LayoutEngine(
            rasterizer: rasterizer,
            scrollOffsetProvider: { [weak self] path in
                self?.scrollOffsets[path] ?? .zero
            },
            scrollOffsetClamper: { [weak self] path, offset, viewport, content in
                let maxX = max(0, content.width - viewport.width)
                let maxY = max(0, content.height - viewport.height)
                let clamped = PikiPoint(
                    x: min(max(0, offset.x), maxX),
                    y: min(max(0, offset.y), maxY)
                )
                self?.scrollOffsets[path] = clamped
                return clamped
            }
        )

        // Layout main content inside safe area (or full screen if ignoresSafeArea / chrome disabled)
        let fullBounds = PikiRect(x: 0, y: 0, width: device.width, height: device.height)
        let safeBounds: PikiRect
        if includeDeviceChrome && !builtRoot.wantsIgnoreSafeArea() {
            safeBounds = PikiRect(
                x: device.safeArea.leading,
                y: device.safeArea.top,
                width: max(0, device.width - device.safeArea.leading - device.safeArea.trailing),
                height: max(0, device.height - device.safeArea.top - device.safeArea.bottom)
            )
        } else {
            safeBounds = fullBounds
        }

        // Run layout inside RenderContext so GeometryReader closures have access to StateStore & Environment
        engine.fullScreenBounds = fullBounds
        engine.safeAreaBounds = safeBounds
        engine.usesVerticalBar = device.usesVerticalBar
        engine.isRegularHorizontalSizeClass = device.isRegularHorizontalSizeClass
        RenderContext.$current.withValue(context) {
            let rootSize = engine.measure(
                builtRoot,
                proposed: ProposedViewSize(width: safeBounds.width, height: safeBounds.height)
            )
            let rootRect = engine.alignedRect(size: rootSize, in: safeBounds, alignment: .center)
            engine.layout(builtRoot, in: rootRect)
        }

        // Dispatch post-layout onGeometryChange observers with each node's real laid-out frame.
        func visitGeometry(_ node: RenderNode) {
            for entry in node.onGeometryChange {
                entry.callback(node.frame, device)
            }
            if case .background(_, let bg) = node.kind { visitGeometry(bg) }
            if case .overlay(_, let ov) = node.kind { visitGeometry(ov) }
            if case .safeAreaInset(_, _, _, let inset) = node.kind { visitGeometry(inset) }
            if case .tabView(let tabs, let sel, _) = node.kind, !tabs.isEmpty {
                let idx = min(max(0, sel), tabs.count - 1)
                visitGeometry(tabs[idx].content)
                return
            }
            if case .viewThatFits = node.kind, !node.children.isEmpty {
                let idx = min(max(0, node.selectedCandidateIndex), node.children.count - 1)
                visitGeometry(node.children[idx])
                return
            }
            for child in node.children {
                visitGeometry(child)
            }
        }
        // Build & layout active presentations (sheets / fullScreenCovers / alerts)
        var presentationNodes: [RenderNode] = []
        for spec in context.presentations {
            let pNode: RenderNode
            switch spec.style {
            case .sheet:
                pNode = RenderNode(
                    path: spec.id,
                    kind: .sheet(isFullScreen: false, onDismiss: spec.onDismiss),
                    children: spec.content.map { [$0] } ?? []
                )
            case .fullScreenCover:
                pNode = RenderNode(
                    path: spec.id,
                    kind: .sheet(isFullScreen: true, onDismiss: spec.onDismiss),
                    children: spec.content.map { [$0] } ?? []
                )
            case .alert(let title, let message, let buttons):
                pNode = RenderNode(
                    path: spec.id,
                    kind: .alert(title: title, message: message, buttons: buttons, onDismiss: spec.onDismiss)
                )
            }
            RenderContext.$current.withValue(context) {
                engine.layout(pNode, in: fullBounds)
            }
            presentationNodes.append(pNode)
        }

        let prevDirty = isDirty
        isDirty = false
        RenderContext.$current.withValue(context) {
            visitGeometry(builtRoot)
            for pNode in presentationNodes {
                visitGeometry(pNode)
            }
        }
        let geometryChanged = isDirty
        isDirty = prevDirty || geometryChanged

        self.currentContentRoot = builtRoot
        self.currentPresentations = presentationNodes

        if geometryChanged && renderPassDepth < 2 {
            renderPassDepth += 1
            defer { renderPassDepth -= 1 }
            return render()
        }
        self.isDirty = false

        // Build SemanticTree & DisplayList first, and only bump `revision` when visual or semantic output actually changed.
        let prevTree = self.currentSemanticTree
        let prevDL = self.currentDisplayList

        let tree = buildSemanticTree(root: builtRoot, presentations: presentationNodes)
        let dl = buildDisplayList(root: builtRoot, presentations: presentationNodes)

        let visuallyChanged: Bool
        if let prevDL, let prevTree {
            visuallyChanged = dl.commands != prevDL.commands
                || dl.width != prevDL.width
                || dl.height != prevDL.height
                || dl.scale != prevDL.scale
                || dl.colorScheme != prevDL.colorScheme
                || dl.lastTap != prevDL.lastTap
                || tree.root != prevTree.root
        } else {
            visuallyChanged = true
        }

        if visuallyChanged {
            self.revision += 1
        }
        let syncedTree = SemanticTree(
            device: tree.device,
            colorScheme: tree.colorScheme,
            revision: self.revision,
            root: tree.root
        )
        let syncedDL = DisplayList(
            width: dl.width,
            height: dl.height,
            scale: dl.scale,
            colorScheme: dl.colorScheme,
            revision: self.revision,
            commands: dl.commands,
            lastTap: dl.lastTap
        )
        self.currentSemanticTree = syncedTree
        self.currentDisplayList = syncedDL

        // Reconcile lifecycles (.onAppear / .onDisappear / .task / .onChange)
        reconcileLifecycles(context: context)

        // If lifecycle callbacks synchronously mutated state, re-render once more (bounded)
        if isDirty {
            isDirty = false
            return render()
        }

        return syncedTree
    }

    // MARK: - Queries

    public func describe() -> SemanticTree {
        lock.lock()
        defer { lock.unlock() }
        renderIfNeeded()
        return currentSemanticTree ?? SemanticTree(
            device: device,
            colorScheme: colorScheme,
            revision: revision,
            root: SemanticNode(ref: "@e1", role: .app, label: appName)
        )
    }

    public func displayList() -> DisplayList {
        lock.lock()
        defer { lock.unlock() }
        renderIfNeeded()
        return currentDisplayList ?? DisplayList(
            width: device.width,
            height: device.height,
            scale: device.scale,
            colorScheme: colorScheme,
            revision: revision,
            commands: [],
            lastTap: lastTap
        )
    }

    /// Rasterizes a pre-snapshotted `DisplayList` into a PNG `ControlResponse`.
    /// Safe to invoke off the main thread so screenshot encoding never blocks UI events.
    public func rasterizeScreenshot(displayList dl: DisplayList, scale: Double?) -> ControlResponse {
        let rendered = rasterizer.renderPNG(displayList: dl, scaleOverride: scale)
        return .success(.screenshot(
            pngBase64: rendered.data.base64EncodedString(),
            width: rendered.width,
            height: rendered.height
        ))
    }

    public func contentRoot() -> RenderNode? {
        lock.lock()
        defer { lock.unlock() }
        renderIfNeeded()
        return currentContentRoot
    }

    public func isFocused(path: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return focusedPath == path
    }

    public func setFocused(path: String?) {
        lock.lock()
        focusedPath = path
        isDirty = true
        lock.unlock()
    }

    // MARK: - Navigation Stack State

    public func navEntries(for stackPath: String) -> [PikiNavEntry] {
        lock.lock()
        defer { lock.unlock() }
        return navStacks[stackPath] ?? []
    }

    public func pushNav(stackPath: String, entry: PikiNavEntry) {
        lock.lock()
        navStacks[stackPath, default: []].append(entry)
        isDirty = true
        lock.unlock()
    }

    public func popNav(stackPath: String) {
        lock.lock()
        if var entries = navStacks[stackPath], !entries.isEmpty {
            entries.removeLast()
            navStacks[stackPath] = entries
            isDirty = true
        }
        lock.unlock()
    }

    public func scrollOffset(for path: String) -> PikiPoint {
        lock.lock()
        defer { lock.unlock() }
        return scrollOffsets[path] ?? .zero
    }

    public func setScrollOffset(_ offset: PikiPoint, for path: String) {
        lock.lock()
        scrollOffsets[path] = offset
        isDirty = true
        lock.unlock()
    }

    // MARK: - State Snapshotting

    public func snapshotState() -> StateSnapshot {
        stateStore.snapshot()
    }

    public func restoreState(_ snapshot: StateSnapshot) {
        lock.lock()
        stateStore.restore(snapshot)
        isDirty = true
        lock.unlock()
        render()
    }

    // MARK: - Input Dispatch

    @discardableResult
    public func tap(ref: String? = nil, x: Double? = nil, y: Double? = nil) throws -> String {
        lock.lock()
        defer { lock.unlock() }
        renderIfNeeded()

        let now = Date().timeIntervalSince1970

        if let ref, !ref.isEmpty {
            // Check synthetic refs first (nav back, alert buttons, tab buttons)
            if let navNode = refToNavBack[ref] {
                if case .navigationStack(_, _, let canPop, let onPop, _, _) = navNode.kind, canPop {
                    if let f = navNode.navBackButtonFrame {
                        lastTap = TapIndicator(x: f.midX, y: f.midY, timestamp: now)
                    }
                    onPop?()
                    render()
                    return "Tapped back button"
                }
            }
            if let alertEntry = refToAlertButton[ref] {
                if case .alert(_, _, let buttons, let onDismiss) = alertEntry.alertNode.kind,
                   alertEntry.index < buttons.count
                {
                    if alertEntry.index < alertEntry.alertNode.alertButtonFrames.count {
                        let f = alertEntry.alertNode.alertButtonFrames[alertEntry.index]
                        lastTap = TapIndicator(x: f.midX, y: f.midY, timestamp: now)
                    }
                    let btn = buttons[alertEntry.index]
                    btn.action()
                    onDismiss()
                    render()
                    return "Tapped alert button '\(btn.title)'"
                }
            }
            if let tabEntry = refToTabButton[ref] {
                if case .tabView(let tabs, _, let onSelect) = tabEntry.tabNode.kind,
                   tabEntry.index < tabs.count
                {
                    if tabEntry.index < tabEntry.tabNode.tabItemFrames.count {
                        let f = tabEntry.tabNode.tabItemFrames[tabEntry.index]
                        lastTap = TapIndicator(x: f.midX, y: f.midY, timestamp: now)
                    }
                    onSelect(tabEntry.index)
                    render()
                    return "Selected tab '\(tabs[tabEntry.index].title)'"
                }
            }

            // Look up by @eN ref, accessibilityIdentifier, or unambiguous visible label
            let resolvedRef = try resolveInteractiveRef(query: ref, textFieldsOnly: false)
            if let navNode = refToNavBack[resolvedRef] {
                if case .navigationStack(_, _, let canPop, let onPop, _, _) = navNode.kind, canPop {
                    if let f = navNode.navBackButtonFrame {
                        lastTap = TapIndicator(x: f.midX, y: f.midY, timestamp: now)
                    }
                    onPop?()
                    render()
                    return "Tapped back button"
                }
            }
            if let alertEntry = refToAlertButton[resolvedRef] {
                if case .alert(_, _, let buttons, let onDismiss) = alertEntry.alertNode.kind,
                   alertEntry.index < buttons.count
                {
                    if alertEntry.index < alertEntry.alertNode.alertButtonFrames.count {
                        let f = alertEntry.alertNode.alertButtonFrames[alertEntry.index]
                        lastTap = TapIndicator(x: f.midX, y: f.midY, timestamp: now)
                    }
                    let btn = buttons[alertEntry.index]
                    btn.action()
                    onDismiss()
                    render()
                    return "Tapped alert button '\(btn.title)'"
                }
            }
            if let tabEntry = refToTabButton[resolvedRef] {
                if case .tabView(let tabs, _, let onSelect) = tabEntry.tabNode.kind,
                   tabEntry.index < tabs.count
                {
                    if tabEntry.index < tabEntry.tabNode.tabItemFrames.count {
                        let f = tabEntry.tabNode.tabItemFrames[tabEntry.index]
                        lastTap = TapIndicator(x: f.midX, y: f.midY, timestamp: now)
                    }
                    onSelect(tabEntry.index)
                    render()
                    return "Selected tab '\(tabs[tabEntry.index].title)'"
                }
            }
            guard let node = resolveNode(refOrIdentifier: resolvedRef) else {
                throw ViewHostError.targetNotFound(missingTargetDescription(query: ref, textFieldsOnly: false))
            }
            if node.isDisabled {
                throw ViewHostError.targetDisabled(ref)
            }
            lastTap = TapIndicator(x: node.frame.midX, y: node.frame.midY, timestamp: now)
            let desc = activateNode(node)
            render()
            return desc
        }

        guard let x, let y else {
            throw ViewHostError.noTargetProvided
        }

        let point = PikiPoint(x: x, y: y)
        lastTap = TapIndicator(x: x, y: y, timestamp: now)

        // Hit-test topmost active presentation first (modal barrier)
        if let topModal = currentPresentations.last {
            if let result = hitTestModal(topModal, at: point) {
                render()
                return result
            }
            render()
            return "Tapped modal at (\(Int(x)), \(Int(y)))"
        }

        if let root = currentContentRoot, let result = hitTestAndActivate(root, at: point, clip: nil) {
            render()
            return result
        }

        focusedPath = nil
        render()
        return "Tapped (\(Int(x)), \(Int(y)))"
    }

    @discardableResult
    public func type(ref: String? = nil, text: String, clearFirst: Bool? = false) throws -> String {
        lock.lock()
        defer { lock.unlock() }
        renderIfNeeded()

        let target: RenderNode
        if let ref, !ref.isEmpty {
            let resolvedRef = try resolveInteractiveRef(query: ref, textFieldsOnly: true)
            guard let found = resolveNode(refOrIdentifier: resolvedRef) else {
                throw ViewHostError.targetNotFound(missingTargetDescription(query: ref, textFieldsOnly: true))
            }
            if found.isDisabled {
                throw ViewHostError.targetDisabled(ref)
            }
            target = found
        } else if let fp = focusedPath, let found = findNode(matchingPath: fp) {
            target = found
        } else if let firstField = findFirstTextField() {
            target = firstField
        } else {
            throw ViewHostError.targetNotFound(missingTargetDescription(query: "focused text field", textFieldsOnly: true))
        }

        guard case .textField(_, let currentText, _, _, _, let onUpdate, _) = target.kind else {
            throw ViewHostError.targetNotFound(
                "Node \(ref ?? target.path) is not a TextField. \(availableElementsHint(textFieldsOnly: true))"
            )
        }

        focusedPath = target.path
        let updated = (clearFirst == true) ? text : (currentText + text)
        onUpdate(updated)
        render()
        return "Typed into \(target.accessibilityIdentifier ?? target.semanticRef)"
    }

    @discardableResult
    public func key(name: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        renderIfNeeded()

        let normalized = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        switch normalized {
        case "backspace", "delete":
            if let fp = focusedPath, let node = findNode(matchingPath: fp),
               case .textField(_, let currentText, _, _, _, let onUpdate, _) = node.kind
            {
                if !currentText.isEmpty {
                    onUpdate(String(currentText.dropLast()))
                }
                render()
                return "Deleted character"
            }
            return "No focused text field"

        case "enter", "return":
            if let fp = focusedPath, let node = findNode(matchingPath: fp),
               case .textField(_, _, _, _, _, _, let onSubmit) = node.kind
            {
                onSubmit?()
                render()
                return "Submitted text field"
            }
            return "No focused text field"

        case "escape", "esc":
            if let topModal = currentPresentations.last {
                dismissModal(topModal)
                render()
                return "Dismissed modal"
            }
            focusedPath = nil
            render()
            return "Cleared focus"

        default:
            return "Unhandled key: \(name)"
        }
    }

    @discardableResult
    public func scroll(ref: String? = nil, dx: Double, dy: Double) throws -> String {
        lock.lock()
        defer { lock.unlock() }
        renderIfNeeded()

        let target: RenderNode?
        if let ref, !ref.isEmpty {
            target = resolveNode(refOrIdentifier: ref)
            guard target != nil else { throw ViewHostError.targetNotFound(ref) }
        } else {
            target = findTopmostScrollable()
        }

        guard let scrollNode = target else {
            throw ViewHostError.targetNotFound("ScrollView")
        }

        let current = scrollOffsets[scrollNode.path] ?? scrollNode.scrollOffset
        let maxX = max(0, scrollNode.contentSize.width - scrollNode.frame.width)
        let maxY = max(0, scrollNode.contentSize.height - scrollNode.frame.height)
        let next = PikiPoint(
            x: min(max(0, current.x + dx), maxX),
            y: min(max(0, current.y + dy), maxY)
        )
        scrollOffsets[scrollNode.path] = next
        render()
        return "Scrolled to (\(Int(next.x)), \(Int(next.y)))"
    }

    @discardableResult
    public func swipe(fromX: Double, fromY: Double, toX: Double, toY: Double) -> String {
        lock.lock()
        defer { lock.unlock() }
        renderIfNeeded()

        let dx = toX - fromX
        let dy = toY - fromY

        // Edge swipe from left -> back
        if fromX < 30 && dx > 60 && abs(dx) > abs(dy) {
            return back()
        }

        // Otherwise scroll the ScrollView containing the start point (or topmost ScrollView)
        let startPt = PikiPoint(x: fromX, y: fromY)
        let scrollNode = findScrollable(containing: startPt) ?? findTopmostScrollable()
        if let scrollNode {
            let current = scrollOffsets[scrollNode.path] ?? scrollNode.scrollOffset
            let maxX = max(0, scrollNode.contentSize.width - scrollNode.frame.width)
            let maxY = max(0, scrollNode.contentSize.height - scrollNode.frame.height)
            // Dragging finger up (dy < 0) scrolls content down (+offset.y)
            let next = PikiPoint(
                x: min(max(0, current.x - dx), maxX),
                y: min(max(0, current.y - dy), maxY)
            )
            scrollOffsets[scrollNode.path] = next
            render()
            return "Swiped scroll view to (\(Int(next.x)), \(Int(next.y)))"
        }

        render()
        return "Swiped (\(Int(fromX)),\(Int(fromY))) -> (\(Int(toX)),\(Int(toY)))"
    }

    @discardableResult
    public func back() -> String {
        lock.lock()
        defer { lock.unlock() }
        renderIfNeeded()

        if let topModal = currentPresentations.last {
            dismissModal(topModal)
            render()
            return "Dismissed top presentation"
        }

        if let root = currentContentRoot, let nav = findPoppableNavigationStack(in: root) {
            if case .navigationStack(_, _, true, let onPop, _, _) = nav.kind {
                onPop?()
                render()
                return "Popped navigation stack"
            }
        }

        return "Nothing to go back to"
    }

    // MARK: - Control RPC Handler

    public func handle(_ request: ControlRequest) -> ControlResponse {
        switch request {
        case .ping:
            lock.lock()
            let rev = revision
            lock.unlock()
            return .success(.pong(simId: simId, appName: appName, revision: rev))

        case .describe:
            return .success(.tree(describe()))

        case .displayList:
            return .success(.displayList(displayList()))

        case .screenshot(let scale):
            let dl = displayList()
            return rasterizeScreenshot(displayList: dl, scale: scale)

        case .tap(let ref, let x, let y):
            do {
                let msg = try tap(ref: ref, x: x, y: y)
                return .success(.ok(message: msg))
            } catch {
                return .failure(error.localizedDescription)
            }

        case .type(let ref, let text, let clearFirst):
            do {
                let msg = try type(ref: ref, text: text, clearFirst: clearFirst)
                return .success(.ok(message: msg))
            } catch {
                return .failure(error.localizedDescription)
            }

        case .key(let name):
            let msg = key(name: name)
            return .success(.ok(message: msg))

        case .scroll(let ref, let dx, let dy):
            do {
                let msg = try scroll(ref: ref, dx: dx, dy: dy)
                return .success(.ok(message: msg))
            } catch {
                return .failure(error.localizedDescription)
            }

        case .swipe(let fx, let fy, let tx, let ty):
            let msg = swipe(fromX: fx, fromY: fy, toX: tx, toY: ty)
            return .success(.ok(message: msg))

        case .back:
            let msg = back()
            return .success(.ok(message: msg))

        case .logs(let sinceId):
            return .success(.logs(PikiLogStore.shared.entries(sinceId: sinceId)))

        case .clearLogs:
            PikiLogStore.shared.clear()
            return .success(.ok(message: "Cleared logs"))

        case .network(let sinceId):
            return .success(.network(PikiNetworkStore.shared.entries(sinceId: sinceId)))

        case .clearNetwork:
            PikiNetworkStore.shared.clear()
            return .success(.ok(message: "Cleared network log"))

        case .device(let action):
            return handleDeviceAction(action)

        case .snapshotState:
            return .success(.stateSnapshot(snapshotState()))

        case .restoreState(let snap):
            restoreState(snap)
            return .success(.ok(message: "Restored \(snap.entries.count) state entries"))

        case .shutdown:
            let cb = onShutdownRequested
            if let cb {
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.05) {
                    cb()
                }
            }
            return .success(.ok(message: "Shutting down"))
        }
    }

    private func currentLocalDeviceState() -> DeviceState {
        let shared = PikiDeviceStateStore.shared.currentState()
        lock.lock()
        defer { lock.unlock() }
        return DeviceState(
            isOffline: shared.isOffline,
            colorScheme: colorScheme,
            deviceId: baseDevice.id,
            orientation: orientation,
            injectedPhotos: shared.injectedPhotos,
            pendingPushes: shared.pendingPushes
        )
    }

    private func handleDeviceAction(_ action: DeviceAction) -> ControlResponse {
        switch action {
        case .getState:
            if syncDeviceStore {
                return .success(.deviceState(PikiDeviceStateStore.shared.currentState()))
            }
            return .success(.deviceState(currentLocalDeviceState()))

        case .setOffline(let offline):
            let st = PikiDeviceStateStore.shared.setOffline(offline)
            markDirty()
            render()
            return .success(.deviceState(syncDeviceStore ? st : currentLocalDeviceState()))

        case .setAppearance(let scheme):
            lock.lock()
            colorScheme = scheme
            isDirty = true
            lock.unlock()
            let st = PikiDeviceStateStore.shared.setAppearance(scheme)
            render()
            return .success(.deviceState(syncDeviceStore ? st : currentLocalDeviceState()))

        case .setDevice(let deviceId):
            guard let profile = DeviceProfile.named(deviceId) else {
                return .failure(ViewHostError.invalidDevice(deviceId).localizedDescription)
            }
            let targetOrientation = profile.defaultOrientation
            lock.lock()
            baseDevice = profile
            orientation = targetOrientation
            device = profile.oriented(for: targetOrientation)
            isDirty = true
            lock.unlock()
            _ = PikiDeviceStateStore.shared.setDevice(profile.id)
            render()
            return .success(.deviceState(syncDeviceStore ? PikiDeviceStateStore.shared.currentState() : currentLocalDeviceState()))

        case .setOrientation(let mode):
            lock.lock()
            orientation = mode
            device = baseDevice.oriented(for: mode)
            isDirty = true
            lock.unlock()
            let st = PikiDeviceStateStore.shared.setOrientation(mode)
            render()
            return .success(.deviceState(syncDeviceStore ? st : currentLocalDeviceState()))

        case .injectPhoto(let path):
            let st = PikiDeviceStateStore.shared.injectPhoto(path)
            return .success(.deviceState(syncDeviceStore ? st : currentLocalDeviceState()))

        case .sendPush(let title, let body, let userInfo):
            let st = PikiDeviceStateStore.shared.sendPush(title: title, body: body, userInfo: userInfo)
            return .success(.deviceState(syncDeviceStore ? st : currentLocalDeviceState()))
        }
    }

    // MARK: - Private Hit Testing & Resolution

    private func resolveInteractiveRef(query: String, textFieldsOnly: Bool) throws -> String {
        if refToNavBack[query] != nil || refToAlertButton[query] != nil || refToTabButton[query] != nil {
            return query
        }
        if resolveNode(refOrIdentifier: query) != nil {
            return query
        }
        // Fallback: match interactive elements by visible label or placeholder (case-insensitive)
        let candidates = collectInteractiveNodes(textFieldsOnly: textFieldsOnly)
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let exactMatches = candidates.filter { node in
            let lbl = node.label?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let ph = node.placeholder?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let id = node.identifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lbl == needle || ph == needle || id == needle
        }
        if exactMatches.count == 1 {
            return exactMatches[0].ref
        }
        if exactMatches.count > 1 {
            let formatted = exactMatches.prefix(8).map(formatSemanticHint).joined(separator: ", ")
            throw ViewHostError.targetNotFound(
                "'\(query)' matches \(exactMatches.count) elements; specify one by @ref: \(formatted)"
            )
        }
        throw ViewHostError.targetNotFound(missingTargetDescription(query: query, textFieldsOnly: textFieldsOnly))
    }

    private func collectInteractiveNodes(textFieldsOnly: Bool) -> [SemanticNode] {
        guard let tree = currentSemanticTree else { return [] }
        var result: [SemanticNode] = []
        func walk(_ node: SemanticNode) {
            let isField = node.role == .textField || node.role == .secureField
            if textFieldsOnly {
                if isField { result.append(node) }
            } else if node.isInteractive {
                result.append(node)
            }
            for child in node.children {
                walk(child)
            }
        }
        // Respect topmost modal barrier if a sheet or alert is presented
        if let topModal = tree.root.children.last(where: { $0.role == .sheet || $0.role == .alert }) {
            walk(topModal)
            if !result.isEmpty {
                return result
            }
        }
        walk(tree.root)
        return result
    }

    private func formatSemanticHint(_ node: SemanticNode) -> String {
        var parts = ["\(node.ref) [\(node.role.rawValue)]"]
        if let label = node.label, !label.isEmpty {
            parts.append("\"\(label)\"")
        } else if let ph = node.placeholder, !ph.isEmpty {
            parts.append("placeholder=\"\(ph)\"")
        }
        if let id = node.identifier, !id.isEmpty {
            parts.append("id=\(id)")
        }
        return parts.joined(separator: " ")
    }

    private func availableElementsHint(textFieldsOnly: Bool) -> String {
        let candidates = collectInteractiveNodes(textFieldsOnly: textFieldsOnly)
        if candidates.isEmpty {
            return textFieldsOnly ? "No text fields on current screen." : "No interactive elements on current screen."
        }
        let preview = candidates.prefix(12).map(formatSemanticHint).joined(separator: ", ")
        let suffix = candidates.count > 12 ? ", ... (+\(candidates.count - 12) more; run `piki describe`)" : ""
        let noun = textFieldsOnly ? "text fields" : "interactive elements"
        return "Available \(noun): \(preview)\(suffix)"
    }

    private func missingTargetDescription(query: String, textFieldsOnly: Bool) -> String {
        "\(query). \(availableElementsHint(textFieldsOnly: textFieldsOnly))"
    }

    private func resolveNode(refOrIdentifier key: String) -> RenderNode? {
        if let direct = refToNode[key] {
            return direct
        }
        // Check active presentations first (topmost modal wins!)
        for modal in currentPresentations.reversed() {
            if let found = findByIdentifier(key, in: modal) {
                return found
            }
        }
        if let root = currentContentRoot, let found = findByIdentifier(key, in: root) {
            return found
        }
        return nil
    }

    private func findByIdentifier(_ id: String, in node: RenderNode) -> RenderNode? {
        if node.accessibilityIdentifier == id {
            return node
        }
        switch node.kind {
        case .background(_, let bg):
            if let f = findByIdentifier(id, in: bg) { return f }
        case .overlay(_, let ov):
            if let f = findByIdentifier(id, in: ov) { return f }
        case .safeAreaInset(_, _, _, let inset):
            if let f = findByIdentifier(id, in: inset) { return f }
        case .navigationStack(_, _, _, _, let leading, let trailing):
            for item in leading + trailing {
                if let f = findByIdentifier(id, in: item) { return f }
            }
        case .tabView(let tabs, let selected, _):
            if !tabs.isEmpty {
                let idx = min(max(0, selected), tabs.count - 1)
                if let f = findByIdentifier(id, in: tabs[idx].content) { return f }
            }
            return nil
        case .viewThatFits:
            if !node.children.isEmpty {
                let idx = min(max(0, node.selectedCandidateIndex), node.children.count - 1)
                return findByIdentifier(id, in: node.children[idx])
            }
            return nil
        default:
            break
        }
        for child in node.children {
            if let f = findByIdentifier(id, in: child) { return f }
        }
        return nil
    }

    private func findNode(matchingPath targetPath: String) -> RenderNode? {
        func walk(_ node: RenderNode) -> RenderNode? {
            if node.path == targetPath { return node }
            switch node.kind {
            case .tabView(let tabs, let selected, _):
                if !tabs.isEmpty {
                    let idx = min(max(0, selected), tabs.count - 1)
                    if let f = walk(tabs[idx].content) { return f }
                }
                return nil
            case .viewThatFits:
                if !node.children.isEmpty {
                    let idx = min(max(0, node.selectedCandidateIndex), node.children.count - 1)
                    return walk(node.children[idx])
                }
                return nil
            default:
                break
            }
            for child in node.children {
                if let f = walk(child) { return f }
            }
            return nil
        }
        for modal in currentPresentations.reversed() {
            if let f = walk(modal) { return f }
        }
        if let root = currentContentRoot {
            return walk(root)
        }
        return nil
    }

    private func findFirstTextField() -> RenderNode? {
        func walk(_ node: RenderNode) -> RenderNode? {
            if case .textField = node.kind, !node.isDisabled { return node }
            if case .tabView(let tabs, let selected, _) = node.kind, !tabs.isEmpty {
                let idx = min(max(0, selected), tabs.count - 1)
                if let f = walk(tabs[idx].content) { return f }
            }
            for child in node.children {
                if let f = walk(child) { return f }
            }
            return nil
        }
        for modal in currentPresentations.reversed() {
            if let f = walk(modal) { return f }
        }
        if let root = currentContentRoot {
            return walk(root)
        }
        return nil
    }

    private func findTopmostScrollable() -> RenderNode? {
        func walk(_ node: RenderNode) -> RenderNode? {
            switch node.kind {
            case .scrollView, .list:
                return node
            case .tabView(let tabs, let selected, _):
                if !tabs.isEmpty {
                    let idx = min(max(0, selected), tabs.count - 1)
                    if let f = walk(tabs[idx].content) { return f }
                }
                return nil
            case .viewThatFits:
                if !node.children.isEmpty {
                    let idx = min(max(0, node.selectedCandidateIndex), node.children.count - 1)
                    return walk(node.children[idx])
                }
                return nil
            default:
                break
            }
            for child in node.children {
                if let f = walk(child) { return f }
            }
            return nil
        }
        for modal in currentPresentations.reversed() {
            if let f = walk(modal) { return f }
        }
        if let root = currentContentRoot {
            return walk(root)
        }
        return nil
    }

    private func findScrollable(containing point: PikiPoint) -> RenderNode? {
        func walk(_ node: RenderNode) -> RenderNode? {
            for child in node.children.reversed() {
                if let f = walk(child) { return f }
            }
            switch node.kind {
            case .scrollView, .list:
                if node.frame.contains(point) { return node }
            default:
                break
            }
            return nil
        }
        for modal in currentPresentations.reversed() {
            if let f = walk(modal) { return f }
        }
        if let root = currentContentRoot {
            return walk(root)
        }
        return nil
    }

    private func findPoppableNavigationStack(in node: RenderNode) -> RenderNode? {
        for child in node.children.reversed() {
            if let f = findPoppableNavigationStack(in: child) { return f }
        }
        if case .navigationStack(_, _, true, _, _, _) = node.kind {
            return node
        }
        return nil
    }

    private func dismissModal(_ modal: RenderNode) {
        switch modal.kind {
        case .sheet(_, let onDismiss):
            onDismiss()
        case .alert(_, _, _, let onDismiss):
            onDismiss()
        default:
            break
        }
    }

    private func activateNode(_ node: RenderNode) -> String {
        switch node.kind {
        case .button(let labelText, _, _, _, _, let action):
            focusedPath = nil
            action()
            return "Tapped button '\(node.accessibilityLabel ?? labelText ?? node.extractText() ?? node.semanticRef)'"

        case .toggle(let labelText, let isOn, _, _, _, let onToggle):
            focusedPath = nil
            onToggle(!isOn)
            return "Toggled '\(node.accessibilityLabel ?? labelText ?? node.semanticRef)' to \(!isOn)"

        case .textField:
            focusedPath = node.path
            return "Focused text field '\(node.accessibilityIdentifier ?? node.semanticRef)'"

        default:
            if let onTap = node.onTapGesture {
                focusedPath = nil
                onTap()
                return "Tapped '\(node.accessibilityIdentifier ?? node.semanticRef)'"
            }
            // Check if a single child is interactive (e.g. identifier attached to wrapper around button)
            for child in node.children {
                switch child.kind {
                case .button, .toggle, .textField:
                    return activateNode(child)
                default:
                    if child.onTapGesture != nil {
                        return activateNode(child)
                    }
                }
            }
            return "Tapped '\(node.accessibilityIdentifier ?? node.semanticRef)'"
        }
    }

    private func hitTestModal(_ modal: RenderNode, at point: PikiPoint) -> String? {
        switch modal.kind {
        case .sheet(let isFullScreen, let onDismiss):
            if let card = modal.sheetCardFrame, card.contains(point) {
                for child in modal.children.reversed() {
                    if let hit = hitTestAndActivate(child, at: point, clip: card) {
                        return hit
                    }
                }
                return "Tapped inside sheet"
            } else if !isFullScreen {
                onDismiss()
                return "Dismissed sheet by tapping backdrop"
            }
            return nil

        case .alert(_, _, let buttons, let onDismiss):
            for (i, frame) in modal.alertButtonFrames.enumerated() where i < buttons.count {
                if frame.contains(point) {
                    buttons[i].action()
                    onDismiss()
                    return "Tapped alert button '\(buttons[i].title)'"
                }
            }
            return "Tapped alert backdrop"

        default:
            return nil
        }
    }

    private func hitTestAndActivate(_ node: RenderNode, at point: PikiPoint, clip: PikiRect?) -> String? {
        if node.isDisabled || node.opacity <= 0.01 { return nil }
        if let clip, !clip.contains(point) { return nil }

        let nextClip: PikiRect?
        switch node.kind {
        case .scrollView, .list:
            guard node.frame.contains(point) else { return nil }
            nextClip = intersectRects(clip, node.frame)
        default:
            nextClip = node.clipped ? intersectRects(clip, node.frame) : clip
        }

        // Check special chrome hits first (overlay, nav bar, tab bar)
        switch node.kind {
        case .overlay(_, let ov):
            if let hit = hitTestAndActivate(ov, at: point, clip: nextClip) {
                return hit
            }
        case .safeAreaInset(_, _, _, let inset):
            if let hit = hitTestAndActivate(inset, at: point, clip: nextClip) {
                return hit
            }
        case .navigationStack(_, _, let canPop, let onPop, let leading, let trailing):
            if canPop, let backFrame = node.navBackButtonFrame, backFrame.contains(point) {
                onPop?()
                return "Tapped Back"
            }
            for item in (leading + trailing).reversed() {
                if let hit = hitTestAndActivate(item, at: point, clip: nextClip) {
                    return hit
                }
            }
        case .tabView(let tabs, let selected, let onSelect):
            for (i, f) in node.tabItemFrames.enumerated() where i < tabs.count {
                if f.contains(point) {
                    onSelect(i)
                    return "Selected tab '\(tabs[i].title)'"
                }
            }
            if !tabs.isEmpty {
                let idx = min(max(0, selected), tabs.count - 1)
                if let hit = hitTestAndActivate(tabs[idx].content, at: point, clip: nextClip) {
                    return hit
                }
            }
            return nil
        case .viewThatFits:
            if !node.children.isEmpty {
                let idx = min(max(0, node.selectedCandidateIndex), node.children.count - 1)
                return hitTestAndActivate(node.children[idx], at: point, clip: nextClip)
            }
            return nil
        default:
            break
        }

        // Hit-test children front-to-back (reverse order)
        for child in node.children.reversed() {
            if let hit = hitTestAndActivate(child, at: point, clip: nextClip) {
                return hit
            }
        }

        // Check self
        if node.frame.contains(point) {
            switch node.kind {
            case .button, .toggle, .textField:
                return activateNode(node)
            default:
                if node.onTapGesture != nil {
                    return activateNode(node)
                }
            }
        }

        return nil
    }

    private func intersectRects(_ a: PikiRect?, _ b: PikiRect) -> PikiRect {
        guard let a else { return b }
        let x1 = max(a.minX, b.minX)
        let y1 = max(a.minY, b.minY)
        let x2 = min(a.maxX, b.maxX)
        let y2 = min(a.maxY, b.maxY)
        return PikiRect(x: x1, y: y1, width: max(0, x2 - x1), height: max(0, y2 - y1))
    }

    // MARK: - Semantic Tree Generation

    private func buildSemanticTree(root: RenderNode, presentations: [RenderNode]) -> SemanticTree {
        refToNode.removeAll()
        refToAlertButton.removeAll()
        refToNavBack.removeAll()
        refToTabButton.removeAll()

        var counter = 1
        func nextRef() -> String {
            let r = "@e\(counter)"
            counter += 1
            return r
        }

        func convert(_ node: RenderNode) -> SemanticNode? {
            if node.accessibilityHidden { return nil }

            let ref = nextRef()
            node.semanticRef = ref
            refToNode[ref] = node

            let role: SemanticRole
            var label: String? = node.accessibilityLabel
            var value: String? = node.accessibilityValue
            var placeholder: String? = nil
            var isInteractive = node.onTapGesture != nil && !node.isDisabled
            var isFocused = false
            var childSemantics: [SemanticNode] = []
            var skipDefaultChildren = false

            switch node.kind {
            case .empty:
                return nil
            case .group:
                role = .group
            case .vstack, .hstack, .zstack, .lazyVGrid:
                role = .stack
            case .scrollView:
                role = .scrollView
            case .list:
                role = .list
            case .navigationStack(let title, let backTitle, let canPop, _, let leading, let trailing):
                role = .navigationStack
                label = label ?? title
                let hideBack = node.children.first?.wantsHideNavBackButton() == true
                if canPop && !hideBack {
                    let backRef = nextRef()
                    refToNavBack[backRef] = node
                    childSemantics.append(SemanticNode(
                        ref: backRef,
                        role: .button,
                        label: backTitle ?? "Back",
                        identifier: "navigation-back-btn",
                        frame: node.navBackButtonFrame ?? .zero,
                        isInteractive: true
                    ))
                }
                for item in leading + trailing {
                    if let s = convert(item) { childSemantics.append(s) }
                }
            case .tabView(let tabs, let selected, _):
                role = .tabView
                skipDefaultChildren = true
                if !tabs.isEmpty {
                    let idx = min(max(0, selected), tabs.count - 1)
                    if let activeSem = convert(tabs[idx].content) {
                        childSemantics.append(activeSem)
                    }
                    for (i, tab) in tabs.enumerated() {
                        let tabRef = nextRef()
                        refToTabButton[tabRef] = (node, i)
                        let f = i < node.tabItemFrames.count ? node.tabItemFrames[i] : .zero
                        childSemantics.append(SemanticNode(
                            ref: tabRef,
                            role: .button,
                            label: tab.title,
                            value: i == idx ? "selected" : nil,
                            frame: f,
                            isInteractive: true
                        ))
                    }
                }
            case .sheet:
                role = .sheet
            case .alert(let title, let message, let buttons, _):
                role = .alert
                label = label ?? title
                value = value ?? message
                skipDefaultChildren = true
                for (i, btn) in buttons.enumerated() {
                    let btnRef = nextRef()
                    refToAlertButton[btnRef] = (node, i)
                    let f = i < node.alertButtonFrames.count ? node.alertButtonFrames[i] : .zero
                    childSemantics.append(SemanticNode(
                        ref: btnRef,
                        role: .button,
                        label: btn.title,
                        frame: f,
                        isInteractive: true
                    ))
                }
            case .padding, .frame, .containerRelativeFrame, .aspectRatio, .fixedSize, .customLayout, .geometryReader:
                role = .group
            case .viewThatFits:
                role = .group
                skipDefaultChildren = true
                if !node.children.isEmpty {
                    let idx = min(max(0, node.selectedCandidateIndex), node.children.count - 1)
                    if let chosenSem = convert(node.children[idx]) {
                        childSemantics.append(chosenSem)
                    }
                }
            case .background(_, let bg):
                role = .group
                if let bgSem = convert(bg) {
                    childSemantics.append(bgSem)
                }
            case .overlay(_, let ov):
                role = .group
                for c in node.children {
                    if let cs = convert(c) { childSemantics.append(cs) }
                }
                if let ovSem = convert(ov) {
                    childSemantics.append(ovSem)
                }
                skipDefaultChildren = true
            case .safeAreaInset(_, _, _, let inset):
                role = .group
                for c in node.children {
                    if let cs = convert(c) { childSemantics.append(cs) }
                }
                if let insetSem = convert(inset) {
                    childSemantics.append(insetSem)
                }
                skipDefaultChildren = true
            case .text(let content, _, _, _, _):
                role = .text
                label = label ?? content
            case .button(let labelText, _, _, _, _, _):
                role = .button
                label = label ?? labelText ?? node.extractAccessibleLabel()
                isInteractive = !node.isDisabled
                // Avoid duplicating plain text child inside a simple string button
                if labelText != nil {
                    skipDefaultChildren = true
                }
            case .textField(let ph, let text, let isSecure, _, _, _, _):
                role = isSecure ? .secureField : .textField
                value = value ?? (isSecure ? String(repeating: "•", count: text.count) : text)
                placeholder = ph
                isInteractive = !node.isDisabled
                isFocused = (focusedPath == node.path)
            case .toggle(let labelText, let isOn, _, _, _, _):
                role = .toggle
                label = label ?? labelText ?? node.extractText()
                value = value ?? (isOn ? "on" : "off")
                isInteractive = !node.isDisabled
                if labelText != nil {
                    skipDefaultChildren = true
                }
            case .divider:
                role = .divider
            case .spacer:
                role = .spacer
            case .color, .linearGradient, .shape:
                role = .shape
            case .image(let name, let sysName, _, _, _, _):
                role = .image
                label = label ?? sysName ?? name
            }

            if !skipDefaultChildren {
                for child in node.children {
                    if let cs = convert(child) {
                        childSemantics.append(cs)
                    }
                }
            }

            return SemanticNode(
                ref: ref,
                role: role,
                label: label,
                value: value,
                placeholder: placeholder,
                identifier: node.accessibilityIdentifier,
                viewName: node.viewTypeName,
                frame: node.frame,
                isInteractive: isInteractive,
                isEnabled: !node.isDisabled,
                isFocused: isFocused,
                children: childSemantics
            )
        }

        let appRef = nextRef()
        var rootChildren: [SemanticNode] = []
        if let mainSem = convert(root) {
            rootChildren.append(mainSem)
        }
        for modal in presentations {
            if let modalSem = convert(modal) {
                rootChildren.append(modalSem)
            }
        }

        let appNode = SemanticNode(
            ref: appRef,
            role: .app,
            label: appName,
            frame: PikiRect(x: 0, y: 0, width: device.width, height: device.height),
            isInteractive: false,
            children: rootChildren
        )

        return SemanticTree(
            device: device,
            colorScheme: colorScheme,
            revision: revision,
            root: appNode
        )
    }

    // MARK: - DisplayList Emission

    private func buildDisplayList(root: RenderNode, presentations: [RenderNode]) -> DisplayList {
        var commands: [DrawCommand] = []
        let bgColor: PikiColor = colorScheme == .dark ? .systemBackgroundDark : .systemBackgroundLight
        commands.append(.fillRect(
            rect: PikiRect(x: 0, y: 0, width: device.width, height: device.height),
            color: bgColor,
            cornerRadius: 0
        ))

        emitCommands(for: root, into: &commands)

        for modal in presentations {
            emitCommands(for: modal, into: &commands)
        }

        if includeDeviceChrome {
            emitDeviceChrome(into: &commands)
        }

        if let tap = lastTap {
            commands.append(.strokeRect(
                rect: PikiRect(x: tap.x - 16, y: tap.y - 16, width: 32, height: 32),
                color: PikiColor(r: 0.0, g: 0.478, b: 1.0, a: 0.55),
                lineWidth: 2,
                cornerRadius: 16
            ))
            commands.append(.fillRect(
                rect: PikiRect(x: tap.x - 6, y: tap.y - 6, width: 12, height: 12),
                color: PikiColor(r: 0.0, g: 0.478, b: 1.0, a: 0.25),
                cornerRadius: 6
            ))
        }

        return DisplayList(
            width: device.width,
            height: device.height,
            scale: device.scale,
            colorScheme: colorScheme,
            revision: revision,
            commands: commands,
            lastTap: lastTap
        )
    }

    private func emitCommands(for node: RenderNode, into commands: inout [DrawCommand]) {
        if node.opacity <= 0.001 { return }

        let pushedOpacity = node.opacity < 0.999
        if pushedOpacity {
            commands.append(.pushOpacity(node.opacity))
        }

        let effectiveRadius = resolveCornerRadius(for: node)
        if let shadow = node.shadow {
            commands.append(.shadow(
                rect: node.frame,
                color: shadow.color,
                radius: shadow.radius,
                x: shadow.x,
                y: shadow.y,
                cornerRadius: effectiveRadius
            ))
        }

        let needsClip = node.clipped || node.clipShape != nil || (node.cornerRadius != nil && node.cornerRadius! > 0)
        if needsClip {
            commands.append(.pushClip(rect: node.frame, cornerRadius: effectiveRadius))
        }

        switch node.kind {
        case .empty, .spacer:
            break

        case .group, .vstack, .hstack, .zstack, .lazyVGrid, .padding, .frame, .containerRelativeFrame, .aspectRatio, .fixedSize, .customLayout, .geometryReader:
            for child in node.children {
                emitCommands(for: child, into: &commands)
            }

        case .viewThatFits:
            if !node.children.isEmpty {
                let idx = min(max(0, node.selectedCandidateIndex), node.children.count - 1)
                emitCommands(for: node.children[idx], into: &commands)
            }

        case .background(_, let bg):
            emitCommands(for: bg, into: &commands)
            for child in node.children {
                emitCommands(for: child, into: &commands)
            }

        case .overlay(_, let ov):
            for child in node.children {
                emitCommands(for: child, into: &commands)
            }
            emitCommands(for: ov, into: &commands)

        case .safeAreaInset(_, _, _, let inset):
            for child in node.children {
                emitCommands(for: child, into: &commands)
            }
            emitCommands(for: inset, into: &commands)

        case .scrollView:
            commands.append(.pushClip(rect: node.frame, cornerRadius: 0))
            for child in node.children {
                emitCommands(for: child, into: &commands)
            }
            commands.append(.popClip)

        case .list:
            commands.append(.pushClip(rect: node.frame, cornerRadius: 0))
            let sepColor = colorScheme == .dark
                ? PikiColor(r: 0.22, g: 0.22, b: 0.24, a: 1)
                : PikiColor(r: 0.85, g: 0.85, b: 0.88, a: 1)
            for (i, child) in node.children.enumerated() {
                emitCommands(for: child, into: &commands)
                if i < node.children.count - 1 {
                    commands.append(.fillRect(
                        rect: PikiRect(x: node.frame.minX + 16, y: child.frame.maxY + 8, width: max(0, node.frame.width - 16), height: 0.5),
                        color: sepColor,
                        cornerRadius: 0
                    ))
                }
            }
            commands.append(.popClip)

        case .navigationStack(let title, let backTitle, let canPop, _, let leading, let trailing):
            for child in node.children {
                emitCommands(for: child, into: &commands)
            }
            let hidesBar = node.children.first?.wantsHideNavigationBar() == true
            let hideBack = node.children.first?.wantsHideNavBackButton() == true
            let effectiveCanPop = canPop && !hideBack
            let showBar = !hidesBar && ((title != nil && !(title?.isEmpty ?? true)) || effectiveCanPop || !leading.isEmpty || !trailing.isEmpty)
            if showBar {
                let barRect = PikiRect(x: node.frame.minX, y: node.frame.minY, width: node.frame.width, height: LayoutEngine.navBarHeight)
                if colorScheme == .light {
                    let barBg = PikiColor(r: 0.97, g: 0.97, b: 0.98, a: 0.96)
                    let sepColor = PikiColor(r: 0.84, g: 0.84, b: 0.86, a: 1)
                    commands.append(.fillRect(rect: barRect, color: barBg, cornerRadius: 0))
                    commands.append(.fillRect(
                        rect: PikiRect(x: barRect.minX, y: barRect.maxY - 0.5, width: barRect.width, height: 0.5),
                        color: sepColor,
                        cornerRadius: 0
                    ))
                }

                if effectiveCanPop, let backRect = node.navBackButtonFrame {
                    commands.append(.text(
                        rect: backRect,
                        text: "< \(backTitle ?? "Back")",
                        fontFamily: nil,
                        fontSize: 16,
                        weight: .regular,
                        italic: false,
                        color: .blue,
                        alignment: .leading,
                        lineLimit: 1
                    ))
                }

                let hasPrincipalItem = trailing.contains(where: \.isPrincipalToolbarItem)
                let hasPrincipalTitle = hasPrincipalItem || (leading + trailing).contains { item in
                    guard let t = title, !t.isEmpty else { return false }
                    return item.extractText()?.trimmingCharacters(in: .whitespacesAndNewlines) == t
                }
                if let title, !title.isEmpty, !hasPrincipalTitle {
                    let titleColor: PikiColor = colorScheme == .dark ? .white : .black
                    let titleY = device.usesVerticalBar ? (barRect.minY + 25) : (barRect.minY + 11)
                    let titleInset: Double = device.usesVerticalBar ? 16 : 80
                    commands.append(.text(
                        rect: PikiRect(x: barRect.minX + titleInset, y: titleY, width: max(0, barRect.width - titleInset * 2), height: 22),
                        text: title,
                        fontFamily: nil,
                        fontSize: 17,
                        weight: .semibold,
                        italic: false,
                        color: titleColor,
                        alignment: .center,
                        lineLimit: 1
                    ))
                }

                for item in leading + trailing {
                    emitCommands(for: item, into: &commands)
                }
            }

        case .tabView(let tabs, let selectedIndex, _):
            if !tabs.isEmpty {
                let idx = min(max(0, selectedIndex), tabs.count - 1)
                emitCommands(for: tabs[idx].content, into: &commands)

                if !node.tabItemFrames.isEmpty {
                    let barBg = colorScheme == .dark
                        ? PikiColor(r: 0.10, g: 0.10, b: 0.11, a: 0.96)
                        : PikiColor(r: 0.97, g: 0.97, b: 0.98, a: 0.96)
                    let sepColor = colorScheme == .dark
                        ? PikiColor(r: 0.22, g: 0.22, b: 0.24, a: 1)
                        : PikiColor(r: 0.84, g: 0.84, b: 0.86, a: 1)

                    if device.usesVerticalBar {
                        if let first = node.tabItemFrames.first, let last = node.tabItemFrames.last {
                            let pillRect = PikiRect(
                                x: first.minX - 2,
                                y: first.minY - 8,
                                width: first.width + 4,
                                height: (last.maxY - first.minY) + 16
                            )
                            commands.append(.fillRect(rect: pillRect, color: barBg, cornerRadius: 24))
                            commands.append(.strokeRect(rect: pillRect, color: sepColor, lineWidth: 0.5, cornerRadius: 24))
                        }
                    } else {
                        let barH = LayoutEngine.tabBarHeight
                        let barRect = PikiRect(x: node.frame.minX, y: node.frame.maxY - barH, width: node.frame.width, height: barH)
                        commands.append(.fillRect(rect: barRect, color: barBg, cornerRadius: 0))
                        commands.append(.fillRect(
                            rect: PikiRect(x: barRect.minX, y: barRect.minY, width: barRect.width, height: 0.5),
                            color: sepColor,
                            cornerRadius: 0
                        ))
                    }

                    for (i, tab) in tabs.enumerated() where i < node.tabItemFrames.count {
                        let f = node.tabItemFrames[i]
                        let isSelected = (i == idx)
                        let tint: PikiColor = isSelected ? .blue : .gray
                        if let sym = tab.systemImage, !sym.isEmpty {
                            commands.append(.image(
                                rect: PikiRect(x: f.midX - 11, y: f.minY + 6, width: 22, height: 22),
                                assetName: "sf:\(sym)",
                                base64PNG: nil,
                                contentMode: "aspectFit",
                                tintColor: tint
                            ))
                        } else if tab.imageName != nil || tab.imageBase64PNG != nil {
                            commands.append(.image(
                                rect: PikiRect(x: f.midX - 11, y: f.minY + 6, width: 22, height: 22),
                                assetName: tab.imageName,
                                base64PNG: tab.imageBase64PNG,
                                contentMode: "aspectFit",
                                tintColor: tint
                            ))
                        } else {
                            commands.append(.fillRect(
                                rect: PikiRect(x: f.midX - 9, y: f.minY + 8, width: 18, height: 18),
                                color: PikiColor(r: tint.r, g: tint.g, b: tint.b, a: isSelected ? 0.22 : 0.12),
                                cornerRadius: 5
                            ))
                        }
                        commands.append(.text(
                            rect: PikiRect(x: f.minX + 4, y: f.minY + 30, width: max(0, f.width - 8), height: 16),
                            text: tab.title,
                            fontFamily: nil,
                            fontSize: 11,
                            weight: isSelected ? .semibold : .regular,
                            italic: false,
                            color: tint,
                            alignment: .center,
                            lineLimit: 1
                        ))
                    }
                }
            }

        case .sheet(let isFullScreen, _):
            let card = node.sheetCardFrame ?? node.frame
            let isFloatingPartial = !isFullScreen && card.minX > node.frame.minX + 1.0
            if !isFullScreen {
                commands.append(.fillRect(
                    rect: node.frame,
                    color: PikiColor(r: 0, g: 0, b: 0, a: 0.48),
                    cornerRadius: 0
                ))
            }
            let sheetBg: PikiColor = node.resolvedPresentationBackground()
                ?? (colorScheme == .dark ? .secondaryBackgroundDark : .systemBackgroundLight)
            let sheetRadius = isFullScreen ? 0.0 : (isFloatingPartial ? 34.0 : 28.0)
            if !isFullScreen {
                commands.append(.shadow(
                    rect: card,
                    color: PikiColor(r: 0, g: 0, b: 0, a: 0.25),
                    radius: 18,
                    x: 0,
                    y: -4,
                    cornerRadius: sheetRadius
                ))
            }
            commands.append(.fillRect(rect: card, color: sheetBg, cornerRadius: sheetRadius))
            commands.append(.pushClip(rect: card, cornerRadius: sheetRadius))
            for child in node.children {
                emitCommands(for: child, into: &commands)
            }
            let dragInd = node.resolvedPresentationDragIndicator()
            let showGrabber = !isFullScreen && (dragInd == .visible || (dragInd == nil && (node.resolvedPresentationDetents()?.count ?? 0) > 1))
            if showGrabber {
                // iOS 26/27 sheet grabber pill (58x4pt centered 5.7pt below sheet top)
                commands.append(.fillRect(
                    rect: PikiRect(x: card.midX - 29.0, y: card.minY + 5.7, width: 58.0, height: 4.0),
                    color: PikiColor(r: 0.55, g: 0.55, b: 0.58, a: 0.5),
                    cornerRadius: 2.0
                ))
            }
            commands.append(.popClip)

        case .alert(let title, let message, let buttons, _):
            commands.append(.fillRect(
                rect: node.frame,
                color: PikiColor(r: 0, g: 0, b: 0, a: 0.38),
                cornerRadius: 0
            ))
            let card = node.sheetCardFrame ?? node.frame
            let cardBg: PikiColor = colorScheme == .dark
                ? PikiColor(r: 0.16, g: 0.16, b: 0.18, a: 0.98)
                : PikiColor(r: 0.98, g: 0.98, b: 0.99, a: 0.98)
            let textColor: PikiColor = colorScheme == .dark ? .white : .black
            let sepColor = colorScheme == .dark
                ? PikiColor(r: 0.3, g: 0.3, b: 0.32, a: 1)
                : PikiColor(r: 0.82, g: 0.82, b: 0.85, a: 1)
            commands.append(.shadow(rect: card, color: PikiColor(r: 0, g: 0, b: 0, a: 0.25), radius: 18, x: 0, y: 8, cornerRadius: 14))
            commands.append(.fillRect(rect: card, color: cardBg, cornerRadius: 14))
            commands.append(.text(
                rect: PikiRect(x: card.minX + 16, y: card.minY + 18, width: max(0, card.width - 32), height: 22),
                text: title,
                fontFamily: nil,
                fontSize: 17,
                weight: .semibold,
                italic: false,
                color: textColor,
                alignment: .center,
                lineLimit: 2
            ))
            if let message, !message.isEmpty {
                commands.append(.text(
                    rect: PikiRect(x: card.minX + 16, y: card.minY + 44, width: max(0, card.width - 32), height: 40),
                    text: message,
                    fontFamily: nil,
                    fontSize: 13,
                    weight: .regular,
                    italic: false,
                    color: textColor,
                    alignment: .center,
                    lineLimit: 4
                ))
            }
            for (i, btn) in buttons.enumerated() where i < node.alertButtonFrames.count {
                let bf = node.alertButtonFrames[i]
                commands.append(.fillRect(rect: PikiRect(x: bf.minX, y: bf.minY, width: bf.width, height: 0.5), color: sepColor, cornerRadius: 0))
                if buttons.count == 2 && i == 1 {
                    commands.append(.fillRect(rect: PikiRect(x: bf.minX, y: bf.minY, width: 0.5, height: bf.height), color: sepColor, cornerRadius: 0))
                }
                let btnColor: PikiColor = btn.role == .destructive ? .red : .blue
                commands.append(.text(
                    rect: PikiRect(x: bf.minX + 8, y: bf.minY + 12, width: max(0, bf.width - 16), height: 22),
                    text: btn.title,
                    fontFamily: nil,
                    fontSize: 16,
                    weight: btn.role == .cancel ? .semibold : .regular,
                    italic: false,
                    color: btnColor,
                    alignment: .center,
                    lineLimit: 1
                ))
            }

        case .text(let content, let font, let color, let alignment, let lineLimit):
            commands.append(.text(
                rect: node.frame,
                text: content,
                fontFamily: font.family,
                fontSize: font.size,
                weight: font.weight,
                italic: font.italic,
                color: color,
                alignment: alignment,
                lineLimit: lineLimit
            ))

        case .button(_, let style, let role, let tintColor, _, _):
            let accent: PikiColor = (role == .destructive) ? .red : (tintColor ?? .blue)
            let radius: Double = 10
            switch style {
            case .borderedProminent:
                let fill = node.isDisabled
                    ? PikiColor(r: accent.r, g: accent.g, b: accent.b, a: 0.4)
                    : accent
                commands.append(.fillRect(rect: node.frame, color: fill, cornerRadius: radius))
            case .bordered:
                let fill = colorScheme == .dark
                    ? PikiColor(r: accent.r, g: accent.g, b: accent.b, a: 0.22)
                    : PikiColor(r: accent.r, g: accent.g, b: accent.b, a: 0.12)
                commands.append(.fillRect(rect: node.frame, color: fill, cornerRadius: radius))
            case .plain, .automatic, .borderless:
                break
            }
            for child in node.children {
                emitCommands(for: child, into: &commands)
            }

        case .textField(let placeholder, let text, let isSecure, let font, let textColor, _, _):
            let isFocused = (focusedPath == node.path)
            if !node.isPlainTextField {
                let bg = colorScheme == .dark
                    ? PikiColor(r: 0.14, g: 0.14, b: 0.16, a: 1)
                    : PikiColor(r: 0.96, g: 0.96, b: 0.97, a: 1)
                let border = isFocused
                    ? PikiColor.blue
                    : (colorScheme == .dark ? PikiColor(r: 0.28, g: 0.28, b: 0.30, a: 1) : PikiColor(r: 0.80, g: 0.80, b: 0.84, a: 1))
                commands.append(.fillRect(rect: node.frame, color: bg, cornerRadius: 8))
                commands.append(.strokeRect(rect: node.frame, color: border, lineWidth: isFocused ? 2.0 : 1.0, cornerRadius: 8))
            }

            let displayText = text.isEmpty ? placeholder : (isSecure ? String(repeating: "•", count: text.count) : text)
            let displayColor = text.isEmpty
                ? (colorScheme == .dark ? PikiColor(r: 0.48, g: 0.48, b: 0.50, a: 1) : PikiColor.gray)
                : textColor
            let insetX: Double = node.isPlainTextField ? 0 : 10
            let textInsetRect: PikiRect
            if node.isMultilineTextField {
                let insetY: Double = node.isPlainTextField ? 2 : 8
                textInsetRect = PikiRect(
                    x: node.frame.minX + insetX,
                    y: node.frame.minY + insetY,
                    width: max(0, node.frame.width - insetX * 2),
                    height: max(font.size * 1.25, node.frame.height - insetY * 2)
                )
            } else {
                textInsetRect = PikiRect(
                    x: node.frame.minX + insetX,
                    y: node.frame.minY + (node.frame.height - font.size * 1.25) / 2,
                    width: max(0, node.frame.width - insetX * 2),
                    height: font.size * 1.25
                )
            }
            commands.append(.text(
                rect: textInsetRect,
                text: displayText,
                fontFamily: font.family,
                fontSize: font.size,
                weight: font.weight,
                italic: font.italic,
                color: displayColor,
                alignment: .leading,
                lineLimit: node.isMultilineTextField ? nil : 1
            ))
            if isFocused {
                let measuredW = text.isEmpty
                    ? 0
                    : rasterizer.measureText(
                        isSecure ? String(repeating: "•", count: text.count) : text,
                        fontFamily: font.family,
                        fontSize: font.size,
                        weight: font.weight,
                        maxWidth: nil
                    ).width
                let cursorX = min(textInsetRect.minX + measuredW + 1, textInsetRect.maxX - 2)
                commands.append(.fillRect(
                    rect: PikiRect(x: cursorX, y: textInsetRect.minY, width: 2, height: textInsetRect.height),
                    color: .blue,
                    cornerRadius: 1
                ))
            }

        case .toggle(let labelText, let isOn, let font, let textColor, let tintColor, _):
            let switchW: Double = 51
            let switchH: Double = 31
            let switchRect = PikiRect(
                x: node.frame.maxX - switchW,
                y: node.frame.minY + (node.frame.height - switchH) / 2,
                width: switchW,
                height: switchH
            )
            if let labelText, !labelText.isEmpty {
                let labelRect = PikiRect(
                    x: node.frame.minX,
                    y: node.frame.minY + (node.frame.height - font.size * 1.25) / 2,
                    width: max(0, node.frame.width - switchW - 12),
                    height: font.size * 1.25
                )
                commands.append(.text(
                    rect: labelRect,
                    text: labelText,
                    fontFamily: font.family,
                    fontSize: font.size,
                    weight: font.weight,
                    italic: font.italic,
                    color: textColor,
                    alignment: .leading,
                    lineLimit: 2
                ))
            } else {
                for child in node.children {
                    emitCommands(for: child, into: &commands)
                }
            }
            // iOS Pill Switch
            let trackColor: PikiColor = isOn
                ? tintColor
                : (colorScheme == .dark ? PikiColor(r: 0.25, g: 0.25, b: 0.27, a: 1) : PikiColor(r: 0.82, g: 0.82, b: 0.84, a: 1))
            commands.append(.fillRect(rect: switchRect, color: trackColor, cornerRadius: switchH / 2))
            let knobSize: Double = 27
            let knobX = isOn ? (switchRect.maxX - knobSize - 2) : (switchRect.minX + 2)
            let knobRect = PikiRect(x: knobX, y: switchRect.minY + 2, width: knobSize, height: knobSize)
            commands.append(.shadow(rect: knobRect, color: PikiColor(r: 0, g: 0, b: 0, a: 0.18), radius: 2, x: 0, y: 1, cornerRadius: knobSize / 2))
            commands.append(.fillRect(rect: knobRect, color: .white, cornerRadius: knobSize / 2))

        case .divider(let color):
            commands.append(.fillRect(rect: node.frame, color: color, cornerRadius: 0))

        case .color(let c):
            commands.append(.fillRect(rect: node.frame, color: c, cornerRadius: 0))

        case .linearGradient(let colors, let start, let end):
            commands.append(.linearGradient(
                rect: node.frame,
                colors: colors,
                startPoint: start,
                endPoint: end,
                cornerRadius: effectiveRadius
            ))

        case .shape(let kind, let fill, let stroke, let lineWidth):
            let shapeRect: PikiRect
            let radius: Double
            switch kind {
            case .rectangle:
                shapeRect = node.frame
                radius = 0
            case .roundedRectangle(let r):
                shapeRect = node.frame
                radius = r
            case .circle:
                let side = min(node.frame.width, node.frame.height)
                shapeRect = PikiRect(
                    x: node.frame.midX - side / 2,
                    y: node.frame.midY - side / 2,
                    width: side,
                    height: side
                )
                radius = side / 2
            case .capsule:
                shapeRect = node.frame
                radius = min(node.frame.width, node.frame.height) / 2
            }
            if let fill {
                commands.append(.fillRect(rect: shapeRect, color: fill, cornerRadius: radius))
            }
            if let stroke, lineWidth > 0 {
                commands.append(.strokeRect(rect: shapeRect, color: stroke, lineWidth: lineWidth, cornerRadius: radius))
            }

        case .image(let name, let systemName, let base64PNG, _, let contentMode, let tintColor):
            if let base64PNG {
                commands.append(.image(
                    rect: node.frame,
                    assetName: nil,
                    base64PNG: base64PNG,
                    contentMode: contentMode,
                    tintColor: tintColor
                ))
            } else if let name {
                commands.append(.image(
                    rect: node.frame,
                    assetName: name,
                    base64PNG: nil,
                    contentMode: contentMode,
                    tintColor: tintColor
                ))
            } else if let systemName {
                let tint = tintColor ?? (colorScheme == .dark ? .white : .black)
                commands.append(.image(
                    rect: node.frame,
                    assetName: "sf:\(systemName)",
                    base64PNG: nil,
                    contentMode: contentMode,
                    tintColor: tint
                ))
            }
        }

        if needsClip {
            commands.append(.popClip)
        }

        if let borderColor = node.borderColor, node.borderWidth > 0 {
            commands.append(.strokeRect(
                rect: node.frame,
                color: borderColor,
                lineWidth: node.borderWidth,
                cornerRadius: effectiveRadius
            ))
        }

        if pushedOpacity {
            commands.append(.popOpacity)
        }
    }

    private func resolveCornerRadius(for node: RenderNode) -> Double {
        if let clip = node.clipShape {
            switch clip {
            case .rectangle: return 0
            case .roundedRectangle(let r): return r
            case .circle: return min(node.frame.width, node.frame.height) / 2
            case .capsule: return min(node.frame.width, node.frame.height) / 2
            }
        }
        return node.cornerRadius ?? 0
    }

    private func emitDeviceChrome(into commands: inout [DrawCommand]) {
        let fg: PikiColor = colorScheme == .dark ? .white : .black
        let isOffline = PikiDeviceStateStore.shared.isOffline
        let isLandscape = device.width > device.height
        let showDynamicIslandBar = device.hasDynamicIsland && !isLandscape

        if device.usesVerticalBar {
            // Apple iOS 27 iPhone Duo vertical bar: status items sit at the top of the 84pt trailing bar.
            let barW = LayoutEngine.verticalBarWidth
            let barX = device.width - barW
            commands.append(.text(
                rect: PikiRect(x: barX + 4, y: 14, width: barW - 8, height: 20),
                text: "9:41",
                fontFamily: nil,
                fontSize: 15.0,
                weight: .semibold,
                italic: false,
                color: fg,
                alignment: .center,
                lineLimit: 1
            ))
            let rowBottomY = 50.0
            let clusterW = 58.0
            let clusterX = barX + (barW - clusterW) * 0.5
            let barHeights: [Double] = [4.0, 5.5, 7.5, 9.5]
            for i in 0..<4 {
                let bh = barHeights[i]
                commands.append(.fillRect(
                    rect: PikiRect(x: clusterX + Double(i) * 3.8, y: rowBottomY - bh, width: 2.5, height: bh),
                    color: fg,
                    cornerRadius: 1.2
                ))
            }
            commands.append(.image(
                rect: PikiRect(x: clusterX + 18.0, y: rowBottomY - 10.0, width: 13.5, height: 10.0),
                assetName: "piki:statusbar-wifi",
                base64PNG: nil,
                contentMode: "aspectFit",
                tintColor: fg
            ))
            let batX = clusterX + 35.5
            commands.append(.fillRect(
                rect: PikiRect(x: batX, y: rowBottomY - 9.5, width: 19.0, height: 9.5),
                color: fg,
                cornerRadius: 3.0
            ))
            commands.append(.fillRect(
                rect: PikiRect(x: batX + 19.6, y: rowBottomY - 6.5, width: 1.6, height: 3.6),
                color: PikiColor(r: fg.r, g: fg.g, b: fg.b, a: 0.90),
                cornerRadius: 0.8
            ))
        } else if showDynamicIslandBar {
            // Dynamic Island iPhones (iPhone 16 393×852 @top=59, iPhone 16/17/18 Pro 402×874 @top=62, Pro Max 440×956):
            // Scale vertical baseline from safeArea.top and center left/right clusters inside their Dynamic Island ears.
            let earWidth = max(90.0, (device.width - 126.0) / 2.0)
            let iconBottomY = device.safeArea.top - 23.33
            let statusY = iconBottomY - 16.67

            commands.append(.text(
                rect: PikiRect(
                    x: 6.33,
                    y: statusY,
                    width: earWidth - 4.0,
                    height: 21.0
                ),
                text: "9:41",
                fontFamily: nil,
                fontSize: 17.0,
                weight: .semibold,
                italic: false,
                color: fg,
                alignment: .center,
                lineLimit: 1
            ))

            let clusterW: Double = 78.67
            let rightInset = max(18.0, (earWidth - clusterW) * 0.5 + 5.5)
            let rightEdge = device.width - rightInset

            let batBodyW: Double = 25.0
            let batH: Double = 13.0
            let batX = rightEdge - batBodyW - 2.67
            let batY = iconBottomY - batH + 0.67
            commands.append(.fillRect(
                rect: PikiRect(x: batX, y: batY, width: batBodyW, height: batH),
                color: fg,
                cornerRadius: 4.33
            ))
            commands.append(.fillRect(
                rect: PikiRect(x: batX + batBodyW + 0.67, y: batY + 4.0, width: 2.0, height: 5.0),
                color: PikiColor(r: fg.r, g: fg.g, b: fg.b, a: 0.90),
                cornerRadius: 1.0
            ))

            let wifiW: Double = 18.33
            let wifiH: Double = 13.33
            let wifiX = batX - 7.0 - wifiW
            if isOffline {
                commands.append(.text(
                    rect: PikiRect(x: wifiX - 28, y: statusY, width: 44, height: 18),
                    text: "OFF",
                    fontFamily: nil,
                    fontSize: 10,
                    weight: .bold,
                    italic: false,
                    color: .orange,
                    alignment: .trailing,
                    lineLimit: 1
                ))
            } else {
                let barHeights: [Double] = [6.33, 8.33, 10.67, 13.0]
                let sigStartX = wifiX - 6.33 - 19.33
                for i in 0..<4 {
                    let barH = barHeights[i]
                    let barX = sigStartX + Double(i) * 5.333
                    commands.append(.fillRect(
                        rect: PikiRect(x: barX, y: iconBottomY - barH, width: 3.33, height: barH),
                        color: fg,
                        cornerRadius: 1.67
                    ))
                }
                commands.append(.image(
                    rect: PikiRect(x: wifiX, y: iconBottomY - wifiH + 0.33, width: wifiW, height: wifiH),
                    assetName: "piki:statusbar-wifi",
                    base64PNG: nil,
                    contentMode: "aspectFit",
                    tintColor: fg
                ))
            }
        } else if !device.hasDynamicIsland && device.width < 500 && !isLandscape {
            // Classic compact non-Dynamic-Island iPhone (e.g. iPhone SE 375×667 @2x, safeArea.top = 20):
            // Left: 4 signal bars + "Carrier" + Wi-Fi; Center: "9:41 AM"; Right: 100% solid battery pill.
            let iconBottomY = 15.0
            if !isOffline {
                let barHeights: [Double] = [4.0, 6.0, 8.5, 10.5]
                for i in 0..<4 {
                    let barH = barHeights[i]
                    commands.append(.fillRect(
                        rect: PikiRect(x: 6.5 + Double(i) * 4.5, y: iconBottomY - barH, width: 3.0, height: barH),
                        color: fg,
                        cornerRadius: 1.2
                    ))
                }
                commands.append(.text(
                    rect: PikiRect(x: 27.0, y: 3.0, width: 42.0, height: 14.0),
                    text: "Carrier",
                    fontFamily: nil,
                    fontSize: 12.0,
                    weight: .regular,
                    italic: false,
                    color: fg,
                    alignment: .leading,
                    lineLimit: 1
                ))
                commands.append(.image(
                    rect: PikiRect(x: 70.0, y: 4.0, width: 15.5, height: 11.0),
                    assetName: "piki:statusbar-wifi",
                    base64PNG: nil,
                    contentMode: "aspectFit",
                    tintColor: fg
                ))
            }
            commands.append(.text(
                rect: PikiRect(x: (device.width - 80.0) * 0.5, y: 3.0, width: 80.0, height: 14.0),
                text: "9:41 AM",
                fontFamily: nil,
                fontSize: 12.0,
                weight: .semibold,
                italic: false,
                color: fg,
                alignment: .center,
                lineLimit: 1
            ))
            let batX = device.width - 30.5
            commands.append(.fillRect(
                rect: PikiRect(x: batX, y: 4.0, width: 22.0, height: 11.5),
                color: fg,
                cornerRadius: 3.5
            ))
            commands.append(.fillRect(
                rect: PikiRect(x: batX + 23.0, y: 7.0, width: 2.0, height: 5.0),
                color: PikiColor(r: fg.r, g: fg.g, b: fg.b, a: 0.90),
                cornerRadius: 1.0
            ))
        } else {
            // iPad / iPhone Duo Inside Portrait / Landscape phone compact top bar
            let statusY = 4.0
            let leftInset = (device.hasDynamicIsland && isLandscape) ? max(24.0, device.safeArea.leading + 8.0) : 20.0
            let rightInset = (device.hasDynamicIsland && isLandscape) ? max(24.0, device.safeArea.trailing + 8.0) : 24.0
            commands.append(.text(
                rect: PikiRect(x: leftInset, y: statusY, width: 64.0, height: 18.0),
                text: "9:41",
                fontFamily: nil,
                fontSize: 14.0,
                weight: .semibold,
                italic: false,
                color: fg,
                alignment: .leading,
                lineLimit: 1
            ))
            let rightEdge = device.width - rightInset
            let iconBottomY = statusY + 14.0
            let batBodyW: Double = 24.0
            let batH: Double = 12.0
            let batX = rightEdge - batBodyW - 2.67
            let batY = iconBottomY - batH
            commands.append(.fillRect(
                rect: PikiRect(x: batX, y: batY, width: batBodyW, height: batH),
                color: fg,
                cornerRadius: 3.8
            ))
            commands.append(.fillRect(
                rect: PikiRect(x: batX + batBodyW + 0.67, y: batY + 3.5, width: 2.0, height: 5.0),
                color: PikiColor(r: fg.r, g: fg.g, b: fg.b, a: 0.90),
                cornerRadius: 1.0
            ))
            let wifiW: Double = 17.0
            let wifiH: Double = 12.4
            let wifiX = batX - 6.5 - wifiW
            if !isOffline {
                let barHeights: [Double] = [5.5, 7.5, 9.5, 11.5]
                let sigStartX = wifiX - 6.0 - 18.0
                for i in 0..<4 {
                    let barH = barHeights[i]
                    commands.append(.fillRect(
                        rect: PikiRect(x: sigStartX + Double(i) * 5.0, y: iconBottomY - barH, width: 3.0, height: barH),
                        color: fg,
                        cornerRadius: 1.5
                    ))
                }
                commands.append(.image(
                    rect: PikiRect(x: wifiX, y: iconBottomY - wifiH, width: wifiW, height: wifiH),
                    assetName: "piki:statusbar-wifi",
                    base64PNG: nil,
                    contentMode: "aspectFit",
                    tintColor: fg
                ))
            }
        }

        // Home Indicator pill (subtle resting opacity matching iOS 26/27)
        if device.safeArea.bottom > 0 {
            let pillW: Double = device.width >= 600 ? 200 : 134
            let pillH: Double = 5
            let pillAlpha: Double = colorScheme == .dark ? 0.20 : 0.25
            commands.append(.fillRect(
                rect: PikiRect(x: (device.width - pillW) / 2, y: device.height - 13, width: pillW, height: pillH),
                color: PikiColor(r: fg.r, g: fg.g, b: fg.b, a: pillAlpha),
                cornerRadius: pillH / 2
            ))
        }
    }

    private static func sfSymbolGlyph(_ name: String) -> String {
        switch name {
        case "plus", "plus.circle", "plus.circle.fill": return "+"
        case "minus", "minus.circle": return "-"
        case "xmark", "xmark.circle", "xmark.circle.fill": return "×"
        case "checkmark", "checkmark.circle", "checkmark.circle.fill": return "✓"
        case "chevron.left": return "<"
        case "chevron.right": return ">"
        case "gear", "gearshape", "gearshape.fill": return "⚙"
        case "magnifyingglass": return "⌕"
        case "heart", "heart.fill": return "♥"
        case "star", "star.fill": return "★"
        case "trash", "trash.fill": return "⌫"
        default:
            return String(name.prefix(1)).uppercased()
        }
    }

    // MARK: - Lifecycle Reconciliation

    private func reconcileLifecycles(context: RenderContext) {
        let newActive = context.activePaths

        // 1. Disappear: paths that were previously active and are now gone
        let disappeared = appearedPaths.subtracting(newActive)
        for path in disappeared {
            appearedPaths.remove(path)
            if let onDisappear = disappearCallbacks.removeValue(forKey: path) {
                onDisappear()
            }
            if let existing = activeTasks.removeValue(forKey: path) {
                existing.task.cancel()
            }
            onChangePreviousValues.removeValue(forKey: path)
        }

        // Update disappear callbacks for currently active paths
        for (path, cb) in context.onDisappearHandlers {
            disappearCallbacks[path] = cb
        }

        // 2. Appear: newly active paths
        let newlyAppeared = newActive.subtracting(appearedPaths)
        for path in newlyAppeared {
            appearedPaths.insert(path)
            if let onAppear = context.onAppearHandlers[path] {
                onAppear()
            }
        }

        // 3. Tasks: launch new or changed-id tasks
        for (path, spec) in context.taskHandlers {
            if let existing = activeTasks[path] {
                if existing.idKey == spec.idKey {
                    continue
                }
                existing.task.cancel()
            }
            let action = spec.action
            let task = Task { [weak self] in
                await action()
                self?.markDirty()
            }
            activeTasks[path] = (idKey: spec.idKey, task: task)
        }

        // 4. onChange: compare against previous recorded value
        for (path, record) in context.onChangeRecords {
            if let prev = onChangePreviousValues[path] {
                if !record.equalCheck(prev) {
                    onChangePreviousValues[path] = record.rawValue
                    record.fire(prev, record.rawValue)
                }
            } else {
                onChangePreviousValues[path] = record.rawValue
                if record.initial {
                    record.fire(record.rawValue, record.rawValue)
                }
            }
        }
    }

    /// Offscreen snapshot rasterizer backing `SwiftUI.ImageRenderer`.
    public static func renderSnapshotRGBA(
        proposedWidth: Double?,
        proposedHeight: Double?,
        scale: Double,
        isOpaque: Bool,
        colorScheme: ColorSchemeMode = .dark,
        rootBuilder: @escaping () -> RenderNode
    ) -> (pixels: [UInt8], width: Int, height: Int) {
        let probeHost = ViewHost(
            appName: "ImageRenderer",
            device: DeviceProfile(
                id: "offscreen",
                name: "Offscreen",
                width: max(1, proposedWidth ?? 402),
                height: max(1, proposedHeight ?? 874),
                scale: max(1.0, scale),
                safeArea: .zero,
                cornerRadius: 0,
                hasDynamicIsland: false
            ),
            colorScheme: colorScheme,
            includeDeviceChrome: false,
            syncDeviceStore: false,
            rootBuilder: rootBuilder
        )
        let ctx = RenderContext(
            stateStore: probeHost.stateStore,
            host: probeHost,
            device: probeHost.device,
            colorScheme: colorScheme
        )
        let rootNode = RenderContext.$current.withValue(ctx) {
            rootBuilder()
        }

        let engine = LayoutEngine(
            rasterizer: probeHost.rasterizer,
            scrollOffsetProvider: { _ in .zero },
            scrollOffsetClamper: { _, offset, _, _ in offset }
        )
        let measured = engine.measure(
            rootNode,
            proposed: ProposedViewSize(width: proposedWidth, height: proposedHeight)
        )
        let finalW = max(1.0, (proposedWidth ?? (measured.width > 0 ? measured.width : 100)).rounded(.up))
        let finalH = max(1.0, (proposedHeight ?? (measured.height > 0 ? measured.height : 100)).rounded(.up))
        probeHost.device = DeviceProfile(
            id: "offscreen",
            name: "Offscreen",
            width: finalW,
            height: finalH,
            scale: max(1.0, scale),
            safeArea: .zero,
            cornerRadius: 0,
            hasDynamicIsland: false
        )
        probeHost.render()
        guard let dl = probeHost.currentDisplayList else {
            return ([], 0, 0)
        }
        let bg: PikiColor? = isOpaque
            ? (colorScheme == .dark ? .black : .white)
            : .clear
        return probeHost.rasterizer.renderRGBA(displayList: dl, scaleOverride: max(1.0, scale), backgroundOverride: bg)
    }
}
