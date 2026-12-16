import Foundation
@_exported import Observation
import PikiProtocol
import PikiRuntime

#if PIKI_SDK_BUILD
import UIKit
#else
import PikiUIKit
#endif

// MARK: - @State

final class _StateBox<Value>: @unchecked Sendable {
    var fallbackValue: Value
    weak var store: StateStore?
    var key: String?

    init(initialValue: Value) {
        self.fallbackValue = initialValue
    }

    var value: Value {
        get {
            if let store, let key, let existing: Value = store.get(key: key) {
                return existing
            }
            return fallbackValue
        }
        set {
            fallbackValue = newValue
            if let store, let key {
                store.set(key: key, value: newValue)
            }
        }
    }
}

@propertyWrapper
public struct State<Value>: PikiDynamicProperty {
    private let box: _StateBox<Value>

    public init(wrappedValue value: Value) {
        self.box = _StateBox(initialValue: value)
    }

    public init(initialValue value: Value) {
        self.box = _StateBox(initialValue: value)
    }

    public var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }

    public var projectedValue: Binding<Value> {
        let box = self.box
        return Binding(
            get: { box.value },
            set: { box.value = $0 }
        )
    }

    public func _pikiInstall(context: RenderContext, path: String, slotIndex: inout Int) {
        let key = "\(path):state\(slotIndex)"
        slotIndex += 1
        let resolved = context.stateStore.readOrInit(key: key) {
            box.fallbackValue
        }
        box.store = context.stateStore
        box.key = key
        box.fallbackValue = resolved
    }
}

public extension State where Value: ExpressibleByNilLiteral {
    init() {
        self.init(initialValue: nil)
    }
}

// MARK: - @Binding

@propertyWrapper
@dynamicMemberLookup
public struct Binding<Value> {
    private let getter: () -> Value
    private let setter: (Value) -> Void

    public init(get: @escaping () -> Value, set: @escaping (Value) -> Void) {
        self.getter = get
        self.setter = set
    }

    public static func constant(_ value: Value) -> Binding<Value> {
        Binding(get: { value }, set: { _ in })
    }

    public var wrappedValue: Value {
        get { getter() }
        nonmutating set { setter(newValue) }
    }

    public var projectedValue: Binding<Value> { self }

    public subscript<Subject>(dynamicMember keyPath: WritableKeyPath<Value, Subject>) -> Binding<Subject> {
        Binding<Subject>(
            get: { self.wrappedValue[keyPath: keyPath] },
            set: { newVal in
                var copy = self.wrappedValue
                copy[keyPath: keyPath] = newVal
                self.wrappedValue = copy
            }
        )
    }

    public init?(_ base: Binding<Value?>) {
        guard base.wrappedValue != nil else { return nil }
        self.getter = { base.wrappedValue! }
        self.setter = { base.wrappedValue = $0 }
    }

    public init<V>(_ base: Binding<V>) where Value == V? {
        self.getter = { base.wrappedValue }
        self.setter = { newVal in
            if let v = newVal {
                base.wrappedValue = v
            }
        }
    }
}

// MARK: - @Bindable

@propertyWrapper
@dynamicMemberLookup
public struct Bindable<Value: AnyObject> {
    public var wrappedValue: Value

    public init(wrappedValue: Value) {
        self.wrappedValue = wrappedValue
    }

    public init(_ wrappedValue: Value) {
        self.wrappedValue = wrappedValue
    }

    public var projectedValue: Bindable<Value> { self }

    public subscript<Subject>(dynamicMember keyPath: ReferenceWritableKeyPath<Value, Subject>) -> Binding<Subject> {
        let obj = wrappedValue
        return Binding(
            get: { obj[keyPath: keyPath] },
            set: { obj[keyPath: keyPath] = $0 }
        )
    }
}

// MARK: - Environment

public protocol EnvironmentKey {
    associatedtype Value
    static var defaultValue: Self.Value { get }
}

public struct DismissAction: Sendable {
    private let action: @Sendable () -> Void

    public init(action: @escaping @Sendable () -> Void = {}) {
        self.action = action
    }

    public func callAsFunction() {
        action()
    }
}

public struct OpenURLAction: @unchecked Sendable {
    public struct Result: Sendable {
        enum Kind: Sendable {
            case handled
            case discarded
            case systemAction(URL?)
        }
        let kind: Kind

        public static let handled = Result(kind: .handled)
        public static let discarded = Result(kind: .discarded)
        public static let systemAction = Result(kind: .systemAction(nil))
        public static func systemAction(_ url: URL) -> Result { Result(kind: .systemAction(url)) }
    }

    private let handler: (URL) -> Result

    public init(handler: @escaping @Sendable (URL) -> Void = { _ in }) {
        self.handler = { url in
            handler(url)
            return .handled
        }
    }

