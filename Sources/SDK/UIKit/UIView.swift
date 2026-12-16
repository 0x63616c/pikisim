import Foundation
#if !canImport(Darwin) && PIKI_SDK_BUILD
import PikiLinuxFoundation
#endif
import PikiProtocol
#if canImport(CoreGraphics)
import CoreGraphics
#elseif PIKI_SDK_BUILD
import CoreGraphics
#else
import PikiCoreGraphics
#endif
#if canImport(QuartzCore)
import QuartzCore
#endif

// MARK: - Fallback CALayer for Linux

#if !canImport(QuartzCore)
open class CALayer: NSObject, @unchecked Sendable {
    open var bounds: CGRect = .zero
    open var frame: CGRect = .zero
    open var position: CGPoint = .zero
    open var cornerRadius: CGFloat = 0
    open var masksToBounds: Bool = false
    open var borderWidth: CGFloat = 0
    open var opacity: Float = 1.0
    open weak var superlayer: CALayer?
    open var sublayers: [CALayer]?

    public override init() {
        super.init()
    }

    open func presentation() -> CALayer? {
        self
    }

    open func convert(_ rect: CGRect, to layer: CALayer?) -> CGRect {
        rect
    }

    open func convert(_ point: CGPoint, to layer: CALayer?) -> CGPoint {
        point
    }

    open func render(in ctx: CGContext) {}
}
#endif

// MARK: - UIEdgeInsets

public struct UIEdgeInsets: Hashable, Codable, Sendable {
    public var top: CGFloat
    public var left: CGFloat
    public var bottom: CGFloat
    public var right: CGFloat

    public static let zero = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)

    public init() {
        self.top = 0
        self.left = 0
        self.bottom = 0
        self.right = 0
    }

    public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        self.top = top
        self.left = left
        self.bottom = bottom
        self.right = right
    }
}

public extension CGRect {
    func inset(by insets: UIEdgeInsets) -> CGRect {
        CGRect(
            x: origin.x + insets.left,
            y: origin.y + insets.top,
            width: max(0, size.width - insets.left - insets.right),
            height: max(0, size.height - insets.top - insets.bottom)
        )
    }
}

// MARK: - Traits, Style & Content Size Category

public enum UIUserInterfaceStyle: Int, Sendable, Hashable {
    case unspecified = 0
    case light = 1
    case dark = 2
}

public enum UIUserInterfaceLayoutDirection: Int, Sendable, Hashable {
    case leftToRight = 0
    case rightToLeft = 1
}

public struct UIContentSizeCategory: RawRepresentable, Hashable, Sendable, Comparable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let unspecified = UIContentSizeCategory(rawValue: "_UICTContentSizeCategoryUnspecified")
    public static let extraSmall = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryXS")
    public static let small = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryS")
    public static let medium = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryM")
    public static let large = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryL")
    public static let extraLarge = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryXL")
    public static let extraExtraLarge = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryXXL")
    public static let extraExtraExtraLarge = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryXXXL")
    public static let accessibilityMedium = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryAccessibilityM")
    public static let accessibilityLarge = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryAccessibilityL")
    public static let accessibilityExtraLarge = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryAccessibilityXL")
    public static let accessibilityExtraExtraLarge = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryAccessibilityXXL")
    public static let accessibilityExtraExtraExtraLarge = UIContentSizeCategory(rawValue: "UICTContentSizeCategoryAccessibilityXXXL")

    private static let order: [UIContentSizeCategory] = [
        .unspecified, .extraSmall, .small, .medium, .large,
        .extraLarge, .extraExtraLarge, .extraExtraExtraLarge,
        .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
        .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge,
    ]

    public var isAccessibilityCategory: Bool {
        switch self {
        case .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
             .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge:
            return true
        default:
            return false
        }
    }

    public static func < (lhs: UIContentSizeCategory, rhs: UIContentSizeCategory) -> Bool {
        let li = order.firstIndex(of: lhs) ?? 0
        let ri = order.firstIndex(of: rhs) ?? 0
        return li < ri
    }
}

public enum UIVerticalBarEdge: Int, Hashable, Sendable {
    case unspecified = 0
    case leading = 1
    case trailing = 2
}

public protocol UITraitChangeRegistration: AnyObject {}
private final class _PikiTraitChangeRegistration: UITraitChangeRegistration {}

