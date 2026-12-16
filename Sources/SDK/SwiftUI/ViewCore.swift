@_exported import Foundation
#if !canImport(Darwin) && PIKI_SDK_BUILD
@_exported import PikiLinuxFoundation
#endif
import PikiProtocol
import PikiRuntime
#if canImport(CoreGraphics)
@_exported import CoreGraphics
#elseif PIKI_SDK_BUILD
@_exported import CoreGraphics
#else
@_exported import PikiCoreGraphics
#endif

// MARK: - View Protocol & Rendering Bridge

public protocol View {
    associatedtype Body: View
    @ViewBuilder var body: Self.Body { get }
}

extension Never: View {
    public var body: Never {
        fatalError("Never has no body")
    }
}

/// Internal protocol implemented by primitive views and modifiers in SwiftUI
/// to emit `PikiRuntime.RenderNode` trees directly.
protocol _PikiRenderable {
    func _pikiRender(context: RenderContext, path: String) -> RenderNode
}

/// Renders any `View` into a `RenderNode` at the given structural path.
public func pikiRenderView<V: View>(_ view: V, context: RenderContext, path: String) -> RenderNode {
    if let primitive = view as? _PikiRenderable {
        return primitive._pikiRender(context: context, path: path)
    }
    if let rep = view as? any UIViewRepresentable {
        return rep._pikiRenderRepresentable(context: context, path: path)
    }
    if let shape = view as? any Shape {
        return RenderNode(
            path: path,
            kind: .shape(
                shape._pikiShapeKind,
                fill: context.effectiveForegroundColor(),
                stroke: nil,
                lineWidth: 0
            )
        )
    }
    if let rep = view as? any UIViewRepresentable {
        return _pikiRenderUIViewRepresentable(rep, context: context, path: path)
    }
    if let rep = view as? any UIViewControllerRepresentable {
        return _pikiRenderUIViewControllerRepresentable(rep, context: context, path: path)
    }
    if V.Body.self == Never.self {
        return RenderNode(path: path, kind: .empty)
    }
    context.activePaths.insert(path)
    context.installProperties(of: view, at: path)
    let body = view.body
    let rendered = pikiRenderView(body, context: context, path: "\(path)/body")
    if rendered.viewTypeName == nil, let name = _pikiCleanViewTypeName(V.self) {
        rendered.viewTypeName = name
    }
    return rendered
}

private func _pikiCleanViewTypeName<V>(_ type: V.Type) -> String? {
    let raw = String(describing: type)
    // Strip generic parameter lists (e.g. "CardView<Text>" -> "CardView")
    let base: String
    if let lt = raw.firstIndex(of: "<") {
        base = String(raw[..<lt])
    } else {
        base = raw
    }
    // Strip module qualifiers if present
    let short = base.split(separator: ".").last.map(String.init) ?? base
    if short.isEmpty || short.hasPrefix("_") || short.hasPrefix("(") {
        return nil
    }
    switch short {
    case "ModifiedContent", "TupleView", "Optional", "Group", "AnyView", "EmptyView",
         "ForEach", "EquatableView", "SubscriptionView", "Label", "Button", "Text",
         "Image", "VStack", "HStack", "ZStack", "LazyVStack", "LazyHStack", "LazyVGrid",
         "LazyHGrid", "ScrollView", "List", "Form", "Section", "NavigationStack",
         "NavigationLink", "TabView", "Tab", "GeometryReader", "ViewThatFits",
         "Spacer", "Divider", "Color", "LinearGradient", "Circle", "Capsule",
         "Rectangle", "RoundedRectangle", "UnevenRoundedRectangle", "TextField",
         "SecureField", "TextEditor", "Toggle", "Picker", "ProgressView",
         "AsyncImage", "ShareLink", "Menu", "ButtonStyleConfiguration":
        return nil
    default:
        return short
    }
}

private func _pikiRenderUIViewRepresentable(_ rep: any UIViewRepresentable, context: RenderContext, path: String) -> RenderNode {
    func open<R: UIViewRepresentable>(_ r: R) -> RenderNode {
        let coordKey = "\(path):coord"
        let viewKey = "\(path):uiview"
        let coord = context.stateStore.readOrInit(key: coordKey) { r.makeCoordinator() }
        let env = EnvironmentValues(storage: context.environment, context: context)
        let repCtx = UIViewRepresentableContext<R>(coordinator: coord, environment: env)
        let uiView = context.stateStore.readOrInit(key: viewKey) { r.makeUIView(context: repCtx) }
        r.updateUIView(uiView, context: repCtx)
        return RenderNode(path: path, kind: .color(.clear))
    }
    return open(rep)
}