    public init(handler: @escaping (URL) -> Result) {
        self.handler = handler
    }

    public func callAsFunction(_ url: URL) {
        _ = handler(url)
    }

    public func callAsFunction(_ url: URL, completion: @escaping (_ accepted: Bool) -> Void) {
        let res = handler(url)
        switch res.kind {
        case .discarded: completion(false)
        default: completion(true)
        }
    }
}

public enum ScenePhase: Int, Sendable, Equatable, Hashable, Comparable {
    case background = 0
    case inactive = 1
    case active = 2

    public static func < (lhs: ScenePhase, rhs: ScenePhase) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum UserInterfaceSizeClass: Sendable, Equatable, Hashable {
    case compact
    case regular
}

private struct ColorSchemeEnvironmentKey: EnvironmentKey {
    static let defaultValue: ColorScheme = .light
}

private struct IsEnabledEnvironmentKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

private struct FontEnvironmentKey: EnvironmentKey {
    static let defaultValue: Font? = nil
}

private struct MultilineTextAlignmentEnvironmentKey: EnvironmentKey {
    static let defaultValue: TextAlignment = .leading
}

private struct LineLimitEnvironmentKey: EnvironmentKey {
    static let defaultValue: Int? = nil
}

private struct DismissEnvironmentKey: EnvironmentKey {
    static let defaultValue: DismissAction = DismissAction()
}

private struct OpenURLEnvironmentKey: EnvironmentKey {
    static let defaultValue: OpenURLAction = OpenURLAction()
}

private struct ScenePhaseEnvironmentKey: EnvironmentKey {
    static let defaultValue: ScenePhase = .active
}

private struct HorizontalSizeClassEnvironmentKey: EnvironmentKey {
    static let defaultValue: UserInterfaceSizeClass? = .compact
}

private struct VerticalSizeClassEnvironmentKey: EnvironmentKey {
    static let defaultValue: UserInterfaceSizeClass? = .regular
}

private struct DisplayScaleEnvironmentKey: EnvironmentKey {
    static let defaultValue: CGFloat = 2.0
}

private struct LayoutDirectionEnvironmentKey: EnvironmentKey {
    static let defaultValue: LayoutDirection = .leftToRight
}

private struct DynamicTypeSizeEnvironmentKey: EnvironmentKey {
    static let defaultValue: DynamicTypeSize = .large
}

private struct AccessibilityReduceMotionEnvironmentKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct AccessibilityVoiceOverEnabledEnvironmentKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct AccessibilityDifferentiateWithoutColorEnvironmentKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct AccessibilityReduceTransparencyEnvironmentKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct RedactionReasonsEnvironmentKey: EnvironmentKey {
    static let defaultValue: RedactionReasons = []
}

private struct ControlSizeEnvironmentKey: EnvironmentKey {
    static let defaultValue: ControlSize = .regular
}

private struct ToolbarVerticalEdgeEnvironmentKey: EnvironmentKey {
    static let defaultValue: HorizontalEdge? = nil
}

public struct EnvironmentValues {
    var storage: PikiEnvironmentStorage

    public init() {
        self.storage = PikiEnvironmentStorage()
    }

    init(storage: PikiEnvironmentStorage, context: RenderContext? = nil) {
        self.storage = storage.copy()
        if let context {
            if self.storage.values[ObjectIdentifier(ColorSchemeEnvironmentKey.self)] == nil {
                self.storage.values[ObjectIdentifier(ColorSchemeEnvironmentKey.self)] =
                    context.colorScheme == .dark ? ColorScheme.dark : ColorScheme.light
            }
            if self.storage.values[ObjectIdentifier(DisplayScaleEnvironmentKey.self)] == nil {
                self.storage.values[ObjectIdentifier(DisplayScaleEnvironmentKey.self)] = CGFloat(context.device.scale)
            }
            if self.storage.values[ObjectIdentifier(HorizontalSizeClassEnvironmentKey.self)] == nil {
                self.storage.values[ObjectIdentifier(HorizontalSizeClassEnvironmentKey.self)] =
                    context.device.isRegularHorizontalSizeClass ? UserInterfaceSizeClass.regular : UserInterfaceSizeClass.compact
            }
            if self.storage.values[ObjectIdentifier(VerticalSizeClassEnvironmentKey.self)] == nil {
                self.storage.values[ObjectIdentifier(VerticalSizeClassEnvironmentKey.self)] =
                    context.device.isCompactVerticalSizeClass ? UserInterfaceSizeClass.compact : UserInterfaceSizeClass.regular
            }
            if self.storage.values[ObjectIdentifier(ToolbarVerticalEdgeEnvironmentKey.self)] == nil,
               context.device.isFoldable {
                self.storage.values[ObjectIdentifier(ToolbarVerticalEdgeEnvironmentKey.self)] = HorizontalEdge.trailing
            }
            if self.storage.values[ObjectIdentifier(DismissEnvironmentKey.self)] == nil, let host = context.host {
                self.storage.values[ObjectIdentifier(DismissEnvironmentKey.self)] = DismissAction { [weak host] in
                    _ = host?.back()
                }
            }
        }
    }

