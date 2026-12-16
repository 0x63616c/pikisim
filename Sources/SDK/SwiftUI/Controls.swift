import Foundation
import PikiProtocol
import PikiRuntime

#if PIKI_SDK_BUILD
import UIKit
#else
import PikiUIKit
#endif

// MARK: - LocalizedStringKey & Text

public struct LocalizedStringKey: ExpressibleByStringLiteral, ExpressibleByStringInterpolation, Equatable, Hashable, Sendable {
    public let key: String

    public init(_ value: String) {
        self.key = value
    }

    public init(stringLiteral value: String) {
        self.key = value
    }

    public struct StringInterpolation: StringInterpolationProtocol {
        var output: String = ""

        public init(literalCapacity: Int, interpolationCount: Int) {
            output.reserveCapacity(literalCapacity)
        }

        public mutating func appendLiteral(_ literal: String) {
            output.append(literal)
        }

        public mutating func appendInterpolation<T>(_ value: T) {
            output.append(String(describing: value))
        }
    }

    public init(stringInterpolation: StringInterpolation) {
        self.key = stringInterpolation.output
    }
}

public struct Text: View, Equatable, Sendable, _PikiRenderable {
    public typealias Body = Never
    public let content: String
    var explicitFont: Font?
    var explicitWeight: Font.Weight?
    var explicitItalic: Bool = false
    var explicitColor: Color?

    public init<S: StringProtocol>(_ content: S) {
        self.content = String(content)
    }

    public init(verbatim content: String) {
        self.content = content
    }

    public init(_ key: LocalizedStringKey, tableName: String? = nil, bundle: Bundle? = nil, comment: StaticString? = nil) {
        self.content = key.key
    }

    public init(_ attributedContent: AttributedString) {
        self.content = String(attributedContent.characters)
    }

    public struct LineStyle: Hashable, Sendable {
        public static let single = LineStyle()
        public init() {}
    }

    #if canImport(Darwin) || PIKI_SDK_BUILD
    public init(_ resource: LocalizedStringResource) {
        self.content = String(localized: resource)
    }
    #endif

    public init<F: FormatStyle>(_ input: F.FormatInput, format: F) where F.FormatOutput == String {
        self.content = format.format(input)
    }

    public static func + (lhs: Text, rhs: Text) -> Text {
        var combined = Text(verbatim: lhs.content + rhs.content)
        combined.explicitFont = lhs.explicitFont ?? rhs.explicitFont
        combined.explicitWeight = lhs.explicitWeight ?? rhs.explicitWeight
        combined.explicitItalic = lhs.explicitItalic || rhs.explicitItalic
        combined.explicitColor = lhs.explicitColor ?? rhs.explicitColor
        return combined
    }

    public func font(_ font: Font?) -> Text {
        var copy = self
        copy.explicitFont = font
        return copy
    }

    public func fontWeight(_ weight: Font.Weight?) -> Text {
        var copy = self
        copy.explicitWeight = weight
        return copy
    }

    public func bold(_ isActive: Bool = true) -> Text {
        var copy = self
        if isActive { copy.explicitWeight = .bold }
        return copy
    }

    public func italic(_ isActive: Bool = true) -> Text {
        var copy = self
        copy.explicitItalic = isActive
        return copy
    }

    public func foregroundColor(_ color: Color?) -> Text {
        var copy = self
        copy.explicitColor = color
        return copy
    }

    public func foregroundStyle<S: ShapeStyle>(_ style: S) -> Text {
        var copy = self
        if let color = style as? Color {
            copy.explicitColor = color
        }
        return copy
    }

    public func underline(_ isActive: Bool = true, color: Color? = nil) -> Text { self }
    public func strikethrough(_ isActive: Bool = true, color: Color? = nil) -> Text { self }
    public func kerning(_ kerning: CGFloat) -> Text { self }
    public func tracking(_ tracking: CGFloat) -> Text { self }
    public func monospacedDigit() -> Text { self }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        var fontSpec = explicitFont?.spec ?? context.inheritedFont
        let env = EnvironmentValues(storage: context.environment, context: context)
        fontSpec.size *= Double(env.dynamicTypeSize.pikiScaleFactor)
        if let explicitWeight {
            fontSpec.weight = explicitWeight.pikiWeight
        }
        if explicitItalic {
            fontSpec.italic = true
        }
        let color = explicitColor?._pikiResolveColor(context: context) ?? context.effectiveForegroundColor()
        return RenderNode(
            path: path,
            kind: .text(
                content: content,
                font: fontSpec,
                color: color,
                alignment: context.inheritedTextAlignment,
                lineLimit: context.inheritedLineLimit
            )
        )
    }
}

