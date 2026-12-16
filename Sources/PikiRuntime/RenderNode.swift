import Foundation
import PikiProtocol

// MARK: - Style & Layout Descriptor Types

public enum PikiHorizontalAlignment: String, Sendable, Equatable {
    case leading
    case center
    case trailing
}

public enum PikiVerticalAlignment: String, Sendable, Equatable {
    case top
    case center
    case bottom
}

public struct PikiAlignment: Sendable, Equatable {
    public var horizontal: PikiHorizontalAlignment
    public var vertical: PikiVerticalAlignment

    public init(horizontal: PikiHorizontalAlignment = .center, vertical: PikiVerticalAlignment = .center) {
        self.horizontal = horizontal
        self.vertical = vertical
    }

    public static let center = PikiAlignment(horizontal: .center, vertical: .center)
    public static let leading = PikiAlignment(horizontal: .leading, vertical: .center)
    public static let trailing = PikiAlignment(horizontal: .trailing, vertical: .center)
    public static let top = PikiAlignment(horizontal: .center, vertical: .top)
    public static let bottom = PikiAlignment(horizontal: .center, vertical: .bottom)
    public static let topLeading = PikiAlignment(horizontal: .leading, vertical: .top)
    public static let topTrailing = PikiAlignment(horizontal: .trailing, vertical: .top)
    public static let bottomLeading = PikiAlignment(horizontal: .leading, vertical: .bottom)
    public static let bottomTrailing = PikiAlignment(horizontal: .trailing, vertical: .bottom)
}

public struct PikiAxisSet: OptionSet, Sendable, Equatable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let horizontal = PikiAxisSet(rawValue: 1 << 0)
    public static let vertical = PikiAxisSet(rawValue: 1 << 1)
}

public struct PikiFontSpec: Sendable, Equatable, Hashable {
    public var family: String?
    public var size: Double
    public var weight: FontWeightName
    public var italic: Bool

    public init(
        family: String? = nil,
        size: Double = 17,
        weight: FontWeightName = .regular,
        italic: Bool = false
    ) {
        self.family = family
        self.size = size
        self.weight = weight
        self.italic = italic
    }

    public static let largeTitle = PikiFontSpec(size: 34, weight: .regular)
    public static let title = PikiFontSpec(size: 28, weight: .regular)
    public static let title2 = PikiFontSpec(size: 22, weight: .regular)
    public static let title3 = PikiFontSpec(size: 20, weight: .regular)
    public static let headline = PikiFontSpec(size: 17, weight: .semibold)
    public static let subheadline = PikiFontSpec(size: 15, weight: .regular)
    public static let body = PikiFontSpec(size: 17, weight: .regular)
    public static let callout = PikiFontSpec(size: 16, weight: .regular)
    public static let footnote = PikiFontSpec(size: 13, weight: .regular)
    public static let caption = PikiFontSpec(size: 12, weight: .regular)
    public static let caption2 = PikiFontSpec(size: 11, weight: .regular)
}

public enum PikiButtonStyleKind: String, Sendable, Equatable {
    case automatic
    case plain
    case bordered
    case borderedProminent
    case borderless
}

public enum PikiButtonRole: String, Sendable, Equatable {
    case destructive
    case cancel
}

public enum PikiShapeKind: Sendable, Equatable {
    case rectangle
    case roundedRectangle(cornerRadius: Double)
    case circle
    case capsule
}

public struct PikiShadowSpec: Sendable, Equatable {
    public var color: PikiColor
    public var radius: Double
    public var x: Double
    public var y: Double

    public init(color: PikiColor, radius: Double, x: Double = 0, y: Double = 0) {
        self.color = color
        self.radius = radius
        self.x = x
        self.y = y
    }
}

public struct PikiTabDescriptor: @unchecked Sendable {
    public var index: Int
    public var title: String
    public var systemImage: String?
    public var imageName: String?
    public var imageBase64PNG: String?
    public var tag: AnyHashable?
    public var content: RenderNode

    public init(
        index: Int,
        title: String,
        systemImage: String? = nil,
        imageName: String? = nil,
        imageBase64PNG: String? = nil,
        tag: AnyHashable? = nil,
        content: RenderNode
    ) {
        self.index = index
        self.title = title
        self.systemImage = systemImage
        self.imageName = imageName
        self.imageBase64PNG = imageBase64PNG
        self.tag = tag
        self.content = content
    }
}

public enum PikiLabelStyleMode: Sendable, Hashable {
    case automatic
    case iconOnly
    case titleOnly
    case titleAndIcon
}