    public subscript<K: EnvironmentKey>(key: K.Type) -> K.Value {
        get {
            if let existing = storage.values[ObjectIdentifier(key)] as? K.Value {
                return existing
            }
            return K.defaultValue
        }
        set {
            storage.values[ObjectIdentifier(key)] = newValue
        }
    }

    public var colorScheme: ColorScheme {
        get { self[ColorSchemeEnvironmentKey.self] }
        set { self[ColorSchemeEnvironmentKey.self] = newValue }
    }

    public var isEnabled: Bool {
        get {
            if let ctx = RenderContext.current, ctx.inheritedDisabled {
                return false
            }
            return self[IsEnabledEnvironmentKey.self]
        }
        set { self[IsEnabledEnvironmentKey.self] = newValue }
    }

    public var font: Font? {
        get { self[FontEnvironmentKey.self] }
        set { self[FontEnvironmentKey.self] = newValue }
    }

    public var multilineTextAlignment: TextAlignment {
        get { self[MultilineTextAlignmentEnvironmentKey.self] }
        set { self[MultilineTextAlignmentEnvironmentKey.self] = newValue }
    }

    public var lineLimit: Int? {
        get { self[LineLimitEnvironmentKey.self] }
        set { self[LineLimitEnvironmentKey.self] = newValue }
    }

    public var dismiss: DismissAction {
        get { self[DismissEnvironmentKey.self] }
        set { self[DismissEnvironmentKey.self] = newValue }
    }

    public var openURL: OpenURLAction {
        get { self[OpenURLEnvironmentKey.self] }
        set { self[OpenURLEnvironmentKey.self] = newValue }
    }

    public var scenePhase: ScenePhase {
        get { self[ScenePhaseEnvironmentKey.self] }
        set { self[ScenePhaseEnvironmentKey.self] = newValue }
    }

    public var horizontalSizeClass: UserInterfaceSizeClass? {
        get { self[HorizontalSizeClassEnvironmentKey.self] }
        set { self[HorizontalSizeClassEnvironmentKey.self] = newValue }
    }

    public var verticalSizeClass: UserInterfaceSizeClass? {
        get { self[VerticalSizeClassEnvironmentKey.self] }
        set { self[VerticalSizeClassEnvironmentKey.self] = newValue }
    }

    public var displayScale: CGFloat {
        get { self[DisplayScaleEnvironmentKey.self] }
        set { self[DisplayScaleEnvironmentKey.self] = newValue }
    }

    public var layoutDirection: LayoutDirection {
        get { self[LayoutDirectionEnvironmentKey.self] }
        set { self[LayoutDirectionEnvironmentKey.self] = newValue }
    }

    public var dynamicTypeSize: DynamicTypeSize {
        get { self[DynamicTypeSizeEnvironmentKey.self] }
        set { self[DynamicTypeSizeEnvironmentKey.self] = newValue }
    }

    public var fontResolutionContext: Font.Context {
        Font.Context(dynamicTypeSize: dynamicTypeSize)
    }

    public var accessibilityReduceMotion: Bool {
        get { self[AccessibilityReduceMotionEnvironmentKey.self] }
        set { self[AccessibilityReduceMotionEnvironmentKey.self] = newValue }
    }

    public var accessibilityVoiceOverEnabled: Bool {
        get { self[AccessibilityVoiceOverEnabledEnvironmentKey.self] }
        set { self[AccessibilityVoiceOverEnabledEnvironmentKey.self] = newValue }
    }

    public var accessibilityDifferentiateWithoutColor: Bool {
        get { self[AccessibilityDifferentiateWithoutColorEnvironmentKey.self] }
        set { self[AccessibilityDifferentiateWithoutColorEnvironmentKey.self] = newValue }
    }

    public var accessibilityReduceTransparency: Bool {
        get { self[AccessibilityReduceTransparencyEnvironmentKey.self] }
        set { self[AccessibilityReduceTransparencyEnvironmentKey.self] = newValue }
    }

    public var redactionReasons: RedactionReasons {
        get { self[RedactionReasonsEnvironmentKey.self] }
        set { self[RedactionReasonsEnvironmentKey.self] = newValue }
    }

    public var controlSize: ControlSize {
        get { self[ControlSizeEnvironmentKey.self] }
        set { self[ControlSizeEnvironmentKey.self] = newValue }
    }

    public var toolbarVerticalEdge: HorizontalEdge? {
        get { self[ToolbarVerticalEdgeEnvironmentKey.self] }
        set { self[ToolbarVerticalEdgeEnvironmentKey.self] = newValue }
    }
}

final class _EnvironmentBox<Value>: @unchecked Sendable {
    var resolved: Value?
    let resolver: (EnvironmentValues) -> Value