// MARK: - Image & Label

public struct Image: View, Sendable, _PikiRenderable {
    public typealias Body = Never

    public enum TemplateRenderingMode: Hashable, Sendable {
        case original
        case template
    }

    public enum Interpolation: Hashable, Sendable {
        case none
        case low
        case medium
        case high
    }

    public enum Scale: Hashable, Sendable {
        case small
        case medium
        case large
    }

    public enum Orientation: UInt8, CaseIterable, Hashable, Sendable {
        case up, upMirrored, down, downMirrored, left, leftMirrored, right, rightMirrored
    }

    public let name: String?
    public let systemName: String?
    public let base64PNG: String?
    var isResizable: Bool = false
    var contentMode: ContentMode = .fit
    var renderingModeValue: TemplateRenderingMode?

    public init(_ name: String, bundle: Bundle? = nil) {
        self.name = name
        self.systemName = nil
        self.base64PNG = nil
    }

    public init(systemName: String) {
        self.name = nil
        self.systemName = systemName
        self.base64PNG = nil
    }

    public init(decorative name: String, bundle: Bundle? = nil) {
        self.name = name
        self.systemName = nil
        self.base64PNG = nil
    }

    public init(uiImage: UIImage) {
        self.name = uiImage.assetName
        self.systemName = uiImage.systemName
        self.base64PNG = uiImage.pngData()?.base64EncodedString()
    }

    public init(_ cgImage: CGImage, scale: CGFloat, orientation: Image.Orientation = .up, label: Text) {
        _ = (orientation, label)
        self.name = nil
        self.systemName = nil
        self.base64PNG = UIImage(cgImage: cgImage, scale: scale, orientation: .up).pngData()?.base64EncodedString()
    }

    public init(decorative cgImage: CGImage, scale: CGFloat, orientation: Image.Orientation = .up) {
        _ = orientation
        self.name = nil
        self.systemName = nil
        self.base64PNG = UIImage(cgImage: cgImage, scale: scale, orientation: .up).pngData()?.base64EncodedString()
    }

    public func symbolRenderingMode(_ mode: SymbolRenderingMode?) -> Image {
        self
    }

    public func resizable(capInsets: EdgeInsets = EdgeInsets()) -> Image {
        var copy = self
        copy.isResizable = true
        return copy
    }

    public func renderingMode(_ renderingMode: TemplateRenderingMode?) -> Image {
        var copy = self
        copy.renderingModeValue = renderingMode
        return copy
    }

    public func interpolation(_ interpolation: Interpolation) -> Image {
        self
    }

    public func antialiased(_ isAntialiased: Bool) -> Image {
        self
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let tint: PikiColor?
        if renderingModeValue == .original {
            tint = nil
        } else if renderingModeValue == .template || systemName != nil {
            tint = context.inheritedForegroundColor ?? context.inheritedTintColor ?? context.defaultPrimaryColor()
        } else if base64PNG != nil {
            // Bitmap photos (UIImage / CGImage) default to original colors in SwiftUI unless explicitly .template.
            tint = nil
        } else {
            tint = context.inheritedForegroundColor ?? context.inheritedTintColor ?? context.defaultPrimaryColor()
        }
        let node = RenderNode(
            path: path,
            kind: .image(
                name: name,
                systemName: systemName,
                base64PNG: base64PNG,
                resizable: isResizable,
                contentMode: contentMode.pikiString,
                tintColor: tint
            )
        )
        if systemName != nil {
            let scaleMul = context.inheritedImageScale ?? (context.inToolbar ? 1.18 : 1.0)
            node.symbolFontSize = context.inheritedFont.size * scaleMul
        }
        return node
    }
}