open class UITraitCollection: NSObject, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _current = UITraitCollection()

    public static var current: UITraitCollection {
        get { lock.withLock { _current } }
        set { lock.withLock { _current = newValue } }
    }

    public static var systemTraitsAffectingVerticalBarEdge: [AnyHashable] { [] }

    public let userInterfaceStyle: UIUserInterfaceStyle
    public let userInterfaceIdiom: UIUserInterfaceIdiom
    public let displayScale: CGFloat
    public let preferredContentSizeCategory: UIContentSizeCategory
    public let layoutDirection: UIUserInterfaceLayoutDirection
    public var verticalBarEdge: UIVerticalBarEdge = .unspecified

    public init(
        userInterfaceStyle: UIUserInterfaceStyle = .light,
        userInterfaceIdiom: UIUserInterfaceIdiom = .phone,
        displayScale: CGFloat = 2.0,
        preferredContentSizeCategory: UIContentSizeCategory = .large,
        layoutDirection: UIUserInterfaceLayoutDirection = .leftToRight,
        verticalBarEdge: UIVerticalBarEdge = .unspecified
    ) {
        self.userInterfaceStyle = userInterfaceStyle
        self.userInterfaceIdiom = userInterfaceIdiom
        self.displayScale = displayScale
        self.preferredContentSizeCategory = preferredContentSizeCategory
        self.layoutDirection = layoutDirection
        self.verticalBarEdge = verticalBarEdge
        super.init()
    }

    public override init() {
        self.userInterfaceStyle = .light
        self.userInterfaceIdiom = .phone
        self.displayScale = 2.0
        self.preferredContentSizeCategory = .large
        self.layoutDirection = .leftToRight
        super.init()
    }

    public init(preferredContentSizeCategory: UIContentSizeCategory) {
        self.userInterfaceStyle = .unspecified
        self.userInterfaceIdiom = .phone
        self.displayScale = 2.0
        self.preferredContentSizeCategory = preferredContentSizeCategory
        self.layoutDirection = .leftToRight
        super.init()
    }

    public init(userInterfaceStyle: UIUserInterfaceStyle) {
        self.userInterfaceStyle = userInterfaceStyle
        self.userInterfaceIdiom = .phone
        self.displayScale = 2.0
        self.preferredContentSizeCategory = .large
        self.layoutDirection = .leftToRight
        super.init()
    }

    public init(displayScale: CGFloat) {
        self.userInterfaceStyle = .unspecified
        self.userInterfaceIdiom = .phone
        self.displayScale = displayScale
        self.preferredContentSizeCategory = .large
        self.layoutDirection = .leftToRight
        super.init()
    }

    public init(traitsFrom traitCollections: [UITraitCollection]) {
        var style: UIUserInterfaceStyle = .unspecified
        var idiom: UIUserInterfaceIdiom = .phone
        var scale: CGFloat = 2.0
        var category: UIContentSizeCategory = .large
        var direction: UIUserInterfaceLayoutDirection = .leftToRight
        var barEdge: UIVerticalBarEdge = .unspecified
        for tc in traitCollections {
            if tc.userInterfaceStyle != .unspecified { style = tc.userInterfaceStyle }
            if tc.userInterfaceIdiom != .unspecified { idiom = tc.userInterfaceIdiom }
            if tc.displayScale > 0 { scale = tc.displayScale }
            if tc.preferredContentSizeCategory != .unspecified { category = tc.preferredContentSizeCategory }
            direction = tc.layoutDirection
            if tc.verticalBarEdge != .unspecified { barEdge = tc.verticalBarEdge }
        }
        self.userInterfaceStyle = style
        self.userInterfaceIdiom = idiom
        self.displayScale = scale
        self.preferredContentSizeCategory = category
        self.layoutDirection = direction
        self.verticalBarEdge = barEdge
        super.init()
    }
}

// MARK: - Auto Layout Primitives

public struct UILayoutPriority: RawRepresentable, Hashable, Comparable, Sendable {
    public var rawValue: Float
    public init(rawValue: Float) { self.rawValue = rawValue }
    public init(_ rawValue: Float) { self.rawValue = rawValue }

    public static let required = UILayoutPriority(rawValue: 1000)
    public static let defaultHigh = UILayoutPriority(rawValue: 750)
    public static let dragThatCanResizeScene = UILayoutPriority(rawValue: 510)
    public static let sceneSizeStayPut = UILayoutPriority(rawValue: 500)
    public static let dragThatCannotResizeScene = UILayoutPriority(rawValue: 490)
    public static let defaultLow = UILayoutPriority(rawValue: 250)
    public static let fittingSizeLevel = UILayoutPriority(rawValue: 50)

    public static func < (lhs: UILayoutPriority, rhs: UILayoutPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

@MainActor
open class NSLayoutConstraint: NSObject {
    public enum Axis: Int, Sendable, Hashable {
        case horizontal = 0
        case vertical = 1
    }

    open var isActive: Bool = false
    open var constant: CGFloat = 0
    open var priority: UILayoutPriority = .required

    public override init() {
        super.init()
    }

    public static func activate(_ constraints: [NSLayoutConstraint]) {
        for c in constraints { c.isActive = true }
    }

    public static func deactivate(_ constraints: [NSLayoutConstraint]) {
        for c in constraints { c.isActive = false }
    }
}

@MainActor
open class NSLayoutAnchor<AnchorType: AnyObject>: NSObject {
    open func constraint(equalTo anchor: NSLayoutAnchor<AnchorType>, constant c: CGFloat = 0) -> NSLayoutConstraint {
        let constraint = NSLayoutConstraint()
        constraint.constant = c
        return constraint
    }

    open func constraint(greaterThanOrEqualTo anchor: NSLayoutAnchor<AnchorType>, constant c: CGFloat = 0) -> NSLayoutConstraint {
        let constraint = NSLayoutConstraint()
        constraint.constant = c
        return constraint
    }

    open func constraint(lessThanOrEqualTo anchor: NSLayoutAnchor<AnchorType>, constant c: CGFloat = 0) -> NSLayoutConstraint {
        let constraint = NSLayoutConstraint()
        constraint.constant = c
        return constraint
    }
}

@MainActor
open class NSLayoutXAxisAnchor: NSLayoutAnchor<NSLayoutXAxisAnchor> {}

@MainActor
open class NSLayoutYAxisAnchor: NSLayoutAnchor<NSLayoutYAxisAnchor> {}

@MainActor
open class NSLayoutDimension: NSLayoutAnchor<NSLayoutDimension> {
    open func constraint(equalToConstant c: CGFloat) -> NSLayoutConstraint {
        let constraint = NSLayoutConstraint()
        constraint.constant = c
        return constraint
    }

    open func constraint(greaterThanOrEqualToConstant c: CGFloat) -> NSLayoutConstraint {
        let constraint = NSLayoutConstraint()
        constraint.constant = c
        return constraint
    }

    open func constraint(lessThanOrEqualToConstant c: CGFloat) -> NSLayoutConstraint {
        let constraint = NSLayoutConstraint()
        constraint.constant = c
        return constraint
    }

    open func constraint(equalTo anchor: NSLayoutDimension, multiplier m: CGFloat, constant c: CGFloat = 0) -> NSLayoutConstraint {
        let constraint = NSLayoutConstraint()
        constraint.constant = c
        return constraint
    }
}

@MainActor
open class UILayoutGuide: NSObject {
    open var layoutFrame: CGRect = .zero
    open weak var owningView: UIView?
    open var identifier: String = ""

    public lazy var leadingAnchor = NSLayoutXAxisAnchor()
    public lazy var trailingAnchor = NSLayoutXAxisAnchor()
    public lazy var leftAnchor = NSLayoutXAxisAnchor()
    public lazy var rightAnchor = NSLayoutXAxisAnchor()
    public lazy var topAnchor = NSLayoutYAxisAnchor()
    public lazy var bottomAnchor = NSLayoutYAxisAnchor()
    public lazy var widthAnchor = NSLayoutDimension()
    public lazy var heightAnchor = NSLayoutDimension()
    public lazy var centerXAnchor = NSLayoutXAxisAnchor()
    public lazy var centerYAnchor = NSLayoutYAxisAnchor()
}

// MARK: - UIResponder

@MainActor
open class UIResponder: NSObject {
    public static let keyboardWillShowNotification = Notification.Name("UIKeyboardWillShowNotification")
    public static let keyboardDidShowNotification = Notification.Name("UIKeyboardDidShowNotification")
    public static let keyboardWillHideNotification = Notification.Name("UIKeyboardWillHideNotification")
    public static let keyboardDidHideNotification = Notification.Name("UIKeyboardDidHideNotification")
    public static let keyboardWillChangeFrameNotification = Notification.Name("UIKeyboardWillChangeFrameNotification")
    public static let keyboardDidChangeFrameNotification = Notification.Name("UIKeyboardDidChangeFrameNotification")
    public static let keyboardFrameBeginUserInfoKey = "UIKeyboardFrameBeginUserInfoKey"
    public static let keyboardFrameEndUserInfoKey = "UIKeyboardFrameEndUserInfoKey"
    public static let keyboardAnimationDurationUserInfoKey = "UIKeyboardAnimationDurationUserInfoKey"

    open var next: UIResponder? { nil }
    open var canBecomeFirstResponder: Bool { false }
    open var canResignFirstResponder: Bool { true }
    open private(set) var isFirstResponder: Bool = false

    #if canImport(ObjectiveC)
    @objc @discardableResult
    open func becomeFirstResponder() -> Bool {
        guard canBecomeFirstResponder else { return false }
        isFirstResponder = true
        return true
    }

    @objc @discardableResult
    open func resignFirstResponder() -> Bool {
        guard canResignFirstResponder else { return false }
        isFirstResponder = false
        return true
    }
    #else
    @discardableResult
    open func becomeFirstResponder() -> Bool {
        guard canBecomeFirstResponder else { return false }
        isFirstResponder = true
        return true
    }

    @discardableResult
    open func resignFirstResponder() -> Bool {
        guard canResignFirstResponder else { return false }
        isFirstResponder = false
        return true
    }
    #endif

    open func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        next?.touchesBegan(touches, with: event)
    }

    open func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        next?.touchesMoved(touches, with: event)
    }