public enum PikiGridItemSize: Sendable, Hashable {
    case fixed(Double)
    case flexible(minimum: Double, maximum: Double)
    case adaptive(minimum: Double, maximum: Double)
}

public struct PikiGridColumn: Sendable, Hashable {
    public var size: PikiGridItemSize
    public var spacing: Double?

    public init(size: PikiGridItemSize, spacing: Double? = nil) {
        self.size = size
        self.spacing = spacing
    }
}

public struct PikiCustomLayoutProposal: Sendable {
    public var width: Double?
    public var height: Double?

    public init(width: Double?, height: Double?) {
        self.width = width
        self.height = height
    }
}

public enum PikiSafeAreaInsetEdge: String, Sendable, Equatable {
    case top
    case bottom
    case leading
    case trailing
}

public enum PikiPresentationDetent: Sendable, Equatable {
    case medium
    case large
    case height(Double)
    case fraction(Double)
}

public enum PikiPresentationDragIndicator: String, Sendable, Equatable {
    case automatic
    case visible
    case hidden
}

// MARK: - RenderNodeKind

public enum RenderNodeKind {
    case empty
    case group
    case vstack(alignment: PikiHorizontalAlignment, spacing: Double?)
    case hstack(alignment: PikiVerticalAlignment, spacing: Double?)
    case zstack(alignment: PikiAlignment)
    case lazyVGrid(columns: [PikiGridColumn], alignment: PikiHorizontalAlignment, spacing: Double)
    case scrollView(axes: PikiAxisSet, showsIndicators: Bool, defaultAnchorBottom: Bool)
    case list
    case navigationStack(
        title: String?,
        backTitle: String?,
        canPop: Bool,
        onPop: (() -> Void)?,
        leadingItems: [RenderNode],
        trailingItems: [RenderNode]
    )
    case tabView(
        tabs: [PikiTabDescriptor],
        selectedIndex: Int,
        onSelect: (Int) -> Void
    )
    case sheet(isFullScreen: Bool, onDismiss: () -> Void)
    case alert(title: String, message: String?, buttons: [PikiAlertButton], onDismiss: () -> Void)
    case padding(PikiEdgeInsets)
    case frame(
        width: Double?,
        height: Double?,
        minWidth: Double?,
        idealWidth: Double?,
        maxWidth: Double?,
        minHeight: Double?,
        idealHeight: Double?,
        maxHeight: Double?,
        alignment: PikiAlignment
    )
    case containerRelativeFrame(
        axes: PikiAxisSet,
        alignment: PikiAlignment,
        count: Int,
        span: Int,
        spacing: Double,
        lengthTransform: ((Double, PikiAxisSet) -> Double)?
    )
    case aspectRatio(ratio: Double?, contentMode: String)
    case fixedSize(horizontal: Bool, vertical: Bool)
    case customLayout(
        measure: (
            _ proposal: PikiCustomLayoutProposal,
            _ measureChild: @escaping (Int, PikiCustomLayoutProposal) -> PikiSize
        ) -> PikiSize,
        place: (
            _ bounds: PikiRect,
            _ proposal: PikiCustomLayoutProposal,
            _ measureChild: @escaping (Int, PikiCustomLayoutProposal) -> PikiSize,
            _ placeChild: @escaping (Int, PikiPoint, PikiPoint, PikiCustomLayoutProposal) -> Void
        ) -> Void
    )
    case viewThatFits(axes: PikiAxisSet)
    case background(alignment: PikiAlignment, backgroundNode: RenderNode)
    case overlay(alignment: PikiAlignment, overlayNode: RenderNode)
    case safeAreaInset(edge: PikiSafeAreaInsetEdge, alignment: PikiAlignment, spacing: Double?, insetNode: RenderNode)
    case geometryReader(builder: (PikiSize) -> RenderNode)
    case text(
        content: String,
        font: PikiFontSpec,
        color: PikiColor,
        alignment: TextAlignmentMode,
        lineLimit: Int?
    )
    case button(
        labelText: String?,
        style: PikiButtonStyleKind,
        role: PikiButtonRole?,
        tintColor: PikiColor?,
        foregroundColor: PikiColor?,
        action: () -> Void
    )
    case textField(
        placeholder: String,
        text: String,
        isSecure: Bool,
        font: PikiFontSpec,
        textColor: PikiColor,
        onUpdate: (String) -> Void,
        onSubmit: (() -> Void)?
    )
    case toggle(
        labelText: String?,
        isOn: Bool,
        font: PikiFontSpec,
        textColor: PikiColor,
        tintColor: PikiColor,
        onToggle: (Bool) -> Void
    )
    case divider(color: PikiColor)
    case spacer(minLength: Double?)
    case color(PikiColor)
    case linearGradient(colors: [PikiColor], startPoint: PikiPoint, endPoint: PikiPoint)
    case shape(PikiShapeKind, fill: PikiColor?, stroke: PikiColor?, lineWidth: Double)
    case image(
        name: String?,
        systemName: String?,
        base64PNG: String?,
        resizable: Bool,
        contentMode: String,
        tintColor: PikiColor?
    )
}

