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

// MARK: - ButtonStyle & PrimitiveButtonStyle

public struct ButtonStyleConfiguration {
    public struct Label: View, _PikiRenderable {
        public typealias Body = Never
        private let renderFn: (RenderContext, String) -> RenderNode

        init<V: View>(_ view: V) {
            self.renderFn = { ctx, path in
                pikiRenderView(view, context: ctx, path: path)
            }
        }

        init(renderFn: @escaping (RenderContext, String) -> RenderNode) {
            self.renderFn = renderFn
        }

        public var body: Never { fatalError() }

        func _pikiRender(context: RenderContext, path: String) -> RenderNode {
            renderFn(context, path)
        }
    }

    public let role: ButtonRole?
    public let label: Label
    public let isPressed: Bool

    public init<V: View>(label: V, isPressed: Bool = false, role: ButtonRole? = nil) {
        self.label = Label(label)
        self.isPressed = isPressed
        self.role = role
    }

    init(labelBuilder: @escaping (RenderContext, String) -> RenderNode, isPressed: Bool = false, role: ButtonRole? = nil) {
        self.label = Label(renderFn: labelBuilder)
        self.isPressed = isPressed
        self.role = role
    }
}

public protocol ButtonStyle {
    associatedtype Body: View
    typealias Configuration = ButtonStyleConfiguration
    @ViewBuilder func makeBody(configuration: Self.Configuration) -> Self.Body
    var _pikiStyleKind: PikiButtonStyleKind { get }
}

public extension ButtonStyle {
    var _pikiStyleKind: PikiButtonStyleKind { .automatic }
}

public struct AutomaticButtonStyle: ButtonStyle, Sendable {
    public init() {}
    public var _pikiStyleKind: PikiButtonStyleKind { .automatic }
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

public struct PlainButtonStyle: ButtonStyle, Sendable {
    public init() {}
    public var _pikiStyleKind: PikiButtonStyleKind { .plain }
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

public struct BorderedButtonStyle: ButtonStyle, Sendable {
    public init() {}
    public var _pikiStyleKind: PikiButtonStyleKind { .bordered }
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

public struct BorderedProminentButtonStyle: ButtonStyle, Sendable {
    public init() {}
    public var _pikiStyleKind: PikiButtonStyleKind { .borderedProminent }
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

public struct BorderlessButtonStyle: ButtonStyle, Sendable {
    public init() {}
    public var _pikiStyleKind: PikiButtonStyleKind { .borderless }
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

public extension ButtonStyle where Self == AutomaticButtonStyle {
    static var automatic: AutomaticButtonStyle { AutomaticButtonStyle() }
}

public extension ButtonStyle where Self == PlainButtonStyle {
    static var plain: PlainButtonStyle { PlainButtonStyle() }
}

public extension ButtonStyle where Self == BorderedButtonStyle {
    static var bordered: BorderedButtonStyle { BorderedButtonStyle() }
}

public extension ButtonStyle where Self == BorderedProminentButtonStyle {
    static var borderedProminent: BorderedProminentButtonStyle { BorderedProminentButtonStyle() }
}

public extension ButtonStyle where Self == BorderlessButtonStyle {
    static var borderless: BorderlessButtonStyle { BorderlessButtonStyle() }
}

public struct PrimitiveButtonStyleConfiguration {
    public struct Label: View, _PikiRenderable {
        public typealias Body = Never
        private let renderFn: (RenderContext, String) -> RenderNode

        init<V: View>(_ view: V) {
            self.renderFn = { ctx, path in
                pikiRenderView(view, context: ctx, path: path)
            }
        }

        init(renderFn: @escaping (RenderContext, String) -> RenderNode) {
            self.renderFn = renderFn
        }

        public var body: Never { fatalError() }

        func _pikiRender(context: RenderContext, path: String) -> RenderNode {
            renderFn(context, path)
        }
    }

    public let role: ButtonRole?
    public let label: Label
    private let action: () -> Void

    public init<V: View>(label: V, role: ButtonRole? = nil, trigger: @escaping () -> Void = {}) {
        self.label = Label(label)
        self.role = role
        self.action = trigger
    }

    public func trigger() {
        action()
    }
}

public protocol PrimitiveButtonStyle {
    associatedtype Body: View
    typealias Configuration = PrimitiveButtonStyleConfiguration
    @ViewBuilder func makeBody(configuration: Self.Configuration) -> Self.Body
}

// MARK: - ToggleStyle

public struct ToggleStyleConfiguration {
    public struct Label: View, _PikiRenderable {
        public typealias Body = Never
        private let renderFn: (RenderContext, String) -> RenderNode

        init<V: View>(_ view: V) {
            self.renderFn = { ctx, path in
                pikiRenderView(view, context: ctx, path: path)
            }
        }