    open func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        next?.touchesEnded(touches, with: event)
    }

    open func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        next?.touchesCancelled(touches, with: event)
    }

    #if canImport(ObjectiveC)
    @objc open dynamic func motionBegan(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        next?.motionBegan(motion, with: event)
    }

    @objc open dynamic func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        next?.motionEnded(motion, with: event)
    }

    @objc open dynamic func motionCancelled(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        next?.motionCancelled(motion, with: event)
    }
    #else
    open func motionBegan(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        next?.motionBegan(motion, with: event)
    }

    open func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        next?.motionEnded(motion, with: event)
    }

    open func motionCancelled(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        next?.motionCancelled(motion, with: event)
    }
    #endif
}

// MARK: - UIView

@MainActor
open class UIView: UIResponder {
    public enum ContentMode: Int, Sendable, Hashable {
        case scaleToFill = 0
        case scaleAspectFit = 1
        case scaleAspectFill = 2
        case redraw = 3
        case center = 4
        case top = 5
        case bottom = 6
        case left = 7
        case right = 8
        case topLeft = 9
        case topRight = 10
        case bottomLeft = 11
        case bottomRight = 12
    }

    public struct AutoresizingMask: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }

        public static let flexibleLeftMargin = AutoresizingMask(rawValue: 1 << 0)
        public static let flexibleWidth = AutoresizingMask(rawValue: 1 << 1)
        public static let flexibleRightMargin = AutoresizingMask(rawValue: 1 << 2)
        public static let flexibleTopMargin = AutoresizingMask(rawValue: 1 << 3)
        public static let flexibleHeight = AutoresizingMask(rawValue: 1 << 4)
        public static let flexibleBottomMargin = AutoresizingMask(rawValue: 1 << 5)
    }

    public struct AnimationOptions: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }

        public static let layoutSubviews = AnimationOptions(rawValue: 1 << 0)
        public static let allowUserInteraction = AnimationOptions(rawValue: 1 << 1)
        public static let beginFromCurrentState = AnimationOptions(rawValue: 1 << 2)
        public static let `repeat` = AnimationOptions(rawValue: 1 << 3)
        public static let autoreverse = AnimationOptions(rawValue: 1 << 4)
        public static let curveEaseInOut = AnimationOptions(rawValue: 0 << 16)
        public static let curveEaseIn = AnimationOptions(rawValue: 1 << 16)
        public static let curveEaseOut = AnimationOptions(rawValue: 2 << 16)
        public static let curveLinear = AnimationOptions(rawValue: 3 << 16)
    }

    open var frame: CGRect {
        didSet {
            bounds = CGRect(origin: bounds.origin, size: frame.size)
            center = CGPoint(x: frame.midX, y: frame.midY)
            layer.frame = frame
            layer.bounds = bounds
        }
    }
    open var bounds: CGRect = .zero {
        didSet { layer.bounds = bounds }
    }
    open var center: CGPoint = .zero
    open var transform: CGAffineTransform = .identity
    open var alpha: CGFloat = 1.0
    open var isHidden: Bool = false
    open var isOpaque: Bool = true
    open var backgroundColor: UIColor?
    open var tintColor: UIColor! = .systemBlue
    open var clipsToBounds: Bool = false
    open var contentMode: UIView.ContentMode = .scaleToFill
    open var isUserInteractionEnabled: Bool = true
    open var isMultipleTouchEnabled: Bool = false
    open var translatesAutoresizingMaskIntoConstraints: Bool = true
    open var autoresizingMask: UIView.AutoresizingMask = []
    open var overrideUserInterfaceStyle: UIUserInterfaceStyle = .unspecified
    open var effectiveUserInterfaceLayoutDirection: UIUserInterfaceLayoutDirection = .leftToRight
    open var safeAreaInsets: UIEdgeInsets = .zero
    private var _overrideTraitCollection: UITraitCollection?
    private var _lastNotifiedTraitCollection: UITraitCollection?
    private var _traitChangeHandlers: [(UIView, UITraitCollection) -> Void] = []

    open var traitCollection: UITraitCollection {
        get { _overrideTraitCollection ?? UITraitCollection.current }
        set { _overrideTraitCollection = newValue }
    }

    public func pikiSyncTraitCollection(_ next: UITraitCollection) {
        let prev = _lastNotifiedTraitCollection
        let changed = prev == nil
            || prev?.verticalBarEdge != next.verticalBarEdge
            || prev?.userInterfaceStyle != next.userInterfaceStyle
            || prev?.displayScale != next.displayScale
            || prev?.userInterfaceIdiom != next.userInterfaceIdiom
        _lastNotifiedTraitCollection = next
        if changed {
            let old = prev ?? UITraitCollection()
            for handler in _traitChangeHandlers {
                handler(self, old)
            }
        }
    }
    open var tag: Int = 0

    // Accessibility
    open var isAccessibilityElement: Bool = false
    open var accessibilityLabel: String?
    open var accessibilityIdentifier: String?
    open var accessibilityHint: String?
    open var accessibilityValue: String?
    open var accessibilityElementsHidden: Bool = false
    open var accessibilityViewIsModal: Bool = false

    public let layer: CALayer = CALayer()
    open private(set) var subviews: [UIView] = []
    open private(set) weak var superview: UIView?
    open private(set) weak var _window: UIWindow?
    open var window: UIWindow? {
        if let selfWindow = self as? UIWindow { return selfWindow }
        return _window ?? superview?.window
    }

    internal weak var viewController: UIViewController?

    open override var next: UIResponder? {
        viewController ?? superview
    }

    open private(set) var gestureRecognizers: [UIGestureRecognizer]? = []
    open private(set) var interactions: [any UIInteraction] = []

    public lazy var safeAreaLayoutGuide = UILayoutGuide()
    public lazy var leadingAnchor = NSLayoutXAxisAnchor()
    public lazy var trailingAnchor = NSLayoutXAxisAnchor()
    public lazy var leftAnchor = NSLayoutXAxisAnchor()
    public lazy var rightAnchor = NSLayoutXAxisAnchor()
    public lazy var topAnchor = NSLayoutYAxisAnchor()
    public lazy var bottomAnchor = NSLayoutYAxisAnchor()
    public lazy var widthAnchor = NSLayoutDimension()
    public lazy var heightAnchor = NSLayoutDimension()
    public lazy var centerXAnchor = NSLayoutXAxisAnchor()
    public lazy var centerYAnchor = NSLayoutYAxisAnchor()

    private var huggingPriorities: [NSLayoutConstraint.Axis: UILayoutPriority] = [:]
    private var compressionPriorities: [NSLayoutConstraint.Axis: UILayoutPriority] = [:]

    public init(frame: CGRect) {
        self.frame = frame
        self.bounds = CGRect(origin: .zero, size: frame.size)
        self.center = CGPoint(x: frame.midX, y: frame.midY)
        super.init()
        self.layer.frame = frame
        self.layer.bounds = self.bounds
    }

    public convenience override init() {
        self.init(frame: .zero)
    }

    public required init?(coder: NSCoder) {
        self.frame = .zero
        self.bounds = .zero
        super.init()
    }

    open func addSubview(_ view: UIView) {
        if view.superview === self { return }
        view.removeFromSuperview()
        let targetWindow = window
        view.willMove(toWindow: targetWindow)
        view.superview = self
        view._propagateWindow(targetWindow)
        subviews.append(view)
        view.didMoveToSuperview()
        if targetWindow != nil {
            view._notifyDidMoveToWindow()
        }
    }

    private func _propagateWindow(_ newWindow: UIWindow?) {
        _window = newWindow
        for child in subviews {
            child._propagateWindow(newWindow)
        }
    }

    private func _notifyDidMoveToWindow() {
        didMoveToWindow()
        for child in subviews {
            child._notifyDidMoveToWindow()
        }
    }

    open func insertSubview(_ view: UIView, at index: Int) {
        if view.superview === self {
            subviews.removeAll { $0 === view }
        } else {
            view.removeFromSuperview()
            view.willMove(toWindow: window)
            view.superview = self
            view._window = window
        }
        let clamped = max(0, min(index, subviews.count))
        subviews.insert(view, at: clamped)
        view.didMoveToSuperview()
        view.didMoveToWindow()
    }

    open func removeFromSuperview() {
        guard let parent = superview else { return }
        willMove(toWindow: nil)
        parent.subviews.removeAll { $0 === self }
        superview = nil
        _window = nil
        didMoveToSuperview()
        didMoveToWindow()
    }

    open func willMove(toWindow newWindow: UIWindow?) {}
    open func didMoveToWindow() {}
    open func didMoveToSuperview() {}
    open func layoutSubviews() {}
    open func safeAreaInsetsDidChange() {}
    open func setNeedsLayout() {}

    @discardableResult
    public func registerForTraitChanges<T: UIView>(
        _ traits: [AnyHashable],
        handler: @escaping (T, UITraitCollection) -> Void
    ) -> any UITraitChangeRegistration {
        _ = traits
        _traitChangeHandlers.append { view, prev in
            if let typed = view as? T {
                handler(typed, prev)
            }
        }
        return _PikiTraitChangeRegistration()
    }

    open func layoutIfNeeded() {
        layoutSubviews()
        for child in subviews {
            child.layoutIfNeeded()
        }
    }

    open func setNeedsDisplay() {}

    open func sizeThatFits(_ size: CGSize) -> CGSize {
        frame.size
    }

    open func sizeToFit() {
        let fitted = sizeThatFits(bounds.size)
        frame = CGRect(origin: frame.origin, size: fitted)
    }

    open func addGestureRecognizer(_ gestureRecognizer: UIGestureRecognizer) {
        gestureRecognizer.view = self
        if gestureRecognizers == nil { gestureRecognizers = [] }
        gestureRecognizers?.append(gestureRecognizer)
    }

    open func removeGestureRecognizer(_ gestureRecognizer: UIGestureRecognizer) {
        gestureRecognizers?.removeAll { $0 === gestureRecognizer }
        if gestureRecognizer.view === self {
            gestureRecognizer.view = nil
        }
    }

    open func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    open func addInteraction(_ interaction: any UIInteraction) {
        interactions.append(interaction)
        interaction.didMove(to: self)
    }

    open func removeInteraction(_ interaction: any UIInteraction) {
        interaction.willMove(to: nil)
        interactions.removeAll { $0 === interaction }
    }

    open func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.contains(point)
    }

    open func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01 else { return nil }
        guard self.point(inside: point, with: event) else { return nil }
        for subview in subviews.reversed() {
            let converted = convert(point, to: subview)
            if let hit = subview.hitTest(converted, with: event) {
                return hit
            }
        }
        return self
    }

    open func convert(_ point: CGPoint, to view: UIView?) -> CGPoint {
        guard let target = view else { return point }
        if target === self { return point }
        return CGPoint(
            x: point.x + frame.origin.x - target.frame.origin.x,
            y: point.y + frame.origin.y - target.frame.origin.y
        )
    }

    open func convert(_ point: CGPoint, from view: UIView?) -> CGPoint {
        guard let source = view else { return point }
        return source.convert(point, to: self)
    }

    open func convert(_ rect: CGRect, to view: UIView?) -> CGRect {
        let origin = convert(rect.origin, to: view)
        return CGRect(origin: origin, size: rect.size)
    }

    open func convert(_ rect: CGRect, from view: UIView?) -> CGRect {
        let origin = convert(rect.origin, from: view)
        return CGRect(origin: origin, size: rect.size)
    }

    open func setContentHuggingPriority(_ priority: UILayoutPriority, for axis: NSLayoutConstraint.Axis) {
        huggingPriorities[axis] = priority
    }

    open func contentHuggingPriority(for axis: NSLayoutConstraint.Axis) -> UILayoutPriority {
        huggingPriorities[axis] ?? .defaultLow
    }

    open func setContentCompressionResistancePriority(_ priority: UILayoutPriority, for axis: NSLayoutConstraint.Axis) {
        compressionPriorities[axis] = priority
    }

    open func contentCompressionResistancePriority(for axis: NSLayoutConstraint.Axis) -> UILayoutPriority {
        compressionPriorities[axis] ?? .defaultHigh
    }

    open func drawHierarchy(in rect: CGRect, afterScreenUpdates afterUpdates: Bool) -> Bool {
        true
    }

    open func resizableSnapshotView(
        from rect: CGRect,
        afterScreenUpdates afterUpdates: Bool,
        withCapInsets capInsets: UIEdgeInsets
    ) -> UIView? {
        UIView(frame: CGRect(origin: .zero, size: rect.size))
    }

    public static func animate(
        withDuration duration: TimeInterval,
        animations: @escaping () -> Void,
        completion: ((Bool) -> Void)? = nil
    ) {
        animations()
        completion?(true)
    }

    public static func animate(
        withDuration duration: TimeInterval,
        delay: TimeInterval,
        options: UIView.AnimationOptions = [],
        animations: @escaping () -> Void,
        completion: ((Bool) -> Void)? = nil
    ) {
        animations()
        completion?(true)
    }
}

