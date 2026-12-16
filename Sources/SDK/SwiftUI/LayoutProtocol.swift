import Foundation
import PikiProtocol
import PikiRuntime
#if canImport(CoreGraphics)
import CoreGraphics
#elseif PIKI_SDK_BUILD
import CoreGraphics
#else
import PikiCoreGraphics
#endif

// MARK: - ProposedViewSize

public struct ProposedViewSize: Equatable, Hashable, Sendable {
    public var width: CGFloat?
    public var height: CGFloat?

    public static let zero = ProposedViewSize(width: 0, height: 0)
    public static let infinity = ProposedViewSize(width: .infinity, height: .infinity)
    public static let unspecified = ProposedViewSize(width: nil, height: nil)

    public init(width: CGFloat?, height: CGFloat?) {
        self.width = width
        self.height = height
    }

    public init(_ size: CGSize) {
        self.width = size.width
        self.height = size.height
    }

    public func replacingUnspecifiedDimensions(by size: CGSize = CGSize(width: 10, height: 10)) -> CGSize {
        CGSize(width: width ?? size.width, height: height ?? size.height)
    }
}

// MARK: - ViewSpacing & ViewDimensions

public struct ViewSpacing: Equatable, Sendable {
    public static let zero = ViewSpacing()
    public init() {}

    public func distance(to next: ViewSpacing, along axis: Axis) -> CGFloat {
        8
    }

    public mutating func formUnion(_ other: ViewSpacing, edges: Edge.Set = .all) {}
}

public struct ViewDimensions {
    public let width: CGFloat
    public let height: CGFloat

    public init(width: CGFloat, height: CGFloat) {
        self.width = width
        self.height = height
    }

    public subscript(guide: HorizontalAlignment) -> CGFloat {
        switch guide.piki {
        case .leading: return 0
        case .center: return width / 2
        case .trailing: return width
        }
    }

    public subscript(guide: VerticalAlignment) -> CGFloat {
        switch guide.piki {
        case .top: return 0
        case .center: return height / 2
        case .bottom: return height
        }
    }
}

// MARK: - LayoutValueKey, LayoutSubview, LayoutSubviews

public protocol LayoutValueKey {
    associatedtype Value
    static var defaultValue: Self.Value { get }
}

public struct LayoutSubview: Equatable {
    public let id: Int
    public let priority: Double
    public let spacing: ViewSpacing
    private let measureFn: (ProposedViewSize) -> CGSize
    private let placeFn: (CGPoint, UnitPoint, ProposedViewSize) -> Void

    init(
        id: Int,
        priority: Double = 0,
        spacing: ViewSpacing = ViewSpacing(),
        measure: @escaping (ProposedViewSize) -> CGSize = { $0.replacingUnspecifiedDimensions(by: CGSize(width: 44, height: 44)) },
        place: @escaping (CGPoint, UnitPoint, ProposedViewSize) -> Void = { _, _, _ in }
    ) {
        self.id = id
        self.priority = priority
        self.spacing = spacing
        self.measureFn = measure
        self.placeFn = place
    }

    public func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
        measureFn(proposal)
    }

    public func dimensions(in proposal: ProposedViewSize) -> ViewDimensions {
        let sz = sizeThatFits(proposal)
        return ViewDimensions(width: sz.width, height: sz.height)
    }

    public func place(at position: CGPoint, anchor: UnitPoint = .topLeading, proposal: ProposedViewSize) {
        placeFn(position, anchor, proposal)
    }

    public subscript<K: LayoutValueKey>(key: K.Type) -> K.Value {
        K.defaultValue
    }

    public static func == (lhs: LayoutSubview, rhs: LayoutSubview) -> Bool {
        lhs.id == rhs.id
    }
}

public struct LayoutSubviews: RandomAccessCollection, Equatable {
    public typealias Element = LayoutSubview
    public typealias Index = Int

    private var storage: [LayoutSubview]

    public init(_ subviews: [LayoutSubview] = []) {
        self.storage = subviews
    }

    public var startIndex: Int { storage.startIndex }
    public var endIndex: Int { storage.endIndex }

    public subscript(position: Int) -> LayoutSubview {
        storage[position]
    }

