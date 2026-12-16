import Foundation
import PikiProtocol
import PikiRuntime

// MARK: - VStack / HStack / ZStack / LazyVStack / LazyHStack

public struct VStack<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let alignment: HorizontalAlignment
    public let spacing: CGFloat?
    public let content: Content

    public init(
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let child = pikiRenderView(content, context: context, path: "\(path)/0")
        let children: [RenderNode]
        if case .group = child.kind, child.hasNoWrapperEffects {
            children = child.children
        } else {
            children = [child]
        }
        return RenderNode(
            path: path,
            kind: .vstack(alignment: alignment.piki, spacing: spacing.map(Double.init)),
            children: children
        )
    }
}

public struct HStack<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let alignment: VerticalAlignment
    public let spacing: CGFloat?
    public let content: Content

    public init(
        alignment: VerticalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let child = pikiRenderView(content, context: context, path: "\(path)/0")
        let children: [RenderNode]
        if case .group = child.kind, child.hasNoWrapperEffects {
            children = child.children
        } else {
            children = [child]
        }
        return RenderNode(
            path: path,
            kind: .hstack(alignment: alignment.piki, spacing: spacing.map(Double.init)),
            children: children
        )
    }
}

public struct ZStack<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let alignment: Alignment
    public let content: Content

    public init(
        alignment: Alignment = .center,
        @ViewBuilder content: () -> Content
    ) {
        self.alignment = alignment
        self.content = content()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let child = pikiRenderView(content, context: context, path: "\(path)/0")
        let children: [RenderNode]
        if case .group = child.kind, child.hasNoWrapperEffects {
            children = child.children
        } else {
            children = [child]
        }
        return RenderNode(
            path: path,
            kind: .zstack(alignment: alignment.piki),
            children: children
        )
    }
}

public struct LazyVStack<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let alignment: HorizontalAlignment
    public let spacing: CGFloat?
    public let content: Content

    public init(
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        VStack(alignment: alignment, spacing: spacing, content: { content })._pikiRender(context: context, path: path)
    }
}

public struct LazyHStack<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let alignment: VerticalAlignment
    public let spacing: CGFloat?
    public let content: Content

    public init(
        alignment: VerticalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        HStack(alignment: alignment, spacing: spacing, content: { content })._pikiRender(context: context, path: path)
    }
}

// MARK: - ScrollView & ScrollViewReader

public struct ScrollView<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let axes: Axis.Set
    public let showsIndicators: Bool
    public let content: Content

    public init(
        _ axes: Axis.Set = .vertical,
        showsIndicators: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.axes = axes
        self.showsIndicators = showsIndicators
        self.content = content()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let child = pikiRenderView(content, context: context, path: "\(path)/0")
        return RenderNode(
            path: path,
            kind: .scrollView(axes: axes.pikiAxes, showsIndicators: showsIndicators, defaultAnchorBottom: false),
            children: [child]
        )
    }
}

public struct ScrollViewProxy: Sendable {
    public func scrollTo<ID: Hashable>(_ id: ID, anchor: UnitPoint? = nil) {}
}

public struct ScrollViewReader<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let content: (ScrollViewProxy) -> Content

    public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> Content) {
        self.content = content
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        pikiRenderView(content(ScrollViewProxy()), context: context, path: "\(path)/0")
    }
}

// MARK: - List & Section

public struct List<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public init<Data: RandomAccessCollection, RowContent: View>(
        _ data: Data,
        @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent
    ) where Data.Element: Identifiable, Content == ForEach<Data, Data.Element.ID, RowContent> {
        self.content = ForEach(data, content: rowContent)
    }

    public init<Data: RandomAccessCollection, ID: Hashable, RowContent: View>(
        _ data: Data,
        id: KeyPath<Data.Element, ID>,
        @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent
    ) where Content == ForEach<Data, ID, RowContent> {
        self.content = ForEach(data, id: id, content: rowContent)
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let child = pikiRenderView(content, context: context, path: "\(path)/0")
        let children: [RenderNode]
        if case .group = child.kind, child.hasNoWrapperEffects {
            children = child.children
        } else {
            children = [child]
        }
        return RenderNode(path: path, kind: .list, children: children)
    }
}