// MARK: - UIControl

@MainActor
open class UIControl: UIView {
    public struct Event: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }

        public static let touchDown = Event(rawValue: 1 << 0)
        public static let touchUpInside = Event(rawValue: 1 << 6)
        public static let touchUpOutside = Event(rawValue: 1 << 7)
        public static let valueChanged = Event(rawValue: 1 << 12)
        public static let primaryActionTriggered = Event(rawValue: 1 << 13)
        public static let editingDidBegin = Event(rawValue: 1 << 16)
        public static let editingChanged = Event(rawValue: 1 << 17)
        public static let editingDidEnd = Event(rawValue: 1 << 18)
        public static let editingDidEndOnExit = Event(rawValue: 1 << 19)
        public static let allEvents = Event(rawValue: 0xFFFFFFFF)
    }

    public struct State: OptionSet, Sendable {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }

        public static let normal = State([])
        public static let highlighted = State(rawValue: 1 << 0)
        public static let disabled = State(rawValue: 1 << 1)
        public static let selected = State(rawValue: 1 << 2)
        public static let focused = State(rawValue: 1 << 3)
    }

    open var isEnabled: Bool = true
    open var isSelected: Bool = false
    open var isHighlighted: Bool = false

    private struct TargetAction {
        weak var target: AnyObject?
        let action: Selector
        let events: UIControl.Event
    }

    private var targetActions: [TargetAction] = []

    open func addTarget(_ target: Any?, action: Selector, for controlEvents: UIControl.Event) {
        targetActions.append(TargetAction(target: target as AnyObject?, action: action, events: controlEvents))
    }

    open func removeTarget(_ target: Any?, action: Selector?, for controlEvents: UIControl.Event) {
        targetActions.removeAll { entry in
            let targetMatch = target == nil || entry.target === (target as AnyObject?)
            let actionMatch = action == nil || entry.action == action
            return targetMatch && actionMatch && !entry.events.intersection(controlEvents).isEmpty
        }
    }

    open func sendActions(for controlEvents: UIControl.Event) {
        #if canImport(ObjectiveC)
        for entry in targetActions where !entry.events.intersection(controlEvents).isEmpty {
            if let obj = entry.target as? NSObject, obj.responds(to: entry.action) {
                obj.perform(entry.action, with: self)
            }
        }
        #else
        _ = controlEvents
        #endif
    }
}

