import Foundation
import Observation
import PikiProtocol
import PikiRuntime

#if PIKI_SDK_BUILD
import UIKit
#else
import PikiUIKit
#endif

// MARK: - ViewModifier Protocol

public protocol ViewModifier {
    associatedtype Body: View
    typealias Content = _ViewModifier_Content<Self>
    @ViewBuilder func body(content: Self.Content) -> Self.Body
}

public struct _ViewModifier_Content<Modifier: ViewModifier>: View, _PikiRenderable {
    public typealias Body = Never
    let renderBase: (RenderContext, String) -> RenderNode

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        renderBase(context, path)
    }
}

struct _ModifiedContent<Content: View, Modifier: ViewModifier>: View, _PikiRenderable {
    typealias Body = Never
    let content: Content
    let modifier: Modifier

    var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        context.installProperties(of: modifier, at: "\(path)/mod")
        let placeholder = _ViewModifier_Content<Modifier> { ctx, subPath in
            pikiRenderView(content, context: ctx, path: subPath)
        }
        return pikiRenderView(modifier.body(content: placeholder), context: context, path: "\(path)/body")
    }
}

// MARK: - Internal Modifier Primitive

struct _PikiModifierView<Content: View>: View, _PikiRenderable {
    typealias Body = Never
    let content: Content
    let apply: (RenderContext, String, () -> RenderNode) -> RenderNode

    var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        apply(context, path) {
            pikiRenderView(content, context: context, path: "\(path)/c")
        }
    }
}

// MARK: - Layout Modifiers

public extension View {
    func modifier<M: ViewModifier>(_ modifier: M) -> some View {
        _ModifiedContent(content: self, modifier: modifier)
    }

    func padding(_ insets: EdgeInsets) -> some View {
        _PikiModifierView(content: self) { _, path, renderChild in
            RenderNode(path: path, kind: .padding(insets.piki), children: [renderChild()])
        }
    }

    func padding(_ edges: Edge.Set = .all, _ length: CGFloat? = nil) -> some View {
        let amount = Double(length ?? 16)
        let insets = PikiEdgeInsets(
            top: edges.contains(.top) ? amount : 0,
            leading: edges.contains(.leading) ? amount : 0,
            bottom: edges.contains(.bottom) ? amount : 0,
            trailing: edges.contains(.trailing) ? amount : 0
        )
        return _PikiModifierView(content: self) { _, path, renderChild in
            RenderNode(path: path, kind: .padding(insets), children: [renderChild()])
        }
    }

    func padding(_ length: CGFloat) -> some View {
        padding(.all, length)
    }

    func frame(
        width: CGFloat? = nil,
        height: CGFloat? = nil,
        alignment: Alignment = .center
    ) -> some View {
        _PikiModifierView(content: self) { _, path, renderChild in
            RenderNode(
                path: path,
                kind: .frame(
                    width: width.map(Double.init),
                    height: height.map(Double.init),
                    minWidth: nil,
                    idealWidth: nil,
                    maxWidth: nil,
                    minHeight: nil,
                    idealHeight: nil,
                    maxHeight: nil,
                    alignment: alignment.piki
                ),
                children: [renderChild()]
            )
        }
    }

    func frame(
        minWidth: CGFloat? = nil,
        idealWidth: CGFloat? = nil,
        maxWidth: CGFloat? = nil,
        minHeight: CGFloat? = nil,
        idealHeight: CGFloat? = nil,
        maxHeight: CGFloat? = nil,
        alignment: Alignment = .center
    ) -> some View {
        _PikiModifierView(content: self) { _, path, renderChild in
            RenderNode(
                path: path,
                kind: .frame(
                    width: nil,
                    height: nil,
                    minWidth: minWidth.map(Double.init),
                    idealWidth: idealWidth.map(Double.init),
                    maxWidth: maxWidth.map(Double.init),
                    minHeight: minHeight.map(Double.init),
                    idealHeight: idealHeight.map(Double.init),
                    maxHeight: maxHeight.map(Double.init),
                    alignment: alignment.piki
                ),
                children: [renderChild()]
            )
        }
    }

    func ignoresSafeArea(_ regions: SafeAreaRegions = .all, edges: Edge.Set = .all) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            if regions.contains(.container) && !edges.isEmpty {
                child.ignoresSafeArea = true
            }
            return child
        }
    }

    func fixedSize() -> some View {
        fixedSize(horizontal: true, vertical: true)
    }

    func fixedSize(horizontal: Bool, vertical: Bool) -> some View {
        _PikiModifierView(content: self) { _, path, renderChild in
            RenderNode(
                path: path,
                kind: .fixedSize(horizontal: horizontal, vertical: vertical),
                children: [renderChild()]
            )
        }
    }
    func layoutPriority(_ value: Double) -> some View { self }
    func offset(x: CGFloat = 0, y: CGFloat = 0) -> some View {
        let dx = Double(x)
        let dy = Double(y)
        return _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.offset.x += dx
            child.offset.y += dy
            return child
        }
    }

    func offset(_ offset: CGSize) -> some View {
        self.offset(x: offset.width, y: offset.height)
    }

    func position(x: CGFloat = 0, y: CGFloat = 0) -> some View {
        let px = Double(x)
        let py = Double(y)
        return _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.position = PikiPoint(x: px, y: py)
            return child
        }
    }

    func position(_ position: CGPoint) -> some View {
        self.position(x: position.x, y: position.y)
    }
}

// MARK: - Background, Overlay & Visual Modifiers