private func _pikiRenderUIViewControllerRepresentable(_ rep: any UIViewControllerRepresentable, context: RenderContext, path: String) -> RenderNode {
    func open<R: UIViewControllerRepresentable>(_ r: R) -> RenderNode {
        let coordKey = "\(path):coord"
        let vcKey = "\(path):uivc"
        let coord = context.stateStore.readOrInit(key: coordKey) { r.makeCoordinator() }
        let env = EnvironmentValues(storage: context.environment, context: context)
        let repCtx = UIViewControllerRepresentableContext<R>(coordinator: coord, environment: env)
        let vc = context.stateStore.readOrInit(key: vcKey) { r.makeUIViewController(context: repCtx) }
        r.updateUIViewController(vc, context: repCtx)
        return RenderNode(path: path, kind: .color(.clear))
    }
    return open(rep)
}

/// Convenience helper to mount any SwiftUI `View` directly inside a `ViewHost` (ideal for tests & embedding).
public func pikiMakeViewHost<V: View>(
    appName: String = "App",
    device: DeviceProfile = .iPhone16Pro,
    colorScheme: ColorSchemeMode = .light,
    includeDeviceChrome: Bool = true,
    syncDeviceStore: Bool = false,
    stateStore: StateStore = StateStore(),
    @ViewBuilder content: @escaping () -> V
) -> ViewHost {
    ViewHost(
        appName: appName,
        device: device,
        colorScheme: colorScheme,
        includeDeviceChrome: includeDeviceChrome,
        syncDeviceStore: syncDeviceStore,
        stateStore: stateStore,
        rootBuilder: {
            guard let ctx = RenderContext.current else {
                return RenderNode(path: "root", kind: .empty)
            }
            return pikiRenderView(content(), context: ctx, path: "root")
        }
    )
}

// MARK: - Core Composite Views

public struct EmptyView: View, _PikiRenderable, Sendable {
    public typealias Body = Never
    public init() {}
    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(path: path, kind: .empty)
    }
}

public struct AnyView: View, _PikiRenderable {
    public typealias Body = Never
    private let renderFn: (RenderContext, String) -> RenderNode

    public init<V: View>(_ view: V) {
        self.renderFn = { context, path in
            pikiRenderView(view, context: context, path: path)
        }
    }

    public init<V: View>(erasing view: V) {
        self.init(view)
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        renderFn(context, path)
    }
}

public struct _ConditionalContent<TrueContent: View, FalseContent: View>: View, _PikiRenderable {
    public typealias Body = Never

    enum Storage {
        case trueContent(TrueContent)
        case falseContent(FalseContent)
    }

    let storage: Storage

    init(trueContent: TrueContent) {
        self.storage = .trueContent(trueContent)
    }

    init(falseContent: FalseContent) {
        self.storage = .falseContent(falseContent)
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        switch storage {
        case .trueContent(let view):
            return pikiRenderView(view, context: context, path: "\(path)/true")
        case .falseContent(let view):
            return pikiRenderView(view, context: context, path: "\(path)/false")
        }
    }
}

extension Optional: View where Wrapped: View {
    public typealias Body = Never
    public var body: Never { fatalError() }
}

extension Optional: _PikiRenderable where Wrapped: View {
    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        switch self {
        case .some(let wrapped):
            return pikiRenderView(wrapped, context: context, path: "\(path)/some")
        case .none:
            return RenderNode(path: path, kind: .empty)
        }
    }
}

public struct _ArrayView<Element: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let elements: [Element]

    public init(_ elements: [Element]) {
        self.elements = elements
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let children = elements.enumerated().map { idx, el in
            pikiRenderView(el, context: context, path: "\(path)/\(idx)")
        }
        return RenderNode(path: path, kind: .group, children: children)
    }
}

public struct TupleView<T>: View, _PikiRenderable {
    public typealias Body = Never
    public let value: T
    private let renderChildren: (RenderContext, String) -> [RenderNode]

    public init(_ value: T) {
        self.value = value
        self.renderChildren = { context, path in
            let mirror = Mirror(reflecting: value)
            var result: [RenderNode] = []
            for (idx, child) in mirror.children.enumerated() {
                if let renderable = child.value as? _PikiRenderable {
                    result.append(renderable._pikiRender(context: context, path: "\(path)/\(idx)"))
                } else if let view = child.value as? any View {
                    result.append(_pikiRenderExistential(view, context: context, path: "\(path)/\(idx)"))
                }
            }
            return result
        }
    }

    init(value: T, renderChildren: @escaping (RenderContext, String) -> [RenderNode]) {
        self.value = value
        self.renderChildren = renderChildren
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let children = renderChildren(context, path)
        return RenderNode(path: path, kind: .group, children: children)
    }
}