    public subscript(bounds: Range<Int>) -> LayoutSubviews {
        LayoutSubviews(Array(storage[bounds]))
    }

    public var layoutDirection: LayoutDirection { .leftToRight }
}

// MARK: - Layout Protocol & AnyLayout

public protocol Layout {
    associatedtype Cache = Void
    typealias Subviews = LayoutSubviews

    static var layoutProperties: LayoutProperties { get }
    func makeCache(subviews: Self.Subviews) -> Self.Cache
    func updateCache(_ cache: inout Self.Cache, subviews: Self.Subviews)
    func sizeThatFits(proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache) -> CGSize
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Self.Subviews, cache: inout Self.Cache)
}

public struct LayoutProperties: Sendable {
    public var stackOrientation: Axis?
    public init(stackOrientation: Axis? = nil) {
        self.stackOrientation = stackOrientation
    }
}

public extension Layout {
    static var layoutProperties: LayoutProperties { LayoutProperties() }

    func makeCache(subviews: Self.Subviews) -> Void where Cache == Void { () }

    func updateCache(_ cache: inout Self.Cache, subviews: Self.Subviews) {
        cache = makeCache(subviews: subviews)
    }

    func callAsFunction<V: View>(@ViewBuilder _ content: () -> V) -> _LayoutContainerView<Self, V> {
        _LayoutContainerView(layout: self, content: content())
    }
}

public struct _LayoutContainerView<L: Layout, Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let layout: L
    public let content: Content

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let child = pikiRenderView(content, context: context, path: "\(path)/0")
        let children: [RenderNode]
        if case .group = child.kind, child.hasNoWrapperEffects {
            children = child.flattenedChildren()
        } else {
            children = [child]
        }
        let layoutValue = self.layout
        let childCount = children.count

        let measureClosure: (
            PikiCustomLayoutProposal,
            @escaping (Int, PikiCustomLayoutProposal) -> PikiSize
        ) -> PikiSize = { proposal, measureChild in
            let subviews = LayoutSubviews((0..<childCount).map { i in
                LayoutSubview(
                    id: i,
                    measure: { subProp in
                        let res = measureChild(i, PikiCustomLayoutProposal(
                            width: subProp.width.map(Double.init),
                            height: subProp.height.map(Double.init)
                        ))
                        return CGSize(width: res.width, height: res.height)
                    }
                )
            })
            var cache = layoutValue.makeCache(subviews: subviews)
            let swiftProp = ProposedViewSize(
                width: proposal.width.map { CGFloat($0) },
                height: proposal.height.map { CGFloat($0) }
            )
            let sz = layoutValue.sizeThatFits(proposal: swiftProp, subviews: subviews, cache: &cache)
            return PikiSize(width: Double(sz.width), height: Double(sz.height))
        }

        let placeClosure: (
            PikiRect,
            PikiCustomLayoutProposal,
            @escaping (Int, PikiCustomLayoutProposal) -> PikiSize,
            @escaping (Int, PikiPoint, PikiPoint, PikiCustomLayoutProposal) -> Void
        ) -> Void = { bounds, proposal, measureChild, placeChild in
            let subviews = LayoutSubviews((0..<childCount).map { i in
                LayoutSubview(
                    id: i,
                    measure: { subProp in
                        let res = measureChild(i, PikiCustomLayoutProposal(
                            width: subProp.width.map(Double.init),
                            height: subProp.height.map(Double.init)
                        ))
                        return CGSize(width: res.width, height: res.height)
                    },
                    place: { pt, anchor, subProp in
                        placeChild(
                            i,
                            PikiPoint(x: Double(pt.x), y: Double(pt.y)),
                            PikiPoint(x: Double(anchor.x), y: Double(anchor.y)),
                            PikiCustomLayoutProposal(
                                width: subProp.width.map(Double.init),
                                height: subProp.height.map(Double.init)
                            )
                        )
                    }
                )
            })
            var cache = layoutValue.makeCache(subviews: subviews)
            let cgBounds = CGRect(x: bounds.x, y: bounds.y, width: bounds.width, height: bounds.height)
            let swiftProp = ProposedViewSize(
                width: proposal.width.map { CGFloat($0) },
                height: proposal.height.map { CGFloat($0) }
            )
            layoutValue.placeSubviews(in: cgBounds, proposal: swiftProp, subviews: subviews, cache: &cache)
        }

        return RenderNode(
            path: path,
            kind: .customLayout(measure: measureClosure, place: placeClosure),
            children: children
        )
    }
}