// MARK: - RenderNode

public final class RenderNode: @unchecked Sendable {
    public var path: String
    public var kind: RenderNodeKind
    public var children: [RenderNode]

    // Visual & semantic metadata
    public var cornerRadius: Double?
    public var clipShape: PikiShapeKind?
    public var clipped: Bool = false
    public var borderColor: PikiColor?
    public var borderWidth: Double = 0
    public var shadow: PikiShadowSpec?
    public var opacity: Double = 1.0
    public var isDisabled: Bool = false
    public var ignoresSafeArea: Bool = false
    public var offset: PikiPoint = .zero
    public var position: PikiPoint? = nil
    public var presentationDetents: [PikiPresentationDetent]? = nil
    public var presentationBackground: PikiColor? = nil
    public var presentationDragIndicator: PikiPresentationDragIndicator? = nil
    public var symbolFontSize: Double? = nil

    // Semantic / accessibility metadata
    public var accessibilityIdentifier: String?
    public var accessibilityLabel: String?
    public var accessibilityValue: String?
    public var accessibilityHidden: Bool = false

    // Interaction & post-layout metadata
    public var onTapGesture: (() -> Void)?
    public var onGeometryChange: [(key: String, callback: (PikiRect, DeviceProfile) -> Void)] = []
    public var hideTabBar: Bool = false
    public var hideNavigationBar: Bool = false
    public var hideNavBackButton: Bool = false
    public var isPrincipalToolbarItem: Bool = false
    public var isPlainTextField: Bool = false
    public var isMultilineTextField: Bool = false
    public var scrollContentMargins: PikiEdgeInsets = .zero
    public var selectedCandidateIndex: Int = 0

    // Navigation & tab metadata bubbling up from child views
    public var navigationTitle: String?
    public var toolbarLeading: [RenderNode] = []
    public var toolbarTrailing: [RenderNode] = []
    public var tabTag: AnyHashable?
    public var tabItemTitle: String?
    public var tabItemSystemImage: String?
    public var tabItemImageName: String?
    public var tabItemImageBase64PNG: String?
    public var viewTypeName: String?

    // Layout pass outputs
    public var frame: PikiRect = .zero
    public var contentSize: PikiSize = .zero
    public var scrollOffset: PikiPoint = .zero
    public var semanticRef: String = ""

    // Extra hit-test subregions computed during layout (e.g. nav back button, tab bar buttons, alert buttons)
    public var navBackButtonFrame: PikiRect?
    public var tabItemFrames: [PikiRect] = []
    public var alertButtonFrames: [PikiRect] = []
    public var sheetCardFrame: PikiRect?

    public init(path: String, kind: RenderNodeKind, children: [RenderNode] = []) {
        self.path = path
        self.kind = kind
        self.children = children
    }

    /// Recursively flattens transparent `.group` nodes and drops `.empty` nodes for container layout.
    public func flattenedChildren() -> [RenderNode] {
        var result: [RenderNode] = []
        for child in children {
            switch child.kind {
            case .empty:
                continue
            case .group:
                // Only flatten if the group itself has no visual/interactive/accessibility wrapper properties
                if child.hasNoWrapperEffects {
                    result.append(contentsOf: child.flattenedChildren())
                } else {
                    result.append(child)
                }
            default:
                result.append(child)
            }
        }
        return result
    }

    public var hasNoWrapperEffects: Bool {
        return cornerRadius == nil
            && clipShape == nil
            && !clipped
            && borderColor == nil
            && shadow == nil
            && opacity == 1.0
            && onTapGesture == nil
            && onGeometryChange.isEmpty
            && !hideTabBar
            && !hideNavigationBar
            && !hideNavBackButton
            && !isPrincipalToolbarItem
            && scrollContentMargins == .zero
            && offset == .zero
            && position == nil
            && presentationDetents == nil
            && presentationBackground == nil
            && presentationDragIndicator == nil
            && accessibilityIdentifier == nil
            && accessibilityLabel == nil
    }