public struct Label<Title: View, Icon: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let title: Title
    public let icon: Icon
    private let titleText: String?
    private let iconSystemName: String?

    public init(@ViewBuilder title: () -> Title, @ViewBuilder icon: () -> Icon) {
        self.title = title()
        self.icon = icon()
        self.titleText = nil
        self.iconSystemName = nil
    }

    public init(_ title: String, systemImage: String) where Title == Text, Icon == Image {
        self.title = Text(title)
        self.icon = Image(systemName: systemImage)
        self.titleText = title
        self.iconSystemName = systemImage
    }

    public init(_ title: String, image: String) where Title == Text, Icon == Image {
        self.title = Text(title)
        self.icon = Image(image)
        self.titleText = title
        self.iconSystemName = nil
    }

    public init(_ titleKey: LocalizedStringKey, systemImage: String) where Title == Text, Icon == Image {
        self.title = Text(titleKey)
        self.icon = Image(systemName: systemImage)
        self.titleText = titleKey.key
        self.iconSystemName = systemImage
    }

    public init(_ titleKey: LocalizedStringKey, image: String) where Title == Text, Icon == Image {
        self.title = Text(titleKey)
        self.icon = Image(image)
        self.titleText = titleKey.key
        self.iconSystemName = nil
    }

    public init(_ title: String, image: ImageResource) where Title == Text, Icon == Image {
        self.title = Text(title)
        self.icon = Image(image)
        self.titleText = title
        self.iconSystemName = nil
    }

    public init(_ titleKey: LocalizedStringKey, image: ImageResource) where Title == Text, Icon == Image {
        self.title = Text(titleKey)
        self.icon = Image(image)
        self.titleText = titleKey.key
        self.iconSystemName = nil
    }

    #if canImport(Darwin) || PIKI_SDK_BUILD
    public init(_ title: LocalizedStringResource, systemImage: String) where Title == Text, Icon == Image {
        let s = String(localized: title)
        self.title = Text(verbatim: s)
        self.icon = Image(systemName: systemImage)
        self.titleText = s
        self.iconSystemName = systemImage
    }

    public init(_ title: LocalizedStringResource, image: String) where Title == Text, Icon == Image {
        let s = String(localized: title)
        self.title = Text(verbatim: s)
        self.icon = Image(image)
        self.titleText = s
        self.iconSystemName = nil
    }

    public init(_ title: LocalizedStringResource, image: ImageResource) where Title == Text, Icon == Image {
        let s = String(localized: title)
        self.title = Text(verbatim: s)
        self.icon = Image(image)
        self.titleText = s
        self.iconSystemName = nil
    }
    #endif

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let iconNode = pikiRenderView(icon, context: context, path: "\(path)/icon")
        let titleNode = pikiRenderView(title, context: context, path: "\(path)/title")
        let resolvedTitle = titleText ?? titleNode.extractText()
        let styleMode = context.inheritedLabelStyle
        let iconIsEmpty: Bool
        if case .empty = iconNode.kind { iconIsEmpty = true } else { iconIsEmpty = false }

        if styleMode == .titleOnly {
            titleNode.tabItemTitle = resolvedTitle
            titleNode.tabItemSystemImage = iconSystemName
            return titleNode
        }
        if (styleMode == .iconOnly || (styleMode == .automatic && context.inToolbar)) && !iconIsEmpty {
            iconNode.accessibilityLabel = iconNode.accessibilityLabel ?? resolvedTitle
            iconNode.tabItemTitle = resolvedTitle
            iconNode.tabItemSystemImage = iconSystemName
            return iconNode
        }
        let node = RenderNode(
            path: path,
            kind: .hstack(alignment: .center, spacing: 6),
            children: [iconNode, titleNode]
        )
        node.tabItemTitle = resolvedTitle
        node.tabItemSystemImage = iconSystemName
        return node
    }
}

public typealias _PikiLabelView<T: View, I: View> = Label<T, I>

// MARK: - Button