public struct Section<Parent: View, Content: View, Footer: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let header: Parent
    public let content: Content
    public let footer: Footer

    public init(@ViewBuilder content: () -> Content) where Parent == EmptyView, Footer == EmptyView {
        self.header = EmptyView()
        self.content = content()
        self.footer = EmptyView()
    }

    public init(
        @ViewBuilder content: () -> Content,
        @ViewBuilder header: () -> Parent
    ) where Footer == EmptyView {
        self.header = header()
        self.content = content()
        self.footer = EmptyView()
    }

    public init(
        _ headerTitle: String,
        @ViewBuilder content: () -> Content
    ) where Parent == Text, Footer == EmptyView {
        self.header = Text(headerTitle).font(.footnote).foregroundColor(.secondary)
        self.content = content()
        self.footer = EmptyView()
    }

    public init(
        @ViewBuilder content: () -> Content,
        @ViewBuilder header: () -> Parent,
        @ViewBuilder footer: () -> Footer
    ) {
        self.header = header()
        self.content = content()
        self.footer = footer()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        var nodes: [RenderNode] = []
        let h = pikiRenderView(header, context: context, path: "\(path)/header")
        if case .empty = h.kind {} else { nodes.append(h) }
        nodes.append(pikiRenderView(content, context: context, path: "\(path)/content"))
        let f = pikiRenderView(footer, context: context, path: "\(path)/footer")
        if case .empty = f.kind {} else { nodes.append(f) }
        return RenderNode(path: path, kind: .vstack(alignment: .leading, spacing: 6), children: nodes)
    }
}

// MARK: - NavigationPath, NavigationStack & NavigationLink

public struct NavigationPath: Equatable {
    var elements: [AnyHashable] = []

    public init() {}

    public init<S: Sequence>(_ elements: S) where S.Element: Hashable {
        self.elements = elements.map { AnyHashable($0) }
    }

    public var count: Int { elements.count }
    public var isEmpty: Bool { elements.isEmpty }

    public mutating func append<V: Hashable>(_ value: V) {
        elements.append(AnyHashable(value))
    }

    public mutating func removeLast(_ k: Int = 1) {
        guard k > 0 else { return }
        elements.removeLast(min(k, elements.count))
    }
}

public struct NavigationStack<Data, Root: View>: View, _PikiRenderable {
    public typealias Body = Never
    private let pathBinding: Binding<NavigationPath>?
    private let root: Root

    public init(@ViewBuilder root: () -> Root) where Data == NavigationPath {
        self.pathBinding = nil
        self.root = root()
    }

    public init(path: Binding<NavigationPath>, @ViewBuilder root: () -> Root) where Data == NavigationPath {
        self.pathBinding = path
        self.root = root()
    }

    public init<Element: Hashable>(path: Binding<[Element]>, @ViewBuilder root: () -> Root) where Data == [Element] {
        self.pathBinding = Binding<NavigationPath>(
            get: { NavigationPath(path.wrappedValue) },
            set: { newPath in
                path.wrappedValue = newPath.elements.compactMap { $0.base as? Element }
            }
        )
        self.root = root()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let prevStackPath = context.activeNavStackPath
        let prevDestinations = context.activeNavDestinations
        context.activeNavStackPath = path
        defer {
            context.activeNavStackPath = prevStackPath
            context.activeNavDestinations = prevDestinations
        }

        // Always render root first so .navigationDestination(for:) modifiers register on context
        let rootNode = pikiRenderView(root, context: context, path: "\(path)/root")
        let rootTitle = rootNode.findNavigationTitle()

        let activeNode: RenderNode
        let canPop: Bool
        let onPop: (() -> Void)?
        let backTitle: String?

        if let pathBinding, !pathBinding.wrappedValue.isEmpty, let topElement = pathBinding.wrappedValue.elements.last {
            let key = ObjectIdentifier(type(of: topElement.base))
            if let builder = context.activeNavDestinations[key] {
                activeNode = builder(topElement.base)
            } else {
                activeNode = rootNode
            }
            canPop = true
            backTitle = rootTitle ?? "Back"
            onPop = {
                var p = pathBinding.wrappedValue
                p.removeLast()
                pathBinding.wrappedValue = p
            }
        } else if let host = context.host, !host.navEntries(for: path).isEmpty {
            let entries = host.navEntries(for: path)
            let top = entries.last!
            activeNode = top.builder()
            canPop = true
            backTitle = entries.count >= 2 ? (entries[entries.count - 2].title ?? "Back") : (rootTitle ?? "Back")
            onPop = { [weak host] in
                host?.popNav(stackPath: path)
            }
        } else {
            activeNode = rootNode
            canPop = false
            backTitle = nil
            onPop = nil
        }

        let activeTitle = activeNode.findNavigationTitle()
        let toolbar = activeNode.collectToolbarItems()
        let navNode = RenderNode(
            path: path,
            kind: .navigationStack(
                title: activeTitle,
                backTitle: backTitle,
                canPop: canPop,
                onPop: onPop,
                leadingItems: toolbar.leading,
                trailingItems: toolbar.trailing
            ),
            children: [activeNode]
        )
        if rootNode.wantsHideTabBar() || activeNode.wantsHideTabBar() {
            navNode.hideTabBar = true
        }
        return navNode
    }
}