public struct AnyLayout: Layout {
    public struct Cache {
        var box: Any
    }

    private let _makeCache: (LayoutSubviews) -> Cache
    private let _sizeThatFits: (ProposedViewSize, LayoutSubviews, inout Cache) -> CGSize
    private let _placeSubviews: (CGRect, ProposedViewSize, LayoutSubviews, inout Cache) -> Void

    public init<L: Layout>(_ layout: L) {
        self._makeCache = { subviews in Cache(box: layout.makeCache(subviews: subviews)) }
        self._sizeThatFits = { proposal, subviews, cache in
            var typed = cache.box as! L.Cache
            let result = layout.sizeThatFits(proposal: proposal, subviews: subviews, cache: &typed)
            cache.box = typed
            return result
        }
        self._placeSubviews = { bounds, proposal, subviews, cache in
            var typed = cache.box as! L.Cache
            layout.placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &typed)
            cache.box = typed
        }
    }

    public func makeCache(subviews: LayoutSubviews) -> Cache {
        _makeCache(subviews)
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout Cache) -> CGSize {
        _sizeThatFits(proposal, subviews, &cache)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: LayoutSubviews, cache: inout Cache) {
        _placeSubviews(bounds, proposal, subviews, &cache)
    }
}

// MARK: - ViewThatFits

public struct ViewThatFits<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let axes: Axis.Set
    public let content: Content

    public init(in axes: Axis.Set = [.horizontal, .vertical], @ViewBuilder content: () -> Content) {
        self.axes = axes
        self.content = content()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let built = pikiRenderView(content, context: context, path: "\(path)/candidates")
        let candidates: [RenderNode]
        if case .group = built.kind {
            candidates = built.flattenedChildren()
        } else {
            candidates = [built]
        }
        guard candidates.count > 1 else {
            return candidates.first ?? built
        }
        var pikiAxes: PikiAxisSet = []
        if axes.contains(.horizontal) { pikiAxes.insert(.horizontal) }
        if axes.contains(.vertical) { pikiAxes.insert(.vertical) }
        return RenderNode(path: path, kind: .viewThatFits(axes: pikiAxes), children: candidates)
    }
}

// MARK: - Subview & SubviewsCollection (for Group(subviews:))

public struct Subview: View, Identifiable, _PikiRenderable {
    public typealias Body = Never
    public let id: AnyHashable
    public let containerValues: ContainerValues
    private let node: RenderNode

    init(id: AnyHashable, node: RenderNode, containerValues: ContainerValues = ContainerValues()) {
        self.id = id
        self.node = node
        self.containerValues = containerValues
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        node
    }
}

public struct SubviewsCollection: View, RandomAccessCollection, _PikiRenderable {
    public typealias Body = Never
    public typealias Element = Subview
    public typealias Index = Int

    private let items: [Subview]

    public init(_ items: [Subview] = []) {
        self.items = items
    }

    public var startIndex: Int { items.startIndex }
    public var endIndex: Int { items.endIndex }

    public subscript(position: Int) -> Subview {
        items[position]
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(path: path, kind: .group, children: items.enumerated().map { idx, item in
            item._pikiRender(context: context, path: "\(path)/\(idx)")
        })
    }
}

// MARK: - HorizontalEdge, VerticalEdge, SafeAreaRegions

public enum HorizontalEdge: Int8, CaseIterable, Hashable, Sendable {
    case leading
    case trailing

    public struct Set: OptionSet, Hashable, Sendable {
        public let rawValue: Int8
        public init(rawValue: Int8) { self.rawValue = rawValue }
        public static let leading = Set(rawValue: 1 << 0)
        public static let trailing = Set(rawValue: 1 << 1)
        public static let all: Set = [.leading, .trailing]
    }
}

public enum VerticalEdge: Int8, CaseIterable, Hashable, Sendable {
    case top
    case bottom