        init(renderFn: @escaping (RenderContext, String) -> RenderNode) {
            self.renderFn = renderFn
        }

        public var body: Never { fatalError() }

        func _pikiRender(context: RenderContext, path: String) -> RenderNode {
            renderFn(context, path)
        }
    }

    public let label: Label
    @Binding public var isOn: Bool
    public var isMixed: Bool

    public init<V: View>(label: V, isOn: Binding<Bool>, isMixed: Bool = false) {
        self.label = Label(label)
        self._isOn = isOn
        self.isMixed = isMixed
    }

    init(labelBuilder: @escaping (RenderContext, String) -> RenderNode, isOn: Binding<Bool>, isMixed: Bool = false) {
        self.label = Label(renderFn: labelBuilder)
        self._isOn = isOn
        self.isMixed = isMixed
    }
}

public protocol ToggleStyle {
    associatedtype Body: View
    typealias Configuration = ToggleStyleConfiguration
    @ViewBuilder func makeBody(configuration: Self.Configuration) -> Self.Body
}

public struct AutomaticToggleStyle: ToggleStyle, Sendable {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
    }
}

public struct SwitchToggleStyle: ToggleStyle, Sendable {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
    }
}

public struct ButtonToggleStyle: ToggleStyle, Sendable {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
    }
}

public extension ToggleStyle where Self == SwitchToggleStyle {
    static var `switch`: SwitchToggleStyle { .init() }
}

public extension ToggleStyle where Self == ButtonToggleStyle {
    static var button: ButtonToggleStyle { .init() }
}

public extension ToggleStyle where Self == AutomaticToggleStyle {
    static var automatic: AutomaticToggleStyle { .init() }
}

// MARK: - LabelStyle

public struct LabelStyleConfiguration {
    public struct Title: View, _PikiRenderable {
        public typealias Body = Never
        private let renderFn: (RenderContext, String) -> RenderNode

        init<V: View>(_ view: V) {
            self.renderFn = { ctx, path in pikiRenderView(view, context: ctx, path: path) }
        }

        public var body: Never { fatalError() }
        func _pikiRender(context: RenderContext, path: String) -> RenderNode { renderFn(context, path) }
    }

    public struct Icon: View, _PikiRenderable {
        public typealias Body = Never
        private let renderFn: (RenderContext, String) -> RenderNode

        init<V: View>(_ view: V) {
            self.renderFn = { ctx, path in pikiRenderView(view, context: ctx, path: path) }
        }

        public var body: Never { fatalError() }
        func _pikiRender(context: RenderContext, path: String) -> RenderNode { renderFn(context, path) }
    }

    public var title: Title
    public var icon: Icon