    /// Recursively extracts concatenated plain text from a node subtree (useful for Button / Toggle labels).
    public func extractText() -> String? {
        switch kind {
        case .text(let content, _, _, _, _):
            return content
        case .button(let labelText, _, _, _, _, _):
            if let labelText, !labelText.isEmpty { return labelText }
        case .toggle(let labelText, _, _, _, _, _):
            if let labelText, !labelText.isEmpty { return labelText }
        default:
            break
        }
        var parts: [String] = []
        for child in children {
            if let t = child.extractText(), !t.isEmpty {
                parts.append(t)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// Searches subtree for the first declared `navigationTitle`.
    public func findNavigationTitle() -> String? {
        if let navigationTitle { return navigationTitle }
        for child in children {
            if case .navigationStack = child.kind { continue }
            if let found = child.findNavigationTitle() {
                return found
            }
        }
        return nil
    }

    /// Collects toolbar items attached to descendants (stopping at nested NavigationStacks).
    public func collectToolbarItems() -> (leading: [RenderNode], trailing: [RenderNode]) {
        var leading = toolbarLeading
        var trailing = toolbarTrailing
        for child in children {
            if case .navigationStack = child.kind { continue }
            let sub = child.collectToolbarItems()
            leading.append(contentsOf: sub.leading)
            trailing.append(contentsOf: sub.trailing)
        }
        return (leading, trailing)
    }

    /// Checks whether this node or any child requests hiding the system TabView bar.
    public func wantsHideTabBar() -> Bool {
        if hideTabBar { return true }
        for child in children {
            if child.wantsHideTabBar() { return true }
        }
        return false
    }

    /// Checks whether this node or any descendant requests hiding the navigation bar.
    public func wantsHideNavigationBar() -> Bool {
        if hideNavigationBar { return true }
        for child in children {
            if case .navigationStack = child.kind { continue }
            if child.wantsHideNavigationBar() { return true }
        }
        return false
    }

    /// Checks whether this node or any descendant requests hiding the navigation back button.
    public func wantsHideNavBackButton() -> Bool {
        if hideNavBackButton { return true }
        for child in children {
            if case .navigationStack = child.kind { continue }
            if child.wantsHideNavBackButton() { return true }
        }
        return false
    }

    /// Checks whether this node or any direct foreground wrapper requests ignoring safe area.
    /// Note: `.background`'s background layer expands independently in LayoutEngine without shifting foreground safe area.
    public func wantsIgnoreSafeArea() -> Bool {
        if ignoresSafeArea { return true }
        switch kind {
        case .group, .padding, .frame, .overlay, .safeAreaInset:
            return children.contains { $0.wantsIgnoreSafeArea() }
        default:
            return false
        }
    }

    public func resolvedPresentationDetents() -> [PikiPresentationDetent]? {
        if let d = presentationDetents, !d.isEmpty { return d }
        for child in children {
            if let d = child.resolvedPresentationDetents() { return d }
        }
        return nil
    }

    public func resolvedPresentationBackground() -> PikiColor? {
        if let bg = presentationBackground { return bg }
        for child in children {
            if let bg = child.resolvedPresentationBackground() { return bg }
        }
        return nil
    }

    public func resolvedPresentationDragIndicator() -> PikiPresentationDragIndicator? {
        if let ind = presentationDragIndicator { return ind }
        for child in children {
            if let ind = child.resolvedPresentationDragIndicator() { return ind }
        }
        return nil
    }

    public func containsNavigationStack() -> Bool {
        if case .navigationStack = kind { return true }
        return children.contains { $0.containsNavigationStack() }
    }

    /// Recursively finds the first `.image` node in a subtree (used to extract icons for `Tab` / `.tabItem`).
    public func extractImageInfo() -> (systemName: String?, assetName: String?, base64PNG: String?)? {
        if case .image(let name, let systemName, let base64PNG, _, _, _) = kind {
            return (systemName, name, base64PNG)
        }
        for child in children {
            if let found = child.extractImageInfo() {
                return found
            }
        }
        return nil
    }

    /// Extracts human-readable label text from descendant `.text` nodes OR `accessibilityLabel` metadata (e.g. icon-only toolbar labels).
    public func extractAccessibleLabel() -> String? {
        if let lbl = accessibilityLabel, !lbl.isEmpty {
            return lbl
        }
        if let txt = extractText(), !txt.isEmpty {
            return txt
        }
        for child in children {
            if let found = child.extractAccessibleLabel() {
                return found
            }
        }
        return nil
    }
}