    public struct Set: OptionSet, Hashable, Sendable {
        public let rawValue: Int8
        public init(rawValue: Int8) { self.rawValue = rawValue }
        public static let top = Set(rawValue: 1 << 0)
        public static let bottom = Set(rawValue: 1 << 1)
        public static let all: Set = [.top, .bottom]
    }
}

public struct SafeAreaRegions: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let container = SafeAreaRegions(rawValue: 1 << 0)
    public static let keyboard = SafeAreaRegions(rawValue: 1 << 1)
    public static let all: SafeAreaRegions = [.container, .keyboard]
}

// MARK: - CoordinateSpace & CoordinateSpaceProtocol & CoordinateSpaceConverter

public enum CoordinateSpace: Hashable {
    case global
    case local
    case named(AnyHashable)

    public var isGlobal: Bool {
        if case .global = self { return true }
        return false
    }

    public var isLocal: Bool {
        if case .local = self { return true }
        return false
    }
}

public protocol CoordinateSpaceProtocol {
    var coordinateSpace: CoordinateSpace { get }
}

public struct GlobalCoordinateSpace: CoordinateSpaceProtocol, Hashable, Sendable {
    public init() {}
    public var coordinateSpace: CoordinateSpace { .global }
}

public struct LocalCoordinateSpace: CoordinateSpaceProtocol, Hashable, Sendable {
    public init() {}
    public var coordinateSpace: CoordinateSpace { .local }
}

public struct NamedCoordinateSpace: CoordinateSpaceProtocol, Hashable {
    public let name: AnyHashable
    public init(_ name: AnyHashable) { self.name = name }
    public var coordinateSpace: CoordinateSpace { .named(name) }
}

public extension CoordinateSpaceProtocol where Self == GlobalCoordinateSpace {
    static var global: GlobalCoordinateSpace { GlobalCoordinateSpace() }
}

public extension CoordinateSpaceProtocol where Self == LocalCoordinateSpace {
    static var local: LocalCoordinateSpace { LocalCoordinateSpace() }
}

public extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    static func named<T: Hashable>(_ name: T) -> NamedCoordinateSpace {
        NamedCoordinateSpace(AnyHashable(name))
    }
}

public struct CoordinateSpaceConverter {
    public init() {}

    public func convert(point: CGPoint, from source: some CoordinateSpaceProtocol, to destination: some CoordinateSpaceProtocol) -> CGPoint {
        point
    }

    public func convert(rect: CGRect, from source: some CoordinateSpaceProtocol, to destination: some CoordinateSpaceProtocol) -> CGRect {
        rect
    }

    public func convert(size: CGSize, from source: some CoordinateSpaceProtocol, to destination: some CoordinateSpaceProtocol) -> CGSize {
        size
    }

    public func convert(globalPoint: CGPoint, to coordinateSpace: some CoordinateSpaceProtocol) -> CGPoint {
        globalPoint
    }

    public func convert(localPoint: CGPoint, to coordinateSpace: some CoordinateSpaceProtocol) -> CGPoint {
        localPoint
    }
}

// MARK: - ContainerValues

public protocol ContainerValueKey {
    associatedtype Value
    static var defaultValue: Self.Value { get }
}

public struct ContainerValues {
    private var storage: [ObjectIdentifier: Any] = [:]

    public init() {}

    public subscript<K: ContainerValueKey>(key: K.Type) -> K.Value {
        get { (storage[ObjectIdentifier(key)] as? K.Value) ?? K.defaultValue }
        set { storage[ObjectIdentifier(key)] = newValue }
    }
}

// MARK: - PreferenceKey

public protocol PreferenceKey {
    associatedtype Value
    static var defaultValue: Self.Value { get }
    static func reduce(value: inout Self.Value, nextValue: () -> Self.Value)
}

public extension PreferenceKey where Value: ExpressibleByNilLiteral {
    static var defaultValue: Value { nil }
}

// MARK: - Geometry, Preference & Margin Modifiers

public extension View {
    func onGeometryChange<T: Equatable>(
        for type: T.Type,
        of transform: @escaping (GeometryProxy) -> T,
        action: @escaping (_ newValue: T) -> Void
    ) -> some View {
        onGeometryChange(for: type, of: transform) { _, newValue in
            action(newValue)
        }
    }