// MARK: - UIWindow

@MainActor
open class UIWindow: UIView {
    /// Shared host window used when mounting SwiftUI `UIViewRepresentable` views so `view.window != nil`.
    public static let pikiSharedWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))

    public struct Level: RawRepresentable, Hashable, Comparable, Sendable {
        public var rawValue: CGFloat
        public init(rawValue: CGFloat) { self.rawValue = rawValue }

        public static let normal = Level(rawValue: 0)
        public static let statusBar = Level(rawValue: 1000)
        public static let alert = Level(rawValue: 2000)

        public static func < (lhs: Level, rhs: Level) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        public static func + (lhs: Level, rhs: CGFloat) -> Level {
            Level(rawValue: lhs.rawValue + rhs)
        }

        public static func - (lhs: Level, rhs: CGFloat) -> Level {
            Level(rawValue: lhs.rawValue - rhs)
        }
    }

    open weak var windowScene: UIWindowScene?
    open var windowLevel: UIWindow.Level = .normal
    open var rootViewController: UIViewController? {
        didSet {
            if let vc = rootViewController {
                vc.view.frame = bounds
                addSubview(vc.view)
            }
        }
    }
    open private(set) var isKeyWindow: Bool = false
    open var canBecomeKey: Bool { true }

    public init(windowScene: UIWindowScene) {
        self.windowScene = windowScene
        super.init(frame: windowScene.screen.bounds)
        windowScene.windows.append(self)
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    open func makeKey() {
        guard canBecomeKey else { return }
        windowScene?.windows.forEach { $0.isKeyWindow = false }
        isKeyWindow = true
    }

    open func makeKeyAndVisible() {
        isHidden = false
        makeKey()
    }
}