public extension View {
    func background<V: View>(_ background: V, alignment: Alignment = .center) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let primary = renderChild()
            let bgNode = pikiRenderView(background, context: context, path: "\(path)/bg")
            return RenderNode(
                path: path,
                kind: .background(alignment: alignment.piki, backgroundNode: bgNode),
                children: [primary]
            )
        }
    }

    func background<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View {
        background(content(), alignment: alignment)
    }

    @_disfavoredOverload
    func background<S: ShapeStyle>(_ style: S, ignoresSafeAreaEdges edges: Edge.Set = .all) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let primary = renderChild()
            let bgNode = RenderNode(path: "\(path)/bg", kind: .color(style._pikiResolveColor(context: context)))
            if !edges.isEmpty {
                bgNode.ignoresSafeArea = true
            }
            return RenderNode(
                path: path,
                kind: .background(alignment: .center, backgroundNode: bgNode),
                children: [primary]
            )
        }
    }

    func background<S: ShapeStyle, T: Shape>(_ style: S, in shape: T, fillStyle: FillStyle = FillStyle()) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let primary = renderChild()
            let bgNode = RenderNode(
                path: "\(path)/bg",
                kind: .shape(shape._pikiShapeKind, fill: style._pikiResolveColor(context: context), stroke: nil, lineWidth: 0)
            )
            return RenderNode(
                path: path,
                kind: .background(alignment: .center, backgroundNode: bgNode),
                children: [primary]
            )
        }
    }

    func overlay<S: ShapeStyle, T: Shape>(_ style: S, in shape: T, fillStyle: FillStyle = FillStyle()) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let primary = renderChild()
            let ovNode = RenderNode(
                path: "\(path)/ov",
                kind: .shape(shape._pikiShapeKind, fill: style._pikiResolveColor(context: context), stroke: nil, lineWidth: 0)
            )
            return RenderNode(
                path: path,
                kind: .overlay(alignment: .center, overlayNode: ovNode),
                children: [primary]
            )
        }
    }

    @_disfavoredOverload
    func overlay<V: View>(_ overlay: V, alignment: Alignment = .center) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let primary = renderChild()
            let ovNode = pikiRenderView(overlay, context: context, path: "\(path)/ov")
            return RenderNode(
                path: path,
                kind: .overlay(alignment: alignment.piki, overlayNode: ovNode),
                children: [primary]
            )
        }
    }

    func overlay<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View {
        overlay(content(), alignment: alignment)
    }

    func foregroundStyle<S: ShapeStyle>(_ style: S) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedForegroundColor
            context.inheritedForegroundColor = style._pikiResolveColor(context: context)
            defer { context.inheritedForegroundColor = prev }
            return renderChild()
        }
    }

    func foregroundColor(_ color: Color?) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedForegroundColor
            context.inheritedForegroundColor = color?._pikiResolveColor(context: context)
            defer { context.inheritedForegroundColor = prev }
            return renderChild()
        }
    }

    func tint(_ color: Color?) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedTintColor
            context.inheritedTintColor = color?._pikiResolveColor(context: context)
            defer { context.inheritedTintColor = prev }
            return renderChild()
        }
    }

    func font(_ font: Font?) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedFont
            if let font {
                context.inheritedFont = font.spec
            }
            defer { context.inheritedFont = prev }
            return renderChild()
        }
    }

    func fontWeight(_ weight: Font.Weight?) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedFont
            if let weight {
                context.inheritedFont.weight = weight.pikiWeight
            }
            defer { context.inheritedFont = prev }
            return renderChild()
        }
    }

    func bold(_ isActive: Bool = true) -> some View {
        fontWeight(isActive ? .bold : nil)
    }

    func italic(_ isActive: Bool = true) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedFont
            context.inheritedFont.italic = isActive
            defer { context.inheritedFont = prev }
            return renderChild()
        }
    }

    func multilineTextAlignment(_ alignment: TextAlignment) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedTextAlignment
            context.inheritedTextAlignment = alignment.piki
            defer { context.inheritedTextAlignment = prev }
            return renderChild()
        }
    }

    func lineLimit(_ number: Int?) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedLineLimit
            context.inheritedLineLimit = number
            defer { context.inheritedLineLimit = prev }
            return renderChild()
        }
    }

    func lineLimit(_ limit: ClosedRange<Int>) -> some View {
        lineLimit(limit.upperBound)
    }

    func lineLimit(_ limit: PartialRangeFrom<Int>) -> some View {
        lineLimit(nil)
    }

    func lineLimit(_ limit: PartialRangeThrough<Int>) -> some View {
        lineLimit(limit.upperBound)
    }

    func lineLimit(_ number: Int, reservesSpace: Bool) -> some View {
        lineLimit(number)
    }

    func cornerRadius(_ radius: CGFloat, antialiased: Bool = true) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.cornerRadius = Double(radius)
            return child
        }
    }

    func clipShape<S: Shape>(_ shape: S, style: FillStyle = FillStyle()) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.clipShape = shape._pikiShapeKind
            return child
        }
    }

    func clipped(antialiased: Bool = false) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.clipped = true
            return child
        }
    }

    func border<S: ShapeStyle>(_ content: S, width: CGFloat = 1) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let child = renderChild()
            child.borderColor = content._pikiResolveColor(context: context)
            child.borderWidth = Double(width)
            return child
        }
    }

    func shadow(color: Color = Color(white: 0, opacity: 0.33), radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let child = renderChild()
            child.shadow = PikiShadowSpec(
                color: color._pikiResolveColor(context: context),
                radius: Double(radius),
                x: Double(x),
                y: Double(y)
            )
            return child
        }
    }

    func opacity(_ opacity: Double) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.opacity *= opacity
            return child
        }
    }

    func buttonStyle<S: ButtonStyle>(_ style: S) -> some View {
        let isBuiltIn = (style is AutomaticButtonStyle)
            || (style is PlainButtonStyle)
            || (style is BorderedButtonStyle)
            || (style is BorderedProminentButtonStyle)
            || (style is BorderlessButtonStyle)
        return _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedButtonStyle
            let prevCustom = context.inheritedCustomButtonStyle
            context.inheritedButtonStyle = style._pikiStyleKind
            if isBuiltIn {
                context.inheritedCustomButtonStyle = nil
            } else {
                context.inheritedCustomButtonStyle = { labelBuilder, isPressed, pikiRole, ctx, btnPath in
                    let styleCopy = style
                    ctx.installProperties(of: styleCopy, at: "\(btnPath)/style")
                    let swiftRole: ButtonRole? = pikiRole.map {
                        $0 == .destructive ? .destructive : .cancel
                    }
                    let config = ButtonStyleConfiguration(
                        labelBuilder: labelBuilder,
                        isPressed: isPressed,
                        role: swiftRole
                    )
                    let styledView = styleCopy.makeBody(configuration: config)
                    return pikiRenderView(styledView, context: ctx, path: "\(btnPath)/body")
                }
            }
            defer {
                context.inheritedButtonStyle = prev
                context.inheritedCustomButtonStyle = prevCustom
            }
            return renderChild()
        }
    }

    func aspectRatio(_ aspectRatio: CGFloat? = nil, contentMode: ContentMode) -> some View {
        let modeStr = (contentMode == .fill) ? "aspectFill" : "aspectFit"
        let ratioVal = aspectRatio.map(Double.init)
        return _PikiModifierView(content: self) { _, path, renderChild in
            let child = renderChild()
            Self.applyImageContentMode(modeStr, to: child)
            if let ratioVal, ratioVal > 0 {
                return RenderNode(
                    path: path,
                    kind: .aspectRatio(ratio: ratioVal, contentMode: modeStr),
                    children: [child]
                )
            }
            return child
        }
    }
    func scaledToFit() -> some View { aspectRatio(contentMode: .fit) }
    func scaledToFill() -> some View { aspectRatio(contentMode: .fill) }

    private static func applyImageContentMode(_ mode: String, to node: RenderNode) {
        if case .image(let name, let sys, let b64, let resizable, _, let tint) = node.kind {
            node.kind = .image(name: name, systemName: sys, base64PNG: b64, resizable: resizable, contentMode: mode, tintColor: tint)
            return
        }
        if case .group = node.kind, node.children.count == 1 {
            applyImageContentMode(mode, to: node.children[0])
        }
    }
    func scaleEffect(_ s: CGFloat, anchor: UnitPoint = .center) -> some View { self }
    func rotationEffect(_ angle: Angle, anchor: UnitPoint = .center) -> some View { self }
    func blur(radius: CGFloat, opaque: Bool = false) -> some View { self }
    func animation<V: Equatable>(_ animation: Animation?, value: V) -> some View { self }
    func listStyle<S: ListStyle>(_ style: S) -> some View { self }
    func textFieldStyle<S: TextFieldStyle>(_ style: S) -> some View {
        let isRounded = (style is RoundedBorderTextFieldStyle)
        return _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedTextFieldRounded
            context.inheritedTextFieldRounded = isRounded
            defer { context.inheritedTextFieldRounded = prev }
            return renderChild()
        }
    }
    func toggleStyle<S: ToggleStyle>(_ style: S) -> some View {
        let isBuiltIn = (style is AutomaticToggleStyle)
            || (style is SwitchToggleStyle)
            || (style is ButtonToggleStyle)
        return _PikiModifierView(content: self) { context, _, renderChild in
            let prevCustom = context.inheritedCustomToggleStyle
            if isBuiltIn {
                context.inheritedCustomToggleStyle = nil
            } else {
                context.inheritedCustomToggleStyle = { labelBuilder, getIsOn, setIsOn, ctx, tglPath in
                    let styleCopy = style
                    ctx.installProperties(of: styleCopy, at: "\(tglPath)/style")
                    let config = ToggleStyleConfiguration(
                        labelBuilder: labelBuilder,
                        isOn: Binding(get: getIsOn, set: setIsOn)
                    )
                    let saved = ctx.inheritedCustomToggleStyle
                    ctx.inheritedCustomToggleStyle = nil
                    defer { ctx.inheritedCustomToggleStyle = saved }
                    let styledView = styleCopy.makeBody(configuration: config)
                    return pikiRenderView(styledView, context: ctx, path: "\(tglPath)/body")
                }
            }
            defer { context.inheritedCustomToggleStyle = prevCustom }
            return renderChild()
        }
    }
    func scrollContentBackground(_ visibility: Visibility) -> some View { self }
    func contentShape<S: Shape>(_ shape: S, eoFill: Bool = false) -> some View { self }
    func contentShape<S: Shape>(_ kind: ContentShapeKinds, _ shape: S, eoFill: Bool = false) -> some View { self }
    func refreshable(action: @escaping @MainActor @Sendable () async -> Void) -> some View { self }

    func alignmentGuide(
        _ g: HorizontalAlignment,
        computeValue: @escaping (ViewDimensions) -> CGFloat
    ) -> some View {
        _ = (g, computeValue)
        return self
    }

    func alignmentGuide(
        _ g: VerticalAlignment,
        computeValue: @escaping (ViewDimensions) -> CGFloat
    ) -> some View {
        _ = (g, computeValue)
        return self
    }
    func searchable(text: Binding<String>, prompt: String = "Search") -> some View { self }
    func hidden() -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.opacity = 0
            return child
        }
    }
    func allowsHitTesting(_ enabled: Bool) -> some View { self }
    func focusable(_ isFocusable: Bool = true) -> some View { self }
    func imageScale(_ scale: Image.Scale) -> some View {
        let multiplier: Double
        switch scale {
        case .small: multiplier = 0.78
        case .medium: multiplier = 1.0
        case .large: multiplier = 1.22
        }
        return _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedImageScale
            context.inheritedImageScale = multiplier
            let child = renderChild()
            context.inheritedImageScale = prev
            return child
        }
    }
    func dynamicTypeSize(_ size: DynamicTypeSize) -> some View {
        environment(\.dynamicTypeSize, size)
    }
    func dynamicTypeSize<T: RangeExpression>(_ range: T) -> some View where T.Bound == DynamicTypeSize { self }
    func keyboardType(_ type: UIKeyboardType) -> some View { self }
    func textContentType(_ textContentType: UITextContentType?) -> some View { self }
    func textInputAutocapitalization(_ autocapitalization: TextInputAutocapitalization?) -> some View { self }
    func autocorrectionDisabled(_ disable: Bool = true) -> some View { self }
    func submitLabel(_ submitLabel: SubmitLabel) -> some View { self }
    func transition(_ t: AnyTransition) -> some View { self }
    func contentTransition(_ transition: ContentTransition) -> some View { self }
    func redacted(reason: RedactionReasons) -> some View {
        environment(\.redactionReasons, reason)
    }
    func unredacted() -> some View {
        environment(\.redactionReasons, [])
    }
    func scrollPosition(_ position: Binding<ScrollPosition>, anchor: UnitPoint? = nil) -> some View { self }
    func scrollIndicators(_ visibility: ScrollIndicatorVisibility, axes: Axis.Set = [.vertical, .horizontal]) -> some View { self }
    func scrollBounceBehavior(_ behavior: ScrollBounceBehavior, axes: Axis.Set = [.vertical]) -> some View { self }
    func scrollDismissesKeyboard(_ mode: ScrollDismissesKeyboardMode) -> some View { self }
    func defaultScrollAnchor(_ anchor: UnitPoint?, for role: ScrollAnchorRole) -> some View {
        defaultScrollAnchor(anchor)
    }
}