    func onGeometryChange<T: Equatable>(
        for type: T.Type,
        of transform: @escaping (GeometryProxy) -> T,
        action: @escaping (_ oldValue: T, _ newValue: T) -> Void
    ) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let child = renderChild()
            let key = "\(path)/geoChange"
            weak let host = context.host
            child.onGeometryChange.append((key: key, callback: { frame, device in
                let safeInsets = EdgeInsets(
                    top: CGFloat(device.safeArea.top),
                    leading: CGFloat(device.safeArea.leading),
                    bottom: CGFloat(device.safeArea.bottom),
                    trailing: CGFloat(device.safeArea.trailing)
                )
                let proxy = GeometryProxy(
                    size: CGSize(width: CGFloat(frame.width), height: CGFloat(frame.height)),
                    safeAreaInsets: safeInsets,
                    globalOrigin: CGPoint(x: CGFloat(frame.minX), y: CGFloat(frame.minY))
                )
                let newValue = transform(proxy)
                if let host {
                    host.checkGeometryChange(key: key, newValue: newValue, action: action)
                } else {
                    action(newValue, newValue)
                }
            }))
            return child
        }
    }

    func preference<K: PreferenceKey>(key: K.Type = K.self, value: K.Value) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let child = renderChild()
            let keyID = ObjectIdentifier(K.self)
            var current = (context.preferences[keyID] as? K.Value) ?? K.defaultValue
            K.reduce(value: &current) { value }
            context.preferences[keyID] = current
            return child
        }
    }

    func onPreferenceChange<K: PreferenceKey>(
        _ key: K.Type = K.self,
        perform action: @escaping (K.Value) -> Void
    ) -> some View where K.Value: Equatable {
        _PikiModifierView(content: self) { context, path, renderChild in
            let keyID = ObjectIdentifier(K.self)
            let outerPrev = context.preferences.removeValue(forKey: keyID)
            let child = renderChild()
            let val = (context.preferences[keyID] as? K.Value) ?? K.defaultValue
            // Propagate reduced preference upward to any ancestor listener as well.
            if let outerVal = outerPrev as? K.Value {
                var merged = outerVal
                K.reduce(value: &merged) { val }
                context.preferences[keyID] = merged
            }
            context.registerOnChange(
                path: "\(path)/pref:\(keyID)",
                value: val,
                initial: val != K.defaultValue
            ) { _, newValue in
                action(newValue)
            }
            return child
        }
    }

    func backgroundPreferenceValue<K: PreferenceKey, V: View>(
        _ key: K.Type = K.self,
        @ViewBuilder _ transform: @escaping (K.Value) -> V
    ) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let primary = renderChild()
            let val = (context.environment.values[ObjectIdentifier(K.self)] as? K.Value) ?? K.defaultValue
            let bgNode = pikiRenderView(transform(val), context: context, path: "\(path)/bgPref")
            return RenderNode(path: path, kind: .background(alignment: .center, backgroundNode: bgNode), children: [primary])
        }
    }

    func overlayPreferenceValue<K: PreferenceKey, V: View>(
        _ key: K.Type = K.self,
        @ViewBuilder _ transform: @escaping (K.Value) -> V
    ) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let primary = renderChild()
            let val = (context.environment.values[ObjectIdentifier(K.self)] as? K.Value) ?? K.defaultValue
            let ovNode = pikiRenderView(transform(val), context: context, path: "\(path)/ovPref")
            return RenderNode(path: path, kind: .overlay(alignment: .center, overlayNode: ovNode), children: [primary])
        }
    }

    func coordinateSpace<T: Hashable>(name: T) -> some View { self }
    func coordinateSpace(_ name: NamedCoordinateSpace) -> some View { self }

    func safeAreaPadding(_ edges: Edge.Set = .all, _ length: CGFloat? = nil) -> some View {
        padding(edges, length)
    }

    func safeAreaPadding(_ insets: EdgeInsets) -> some View {
        padding(insets)
    }

    func safeAreaPadding(_ length: CGFloat) -> some View {
        padding(.all, length)
    }

    func safeAreaInset<V: View>(
        edge: VerticalEdge,
        alignment: HorizontalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> V
    ) -> some View {
        let insetView = content()
        let pikiEdge: PikiSafeAreaInsetEdge = edge == .top ? .top : .bottom
        let pikiAlign: PikiAlignment = {
            switch (edge, alignment.piki) {
            case (.top, .leading): return .topLeading
            case (.top, .trailing): return .topTrailing
            case (.top, .center): return .top
            case (.bottom, .leading): return .bottomLeading
            case (.bottom, .trailing): return .bottomTrailing
            case (.bottom, .center): return .bottom
            }
        }()
        return _PikiModifierView(content: self) { context, path, renderChild in
            let primary = renderChild()
            let insetNode = pikiRenderView(insetView, context: context, path: "\(path)/safeInset")
            return RenderNode(
                path: path,
                kind: .safeAreaInset(
                    edge: pikiEdge,
                    alignment: pikiAlign,
                    spacing: spacing.map(Double.init),
                    insetNode: insetNode
                ),
                children: [primary]
            )
        }
    }

    func safeAreaInset<V: View>(
        edge: HorizontalEdge,
        alignment: VerticalAlignment = .center,
        spacing: CGFloat? = nil,
        @ViewBuilder content: () -> V
    ) -> some View {
        let insetView = content()
        let pikiEdge: PikiSafeAreaInsetEdge = edge == .leading ? .leading : .trailing
        let pikiAlign: PikiAlignment = {
            switch (edge, alignment.piki) {
            case (.leading, .top): return .topLeading
            case (.leading, .bottom): return .bottomLeading
            case (.leading, .center): return .leading
            case (.trailing, .top): return .topTrailing
            case (.trailing, .bottom): return .bottomTrailing
            case (.trailing, .center): return .trailing
            }
        }()
        return _PikiModifierView(content: self) { context, path, renderChild in
            let primary = renderChild()
            let insetNode = pikiRenderView(insetView, context: context, path: "\(path)/safeInset")
            return RenderNode(
                path: path,
                kind: .safeAreaInset(
                    edge: pikiEdge,
                    alignment: pikiAlign,
                    spacing: spacing.map(Double.init),
                    insetNode: insetNode
                ),
                children: [primary]
            )
        }
    }

    func contentMargins(_ edges: Edge.Set = .all, _ length: CGFloat?, for placement: ContentMarginPlacement = .automatic) -> some View {
        guard let length else { return AnyView(self) }
        let d = Double(length)
        let insets = PikiEdgeInsets(
            top: edges.contains(.top) ? d : 0,
            leading: edges.contains(.leading) ? d : 0,
            bottom: edges.contains(.bottom) ? d : 0,
            trailing: edges.contains(.trailing) ? d : 0
        )
        return AnyView(_PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            Self.attachContentMargins(insets, to: child)
            return child
        })
    }

    func contentMargins(_ edges: Edge.Set = .all, _ insets: EdgeInsets, for placement: ContentMarginPlacement = .automatic) -> some View {
        let resolved = PikiEdgeInsets(
            top: edges.contains(.top) ? Double(insets.top) : 0,
            leading: edges.contains(.leading) ? Double(insets.leading) : 0,
            bottom: edges.contains(.bottom) ? Double(insets.bottom) : 0,
            trailing: edges.contains(.trailing) ? Double(insets.trailing) : 0
        )
        return _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            Self.attachContentMargins(resolved, to: child)
            return child
        }
    }

    func contentMargins(_ length: CGFloat, for placement: ContentMarginPlacement = .automatic) -> some View {
        contentMargins(.all, length, for: placement)
    }

    private static func attachContentMargins(_ insets: PikiEdgeInsets, to node: RenderNode) {
        if case .scrollView = node.kind {
            node.scrollContentMargins = PikiEdgeInsets(
                top: node.scrollContentMargins.top + insets.top,
                leading: node.scrollContentMargins.leading + insets.leading,
                bottom: node.scrollContentMargins.bottom + insets.bottom,
                trailing: node.scrollContentMargins.trailing + insets.trailing
            )
            return
        }
        if case .group = node.kind, node.children.count == 1 {
            attachContentMargins(insets, to: node.children[0])
        }
    }

    func scrollEdgeEffectHidden(_ hidden: Bool = true, for edges: Edge.Set = .all) -> some View {
        self
    }

    func containerValue<V>(_ keyPath: WritableKeyPath<ContainerValues, V>, _ value: V) -> some View {
        self
    }
}