// MARK: - UIViewController & UINavigationController

@MainActor
public protocol UIViewControllerTransitionCoordinator: AnyObject {
    var isAnimated: Bool { get }
    var isInteractive: Bool { get }
    var isCancelled: Bool { get }
    var transitionDuration: TimeInterval { get }
}

@MainActor
open class UINavigationItem: NSObject {
    open var title: String?
    open var prompt: String?
    open var hidesBackButton: Bool = false
}

@MainActor
open class UIViewController: UIResponder {
    private var _view: UIView?
    open var view: UIView! {
        get {
            if _view == nil {
                loadView()
                viewDidLoad()
            }
            return _view
        }
        set {
            _view = newValue
            _view?.viewController = self
        }
    }

    open var isViewLoaded: Bool { _view != nil }
    open var title: String?
    open var navigationItem: UINavigationItem = UINavigationItem()
    open weak var navigationController: UINavigationController?
    open weak var parent: UIViewController?
    open private(set) var children: [UIViewController] = []
    open private(set) var presentedViewController: UIViewController?
    open private(set) weak var presentingViewController: UIViewController?
    open var additionalSafeAreaInsets: UIEdgeInsets = .zero {
        didSet {
            _applyAdditionalSafeAreaInsets()
        }
    }
    open var transitionCoordinator: (any UIViewControllerTransitionCoordinator)?

    open func _applyAdditionalSafeAreaInsets() {}

    open override var next: UIResponder? {
        navigationController ?? parent ?? view.superview
    }

    public init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        super.init()
    }

    public convenience override init() {
        self.init(nibName: nil, bundle: nil)
    }

    public required init?(coder: NSCoder) {
        super.init()
    }

    open func loadView() {
        let v = UIView(frame: UIScreen.main.bounds)
        v.viewController = self
        _view = v
    }

    open func viewDidLoad() {}
    open func viewWillAppear(_ animated: Bool) {}
    open func viewDidAppear(_ animated: Bool) {}
    open func viewWillDisappear(_ animated: Bool) {}
    open func viewDidDisappear(_ animated: Bool) {}
    open func viewWillLayoutSubviews() {}
    open func viewDidLayoutSubviews() {}

    open func addChild(_ childController: UIViewController) {
        childController.parent = self
        children.append(childController)
    }

    open func removeFromParent() {
        parent?.children.removeAll { $0 === self }
        parent = nil
    }

    open func didMove(toParent parent: UIViewController?) {}

    open func present(
        _ viewControllerToPresent: UIViewController,
        animated flag: Bool,
        completion: (() -> Void)? = nil
    ) {
        presentedViewController = viewControllerToPresent
        viewControllerToPresent.presentingViewController = self
        completion?()
    }

    open func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        if let presented = presentedViewController {
            presented.presentingViewController = nil
            presentedViewController = nil
        } else if let presenting = presentingViewController {
            presenting.presentedViewController = nil
            presentingViewController = nil
        }
        completion?()
    }
}

#if canImport(ObjectiveC)
@MainActor
@objc public protocol UINavigationControllerDelegate: NSObjectProtocol {
    @objc optional func navigationController(
        _ navigationController: UINavigationController,
        willShow viewController: UIViewController,
        animated: Bool
    )
    @objc optional func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    )
}
#else
@MainActor
public protocol UINavigationControllerDelegate: AnyObject {}
#endif

@MainActor
open class UINavigationBar: UIView {
    open var prefersLargeTitles: Bool = false
    open var isTranslucent: Bool = true
}

@MainActor
open class UINavigationController: UIViewController {
    open var viewControllers: [UIViewController] = [] {
        didSet {
            for vc in viewControllers {
                vc.navigationController = self
                vc.parent = self
            }
            _attachTopViewIfLoaded()
            _applyAdditionalSafeAreaInsets()
        }
    }
    open var topViewController: UIViewController? { viewControllers.last }
    open var visibleViewController: UIViewController? { presentedViewController ?? topViewController }
    open weak var delegate: (any UINavigationControllerDelegate)?
    open var isNavigationBarHidden: Bool = false
    open var navigationBar: UINavigationBar = UINavigationBar(frame: CGRect(x: 0, y: 0, width: 402, height: 44))
    open var interactivePopGestureRecognizer: UIGestureRecognizer? = UIScreenEdgePanGestureRecognizer()
    open var interactiveContentPopGestureRecognizer: UIGestureRecognizer? = UIPanGestureRecognizer()

    private let _baseTopSafeArea: CGFloat = 54

    public init(rootViewController: UIViewController) {
        super.init(nibName: nil, bundle: nil)
        self.viewControllers = [rootViewController]
        rootViewController.navigationController = self
        rootViewController.parent = self
    }

    public override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    open override func loadView() {
        super.loadView()
        view.addSubview(navigationBar)
        _attachTopViewIfLoaded()
        _applyAdditionalSafeAreaInsets()
    }

    private func _attachTopViewIfLoaded() {
        guard isViewLoaded, let top = topViewController else { return }
        if top.view.superview !== view {
            top.view.frame = view.bounds
            view.insertSubview(top.view, at: 0)
        }
    }

    open override func _applyAdditionalSafeAreaInsets() {
        let barTop = _baseTopSafeArea + additionalSafeAreaInsets.top
        navigationBar.frame = CGRect(
            x: 0,
            y: barTop,
            width: max(view.bounds.width, 402),
            height: 44
        )
        let contentTop = barTop + (isNavigationBarHidden ? 0 : navigationBar.frame.height)
        for vc in viewControllers {
            vc.view.safeAreaInsets.top = contentTop + vc.additionalSafeAreaInsets.top
        }
    }