// MARK: - Interaction & Lifecycle Modifiers

public extension View {
    func disabled(_ disabled: Bool) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.inheritedDisabled
            context.inheritedDisabled = prev || disabled
            defer { context.inheritedDisabled = prev }
            let child = renderChild()
            if disabled { child.isDisabled = true }
            return child
        }
    }

    func onTapGesture(count: Int = 1, perform action: @escaping () -> Void) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.onTapGesture = action
            return child
        }
    }

    func onTapGesture(
        count: Int = 1,
        coordinateSpace: CoordinateSpace = .local,
        perform action: @escaping (CGPoint) -> Void
    ) -> some View {
        _ = (count, coordinateSpace)
        return _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.onTapGesture = { action(.zero) }
            return child
        }
    }

    func onOpenURL(perform action: @escaping (URL) -> Void) -> some View {
        _ = action
        return self
    }

    func onAppear(perform action: (() -> Void)? = nil) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            if let action {
                context.registerAppear(path: path, action: action)
            }
            return renderChild()
        }
    }

    func onDisappear(perform action: (() -> Void)? = nil) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            if let action {
                context.registerDisappear(path: path, action: action)
            }
            return renderChild()
        }
    }

    func onChange<V: Equatable>(
        of value: V,
        initial: Bool = false,
        _ action: @escaping (_ oldValue: V, _ newValue: V) -> Void
    ) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            context.registerOnChange(path: path, value: value, initial: initial, action: action)
            return renderChild()
        }
    }

    func onChange<V: Equatable>(
        of value: V,
        initial: Bool = false,
        _ action: @escaping () -> Void
    ) -> some View {
        onChange(of: value, initial: initial) { _, _ in action() }
    }

    func onSubmit(of triggers: SubmitTriggers = .text, _ action: @escaping () -> Void) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            if case .textField(let ph, let text, let isSecure, let font, let color, let onUpdate, _) = child.kind {
                child.kind = .textField(
                    placeholder: ph,
                    text: text,
                    isSecure: isSecure,
                    font: font,
                    textColor: color,
                    onUpdate: onUpdate,
                    onSubmit: action
                )
            }
            return child
        }
    }

    func task(priority: TaskPriority = .userInitiated, _ action: @MainActor @escaping () async -> Void) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let wrapped: @Sendable () async -> Void = {
                await action()
            }
            context.registerTask(path: path, idKey: "default", action: wrapped)
            return renderChild()
        }
    }

    func task<T: Equatable>(id value: T, priority: TaskPriority = .userInitiated, _ action: @MainActor @escaping () async -> Void) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let wrapped: @Sendable () async -> Void = {
                await action()
            }
            context.registerTask(path: path, idKey: String(describing: value), action: wrapped)
            return renderChild()
        }
    }

    func focused(_ condition: FocusState<Bool>.Binding) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let child = renderChild()
            if condition.wrappedValue, let host = context.host {
                host.setFocused(path: child.path)
            }
            return child
        }
    }

    func focused<Value: Hashable>(_ binding: FocusState<Value?>.Binding, equals value: Value) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let child = renderChild()
            if binding.wrappedValue == value, let host = context.host {
                host.setFocused(path: child.path)
            }
            return child
        }
    }
}