public struct Button<Label: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let role: ButtonRole?
    public let action: () -> Void
    public let label: Label
    private let labelText: String?

    public init(action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.role = nil
        self.action = action
        self.label = label()
        self.labelText = nil
    }

    public init(role: ButtonRole?, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.role = role
        self.action = action
        self.label = label()
        self.labelText = nil
    }

    public init<S: StringProtocol>(_ title: S, action: @escaping () -> Void) where Label == Text {
        let s = String(title)
        self.role = nil
        self.action = action
        self.label = Text(s)
        self.labelText = s
    }

    public init<S: StringProtocol>(_ title: S, role: ButtonRole?, action: @escaping () -> Void) where Label == Text {
        let s = String(title)
        self.role = role
        self.action = action
        self.label = Text(s)
        self.labelText = s
    }

    public init(_ titleKey: LocalizedStringKey, action: @escaping () -> Void) where Label == Text {
        self.role = nil
        self.action = action
        self.label = Text(titleKey.key)
        self.labelText = titleKey.key
    }

    public init(_ titleKey: LocalizedStringKey, role: ButtonRole?, action: @escaping () -> Void) where Label == Text {
        self.role = role
        self.action = action
        self.label = Text(titleKey.key)
        self.labelText = titleKey.key
    }

    #if canImport(Darwin) || PIKI_SDK_BUILD
    public init(_ titleResource: LocalizedStringResource, role: ButtonRole? = nil, action: @escaping () -> Void) where Label == Text {
        let s = String(localized: titleResource)
        self.role = role
        self.action = action
        self.label = Text(verbatim: s)
        self.labelText = s
    }

    public init(_ titleResource: LocalizedStringResource, systemImage: String, role: ButtonRole? = nil, action: @escaping () -> Void) where Label == _PikiLabelView<Text, Image> {
        let s = String(localized: titleResource)
        self.role = role
        self.action = action
        self.label = _PikiLabelView(s, systemImage: systemImage)
        self.labelText = s
    }
    #endif

    public init<S: StringProtocol>(_ title: S, systemImage: String, role: ButtonRole? = nil, action: @escaping () -> Void) where Label == _PikiLabelView<Text, Image> {
        let s = String(title)
        self.role = role
        self.action = action
        self.label = _PikiLabelView(s, systemImage: systemImage)
        self.labelText = s
    }

    public init(_ titleKey: LocalizedStringKey, systemImage: String, role: ButtonRole? = nil, action: @escaping () -> Void) where Label == _PikiLabelView<Text, Image> {
        self.role = role
        self.action = action
        self.label = _PikiLabelView(titleKey, systemImage: systemImage)
        self.labelText = titleKey.key
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let style = context.inheritedButtonStyle
        let tint = context.inheritedTintColor
        let explicitFg = context.inheritedForegroundColor

        if let customStyle = context.inheritedCustomButtonStyle {
            let capturedLabel = label
            let styledBody = customStyle({ ctx, lblPath in
                pikiRenderView(capturedLabel, context: ctx, path: lblPath)
            }, false, role?.piki, context, path)
            let node = RenderNode(
                path: path,
                kind: .button(
                    labelText: labelText ?? styledBody.extractText(),
                    style: .plain,
                    role: role?.piki,
                    tintColor: tint ?? (role == .destructive ? .red : .blue),
                    foregroundColor: explicitFg ?? context.defaultPrimaryColor(),
                    action: action
                ),
                children: [styledBody]
            )
            node.isDisabled = context.inheritedDisabled
            return node
        }

        let labelColor: PikiColor
        if style == .borderedProminent {
            labelColor = .white
        } else if role == .destructive {
            labelColor = .red
        } else if let explicitFg {
            labelColor = explicitFg
        } else {
            labelColor = tint ?? .blue
        }

        let savedFg = context.inheritedForegroundColor
        let savedFont = context.inheritedFont
        context.inheritedForegroundColor = labelColor
        if style == .borderedProminent || style == .bordered {
            if context.inheritedFont.weight == .regular {
                context.inheritedFont.weight = .medium
            }
        }
        let labelNode = pikiRenderView(label, context: context, path: "\(path)/label")
        context.inheritedForegroundColor = savedFg
        context.inheritedFont = savedFont

        let node = RenderNode(
            path: path,
            kind: .button(
                labelText: labelText,
                style: style,
                role: role?.piki,
                tintColor: tint ?? (role == .destructive ? .red : .blue),
                foregroundColor: labelColor,
                action: action
            ),
            children: [labelNode]
        )
        node.isDisabled = context.inheritedDisabled
        return node
    }
}

// MARK: - TextField, SecureField, TextEditor