    open func pushViewController(_ viewController: UIViewController, animated: Bool) {
        viewController.navigationController = self
        viewControllers.append(viewController)
    }

    @discardableResult
    open func popViewController(animated: Bool) -> UIViewController? {
        guard viewControllers.count > 1 else { return nil }
        let popped = viewControllers.removeLast()
        popped.navigationController = nil
        return popped
    }

    @discardableResult
    open func popToRootViewController(animated: Bool) -> [UIViewController]? {
        guard viewControllers.count > 1 else { return nil }
        let popped = Array(viewControllers.dropFirst())
        viewControllers = [viewControllers[0]]
        popped.forEach { $0.navigationController = nil }
        return popped
    }

    open func setViewControllers(_ viewControllers: [UIViewController], animated: Bool) {
        self.viewControllers = viewControllers
    }

    open func setNavigationBarHidden(_ hidden: Bool, animated: Bool) {
        isNavigationBarHidden = hidden
    }
}

// MARK: - UIScrollView

#if canImport(ObjectiveC)
@MainActor
@objc public protocol UIScrollViewDelegate: NSObjectProtocol {
    @objc optional func scrollViewDidScroll(_ scrollView: UIScrollView)
    @objc optional func scrollViewDidZoom(_ scrollView: UIScrollView)
    @objc optional func scrollViewWillBeginDragging(_ scrollView: UIScrollView)
    @objc optional func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool)
    @objc optional func scrollViewDidEndDecelerating(_ scrollView: UIScrollView)
    @objc optional func viewForZooming(in scrollView: UIScrollView) -> UIView?
    @objc optional func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?)
    @objc optional func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat)
}
#else
@MainActor
public protocol UIScrollViewDelegate: AnyObject {
    func scrollViewDidScroll(_ scrollView: UIScrollView)
    func viewForZooming(in scrollView: UIScrollView) -> UIView?
}
public extension UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {}
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { nil }
}
#endif

@MainActor
open class UIScrollView: UIView {
    public enum ContentInsetAdjustmentBehavior: Int, Sendable, Hashable {
        case automatic = 0
        case scrollableAxes = 1
        case never = 2
        case always = 3
    }

    public enum KeyboardDismissMode: Int, Sendable, Hashable {
        case none = 0
        case onDrag = 1
        case interactive = 2
        case onDragWithAccessory = 3
        case interactiveWithAccessory = 4
    }

    open weak var delegate: (any UIScrollViewDelegate)?
    open var contentOffset: CGPoint = .zero
    open var contentSize: CGSize = .zero
    open var contentInset: UIEdgeInsets = .zero
    open var adjustedContentInset: UIEdgeInsets { contentInset }
    open var contentInsetAdjustmentBehavior: ContentInsetAdjustmentBehavior = .automatic
    open var keyboardDismissMode: KeyboardDismissMode = .none
    open var isScrollEnabled: Bool = true
    open var isPagingEnabled: Bool = false
    open var bounces: Bool = true
    open var showsHorizontalScrollIndicator: Bool = true
    open var showsVerticalScrollIndicator: Bool = true
    open var minimumZoomScale: CGFloat = 1.0
    open var maximumZoomScale: CGFloat = 1.0
    open var zoomScale: CGFloat = 1.0

    public let contentLayoutGuide = UILayoutGuide()
    public let frameLayoutGuide = UILayoutGuide()

    open func setContentOffset(_ contentOffset: CGPoint, animated: Bool) {
        self.contentOffset = contentOffset
    }

    open func setZoomScale(_ scale: CGFloat, animated: Bool) {
        self.zoomScale = max(minimumZoomScale, min(maximumZoomScale, scale))
    }

    open func zoom(to rect: CGRect, animated: Bool) {
        guard rect.width > 0, bounds.width > 0 else { return }
        let targetScale = bounds.width / rect.width
        setZoomScale(targetScale, animated: animated)
    }
}

// MARK: - UIImageView

@MainActor
open class UIImageView: UIView {
    open var image: UIImage?
    open var highlightedImage: UIImage?
    open var isHighlighted: Bool = false

    public init(image: UIImage?) {
        self.image = image
        let size = image?.size ?? .zero
        super.init(frame: CGRect(origin: .zero, size: size))
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
    }
}

// MARK: - UITextInput, UITextField & Text Configuration

public struct UITextContentType: RawRepresentable, Hashable, Sendable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let name = UITextContentType(rawValue: "name")
    public static let givenName = UITextContentType(rawValue: "givenName")
    public static let familyName = UITextContentType(rawValue: "familyName")
    public static let nickname = UITextContentType(rawValue: "nickname")
    public static let username = UITextContentType(rawValue: "username")
    public static let password = UITextContentType(rawValue: "password")
    public static let newPassword = UITextContentType(rawValue: "newPassword")
    public static let oneTimeCode = UITextContentType(rawValue: "oneTimeCode")
    public static let emailAddress = UITextContentType(rawValue: "emailAddress")
    public static let telephoneNumber = UITextContentType(rawValue: "telephoneNumber")
    public static let addressCity = UITextContentType(rawValue: "addressCity")
    public static let addressState = UITextContentType(rawValue: "addressState")
    public static let addressCityAndState = UITextContentType(rawValue: "addressCityAndState")
    public static let countryName = UITextContentType(rawValue: "countryName")
    public static let postalCode = UITextContentType(rawValue: "postalCode")
    public static let location = UITextContentType(rawValue: "location")
    public static let URL = UITextContentType(rawValue: "URL")
}

open class UITextInputPasswordRules: NSObject, @unchecked Sendable {
    public let passwordRulesDescriptor: String

    public init(descriptor passwordRulesDescriptor: String) {
        self.passwordRulesDescriptor = passwordRulesDescriptor
        super.init()
    }
}

public enum UITextAutocapitalizationType: Int, Sendable, Hashable {
    case none = 0
    case words = 1
    case sentences = 2
    case allCharacters = 3
}

public enum UITextAutocorrectionType: Int, Sendable, Hashable {
    case `default` = 0
    case no = 1
    case yes = 2
}