public struct NavigationLink<Label: View, Destination: View>: View, _PikiRenderable {
    public typealias Body = Never
    private let labelText: String?
    private let label: Label
    private let destinationBuilder: (() -> Destination)?
    private let value: AnyHashable?

    public init(
        @ViewBuilder destination: @escaping () -> Destination,
        @ViewBuilder label: () -> Label
    ) {
        self.labelText = nil
        self.label = label()
        self.destinationBuilder = destination
        self.value = nil
    }

    public init(
        _ title: String,
        @ViewBuilder destination: @escaping () -> Destination
    ) where Label == Text {
        self.labelText = title
        self.label = Text(title)
        self.destinationBuilder = destination
        self.value = nil
    }

    public init<P: Hashable>(
        value: P?,
        @ViewBuilder label: () -> Label
    ) where Destination == Never {
        self.labelText = nil
        self.label = label()
        self.destinationBuilder = nil
        self.value = value.map { AnyHashable($0) }
    }

    public init<P: Hashable>(
        _ title: String,
        value: P?
    ) where Label == Text, Destination == Never {
        self.labelText = title
        self.label = Text(title)
        self.destinationBuilder = nil
        self.value = value.map { AnyHashable($0) }
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let navPath = context.activeNavStackPath ?? "root"
        let host = context.host
        let destinations = context.activeNavDestinations
        let destBuilder = self.destinationBuilder
        let pushedValue = self.value

        let savedColor = context.inheritedForegroundColor
        context.inheritedForegroundColor = savedColor ?? context.inheritedTintColor ?? .blue
        let labelNode = pikiRenderView(label, context: context, path: "\(path)/label")
        context.inheritedForegroundColor = savedColor

        let action: () -> Void = { [weak host] in
            guard let host else { return }
            if let destBuilder {
                let entry = PikiNavEntry(id: "\(path)/dest", title: labelText) {
                    guard let ctx = RenderContext.current else {
                        return RenderNode(path: "\(path)/dest", kind: .empty)
                    }
                    return pikiRenderView(destBuilder(), context: ctx, path: "\(path)/dest")
                }
                host.pushNav(stackPath: navPath, entry: entry)
            } else if let pushedValue {
                let key = ObjectIdentifier(type(of: pushedValue.base))
                if let builder = destinations[key] {
                    let entry = PikiNavEntry(id: "\(path)/dest", title: labelText) {
                        builder(pushedValue.base)
                    }
                    host.pushNav(stackPath: navPath, entry: entry)
                }
            }
        }

        return RenderNode(
            path: path,
            kind: .button(
                labelText: labelText,
                style: .plain,
                role: nil,
                tintColor: context.inheritedTintColor,
                foregroundColor: savedColor,
                action: action
            ),
            children: [labelNode]
        )
    }
}

// MARK: - Tab & TabView

public struct Tab<Value: Hashable, Content: View, TabLabel: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let value: Value?
    private let content: Content
    private let label: TabLabel

    public init(
        value: Value,
        @ViewBuilder content: () -> Content,
        @ViewBuilder label: () -> TabLabel
    ) {
        self.value = value
        self.content = content()
        self.label = label()
    }

    public init(
        _ title: String,
        systemImage: String,
        value: Value,
        @ViewBuilder content: () -> Content
    ) where TabLabel == Label<Text, Image> {
        self.value = value
        self.content = content()
        self.label = Label(title, systemImage: systemImage)
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let child = pikiRenderView(content, context: context, path: "\(path)/tabContent")
        let labelNode = pikiRenderView(label, context: context, path: "\(path)/tabLabel")
        let imageInfo = labelNode.extractImageInfo()
        child.tabItemTitle = labelNode.tabItemTitle ?? labelNode.extractText()
        child.tabItemSystemImage = labelNode.tabItemSystemImage ?? imageInfo?.systemName
        child.tabItemImageName = labelNode.tabItemImageName ?? imageInfo?.assetName
        child.tabItemImageBase64PNG = labelNode.tabItemImageBase64PNG ?? imageInfo?.base64PNG
        if let value {
            child.tabTag = AnyHashable(value)
        }
        return child
    }
}