func _pikiRenderExistential(_ view: any View, context: RenderContext, path: String) -> RenderNode {
    func open<V: View>(_ v: V) -> RenderNode {
        pikiRenderView(v, context: context, path: path)
    }
    return open(view)
}

// MARK: - ViewBuilder

@resultBuilder
public struct ViewBuilder {
    public static func buildBlock() -> EmptyView {
        EmptyView()
    }

    public static func buildBlock<Content: View>(_ content: Content) -> Content {
        content
    }

    public static func buildBlock<each Content: View>(
        _ content: repeat each Content
    ) -> TupleView<(repeat each Content)> {
        TupleView(
            value: (repeat each content),
            renderChildren: { context, path in
                var nodes: [RenderNode] = []
                var idx = 0
                func append<V: View>(_ v: V) {
                    nodes.append(pikiRenderView(v, context: context, path: "\(path)/\(idx)"))
                    idx += 1
                }
                repeat append(each content)
                return nodes
            }
        )
    }

    public static func buildExpression<Content: View>(_ expression: Content) -> Content {
        expression
    }

    public static func buildOptional<Content: View>(_ component: Content?) -> Content? {
        component
    }

    public static func buildEither<TrueContent: View, FalseContent: View>(
        first component: TrueContent
    ) -> _ConditionalContent<TrueContent, FalseContent> {
        _ConditionalContent(trueContent: component)
    }

    public static func buildEither<TrueContent: View, FalseContent: View>(
        second component: FalseContent
    ) -> _ConditionalContent<TrueContent, FalseContent> {
        _ConditionalContent(falseContent: component)
    }

    public static func buildArray<Content: View>(_ components: [Content]) -> _ArrayView<Content> {
        _ArrayView(components)
    }

    public static func buildLimitedAvailability<Content: View>(_ component: Content) -> Content {
        component
    }
}

// MARK: - Group & ForEach

public struct Group<Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public init<Base: View, Result: View>(
        subviews view: Base,
        @ViewBuilder transform: @escaping (SubviewsCollection) -> Result
    ) where Content == _SubviewsGroupView<Base, Result> {
        self.content = _SubviewsGroupView(base: view, transform: transform)
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let child = pikiRenderView(content, context: context, path: "\(path)/0")
        if case .group = child.kind {
            return child
        }
        return RenderNode(path: path, kind: .group, children: [child])
    }
}

public struct _SubviewsGroupView<Base: View, Result: View>: View, _PikiRenderable {
    public typealias Body = Never
    let base: Base
    let transform: (SubviewsCollection) -> Result

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let renderedBase = pikiRenderView(base, context: context, path: "\(path)/base")
        let candidateNodes: [RenderNode]
        if case .group = renderedBase.kind {
            candidateNodes = renderedBase.flattenedChildren()
        } else {
            candidateNodes = [renderedBase]
        }
        let rawChildren = candidateNodes.filter {
            if case .empty = $0.kind { return false }
            return true
        }
        let subviews = rawChildren.enumerated().map { idx, node in
            Subview(id: AnyHashable(node.path.isEmpty ? "\(idx)" : node.path), node: node)
        }
        let collection = SubviewsCollection(subviews)
        return pikiRenderView(transform(collection), context: context, path: "\(path)/result")
    }
}

public struct ForEach<Data: RandomAccessCollection, ID: Hashable, Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let data: Data
    private let idProvider: (Data.Element) -> ID
    public let content: (Data.Element) -> Content

    public init(
        _ data: Data,
        id: KeyPath<Data.Element, ID>,
        @ViewBuilder content: @escaping (Data.Element) -> Content
    ) {
        self.data = data
        self.idProvider = { $0[keyPath: id] }
        self.content = content
    }

    public init(
        _ data: Data,
        @ViewBuilder content: @escaping (Data.Element) -> Content
    ) where Data.Element: Identifiable, ID == Data.Element.ID {
        self.data = data
        self.idProvider = { $0.id }
        self.content = content
    }

    public init(
        _ data: Range<Int>,
        @ViewBuilder content: @escaping (Int) -> Content
    ) where Data == Range<Int>, ID == Int {
        self.data = data
        self.idProvider = { $0 }
        self.content = content
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        var children: [RenderNode] = []
        children.reserveCapacity(data.count)
        for element in data {
            let itemId = idProvider(element)
            let itemPath = "\(path)/item(\(itemId))"
            let view = content(element)
            children.append(pikiRenderView(view, context: context, path: itemPath))
        }
        return RenderNode(path: path, kind: .group, children: children)
    }
}