    public init<T: View, I: View>(title: T, icon: I) {
        self.title = Title(title)
        self.icon = Icon(icon)
    }
}

public protocol LabelStyle {
    associatedtype Body: View
    typealias Configuration = LabelStyleConfiguration
    @ViewBuilder func makeBody(configuration: Self.Configuration) -> Self.Body
}

public struct AutomaticLabelStyle: LabelStyle, Sendable {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

public struct IconOnlyLabelStyle: LabelStyle, Sendable {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.icon
    }
}

public struct TitleOnlyLabelStyle: LabelStyle, Sendable {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.title
    }
}

public struct TitleAndIconLabelStyle: LabelStyle, Sendable {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

public extension LabelStyle where Self == AutomaticLabelStyle {
    static var automatic: AutomaticLabelStyle { .init() }
}

public extension LabelStyle where Self == IconOnlyLabelStyle {
    static var iconOnly: IconOnlyLabelStyle { .init() }
}

public extension LabelStyle where Self == TitleOnlyLabelStyle {
    static var titleOnly: TitleOnlyLabelStyle { .init() }
}

public extension LabelStyle where Self == TitleAndIconLabelStyle {
    static var titleAndIcon: TitleAndIconLabelStyle { .init() }
}

// MARK: - TextFieldStyle, ProgressViewStyle, PickerStyle

public protocol TextFieldStyle {}
public struct PlainTextFieldStyle: TextFieldStyle, Sendable { public init() {} }
public struct RoundedBorderTextFieldStyle: TextFieldStyle, Sendable { public init() {} }
public struct AutomaticTextFieldStyle: TextFieldStyle, Sendable { public init() {} }

public extension TextFieldStyle where Self == PlainTextFieldStyle { static var plain: PlainTextFieldStyle { .init() } }
public extension TextFieldStyle where Self == RoundedBorderTextFieldStyle { static var roundedBorder: RoundedBorderTextFieldStyle { .init() } }
public extension TextFieldStyle where Self == AutomaticTextFieldStyle { static var automatic: AutomaticTextFieldStyle { .init() } }

public struct ProgressViewStyleConfiguration {
    public let fractionCompleted: Double?
    public init(fractionCompleted: Double? = nil) {
        self.fractionCompleted = fractionCompleted
    }
}

public protocol ProgressViewStyle {
    associatedtype Body: View
    typealias Configuration = ProgressViewStyleConfiguration
    @ViewBuilder func makeBody(configuration: Self.Configuration) -> Self.Body
}

public struct AutomaticProgressViewStyle: ProgressViewStyle, Sendable {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { EmptyView() }
}

public struct LinearProgressViewStyle: ProgressViewStyle, Sendable {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { EmptyView() }
}

public struct CircularProgressViewStyle: ProgressViewStyle, Sendable {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View { EmptyView() }
}

public extension ProgressViewStyle where Self == AutomaticProgressViewStyle { static var automatic: AutomaticProgressViewStyle { .init() } }
public extension ProgressViewStyle where Self == LinearProgressViewStyle { static var linear: LinearProgressViewStyle { .init() } }
public extension ProgressViewStyle where Self == CircularProgressViewStyle { static var circular: CircularProgressViewStyle { .init() } }

public protocol PickerStyle {}
public struct AutomaticPickerStyle: PickerStyle, Sendable { public init() {} }
public struct MenuPickerStyle: PickerStyle, Sendable { public init() {} }
public struct SegmentedPickerStyle: PickerStyle, Sendable { public init() {} }
public struct WheelPickerStyle: PickerStyle, Sendable { public init() {} }
public struct InlinePickerStyle: PickerStyle, Sendable { public init() {} }
public struct NavigationLinkPickerStyle: PickerStyle, Sendable { public init() {} }

public extension PickerStyle where Self == AutomaticPickerStyle { static var automatic: AutomaticPickerStyle { .init() } }
public extension PickerStyle where Self == MenuPickerStyle { static var menu: MenuPickerStyle { .init() } }
public extension PickerStyle where Self == SegmentedPickerStyle { static var segmented: SegmentedPickerStyle { .init() } }
public extension PickerStyle where Self == WheelPickerStyle { static var wheel: WheelPickerStyle { .init() } }
public extension PickerStyle where Self == InlinePickerStyle { static var inline: InlinePickerStyle { .init() } }
public extension PickerStyle where Self == NavigationLinkPickerStyle { static var navigationLink: NavigationLinkPickerStyle { .init() } }

// MARK: - ControlSize, Visibility, ToolbarPlacement

public enum ControlSize: Int, CaseIterable, Hashable, Comparable, Sendable {
    case mini = 0
    case small = 1
    case regular = 2
    case large = 3
    case extraLarge = 4

    public static func < (lhs: ControlSize, rhs: ControlSize) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum Visibility: Hashable, CaseIterable, Sendable {
    case automatic
    case visible
    case hidden
}

public struct ToolbarPlacement: Hashable, Sendable {
    let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let automatic = ToolbarPlacement("automatic")
    public static let navigationBar = ToolbarPlacement("navigationBar")
    public static let tabBar = ToolbarPlacement("tabBar")
    public static let bottomBar = ToolbarPlacement("bottomBar")
    public static let windowToolbar = ToolbarPlacement("windowToolbar")
}

// MARK: - PresentationDetent & CustomPresentationDetent

public struct CustomPresentationDetentContext {
    public let maxDetentValue: CGFloat
    public let dynamicTypeSize: DynamicTypeSize
    private let environment: EnvironmentValues

    public init(
        maxDetentValue: CGFloat = 700,
        dynamicTypeSize: DynamicTypeSize = .large,
        environment: EnvironmentValues = EnvironmentValues()
    ) {
        self.maxDetentValue = maxDetentValue
        self.dynamicTypeSize = dynamicTypeSize
        self.environment = environment
    }

    public subscript<T>(dynamicMember keyPath: KeyPath<EnvironmentValues, T>) -> T {
        environment[keyPath: keyPath]
    }
}

public protocol CustomPresentationDetent {
    typealias Context = CustomPresentationDetentContext
    static func height(in context: Context) -> CGFloat?
}

public struct PresentationDetent: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case medium
        case large
        case fraction(CGFloat)
        case height(CGFloat)
        case custom(String)
    }

    let kind: Kind

    public static let medium = PresentationDetent(kind: .medium)
    public static let large = PresentationDetent(kind: .large)

    public static func fraction(_ fraction: CGFloat) -> PresentationDetent {
        PresentationDetent(kind: .fraction(fraction))
    }

    public static func height(_ height: CGFloat) -> PresentationDetent {
        PresentationDetent(kind: .height(height))
    }