public struct TabView<SelectionValue: Hashable, Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    private let selection: Binding<SelectionValue>?
    private let content: Content

    public init(@ViewBuilder content: () -> Content) where SelectionValue == Int {
        self.selection = nil
        self.content = content()
    }

    public init(selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        self.selection = selection
        self.content = content()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let built = pikiRenderView(content, context: context, path: "\(path)/content")
        let tabNodes: [RenderNode]
        if case .group = built.kind {
            tabNodes = built.flattenedChildren()
        } else if case .empty = built.kind {
            tabNodes = []
        } else {
            tabNodes = [built]
        }

        let storeKey = "\(path):tabSelection"
        let currentIndex: Int
        if let selection {
            let target = AnyHashable(selection.wrappedValue)
            if let matchIdx = tabNodes.firstIndex(where: { $0.tabTag == target }) {
                currentIndex = matchIdx
            } else if let intVal = selection.wrappedValue as? Int {
                currentIndex = min(max(0, intVal), max(0, tabNodes.count - 1))
            } else {
                currentIndex = 0
            }
        } else {
            currentIndex = context.stateStore.readOrInit(key: storeKey) { 0 }
        }

        let descriptors: [PikiTabDescriptor] = tabNodes.enumerated().map { (i, node) in
            PikiTabDescriptor(
                index: i,
                title: node.tabItemTitle ?? "Tab \(i + 1)",
                systemImage: node.tabItemSystemImage,
                imageName: node.tabItemImageName,
                imageBase64PNG: node.tabItemImageBase64PNG,
                tag: node.tabTag,
                content: node
            )
        }

        let store = context.stateStore
        let selectionBinding = self.selection
        let onSelect: (Int) -> Void = { newIdx in
            if let selectionBinding {
                if newIdx < descriptors.count, let tag = descriptors[newIdx].tag?.base as? SelectionValue {
                    selectionBinding.wrappedValue = tag
                } else if let intVal = newIdx as? SelectionValue {
                    selectionBinding.wrappedValue = intVal
                }
            } else {
                store.set(key: storeKey, value: newIdx)
            }
        }

        return RenderNode(
            path: path,
            kind: .tabView(tabs: descriptors, selectedIndex: currentIndex, onSelect: onSelect)
        )
    }
}

// MARK: - GeometryReader & GeometryProxy

public struct GeometryProxy: Sendable {
    public let size: CGSize
    public let safeAreaInsets: EdgeInsets
    private let globalOrigin: CGPoint

    public init(size: CGSize, safeAreaInsets: EdgeInsets = EdgeInsets(), globalOrigin: CGPoint? = nil) {
        self.size = size
        self.safeAreaInsets = safeAreaInsets
        self.globalOrigin = globalOrigin ?? CGPoint(x: 0, y: 0)
    }

    public func frame(in coordinateSpace: CoordinateSpace) -> CGRect {
        switch coordinateSpace {
        case .local:
            return CGRect(origin: CGPoint(x: 0, y: 0), size: size)
        case .global, .named:
            return CGRect(origin: globalOrigin, size: size)
        }
    }

    @_disfavoredOverload
    public func frame<C: CoordinateSpaceProtocol>(in coordinateSpace: C) -> CGRect {
        frame(in: coordinateSpace.coordinateSpace)
    }
}

public struct GeometryReader<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let content: (GeometryProxy) -> Content

    public init(@ViewBuilder content: @escaping (GeometryProxy) -> Content) {
        self.content = content
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let safeInsets = EdgeInsets(
            top: CGFloat(context.device.safeArea.top),
            leading: CGFloat(context.device.safeArea.leading),
            bottom: CGFloat(context.device.safeArea.bottom),
            trailing: CGFloat(context.device.safeArea.trailing)
        )
        let contentBuilder = self.content
        return RenderNode(
            path: path,
            kind: .geometryReader { size in
                let proxy = GeometryProxy(
                    size: CGSize(width: CGFloat(size.width), height: CGFloat(size.height)),
                    safeAreaInsets: safeInsets
                )
                guard let ctx = RenderContext.current else {
                    return RenderNode(path: "\(path)/geo", kind: .empty)
                }
                return pikiRenderView(contentBuilder(proxy), context: ctx, path: "\(path)/geo")
            }
        )
    }
}

// MARK: - Toolbar