public struct TextField<Label: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let placeholder: String
    public let text: Binding<String>
    public let axis: Axis

    public init<S: StringProtocol>(_ title: S, text: Binding<String>, axis: Axis = .horizontal) where Label == Text {
        self.placeholder = String(title)
        self.text = text
        self.axis = axis
    }

    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, axis: Axis = .horizontal) where Label == Text {
        self.placeholder = titleKey.key
        self.text = text
        self.axis = axis
    }

    public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text?, axis: Axis = .horizontal) where Label == Text {
        self.placeholder = prompt?.content ?? String(title)
        self.text = text
        self.axis = axis
    }

    public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text?, axis: Axis = .horizontal) where Label == Text {
        self.placeholder = prompt?.content ?? titleKey.key
        self.text = text
        self.axis = axis
    }

    public init(text: Binding<String>, prompt: Text? = nil, axis: Axis = .horizontal, @ViewBuilder label: () -> Label) {
        self.placeholder = prompt?.content ?? ""
        self.text = text
        self.axis = axis
        _ = label()
    }

    #if canImport(Darwin) || PIKI_SDK_BUILD
    public init(_ titleResource: LocalizedStringResource, text: Binding<String>, prompt: Text? = nil, axis: Axis = .horizontal) where Label == Text {
        self.placeholder = prompt?.content ?? String(localized: titleResource)
        self.text = text
        self.axis = axis
    }
    #endif

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let binding = self.text
        let node = RenderNode(
            path: path,
            kind: .textField(
                placeholder: placeholder,
                text: binding.wrappedValue,
                isSecure: false,
                font: context.inheritedFont,
                textColor: context.effectiveForegroundColor(),
                onUpdate: { newText in
                    binding.wrappedValue = newText
                },
                onSubmit: nil
            )
        )
        node.isDisabled = context.inheritedDisabled
        node.isPlainTextField = !context.inheritedTextFieldRounded
        node.isMultilineTextField = (axis == .vertical)
        return node
    }
}

public struct SecureField<Label: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let placeholder: String
    public let text: Binding<String>

    public init<S: StringProtocol>(_ title: S, text: Binding<String>) where Label == Text {
        self.placeholder = String(title)
        self.text = text
    }

    public init(_ titleKey: LocalizedStringKey, text: Binding<String>) where Label == Text {
        self.placeholder = titleKey.key
        self.text = text
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let binding = self.text
        let node = RenderNode(
            path: path,
            kind: .textField(
                placeholder: placeholder,
                text: binding.wrappedValue,
                isSecure: true,
                font: context.inheritedFont,
                textColor: context.effectiveForegroundColor(),
                onUpdate: { newText in
                    binding.wrappedValue = newText
                },
                onSubmit: nil
            )
        )
        node.isDisabled = context.inheritedDisabled
        node.isPlainTextField = !context.inheritedTextFieldRounded
        return node
    }
}

public struct TextEditor: View, _PikiRenderable {
    public typealias Body = Never
    public let text: Binding<String>

    public init(text: Binding<String>) {
        self.text = text
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let binding = self.text
        let node = RenderNode(
            path: path,
            kind: .textField(
                placeholder: "",
                text: binding.wrappedValue,
                isSecure: false,
                font: context.inheritedFont,
                textColor: context.effectiveForegroundColor(),
                onUpdate: { newText in
                    binding.wrappedValue = newText
                },
                onSubmit: nil
            )
        )
        node.isDisabled = context.inheritedDisabled
        node.isPlainTextField = !context.inheritedTextFieldRounded
        node.isMultilineTextField = true
        return node
    }
}

// MARK: - Toggle

public struct Toggle<Label: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let isOn: Binding<Bool>
    public let label: Label
    private let labelText: String?

    public init(isOn: Binding<Bool>, @ViewBuilder label: () -> Label) {
        self.isOn = isOn
        self.label = label()
        self.labelText = nil
    }

    public init<S: StringProtocol>(_ title: S, isOn: Binding<Bool>) where Label == Text {
        let s = String(title)
        self.isOn = isOn
        self.label = Text(s)
        self.labelText = s
    }

    public init(_ titleKey: LocalizedStringKey, isOn: Binding<Bool>) where Label == Text {
        self.isOn = isOn
        self.label = Text(titleKey.key)
        self.labelText = titleKey.key
    }

    public init(_ configuration: ToggleStyleConfiguration) where Label == ToggleStyleConfiguration.Label {
        self.isOn = configuration.$isOn
        self.label = configuration.label
        self.labelText = nil
    }

    #if canImport(Darwin) || PIKI_SDK_BUILD
    public init(_ titleResource: LocalizedStringResource, isOn: Binding<Bool>) where Label == Text {
        let s = String(localized: titleResource)
        self.isOn = isOn
        self.label = Text(verbatim: s)
        self.labelText = s
    }
    #endif

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let binding = self.isOn
        if let customStyle = context.inheritedCustomToggleStyle {
            let capturedLabel = label
            let styledBody = customStyle(
                { ctx, lblPath in pikiRenderView(capturedLabel, context: ctx, path: lblPath) },
                { binding.wrappedValue },
                { binding.wrappedValue = $0 },
                context,
                path
            )
            styledBody.isDisabled = styledBody.isDisabled || context.inheritedDisabled
            return styledBody
        }
        let hideLabel = context.inheritedLabelsHidden
        let effectiveLabelText: String? = hideLabel ? nil : labelText
        let children: [RenderNode]
        if !hideLabel && labelText == nil {
            children = [pikiRenderView(label, context: context, path: "\(path)/label")]
        } else {
            children = []
        }
        let node = RenderNode(
            path: path,
            kind: .toggle(
                labelText: effectiveLabelText,
                isOn: binding.wrappedValue,
                font: context.inheritedFont,
                textColor: context.effectiveForegroundColor(),
                tintColor: context.inheritedTintColor ?? .green,
                onToggle: { newValue in
                    binding.wrappedValue = newValue
                }
            ),
            children: children
        )
        node.isDisabled = context.inheritedDisabled
        return node
    }
}