// MARK: - Navigation, Toolbar & Presentation Modifiers

public extension View {
    func navigationTitle(_ title: String) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.navigationTitle = title
            return child
        }
    }

    func navigationTitle(_ titleKey: LocalizedStringKey) -> some View {
        navigationTitle(titleKey.key)
    }

    func navigationTitle(_ title: Text) -> some View {
        navigationTitle(title.content)
    }

    #if canImport(Darwin) || PIKI_SDK_BUILD
    func navigationTitle(_ title: LocalizedStringResource) -> some View {
        navigationTitle(String(localized: title))
    }
    #endif

    func navigationBarTitleDisplayMode(_ displayMode: NavigationBarItem.TitleDisplayMode) -> some View {
        self
    }

    func navigationBarHidden(_ hidden: Bool) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            if hidden { child.hideNavigationBar = true }
            return child
        }
    }

    func navigationBarBackButtonHidden(_ hidesBackButton: Bool = true) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            if hidesBackButton { child.hideNavBackButton = true }
            return child
        }
    }

    func navigationDestination<D: Hashable, C: View>(
        for data: D.Type,
        @ViewBuilder destination: @escaping (D) -> C
    ) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            context.activeNavDestinations[ObjectIdentifier(D.self)] = { anyValue in
                guard let typed = anyValue as? D, let ctx = RenderContext.current else {
                    return RenderNode(path: "\(path)/dest", kind: .empty)
                }
                return pikiRenderView(destination(typed), context: ctx, path: "\(path)/dest(\(typed))")
            }
            return renderChild()
        }
    }

    func navigationDestination<V: View>(
        isPresented: Binding<Bool>,
        @ViewBuilder destination: @escaping () -> V
    ) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let child = renderChild()
            if isPresented.wrappedValue {
                let modalContent = pikiRenderView(destination(), context: context, path: "\(path)/navDest")
                context.presentations.append(PikiPresentationSpec(
                    id: "\(path)/navDest",
                    style: .fullScreenCover,
                    content: modalContent,
                    onDismiss: { isPresented.wrappedValue = false }
                ))
            }
            return child
        }
    }

    func toolbar<Content: ToolbarContent>(@ToolbarContentBuilder content: () -> Content) -> some View {
        let tb = content()
        return _PikiModifierView(content: self) { context, path, renderChild in
            let child = renderChild()
            let prevInToolbar = context.inToolbar
            context.inToolbar = true
            let collected = tb._pikiCollectToolbar(context: context, path: "\(path)/toolbar")
            context.inToolbar = prevInToolbar
            child.toolbarLeading.append(contentsOf: collected.leading)
            child.toolbarTrailing.append(contentsOf: collected.trailing)
            return child
        }
    }

    @_disfavoredOverload
    func toolbar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let tbView = content()
        return _PikiModifierView(content: self) { context, path, renderChild in
            let child = renderChild()
            let itemNode = pikiRenderView(tbView, context: context, path: "\(path)/toolbar")
            child.toolbarTrailing.append(itemNode)
            return child
        }
    }

    func sheet<Content: View>(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let child = renderChild()
            if isPresented.wrappedValue {
                let sheetPath = "\(path)/sheet"
                let sheetNode = pikiRenderView(content(), context: context, path: sheetPath)
                context.presentations.append(PikiPresentationSpec(
                    id: sheetPath,
                    style: .sheet,
                    content: sheetNode,
                    onDismiss: {
                        isPresented.wrappedValue = false
                        onDismiss?()
                    }
                ))
            }
            return child
        }
    }

    func sheet<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let child = renderChild()
            if let current = item.wrappedValue {
                let sheetPath = "\(path)/sheet(\(current.id))"
                let sheetNode = pikiRenderView(content(current), context: context, path: sheetPath)
                context.presentations.append(PikiPresentationSpec(
                    id: sheetPath,
                    style: .sheet,
                    content: sheetNode,
                    onDismiss: {
                        item.wrappedValue = nil
                        onDismiss?()
                    }
                ))
            }
            return child
        }
    }

    func fullScreenCover<Content: View>(
        isPresented: Binding<Bool>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let child = renderChild()
            if isPresented.wrappedValue {
                let coverPath = "\(path)/cover"
                let coverNode = pikiRenderView(content(), context: context, path: coverPath)
                context.presentations.append(PikiPresentationSpec(
                    id: coverPath,
                    style: .fullScreenCover,
                    content: coverNode,
                    onDismiss: {
                        isPresented.wrappedValue = false
                        onDismiss?()
                    }
                ))
            }
            return child
        }
    }

    func fullScreenCover<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        _PikiModifierView(content: self) { context, path, renderChild in
            let child = renderChild()
            if let current = item.wrappedValue {
                let coverPath = "\(path)/cover(\(current.id))"
                let coverNode = pikiRenderView(content(current), context: context, path: coverPath)
                context.presentations.append(PikiPresentationSpec(
                    id: coverPath,
                    style: .fullScreenCover,
                    content: coverNode,
                    onDismiss: {
                        item.wrappedValue = nil
                        onDismiss?()
                    }
                ))
            }
            return child
        }
    }

    func alert<A: View, M: View>(
        _ title: String,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> A,
        @ViewBuilder message: () -> M
    ) -> some View {
        let actionsView = actions()
        let messageView = message()
        return _PikiModifierView(content: self) { context, path, renderChild in
            let child = renderChild()
            if isPresented.wrappedValue {
                let actionsNode = pikiRenderView(actionsView, context: context, path: "\(path)/alertActions")
                let messageNode = pikiRenderView(messageView, context: context, path: "\(path)/alertMsg")
                var buttons = _extractAlertButtons(from: actionsNode)
                if buttons.isEmpty {
                    buttons.append(PikiAlertButton(title: "OK", role: .cancel, action: {}))
                }
                context.presentations.append(PikiPresentationSpec(
                    id: "\(path)/alert",
                    style: .alert(title: title, message: messageNode.extractText(), buttons: buttons),
                    content: nil,
                    onDismiss: { isPresented.wrappedValue = false }
                ))
            }
            return child
        }
    }

    func alert<A: View>(
        _ title: String,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> A
    ) -> some View {
        alert(title, isPresented: isPresented, actions: actions, message: { EmptyView() })
    }

    func alert<A: View, M: View>(
        _ title: Text,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> A,
        @ViewBuilder message: () -> M
    ) -> some View {
        alert(title.content, isPresented: isPresented, actions: actions, message: message)
    }

    func alert<A: View>(
        _ title: Text,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> A
    ) -> some View {
        alert(title.content, isPresented: isPresented, actions: actions, message: { EmptyView() })
    }

    func alert<A: View, M: View>(
        _ titleKey: LocalizedStringKey,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> A,
        @ViewBuilder message: () -> M
    ) -> some View {
        alert(titleKey.key, isPresented: isPresented, actions: actions, message: message)
    }

    func alert<A: View>(
        _ titleKey: LocalizedStringKey,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> A
    ) -> some View {
        alert(titleKey.key, isPresented: isPresented, actions: actions, message: { EmptyView() })
    }

    #if canImport(Darwin) || PIKI_SDK_BUILD
    func alert<A: View, M: View>(
        _ titleResource: LocalizedStringResource,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> A,
        @ViewBuilder message: () -> M
    ) -> some View {
        alert(String(localized: titleResource), isPresented: isPresented, actions: actions, message: message)
    }

    func alert<A: View>(
        _ titleResource: LocalizedStringResource,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> A
    ) -> some View {
        alert(String(localized: titleResource), isPresented: isPresented, actions: actions, message: { EmptyView() })
    }

    func alert<T, A: View, M: View>(
        _ titleResource: LocalizedStringResource,
        isPresented: Binding<Bool>,
        presenting data: T?,
        @ViewBuilder actions: (T) -> A,
        @ViewBuilder message: (T) -> M
    ) -> some View {
        alert(String(localized: titleResource), isPresented: isPresented, presenting: data, actions: actions, message: message)
    }

    func alert<T, A: View>(
        _ titleResource: LocalizedStringResource,
        isPresented: Binding<Bool>,
        presenting data: T?,
        @ViewBuilder actions: (T) -> A
    ) -> some View {
        alert(String(localized: titleResource), isPresented: isPresented, presenting: data, actions: actions, message: { _ in EmptyView() })
    }

    func alert<Item, A: View, M: View>(
        _ titleResource: LocalizedStringResource,
        item: Binding<Item?>,
        @ViewBuilder actions: (Item) -> A,
        @ViewBuilder message: (Item) -> M
    ) -> some View {
        let isPresented = Binding<Bool>(
            get: { item.wrappedValue != nil },
            set: { if !$0 { item.wrappedValue = nil } }
        )
        return alert(String(localized: titleResource), isPresented: isPresented, presenting: item.wrappedValue, actions: actions, message: message)
    }
    #endif

    func alert<T, A: View, M: View>(
        _ title: String,
        isPresented: Binding<Bool>,
        presenting data: T?,
        @ViewBuilder actions: (T) -> A,
        @ViewBuilder message: (T) -> M
    ) -> some View {
        let contentView: AnyView? = data.map { AnyView(actions($0)) }
        let msgView: AnyView? = data.map { AnyView(message($0)) }
        return alert(title, isPresented: isPresented, actions: { contentView }, message: { msgView })
    }

    func alert<T, A: View>(
        _ title: String,
        isPresented: Binding<Bool>,
        presenting data: T?,
        @ViewBuilder actions: (T) -> A
    ) -> some View {
        alert(title, isPresented: isPresented, presenting: data, actions: actions, message: { _ in EmptyView() })
    }

    func alert<T, A: View, M: View>(
        _ title: Text,
        isPresented: Binding<Bool>,
        presenting data: T?,
        @ViewBuilder actions: (T) -> A,
        @ViewBuilder message: (T) -> M
    ) -> some View {
        alert(title.content, isPresented: isPresented, presenting: data, actions: actions, message: message)
    }

    func alert<T, A: View>(
        _ title: Text,
        isPresented: Binding<Bool>,
        presenting data: T?,
        @ViewBuilder actions: (T) -> A
    ) -> some View {
        alert(title.content, isPresented: isPresented, presenting: data, actions: actions, message: { _ in EmptyView() })
    }

    func alert<T, A: View, M: View>(
        _ titleKey: LocalizedStringKey,
        isPresented: Binding<Bool>,
        presenting data: T?,
        @ViewBuilder actions: (T) -> A,
        @ViewBuilder message: (T) -> M
    ) -> some View {
        alert(titleKey.key, isPresented: isPresented, presenting: data, actions: actions, message: message)
    }

    func alert<Item, A: View, M: View>(
        _ title: Text,
        item: Binding<Item?>,
        @ViewBuilder actions: (Item) -> A,
        @ViewBuilder message: (Item) -> M
    ) -> some View {
        let isPresented = Binding<Bool>(
            get: { item.wrappedValue != nil },
            set: { if !$0 { item.wrappedValue = nil } }
        )
        return alert(title.content, isPresented: isPresented, presenting: item.wrappedValue, actions: actions, message: message)
    }

    func confirmationDialog<A: View>(
        _ title: String,
        isPresented: Binding<Bool>,
        @ViewBuilder actions: () -> A
    ) -> some View {
        alert(title, isPresented: isPresented, actions: actions)
    }
}