public enum ToolbarItemPlacement: Hashable, Sendable {
    case automatic
    case principal
    case navigation
    case primaryAction
    case confirmationAction
    case cancellationAction
    case destructiveAction
    case navigationBarLeading
    case navigationBarTrailing
    case topBarLeading
    case topBarTrailing
    case bottomBar
    case keyboard

    var isLeading: Bool {
        switch self {
        case .navigation, .cancellationAction, .navigationBarLeading, .topBarLeading:
            return true
        default:
            return false
        }
    }
}

public protocol ToolbarContent {
    associatedtype Body: ToolbarContent
    @ToolbarContentBuilder var body: Self.Body { get }
    func _pikiCollectToolbar(context: RenderContext, path: String) -> (leading: [RenderNode], trailing: [RenderNode])
}

extension Never: ToolbarContent {
    public func _pikiCollectToolbar(context: RenderContext, path: String) -> (leading: [RenderNode], trailing: [RenderNode]) {
        ([], [])
    }
}

public extension ToolbarContent {
    func _pikiCollectToolbar(context: RenderContext, path: String) -> (leading: [RenderNode], trailing: [RenderNode]) {
        body._pikiCollectToolbar(context: context, path: path)
    }

    func sharedBackgroundVisibility(_ visibility: Visibility) -> some ToolbarContent {
        self
    }
}

public struct ToolbarItem<ID, Content: View>: ToolbarContent {
    public typealias Body = Never
    public let placement: ToolbarItemPlacement
    public let content: Content

    public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) where ID == Void {
        self.placement = placement
        self.content = content()
    }

    public init(id: ID, placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
        self.placement = placement
        self.content = content()
    }

    public var body: Never { fatalError() }

    public func _pikiCollectToolbar(context: RenderContext, path: String) -> (leading: [RenderNode], trailing: [RenderNode]) {
        let node = pikiRenderView(content, context: context, path: path)
        if placement == .principal {
            node.isPrincipalToolbarItem = true
            return ([], [node])
        } else if placement.isLeading {
            return ([node], [])
        } else {
            return ([], [node])
        }
    }
}

public struct _TupleToolbarContent: ToolbarContent {
    public typealias Body = Never
    let items: [any ToolbarContent]

    public var body: Never { fatalError() }

    public func _pikiCollectToolbar(context: RenderContext, path: String) -> (leading: [RenderNode], trailing: [RenderNode]) {
        var leading: [RenderNode] = []
        var trailing: [RenderNode] = []
        for (i, item) in items.enumerated() {
            let sub = item._pikiCollectToolbar(context: context, path: "\(path)/tb\(i)")
            leading.append(contentsOf: sub.leading)
            trailing.append(contentsOf: sub.trailing)
        }
        return (leading, trailing)
    }
}

public struct _EmptyToolbarContent: ToolbarContent {
    public typealias Body = Never
    public var body: Never { fatalError() }
    public func _pikiCollectToolbar(context: RenderContext, path: String) -> (leading: [RenderNode], trailing: [RenderNode]) {
        ([], [])
    }
}

public struct _OptionalToolbarContent<Wrapped: ToolbarContent>: ToolbarContent {
    public typealias Body = Never
    let wrapped: Wrapped?
    public var body: Never { fatalError() }
    public func _pikiCollectToolbar(context: RenderContext, path: String) -> (leading: [RenderNode], trailing: [RenderNode]) {
        wrapped?._pikiCollectToolbar(context: context, path: path) ?? ([], [])
    }
}

public struct _ConditionalToolbarContent<TrueContent: ToolbarContent, FalseContent: ToolbarContent>: ToolbarContent {
    public typealias Body = Never
    enum Storage {
        case first(TrueContent)
        case second(FalseContent)
    }
    let storage: Storage
    public var body: Never { fatalError() }
    public func _pikiCollectToolbar(context: RenderContext, path: String) -> (leading: [RenderNode], trailing: [RenderNode]) {
        switch storage {
        case .first(let c): return c._pikiCollectToolbar(context: context, path: path)
        case .second(let c): return c._pikiCollectToolbar(context: context, path: path)
        }
    }
}

// MARK: - PinnedScrollableViews, GridItem, LazyVGrid, LazyHGrid, EquatableView & ForEach.onMove

public struct PinnedScrollableViews: OptionSet, Sendable, Hashable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let sectionHeaders = PinnedScrollableViews(rawValue: 1 << 0)
    public static let sectionFooters = PinnedScrollableViews(rawValue: 1 << 1)
}