// MARK: - ProgressView, Spacer, Divider

public struct ProgressView<Label: View>: View, _PikiRenderable {
    public typealias Body = Never
    private let title: String?
    private let value: Double?

    public init() where Label == EmptyView {
        self.title = nil
        self.value = nil
    }

    public init(_ title: String) where Label == Text {
        self.title = title
        self.value = nil
    }

    public init(value: Double?, total: Double = 1.0) where Label == EmptyView {
        self.title = nil
        self.value = value.map { $0 / max(total, 0.0001) }
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        if title == nil && value == nil {
            let tint = context.inheritedTintColor ?? PikiColor(r: 0.62, g: 0.62, b: 0.65, a: 1.0)
            return RenderNode(
                path: path,
                kind: .image(
                    name: "sf:progress.spinner",
                    systemName: "progress.spinner",
                    base64PNG: nil,
                    resizable: false,
                    contentMode: "aspectFit",
                    tintColor: tint
                )
            )
        }
        let text = title ?? (value.map { "\(Int($0 * 100))%" } ?? "Loading...")
        return RenderNode(
            path: path,
            kind: .text(
                content: text,
                font: .footnote,
                color: context.defaultSecondaryColor(),
                alignment: .center,
                lineLimit: 1
            )
        )
    }
}

public struct Spacer: View, Sendable, _PikiRenderable {
    public typealias Body = Never
    public let minLength: CGFloat?

    public init(minLength: CGFloat? = nil) {
        self.minLength = minLength
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(path: path, kind: .spacer(minLength: minLength.map(Double.init)))
    }
}

public struct Divider: View, Sendable, _PikiRenderable {
    public typealias Body = Never
    public init() {}

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let color = context.colorScheme == .dark
            ? PikiColor(r: 0.24, g: 0.24, b: 0.26, a: 1.0)
            : PikiColor(r: 0.84, g: 0.84, b: 0.86, a: 1.0)
        return RenderNode(path: path, kind: .divider(color: color))
    }
}

// MARK: - ShareLink

public struct ShareLink<LabelContent: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let label: LabelContent
    private let itemDescription: String

    public init<Item>(item: Item, @ViewBuilder label: () -> LabelContent) {
        self.itemDescription = String(describing: item)
        self.label = label()
    }

    public init<Item>(item: Item, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> LabelContent) {
        self.itemDescription = String(describing: item)
        self.label = label()
    }

    public init<Item>(_ title: String, item: Item) where LabelContent == Label<Text, Image> {
        self.itemDescription = String(describing: item)
        self.label = Label(title, systemImage: "square.and.arrow.up")
    }

    public init<Item>(_ titleKey: LocalizedStringKey, item: Item) where LabelContent == Label<Text, Image> {
        self.itemDescription = String(describing: item)
        self.label = Label(titleKey, systemImage: "square.and.arrow.up")
    }

    public init<Item>(item: Item) where LabelContent == Label<Text, Image> {
        self.itemDescription = String(describing: item)
        self.label = Label("Share", systemImage: "square.and.arrow.up")
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        if let customStyle = context.inheritedCustomButtonStyle {
            let capturedLabel = label
            let styledBody = customStyle({ ctx, lblPath in
                pikiRenderView(capturedLabel, context: ctx, path: lblPath)
            }, false, nil, context, path)
            let node = RenderNode(
                path: path,
                kind: .button(
                    labelText: styledBody.extractText(),
                    style: .plain,
                    role: nil,
                    tintColor: context.inheritedTintColor ?? .blue,
                    foregroundColor: context.effectiveForegroundColor(),
                    action: {}
                ),
                children: [styledBody]
            )
            node.isDisabled = context.inheritedDisabled
            return node
        }
        let labelNode = pikiRenderView(label, context: context, path: "\(path)/label")
        let node = RenderNode(
            path: path,
            kind: .button(
                labelText: nil,
                style: context.inheritedButtonStyle,
                role: nil,
                tintColor: context.inheritedTintColor ?? .blue,
                foregroundColor: context.effectiveForegroundColor(),
                action: {}
            ),
            children: [labelNode]
        )
        node.isDisabled = context.inheritedDisabled
        return node
    }
}

