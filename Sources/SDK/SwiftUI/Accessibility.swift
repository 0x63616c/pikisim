import Foundation
import PikiProtocol
import PikiRuntime

#if PIKI_SDK_BUILD
import UIKit
#else
import PikiUIKit
#endif

// MARK: - AccessibilityTraits

public struct AccessibilityTraits: OptionSet, Hashable, Sendable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let isButton = AccessibilityTraits(rawValue: 1 << 0)
    public static let isHeader = AccessibilityTraits(rawValue: 1 << 1)
    public static let isSelected = AccessibilityTraits(rawValue: 1 << 2)
    public static let isImage = AccessibilityTraits(rawValue: 1 << 3)
    public static let isStaticText = AccessibilityTraits(rawValue: 1 << 4)
    public static let isLink = AccessibilityTraits(rawValue: 1 << 5)
    public static let isModal = AccessibilityTraits(rawValue: 1 << 6)
    public static let isToggle = AccessibilityTraits(rawValue: 1 << 7)
    public static let updatesFrequently = AccessibilityTraits(rawValue: 1 << 8)
    public static let causesPageTurn = AccessibilityTraits(rawValue: 1 << 9)
    public static let startsMediaSession = AccessibilityTraits(rawValue: 1 << 10)
    public static let isTabBar = AccessibilityTraits(rawValue: 1 << 11)
    public static let isSearchField = AccessibilityTraits(rawValue: 1 << 12)
    public static let isKeyboardKey = AccessibilityTraits(rawValue: 1 << 13)
    public static let allowsDirectInteraction = AccessibilityTraits(rawValue: 1 << 14)
    public static let playsSound = AccessibilityTraits(rawValue: 1 << 15)
    public static let isSummaryElement = AccessibilityTraits(rawValue: 1 << 16)
}

// MARK: - AccessibilityChildBehavior

public struct AccessibilityChildBehavior: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case ignore
        case contain
        case combine
    }

    let kind: Kind

    public static let ignore = AccessibilityChildBehavior(kind: .ignore)
    public static let contain = AccessibilityChildBehavior(kind: .contain)
    public static let combine = AccessibilityChildBehavior(kind: .combine)
}

// MARK: - AccessibilityNotification

public enum AccessibilityNotification {
    public struct Announcement: Sendable {
        public let text: String

        public init(_ text: String) {
            self.text = text
        }

        public init(_ text: AttributedString) {
            self.text = String(text.characters)
        }

        public func post() {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    public struct ScreenChanged {
        public let argument: Any?

        public init(_ argument: Any? = nil) {
            self.argument = argument
        }

        public func post() {
            UIAccessibility.post(notification: .screenChanged, argument: argument)
        }
    }

    public struct LayoutChanged {
        public let argument: Any?

        public init(_ argument: Any? = nil) {
            self.argument = argument
        }

        public func post() {
            UIAccessibility.post(notification: .layoutChanged, argument: argument)
        }
    }

    public struct PageScrolled: Sendable {
        public let text: String

        public init(_ text: String) {
            self.text = text
        }

        public func post() {
            UIAccessibility.post(notification: .pageScrolled, argument: text)
        }
    }
}

// MARK: - AccessibilityActionKind

public struct AccessibilityActionKind: Equatable, Hashable, Sendable {
    let rawValue: String

    private init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let `default` = AccessibilityActionKind(rawValue: "default")
    public static let escape = AccessibilityActionKind(rawValue: "escape")
    public static let magicTap = AccessibilityActionKind(rawValue: "magicTap")

    public init(named name: Text) {
        self.rawValue = name.content
    }
}

// MARK: - @AccessibilityFocusState

@propertyWrapper
public struct AccessibilityFocusState<Value: Hashable>: PikiDynamicProperty {
    @propertyWrapper
    public struct Binding {
        let getter: () -> Value
        let setter: (Value) -> Void

        public var wrappedValue: Value {
            get { getter() }
            nonmutating set { setter(newValue) }
        }

        public var projectedValue: Binding { self }
    }

    private let box: _StateBox<Value>

    public init() where Value == Bool {
        self.box = _StateBox(initialValue: false)
    }

    public init<T: Hashable>() where Value == T? {
        self.box = _StateBox(initialValue: nil)
    }

    public var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }

    public var projectedValue: Binding {
        let box = self.box
        return Binding(getter: { box.value }, setter: { box.value = $0 })
    }

    public func _pikiInstall(context: RenderContext, path: String, slotIndex: inout Int) {
        let key = "\(path):a11yFocus\(slotIndex)"
        slotIndex += 1
        let resolved = context.stateStore.readOrInit(key: key) { box.fallbackValue }
        box.store = context.stateStore
        box.key = key
        box.fallbackValue = resolved
    }
}

// MARK: - Accessibility View Modifiers

public extension View {
    func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> some View {
        self
    }

    func accessibilityAddTraits(_ traits: AccessibilityTraits) -> some View {
        self
    }

    func accessibilityRemoveTraits(_ traits: AccessibilityTraits) -> some View {
        self
    }

    func accessibilityLabel(_ label: Text) -> some View {
        accessibilityLabel(label.content)
    }

    func accessibilityValue(_ value: Text) -> some View {
        accessibilityValue(value.content)
    }

    func accessibilityHint(_ hint: String) -> some View { self }
    func accessibilityHint(_ hint: Text) -> some View { self }
    func accessibilityHint(_ hintKey: LocalizedStringKey) -> some View { self }

    #if canImport(Darwin) || PIKI_SDK_BUILD
    func accessibilityLabel(_ label: LocalizedStringResource) -> some View {
        accessibilityLabel(String(localized: label))
    }

    func accessibilityValue(_ value: LocalizedStringResource) -> some View {
        accessibilityValue(String(localized: value))
    }

    func accessibilityHint(_ hint: LocalizedStringResource) -> some View { self }
    #endif

    func accessibilityAction(_ actionKind: AccessibilityActionKind = .default, _ handler: @escaping () -> Void) -> some View {
        self
    }

    func accessibilityAction(named name: String, _ handler: @escaping () -> Void) -> some View {
        self
    }

    func accessibilityAction(named name: Text, _ handler: @escaping () -> Void) -> some View {
        self
    }

    func accessibilityAction(named nameKey: LocalizedStringKey, _ handler: @escaping () -> Void) -> some View {
        self
    }

    func accessibilityActions<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        self
    }

    func accessibilitySortPriority(_ sortPriority: Double) -> some View {
        self
    }

    func accessibilityRepresentation<V: View>(@ViewBuilder representation: () -> V) -> some View {
        self
    }

    func accessibilityFocused(_ condition: AccessibilityFocusState<Bool>.Binding) -> some View {
        self
    }

    func accessibilityFocused<Value: Hashable>(_ binding: AccessibilityFocusState<Value?>.Binding, equals value: Value) -> some View {
        self
    }

    func accessibilityShowsLargeContentViewer() -> some View {
        self
    }

    func accessibilityShowsLargeContentViewer<V: View>(@ViewBuilder _ largeContentView: () -> V) -> some View {
        self
    }

    func accessibilityAdjustableAction(_ handler: @escaping (AccessibilityAdjustmentDirection) -> Void) -> some View {
        self
    }

    func accessibilityChildren<V: View>(@ViewBuilder children: () -> V) -> some View {
        self
    }
}