public struct GridItem: Sendable {
    public enum Size: Sendable {
        case fixed(CGFloat)
        case flexible(minimum: CGFloat = 10, maximum: CGFloat = .infinity)
        case adaptive(minimum: CGFloat, maximum: CGFloat = .infinity)
    }

    public var size: Size
    public var spacing: CGFloat?
    public var alignment: Alignment?

    public init(_ size: Size = .flexible(), spacing: CGFloat? = nil, alignment: Alignment? = nil) {
        self.size = size
        self.spacing = spacing
        self.alignment = alignment
    }
}

public struct LazyVGrid<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let columns: [GridItem]
    public let alignment: HorizontalAlignment
    public let spacing: CGFloat?
    public let content: Content

    public init(
        columns: [GridItem],
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        pinnedViews: PinnedScrollableViews = [],
        @ViewBuilder content: () -> Content
    ) {
        _ = pinnedViews
        self.columns = columns
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let built = pikiRenderView(content, context: context, path: "\(path)/content")
        let pikiCols: [PikiGridColumn] = columns.map { item in
            let sz: PikiGridItemSize
            switch item.size {
            case .fixed(let w):
                sz = .fixed(Double(w))
            case .flexible(let minW, let maxW):
                sz = .flexible(minimum: Double(minW), maximum: maxW.isFinite ? Double(maxW) : .infinity)
            case .adaptive(let minW, let maxW):
                sz = .adaptive(minimum: Double(minW), maximum: maxW.isFinite ? Double(maxW) : .infinity)
            }
            return PikiGridColumn(size: sz, spacing: item.spacing.map(Double.init))
        }
        return RenderNode(
            path: path,
            kind: .lazyVGrid(columns: pikiCols, alignment: alignment.piki, spacing: Double(spacing ?? 8)),
            children: built.flattenedChildren()
        )
    }
}

public struct LazyHGrid<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let rows: [GridItem]
    public let alignment: VerticalAlignment
    public let spacing: CGFloat?
    public let content: Content

    public init(
        rows: [GridItem],
        alignment: VerticalAlignment = .center,
        spacing: CGFloat? = nil,
        pinnedViews: PinnedScrollableViews = [],
        @ViewBuilder content: () -> Content
    ) {
        _ = pinnedViews
        self.rows = rows
        self.alignment = alignment
        self.spacing = spacing
        self.content = content()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let built = pikiRenderView(content, context: context, path: "\(path)/content")
        return RenderNode(
            path: path,
            kind: .hstack(alignment: alignment.piki, spacing: Double(spacing ?? 8)),
            children: built.flattenedChildren()
        )
    }
}

public extension ForEach {
    func onMove(perform action: ((IndexSet, Int) -> Void)?) -> some View {
        self
    }

    func onDelete(perform action: ((IndexSet) -> Void)?) -> some View {
        self
    }
}

public struct EquatableView<Content: Equatable & View>: View, _PikiRenderable {
    public typealias Body = Never
    public var content: Content

    public init(content: Content) {
        self.content = content
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        pikiRenderView(content, context: context, path: path)
    }
}

@resultBuilder
public struct ToolbarContentBuilder {
    public static func buildExpression<C: ToolbarContent>(_ expression: C) -> C {
        expression
    }

    public static func buildBlock() -> _EmptyToolbarContent {
        _EmptyToolbarContent()
    }

    public static func buildBlock<C: ToolbarContent>(_ content: C) -> C {
        content
    }

    public static func buildBlock<each C: ToolbarContent>(_ content: repeat each C) -> _TupleToolbarContent {
        var list: [any ToolbarContent] = []
        func append<T: ToolbarContent>(_ item: T) { list.append(item) }
        repeat append(each content)
        return _TupleToolbarContent(items: list)
    }

    public static func buildOptional<C: ToolbarContent>(_ component: C?) -> _OptionalToolbarContent<C> {
        _OptionalToolbarContent(wrapped: component)
    }

    public static func buildEither<T: ToolbarContent, F: ToolbarContent>(first component: T) -> _ConditionalToolbarContent<T, F> {
        _ConditionalToolbarContent(storage: .first(component))
    }

    public static func buildEither<T: ToolbarContent, F: ToolbarContent>(second component: F) -> _ConditionalToolbarContent<T, F> {
        _ConditionalToolbarContent(storage: .second(component))
    }

    public static func buildLimitedAvailability<C: ToolbarContent>(_ component: C) -> C {
        component
    }
}