// MARK: - Link, Menu, DatePicker, Picker, Slider

public struct Link<LabelContent: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let destination: URL
    public let label: LabelContent

    public init(destination: URL, @ViewBuilder label: () -> LabelContent) {
        self.destination = destination
        self.label = label()
    }

    public init<S: StringProtocol>(_ title: S, destination: URL) where LabelContent == Text {
        self.destination = destination
        self.label = Text(String(title))
    }

    public init(_ titleKey: LocalizedStringKey, destination: URL) where LabelContent == Text {
        self.destination = destination
        self.label = Text(titleKey)
    }

    #if canImport(Darwin) || PIKI_SDK_BUILD
    public init(_ titleResource: LocalizedStringResource, destination: URL) where LabelContent == Text {
        self.destination = destination
        self.label = Text(titleResource)
    }
    #endif

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        if let customStyle = context.inheritedCustomButtonStyle {
            let capturedLabel = label
            let styledBody = customStyle({ ctx, lblPath in
                pikiRenderView(capturedLabel, context: ctx, path: lblPath)
            }, false, nil, context, path)
            let node = RenderNode(
                path: path,
                kind: .button(
                    labelText: styledBody.extractText(),
                    style: .plain,
                    role: nil,
                    tintColor: context.inheritedTintColor ?? .blue,
                    foregroundColor: context.effectiveForegroundColor(),
                    action: {}
                ),
                children: [styledBody]
            )
            node.isDisabled = context.inheritedDisabled
            return node
        }
        let labelNode = pikiRenderView(label, context: context, path: "\(path)/label")
        let node = RenderNode(
            path: path,
            kind: .button(
                labelText: nil,
                style: context.inheritedButtonStyle,
                role: nil,
                tintColor: context.inheritedTintColor ?? .blue,
                foregroundColor: context.effectiveForegroundColor(),
                action: {}
            ),
            children: [labelNode]
        )
        node.isDisabled = context.inheritedDisabled
        return node
    }
}

public struct Menu<LabelContent: View, Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let label: LabelContent
    public let content: Content

    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> LabelContent) {
        self.content = content()
        self.label = label()
    }

    public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) where LabelContent == Text {
        self.label = Text(String(title))
        self.content = content()
    }

    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) where LabelContent == Text {
        self.label = Text(titleKey)
        self.content = content()
    }

    #if canImport(Darwin) || PIKI_SDK_BUILD
    public init(_ titleResource: LocalizedStringResource, @ViewBuilder content: () -> Content) where LabelContent == Text {
        self.label = Text(titleResource)
        self.content = content()
    }
    #endif

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        pikiRenderView(label, context: context, path: "\(path)/label")
    }
}

public struct DatePickerComponents: OptionSet, Hashable, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let hourAndMinute = DatePickerComponents(rawValue: 1 << 0)
    public static let date = DatePickerComponents(rawValue: 1 << 1)
}

public protocol DatePickerStyle {}
public struct DefaultDatePickerStyle: DatePickerStyle, Sendable { public init() {} }
public struct CompactDatePickerStyle: DatePickerStyle, Sendable { public init() {} }
public struct GraphicalDatePickerStyle: DatePickerStyle, Sendable { public init() {} }
public struct WheelDatePickerStyle: DatePickerStyle, Sendable { public init() {} }

public extension DatePickerStyle where Self == DefaultDatePickerStyle { static var automatic: DefaultDatePickerStyle { .init() } }
public extension DatePickerStyle where Self == CompactDatePickerStyle { static var compact: CompactDatePickerStyle { .init() } }
public extension DatePickerStyle where Self == GraphicalDatePickerStyle { static var graphical: GraphicalDatePickerStyle { .init() } }
public extension DatePickerStyle where Self == WheelDatePickerStyle { static var wheel: WheelDatePickerStyle { .init() } }