    init(resolver: @escaping (EnvironmentValues) -> Value) {
        self.resolver = resolver
    }
}

@propertyWrapper
public struct Environment<Value>: PikiDynamicProperty {
    private let box: _EnvironmentBox<Value>

    public init(_ keyPath: KeyPath<EnvironmentValues, Value>) {
        self.box = _EnvironmentBox { env in env[keyPath: keyPath] }
    }

    public init(_ objectType: Value.Type) where Value: AnyObject & Observable {
        self.box = _EnvironmentBox { env in
            if let obj = env.storage.objects[ObjectIdentifier(Value.self)] as? Value {
                return obj
            }
            fatalError("No Observable object of type \(Value.self) found in Environment")
        }
    }

    public init<T: AnyObject & Observable>(_ objectType: T.Type) where Value == T? {
        self.box = _EnvironmentBox { env in
            env.storage.objects[ObjectIdentifier(T.self)] as? T
        }
    }

    public var wrappedValue: Value {
        if let resolved = box.resolved {
            return resolved
        }
        let env = RenderContext.current.map { EnvironmentValues(storage: $0.environment, context: $0) } ?? EnvironmentValues()
        return box.resolver(env)
    }

    public func _pikiInstall(context: RenderContext, path: String, slotIndex: inout Int) {
        let env = EnvironmentValues(storage: context.environment, context: context)
        box.resolved = box.resolver(env)
    }
}

// MARK: - @FocusState

@propertyWrapper
public struct FocusState<Value: Hashable>: PikiDynamicProperty {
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
        let key = "\(path):focus\(slotIndex)"
        slotIndex += 1
        let resolved = context.stateStore.readOrInit(key: key) { box.fallbackValue }
        box.store = context.stateStore
        box.key = key
        box.fallbackValue = resolved
    }
}

// MARK: - @ScaledMetric

@propertyWrapper
public struct ScaledMetric<Value: BinaryFloatingPoint> {
    public var wrappedValue: Value

    public init(wrappedValue: Value, relativeTo textStyle: Font.TextStyle = .body) {
        self.wrappedValue = wrappedValue
    }
}

extension ScaledMetric: Sendable where Value: Sendable {}

// MARK: - @GestureState

@propertyWrapper
public struct GestureState<Value>: PikiDynamicProperty {
    private let box: _StateBox<Value>

    public init(wrappedValue: Value) {
        self.box = _StateBox(initialValue: wrappedValue)
    }

    public init(initialValue: Value) {
        self.box = _StateBox(initialValue: initialValue)
    }

    public var wrappedValue: Value {
        box.value
    }

    public var projectedValue: GestureState<Value> { self }

    public func _pikiInstall(context: RenderContext, path: String, slotIndex: inout Int) {
        let key = "\(path):gesture\(slotIndex)"
        slotIndex += 1
        let resolved = context.stateStore.readOrInit(key: key) { box.fallbackValue }
        box.store = context.stateStore
        box.key = key
        box.fallbackValue = resolved
    }
}

// MARK: - @Namespace

@propertyWrapper
public struct Namespace: PikiDynamicProperty {
    public struct ID: Hashable, Sendable {
        let uuid: UUID
        public init() { self.uuid = UUID() }
    }

    private let box: _StateBox<ID>

    public init() {
        self.box = _StateBox(initialValue: ID())
    }

    public var wrappedValue: ID {
        box.value
    }

    public func _pikiInstall(context: RenderContext, path: String, slotIndex: inout Int) {
        let key = "\(path):ns\(slotIndex)"
        slotIndex += 1
        let resolved = context.stateStore.readOrInit(key: key) { box.fallbackValue }
        box.store = context.stateStore
        box.key = key
        box.fallbackValue = resolved
    }
}

// MARK: - @UIApplicationDelegateAdaptor

@propertyWrapper
public struct UIApplicationDelegateAdaptor<DelegateType: NSObject & UIApplicationDelegate>: PikiDynamicProperty {
    private let box: _StateBox<DelegateType>

    @MainActor
    public init(_ delegateType: DelegateType.Type = DelegateType.self) {
        self.box = _StateBox(initialValue: DelegateType())
    }

    public var wrappedValue: DelegateType {
        box.value
    }

    public var projectedValue: DelegateType {
        box.value
    }

    public func _pikiInstall(context: RenderContext, path: String, slotIndex: inout Int) {
        let key = "\(path):appDelegate\(slotIndex)"
        slotIndex += 1
        let resolved = context.stateStore.readOrInit(key: key) { box.fallbackValue }
        box.store = context.stateStore
        box.key = key
        box.fallbackValue = resolved
    }
}