public enum UITextSpellCheckingType: Int, Sendable, Hashable {
    case `default` = 0
    case no = 1
    case yes = 2
}

public enum UITextSmartQuotesType: Int, Sendable, Hashable {
    case `default` = 0
    case no = 1
    case yes = 2
}

public enum UITextSmartDashesType: Int, Sendable, Hashable {
    case `default` = 0
    case no = 1
    case yes = 2
}

public enum UITextSmartInsertDeleteType: Int, Sendable, Hashable {
    case `default` = 0
    case no = 1
    case yes = 2
}

public enum UIReturnKeyType: Int, Sendable, Hashable {
    case `default` = 0
    case go = 1
    case google = 2
    case join = 3
    case next = 4
    case route = 5
    case search = 6
    case send = 7
    case yahoo = 8
    case done = 9
    case emergencyCall = 10
    case `continue` = 11
}

public enum UIKeyboardType: Int, Sendable, Hashable {
    case `default` = 0
    case asciiCapable = 1
    case numbersAndPunctuation = 2
    case URL = 3
    case numberPad = 4
    case phonePad = 5
    case namePhonePad = 6
    case emailAddress = 7
    case decimalPad = 8
    case twitter = 9
    case webSearch = 10
    case asciiCapableNumberPad = 11
}

public enum NSTextAlignment: Int, Sendable, Hashable {
    case left = 0
    case center = 1
    case right = 2
    case justified = 3
    case natural = 4
}

@MainActor
open class UITextPosition: NSObject {
    public let offset: Int
    public init(offset: Int) {
        self.offset = offset
        super.init()
    }
}

@MainActor
open class UITextRange: NSObject {
    public let start: UITextPosition
    public let end: UITextPosition
    public var isEmpty: Bool { start.offset == end.offset }

    public init(start: UITextPosition, end: UITextPosition) {
        self.start = start
        self.end = end
        super.init()
    }
}

@MainActor
public protocol UITextInput: AnyObject {
    var beginningOfDocument: UITextPosition { get }
    var endOfDocument: UITextPosition { get }
    var selectedTextRange: UITextRange? { get set }
    func position(from position: UITextPosition, offset: Int) -> UITextPosition?
    func textRange(from fromPosition: UITextPosition, to toPosition: UITextPosition) -> UITextRange?
}

#if canImport(ObjectiveC)
@MainActor
@objc public protocol UITextFieldDelegate: NSObjectProtocol {
    @objc optional func textFieldShouldBeginEditing(_ textField: UITextField) -> Bool
    @objc optional func textFieldDidBeginEditing(_ textField: UITextField)
    @objc optional func textFieldShouldEndEditing(_ textField: UITextField) -> Bool
    @objc optional func textFieldDidEndEditing(_ textField: UITextField)
    @objc optional func textField(
        _ textField: UITextField,
        shouldChangeCharactersIn range: NSRange,
        replacementString string: String
    ) -> Bool
    @objc optional func textFieldShouldClear(_ textField: UITextField) -> Bool
    @objc optional func textFieldShouldReturn(_ textField: UITextField) -> Bool
}
#else
@MainActor
public protocol UITextFieldDelegate: AnyObject {
    func textFieldShouldBeginEditing(_ textField: UITextField) -> Bool
    func textFieldDidBeginEditing(_ textField: UITextField)
    func textFieldDidEndEditing(_ textField: UITextField)
    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool
    func textFieldShouldReturn(_ textField: UITextField) -> Bool
}
public extension UITextFieldDelegate {
    func textFieldShouldBeginEditing(_ textField: UITextField) -> Bool { true }
    func textFieldDidBeginEditing(_ textField: UITextField) {}
    func textFieldDidEndEditing(_ textField: UITextField) {}
    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool { true }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool { true }
}
#endif

@MainActor
open class UITextField: UIControl, UITextInput {
    public static let textDidBeginEditingNotification = Notification.Name("UITextFieldTextDidBeginEditingNotification")
    public static let textDidChangeNotification = Notification.Name("UITextFieldTextDidChangeNotification")
    public static let textDidEndEditingNotification = Notification.Name("UITextFieldTextDidEndEditingNotification")

    open weak var delegate: (any UITextFieldDelegate)?
    open var text: String? = ""
    open var attributedText: NSAttributedString?
    open var placeholder: String?
    open var attributedPlaceholder: NSAttributedString?
    open var font: UIFont? = .systemFont(ofSize: 17)
    open var textColor: UIColor? = .label
    open var textAlignment: NSTextAlignment = .natural
    open var isSecureTextEntry: Bool = false
    open var adjustsFontForContentSizeCategory: Bool = false
    open var textContentType: UITextContentType! = nil
    open var passwordRules: UITextInputPasswordRules?
    open var autocapitalizationType: UITextAutocapitalizationType = .sentences
    open var autocorrectionType: UITextAutocorrectionType = .default
    open var spellCheckingType: UITextSpellCheckingType = .default
    open var smartQuotesType: UITextSmartQuotesType = .default
    open var smartDashesType: UITextSmartDashesType = .default
    open var smartInsertDeleteType: UITextSmartInsertDeleteType = .default
    open var returnKeyType: UIReturnKeyType = .default
    open var keyboardType: UIKeyboardType = .default

    open override var canBecomeFirstResponder: Bool { isEnabled }

    open var beginningOfDocument: UITextPosition {
        UITextPosition(offset: 0)
    }

    open var endOfDocument: UITextPosition {
        UITextPosition(offset: (text ?? "").utf16.count)
    }

    open var selectedTextRange: UITextRange?

    open func position(from position: UITextPosition, offset: Int) -> UITextPosition? {
        let count = (text ?? "").utf16.count
        let target = position.offset + offset
        guard target >= 0 && target <= count else { return nil }
        return UITextPosition(offset: target)
    }

    open func textRange(from fromPosition: UITextPosition, to toPosition: UITextPosition) -> UITextRange? {
        UITextRange(start: fromPosition, end: toPosition)
    }
}

// MARK: - UIHostingController

@MainActor
open class UIHostingController<Content>: UIViewController {
    open var rootView: Content

    public init(rootView: Content) {
        self.rootView = rootView
        super.init(nibName: nil, bundle: nil)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