public struct DatePicker<LabelContent: View>: View, _PikiRenderable {
    public typealias Body = Never
    public typealias Components = DatePickerComponents
    public let selection: Binding<Date>
    public let label: LabelContent

    public init(
        selection: Binding<Date>,
        displayedComponents: DatePickerComponents = [.hourAndMinute, .date],
        @ViewBuilder label: () -> LabelContent
    ) {
        self.selection = selection
        self.label = label()
    }

    public init(
        selection: Binding<Date>,
        in range: ClosedRange<Date>,
        displayedComponents: DatePickerComponents = [.hourAndMinute, .date],
        @ViewBuilder label: () -> LabelContent
    ) {
        _ = range
        self.selection = selection
        self.label = label()
    }

    public init(
        selection: Binding<Date>,
        in range: PartialRangeFrom<Date>,
        displayedComponents: DatePickerComponents = [.hourAndMinute, .date],
        @ViewBuilder label: () -> LabelContent
    ) {
        _ = range
        self.selection = selection
        self.label = label()
    }

    public init(
        selection: Binding<Date>,
        in range: PartialRangeThrough<Date>,
        displayedComponents: DatePickerComponents = [.hourAndMinute, .date],
        @ViewBuilder label: () -> LabelContent
    ) {
        _ = range
        self.selection = selection
        self.label = label()
    }

    public init<S: StringProtocol>(
        _ title: S,
        selection: Binding<Date>,
        in range: ClosedRange<Date>? = nil,
        displayedComponents: DatePickerComponents = [.hourAndMinute, .date]
    ) where LabelContent == Text {
        _ = (range, displayedComponents)
        self.selection = selection
        self.label = Text(String(title))
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        pikiRenderView(label, context: context, path: "\(path)/label")
    }
}

public struct Picker<LabelContent: View, SelectionValue: Hashable, Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let selection: Binding<SelectionValue>
    public let content: Content
    public let label: LabelContent

    public init(
        selection: Binding<SelectionValue>,
        @ViewBuilder content: () -> Content,
        @ViewBuilder label: () -> LabelContent
    ) {
        self.selection = selection
        self.content = content()
        self.label = label()
    }

    public init<S: StringProtocol>(
        _ title: S,
        selection: Binding<SelectionValue>,
        @ViewBuilder content: () -> Content
    ) where LabelContent == Text {
        self.selection = selection
        self.content = content()
        self.label = Text(String(title))
    }

    public init(
        _ titleKey: LocalizedStringKey,
        selection: Binding<SelectionValue>,
        @ViewBuilder content: () -> Content
    ) where LabelContent == Text {
        self.selection = selection
        self.content = content()
        self.label = Text(titleKey)
    }

    #if canImport(Darwin) || PIKI_SDK_BUILD
    public init(
        _ titleResource: LocalizedStringResource,
        selection: Binding<SelectionValue>,
        @ViewBuilder content: () -> Content
    ) where LabelContent == Text {
        self.selection = selection
        self.content = content()
        self.label = Text(titleResource)
    }
    #endif

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        pikiRenderView(content, context: context, path: "\(path)/content")
    }
}

public struct Slider<LabelContent: View, ValueLabel: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let label: LabelContent

    public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        @ViewBuilder label: () -> LabelContent,
        @ViewBuilder minimumValueLabel: () -> ValueLabel,
        @ViewBuilder maximumValueLabel: () -> ValueLabel,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint {
        _ = (value, bounds, minimumValueLabel, maximumValueLabel, onEditingChanged)
        self.label = label()
    }

    public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        step: V.Stride = 1,
        @ViewBuilder label: () -> LabelContent,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint, ValueLabel == EmptyView {
        _ = (value, bounds, step, onEditingChanged)
        self.label = label()
    }

    public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        @ViewBuilder label: () -> LabelContent,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint, ValueLabel == EmptyView {
        _ = (value, bounds, onEditingChanged)
        self.label = label()
    }

    public init<V: BinaryFloatingPoint>(
        value: Binding<V>,
        in bounds: ClosedRange<V> = 0...1,
        onEditingChanged: @escaping (Bool) -> Void = { _ in }
    ) where V.Stride: BinaryFloatingPoint, LabelContent == EmptyView, ValueLabel == EmptyView {
        _ = (value, bounds, onEditingChanged)
        self.label = EmptyView()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        pikiRenderView(label, context: context, path: "\(path)/label")
    }
}