private func _extractAlertButtons(from node: RenderNode) -> [PikiAlertButton] {
    var result: [PikiAlertButton] = []
    if case .button(let labelText, _, let role, _, _, let action) = node.kind {
        let title = labelText ?? node.extractText() ?? "OK"
        result.append(PikiAlertButton(title: title, role: role, action: action))
    } else {
        for child in node.children {
            result.append(contentsOf: _extractAlertButtons(from: child))
        }
    }
    return result
}

// MARK: - Accessibility, Environment, Identity, Scroll & Tabs

public extension View {
    func accessibilityIdentifier(_ identifier: String) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.accessibilityIdentifier = identifier
            return child
        }
    }

    func accessibilityLabel(_ label: String) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.accessibilityLabel = label
            return child
        }
    }

    func accessibilityLabel(_ labelKey: LocalizedStringKey) -> some View {
        accessibilityLabel(labelKey.key)
    }

    func accessibilityValue(_ value: String) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.accessibilityValue = value
            return child
        }
    }

    func accessibilityHidden(_ hidden: Bool) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.accessibilityHidden = hidden
            return child
        }
    }

    func environment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>, _ value: V) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            var env = EnvironmentValues(storage: context.environment, context: context)
            env[keyPath: keyPath] = value
            let savedEnv = context.environment
            let savedScheme = context.colorScheme
            context.environment = env.storage
            if let scheme = value as? ColorScheme {
                context.colorScheme = (scheme == .dark) ? .dark : .light
            }
            defer {
                context.environment = savedEnv
                context.colorScheme = savedScheme
            }
            return renderChild()
        }
    }

    func environment<T: AnyObject & Observable>(_ object: T?) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            context.withChildEnvironment({ storage in
                if let object {
                    storage.objects[ObjectIdentifier(T.self)] = object
                } else {
                    storage.objects.removeValue(forKey: ObjectIdentifier(T.self))
                }
            }) {
                renderChild()
            }
        }
    }

    func preferredColorScheme(_ colorScheme: ColorScheme?) -> some View {
        _PikiModifierView(content: self) { context, _, renderChild in
            let prev = context.colorScheme
            if let colorScheme {
                context.colorScheme = (colorScheme == .dark) ? .dark : .light
            }
            defer { context.colorScheme = prev }
            return renderChild()
        }
    }

    func defaultScrollAnchor(_ anchor: UnitPoint?) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            if anchor == .bottom, case .scrollView(let axes, let shows, _) = child.kind {
                child.kind = .scrollView(axes: axes, showsIndicators: shows, defaultAnchorBottom: true)
            }
            return child
        }
    }

    func tag<V: Hashable>(_ tag: V) -> some View {
        _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            child.tabTag = AnyHashable(tag)
            return child
        }
    }

    func tabItem<V: View>(@ViewBuilder _ label: () -> V) -> some View {
        let labelView = label()
        return _PikiModifierView(content: self) { context, path, renderChild in
            let child = renderChild()
            let labelNode = pikiRenderView(labelView, context: context, path: "\(path)/tabItem")
            let imageInfo = labelNode.extractImageInfo()
            child.tabItemTitle = labelNode.tabItemTitle ?? labelNode.extractText()
            child.tabItemSystemImage = labelNode.tabItemSystemImage ?? imageInfo?.systemName
            child.tabItemImageName = labelNode.tabItemImageName ?? imageInfo?.assetName
            child.tabItemImageBase64PNG = labelNode.tabItemImageBase64PNG ?? imageInfo?.base64PNG
            return child
        }
    }

    func id<ID: Hashable>(_ id: ID) -> some View {
        _PikiModifierView(content: self) { context, path, _ in
            pikiRenderView(self, context: context, path: "\(path)/id(\(id))")
        }
    }

    func minimumScaleFactor(_ factor: CGFloat) -> some View {
        self
    }

    func matchedGeometryEffect<ID: Hashable>(
        id: ID,
        in namespace: Namespace.ID,
        properties: MatchedGeometryProperties = .frame,
        anchor: UnitPoint = .center,
        isSource: Bool = true
    ) -> some View {
        self
    }

    func listRowBackground<V: View>(_ view: V?) -> some View { self }
    func listRowInsets(_ insets: EdgeInsets?) -> some View { self }
    func listRowSeparator(_ visibility: Visibility, edges: VerticalEdge.Set = .all) -> some View { self }
    func scrollDisabled(_ disabled: Bool) -> some View { self }

    func foregroundStyle<S1: ShapeStyle, S2: ShapeStyle>(_ primary: S1, _ secondary: S2) -> some View {
        foregroundStyle(primary)
    }

    func foregroundStyle<S1: ShapeStyle, S2: ShapeStyle, S3: ShapeStyle>(_ primary: S1, _ secondary: S2, _ tertiary: S3) -> some View {
        foregroundStyle(primary)
    }

    func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center) -> some View {
        containerRelativeFrame(axes, count: 1, span: 1, spacing: 0, alignment: alignment)
    }

    func containerRelativeFrame(_ axes: Axis.Set, count: Int, span: Int = 1, spacing: CGFloat, alignment: Alignment = .center) -> some View {
        var pikiAxes: PikiAxisSet = []
        if axes.contains(.horizontal) { pikiAxes.insert(.horizontal) }
        if axes.contains(.vertical) { pikiAxes.insert(.vertical) }
        let pikiAlign = alignment.piki
        let c = max(1, count)
        let s = max(1, span)
        let sp = Double(spacing)
        return _PikiModifierView(content: self) { _, path, renderChild in
            RenderNode(
                path: path,
                kind: .containerRelativeFrame(
                    axes: pikiAxes,
                    alignment: pikiAlign,
                    count: c,
                    span: s,
                    spacing: sp,
                    lengthTransform: nil
                ),
                children: [renderChild()]
            )
        }
    }

    func containerRelativeFrame(_ axes: Axis.Set, alignment: Alignment = .center, _ length: @escaping (CGFloat, Axis) -> CGFloat) -> some View {
        var pikiAxes: PikiAxisSet = []
        if axes.contains(.horizontal) { pikiAxes.insert(.horizontal) }
        if axes.contains(.vertical) { pikiAxes.insert(.vertical) }
        let pikiAlign = alignment.piki
        return _PikiModifierView(content: self) { _, path, renderChild in
            RenderNode(
                path: path,
                kind: .containerRelativeFrame(
                    axes: pikiAxes,
                    alignment: pikiAlign,
                    count: 1,
                    span: 1,
                    spacing: 0,
                    lengthTransform: { containerLen, axis in
                        let swiftAxis: Axis = axis.contains(.horizontal) ? .horizontal : .vertical
                        return Double(length(CGFloat(containerLen), swiftAxis))
                    }
                ),
                children: [renderChild()]
            )
        }
    }

    func scrollTargetLayout(isEnabled: Bool = true) -> some View { self }
    func scrollTargetBehavior<T: ScrollTargetBehavior>(_ behavior: T) -> some View { self }
    func scrollPosition<ID: Hashable>(id: Binding<ID?>, anchor: UnitPoint? = nil) -> some View { self }

    func onScrollGeometryChange<T: Equatable>(
        for type: T.Type,
        of transform: @escaping (ScrollGeometry) -> T,
        action: @escaping (_ oldValue: T, _ newValue: T) -> Void
    ) -> some View {
        self
    }

    func contextMenu<MenuItems: View>(@ViewBuilder menuItems: () -> MenuItems) -> some View { self }
    func contextMenu<M: View, P: View>(@ViewBuilder menuItems: () -> M, @ViewBuilder preview: () -> P) -> some View { self }

    func onLongPressGesture(
        minimumDuration: Double = 0.5,
        maximumDistance: CGFloat = 10,
        perform action: @escaping () -> Void,
        onPressingChanged: ((Bool) -> Void)? = nil
    ) -> some View {
        self
    }

    func textSelection<S: TextSelectability>(_ selectability: S) -> some View { self }
    func symbolRenderingMode(_ mode: SymbolRenderingMode?) -> some View { self }
    func tabViewStyle<S: TabViewStyle>(_ style: S) -> some View {
        let isPage = (style is PageTabViewStyle)
        return _PikiModifierView(content: self) { _, _, renderChild in
            let child = renderChild()
            if isPage { child.hideTabBar = true }
            return child
        }
    }
    func datePickerStyle<S: DatePickerStyle>(_ style: S) -> some View { self }

    func sensoryFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T) -> some View { self }
    func sensoryFeedback<T: Equatable>(trigger: T, _ feedback: @escaping (_ oldValue: T, _ newValue: T) -> SensoryFeedback?) -> some View { self }
    func sensoryFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T, condition: @escaping (_ oldValue: T, _ newValue: T) -> Bool) -> some View { self }
}