    public static func custom<D: CustomPresentationDetent>(_ type: D.Type) -> PresentationDetent {
        PresentationDetent(kind: .custom(String(reflecting: type)))
    }
}

public struct PresentationBackgroundInteraction: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case automatic
        case enabled
        case enabledUpThrough(PresentationDetent)
        case disabled
    }

    let kind: Kind

    public static let automatic = PresentationBackgroundInteraction(kind: .automatic)
    public static let enabled = PresentationBackgroundInteraction(kind: .enabled)
    public static let disabled = PresentationBackgroundInteraction(kind: .disabled)

    public static func enabled(upThrough detent: PresentationDetent) -> PresentationBackgroundInteraction {
        PresentationBackgroundInteraction(kind: .enabledUpThrough(detent))
    }
}

public typealias PresentationDragIndicator = Visibility

// MARK: - Style, Presentation & Toolbar Modifiers

public extension View {
    func buttonStyle<S: PrimitiveButtonStyle>(_ style: S) -> some View { self }
    func labelStyle<S: LabelStyle>(_ style: S) -> some View {
        let mode: PikiLabelStyleMode
        if style is IconOnlyLabelStyle {
            mode = .iconOnly
        } else if style is TitleOnlyLabelStyle {
            mode = .titleOnly
        } else if style is TitleAndIconLabelStyle {
            mode = .titleAndIcon
        } else {
            mode = .automatic
        }
        return _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedLabelStyle
            context.inheritedLabelStyle = mode
            defer { context.inheritedLabelStyle = prev }
            return renderChild()
        }
    }
    func labelsHidden() -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedLabelsHidden
            context.inheritedLabelsHidden = true
            defer { context.inheritedLabelsHidden = prev }
            return renderChild()
        }
    }
    func progressViewStyle<S: ProgressViewStyle>(_ style: S) -> some View { self }
    func pickerStyle<S: PickerStyle>(_ style: S) -> some View { self }
    func controlSize(_ controlSize: ControlSize) -> some View {
        environment(\.controlSize, controlSize)
    }

    func presentationDetents(_ detents: Set<PresentationDetent>) -> some View {
        let mapped: [PikiPresentationDetent] = detents.map { d in
            switch d.kind {
            case .medium: return .medium
            case .large: return .large
            case .height(let h): return .height(Double(h))
            case .fraction(let f): return .fraction(Double(f))
            case .custom: return .large
            }
        }
        return _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.presentationDetents = mapped
            return child
        }
    }

    func presentationDetents(_ detents: Set<PresentationDetent>, selection: Binding<PresentationDetent>) -> some View {
        presentationDetents([selection.wrappedValue])
    }

    func presentationDragIndicator(_ visibility: Visibility) -> some View {
        let mapped: PikiPresentationDragIndicator
        switch visibility {
        case .visible: mapped = .visible
        case .hidden: mapped = .hidden
        case .automatic: mapped = .automatic
        }
        return _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.presentationDragIndicator = mapped
            return child
        }
    }

    func presentationBackground<S: ShapeStyle>(_ style: S) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let child = renderChild()
            child.presentationBackground = style._pikiResolveColor(context: context)
            return child
        }
    }
    func presentationBackground<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { self }
    func presentationBackgroundInteraction(_ interaction: PresentationBackgroundInteraction) -> some View { self }
    func presentationCornerRadius(_ cornerRadius: CGFloat?) -> some View { self }
    func interactiveDismissDisabled(_ isDisabled: Bool = true) -> some View { self }

    func toolbarBackground<S: ShapeStyle>(_ style: S, for bars: ToolbarPlacement...) -> some View { self }
    func toolbarBackground(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { self }
    func toolbarBackgroundVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { self }
    func toolbarVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        let hidesTabBar = (visibility == .hidden) && bars.contains(.tabBar)
        let hidesNavBar = (visibility == .hidden) && (bars.contains(.navigationBar) || bars.contains(.automatic))
        return _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            if hidesTabBar { child.hideTabBar = true }
            if hidesNavBar { child.hideNavigationBar = true }
            return child
        }
    }
    @_disfavoredOverload
    func toolbar(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
        let hidesTabBar = (visibility == .hidden) && bars.contains(.tabBar)
        let hidesNavBar = (visibility == .hidden) && (bars.contains(.navigationBar) || bars.contains(.automatic))
        return _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            if hidesTabBar { child.hideTabBar = true }
            if hidesNavBar { child.hideNavigationBar = true }
            return child
        }
    }

    func badge(_ count: Int) -> some View { self }
    func badge(_ label: Text?) -> some View { self }
    func badge(_ label: String?) -> some View { self }
    func badge(_ key: LocalizedStringKey?) -> some View { self }
}