public extension View where Self: Equatable {
    func equatable() -> EquatableView<Self> {
        EquatableView(content: self)
    }
}

public struct MatchedGeometryProperties: OptionSet, Sendable, Hashable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let position = MatchedGeometryProperties(rawValue: 1 << 0)
    public static let size = MatchedGeometryProperties(rawValue: 1 << 1)
    public static let frame: MatchedGeometryProperties = [.position, .size]
}

// MARK: - UIViewRepresentable & UIViewControllerRepresentable

public struct UIViewRepresentableContext<Representable: UIViewRepresentable> {
    public let coordinator: Representable.Coordinator
    public let environment: EnvironmentValues

    public init(coordinator: Representable.Coordinator, environment: EnvironmentValues = EnvironmentValues()) {
        self.coordinator = coordinator
        self.environment = environment
    }
}

public protocol UIViewRepresentable: View {
    associatedtype UIViewType
    associatedtype Coordinator = Void
    typealias Context = UIViewRepresentableContext<Self>

    func makeUIView(context: Context) -> UIViewType
    func updateUIView(_ uiView: UIViewType, context: Context)
    func makeCoordinator() -> Coordinator
    static func dismantleUIView(_ uiView: UIViewType, coordinator: Coordinator)
}

private final class _UIViewRepBox<C, V> {
    let coordinator: C
    let uiView: V
    var lastTraitKey: String = ""
    init(coordinator: C, uiView: V) {
        self.coordinator = coordinator
        self.uiView = uiView
    }
}

public extension UIViewRepresentable {
    var body: Never { fatalError() }

    func makeCoordinator() -> Void where Coordinator == Void { () }
    static func dismantleUIView(_ uiView: UIViewType, coordinator: Coordinator) {}

    internal func _pikiRenderRepresentable(context: RenderContext, path: String) -> RenderNode {
        let storageKey = "\(path)/uiviewrep"
        let env = EnvironmentValues(storage: context.environment, context: context)
        let currentTraits = UITraitCollection(
            userInterfaceStyle: context.colorScheme == .dark ? .dark : .light,
            userInterfaceIdiom: context.device.id.hasPrefix("ipad") ? .pad : .phone,
            displayScale: CGFloat(context.device.scale),
            verticalBarEdge: context.device.isFoldable ? .trailing : .unspecified
        )
        UITraitCollection.current = currentTraits
        UIScreen.pikiUpdateMain(width: context.device.width, height: context.device.height, scale: context.device.scale)

        var isNew = false
        let box: _UIViewRepBox<Coordinator, UIViewType> = context.stateStore.readOrInit(key: storageKey) {
            isNew = true
            let coord = makeCoordinator()
            let repCtx = UIViewRepresentableContext<Self>(coordinator: coord, environment: env)
            let v = makeUIView(context: repCtx)
            return _UIViewRepBox(coordinator: coord, uiView: v)
        }
        if let uiView = box.uiView as? UIView {
            let traitKey = "\(currentTraits.userInterfaceStyle.rawValue):\(currentTraits.userInterfaceIdiom.rawValue):\(currentTraits.displayScale):\(currentTraits.verticalBarEdge.rawValue)"
            let traitsChanged = box.lastTraitKey != traitKey
            if isNew || traitsChanged {
                box.lastTraitKey = traitKey
                let host = context.host
                let needsDidMove = isNew
                let devW = context.device.width
                let devH = context.device.height
                let attachAndSync: @MainActor () -> Void = {
                    let win = UIWindow.pikiSharedWindow
                    win.frame = CGRect(x: 0, y: 0, width: devW, height: devH)
                    if uiView.window == nil {
                        win.addSubview(uiView)
                    } else if needsDidMove {
                        uiView.didMoveToWindow()
                    }
                    uiView.pikiSyncTraitCollection(currentTraits)
                }
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        attachAndSync()
                    }
                } else {
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            attachAndSync()
                            host?.markDirty()
                        }
                    }
                }
            }
        }
        let repCtx = UIViewRepresentableContext<Self>(coordinator: box.coordinator, environment: env)
        updateUIView(box.uiView, context: repCtx)

        if let field = box.uiView as? UITextField {
            return MainActor.assumeIsolated {
                let ph = field.attributedPlaceholder?.string ?? field.placeholder ?? ""
                let currentText = field.text ?? ""
                var fontSpec = context.inheritedFont
                if let uf = field.font {
                    fontSpec.size = Double(uf.pointSize)
                }
                let textColor = context.effectiveForegroundColor()
                let node = RenderNode(
                    path: path,
                    kind: .textField(
                        placeholder: ph,
                        text: currentText,
                        isSecure: field.isSecureTextEntry,
                        font: fontSpec,
                        textColor: textColor,
                        onUpdate: { newText in
                            MainActor.assumeIsolated {
                                field.text = newText
                                field.sendActions(for: .editingChanged)
                                NotificationCenter.default.post(name: UITextField.textDidChangeNotification, object: field)
                            }
                        },
                        onSubmit: {
                            MainActor.assumeIsolated {
                                _ = field.delegate?.textFieldShouldReturn?(field)
                            }
                        }
                    )
                )
                node.isPlainTextField = true
                node.isDisabled = context.inheritedDisabled || !field.isEnabled
                if let aLabel = field.accessibilityLabel, !aLabel.isEmpty {
                    node.accessibilityLabel = aLabel
                }
                if let aId = field.accessibilityIdentifier, !aId.isEmpty {
                    node.accessibilityIdentifier = aId
                }
                return node
            }
        }

        return RenderNode(path: path, kind: .empty)
    }
}

public struct UIViewControllerRepresentableContext<Representable: UIViewControllerRepresentable> {
    public let coordinator: Representable.Coordinator
    public let environment: EnvironmentValues

    public init(coordinator: Representable.Coordinator, environment: EnvironmentValues = EnvironmentValues()) {
        self.coordinator = coordinator
        self.environment = environment
    }
}

public protocol UIViewControllerRepresentable: View {
    associatedtype UIViewControllerType
    associatedtype Coordinator = Void
    typealias Context = UIViewControllerRepresentableContext<Self>

    func makeUIViewController(context: Context) -> UIViewControllerType
    func updateUIViewController(_ uiViewController: UIViewControllerType, context: Context)
    func makeCoordinator() -> Coordinator
    static func dismantleUIViewController(_ uiViewController: UIViewControllerType, coordinator: Coordinator)
}

public extension UIViewControllerRepresentable {
    var body: Never { fatalError() }

    func makeCoordinator() -> Void where Coordinator == Void { () }
    static func dismantleUIViewController(_ uiViewController: UIViewControllerType, coordinator: Coordinator) {}
}
