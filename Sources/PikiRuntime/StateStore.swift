import Foundation
import PikiProtocol

// MARK: - Structural @State Store & Snapshotting

public final class StateStore: @unchecked Sendable {
    private struct Slot {
        var value: Any
        var encode: ((Any) -> String?)?
    }

    private let lock = NSRecursiveLock()
    private var slots: [String: Slot] = [:]
    private var pendingSnapshot: [String: String] = [:]
    public var onMutate: (@Sendable () -> Void)?

    public init() {}

    /// Fetches or initializes a typed state value at a structural key.
    /// If a restored snapshot entry exists for `key` and `Value` conforms to `Decodable`,
    /// the snapshot entry is decoded and hydrated automatically.
    public func readOrInit<Value>(
        key: String,
        initial: () -> Value
    ) -> Value {
        lock.lock()
        defer { lock.unlock() }

        if let existing = slots[key]?.value as? Value {
            return existing
        }

        if let json = pendingSnapshot[key], let decoded = Self.decodeIfDecodable(Value.self, json: json) {
            pendingSnapshot.removeValue(forKey: key)
            slots[key] = Slot(value: decoded, encode: Self.makeEncoder(for: Value.self))
            return decoded
        }

        let value = initial()
        slots[key] = Slot(value: value, encode: Self.makeEncoder(for: Value.self))
        return value
    }

    /// Reads an existing typed state value if present.
    public func get<Value>(key: String, as type: Value.Type = Value.self) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        return slots[key]?.value as? Value
    }

    /// Updates a typed state value and notifies `onMutate`.
    public func set<Value>(key: String, value: Value) {
        lock.lock()
        let encoder = slots[key]?.encode ?? Self.makeEncoder(for: Value.self)
        slots[key] = Slot(value: value, encode: encoder)
        pendingSnapshot.removeValue(forKey: key)
        let callback = onMutate
        lock.unlock()

        callback?()
    }

    /// Produces a JSON-serializable `StateSnapshot` of all `Encodable` state entries.
    public func snapshot() -> StateSnapshot {
        lock.lock()
        defer { lock.unlock() }

        var entries: [String: String] = pendingSnapshot
        for (key, slot) in slots {
            if let encode = slot.encode, let encoded = encode(slot.value) {
                entries[key] = encoded
            }
        }
        return StateSnapshot(version: 1, entries: entries)
    }

    /// Restores state entries from a `StateSnapshot`.
    /// Entries matching keys in `snapshot.entries` are evicted from memory so the next
    /// view evaluation re-hydrates them with full type information.
    public func restore(_ snapshot: StateSnapshot) {
        lock.lock()
        for (key, json) in snapshot.entries {
            slots.removeValue(forKey: key)
            pendingSnapshot[key] = json
        }
        let callback = onMutate
        lock.unlock()

        callback?()
    }

    public func clear() {
        lock.lock()
        slots.removeAll()
        pendingSnapshot.removeAll()
        lock.unlock()
    }

    // MARK: - Existential Codable Helpers

    private static func makeEncoder<T>(for type: T.Type) -> ((Any) -> String?)? {
        guard type is any Encodable.Type else { return nil }
        return { anyValue in
            guard let encodable = anyValue as? any Encodable else { return nil }
            func encodeBoxed<E: Encodable>(_ value: E) -> String? {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                guard let data = try? encoder.encode(value) else { return nil }
                return String(data: data, encoding: .utf8)
            }
            return encodeBoxed(encodable)
        }
    }

    private static func decodeIfDecodable<T>(_ type: T.Type, json: String) -> T? {
        guard let decodableType = type as? any Decodable.Type,
              let data = json.data(using: .utf8)
        else {
            return nil
        }
        func decodeBoxed<D: Decodable>(_ t: D.Type) -> Any? {
            try? JSONDecoder().decode(t, from: data)
        }
        return decodeBoxed(decodableType) as? T
    }
}

// MARK: - Dynamic Property Installation Protocol

/// Implemented by SwiftUI property wrappers (`@State`, `@Environment`, `@FocusState`, etc.)
/// so `ViewHost` / `RenderContext` can bind them to structural paths before evaluating `body`.
public protocol PikiDynamicProperty {
    func _pikiInstall(context: RenderContext, path: String, slotIndex: inout Int)
}

/// Shared box for arbitrary environment storage passed down through `RenderContext`.
public final class PikiEnvironmentStorage: @unchecked Sendable {
    public var values: [ObjectIdentifier: Any]
    public var objects: [ObjectIdentifier: AnyObject]

    public init(
        values: [ObjectIdentifier: Any] = [:],
        objects: [ObjectIdentifier: AnyObject] = [:]
    ) {
        self.values = values
        self.objects = objects
    }

    public func copy() -> PikiEnvironmentStorage {
        PikiEnvironmentStorage(values: values, objects: objects)
    }
}

// MARK: - Render Context (Task-Local during View Evaluation)

public struct PikiPresentationSpec: @unchecked Sendable {
    public enum Style: Sendable {
        case sheet
        case fullScreenCover
        case alert(title: String, message: String?, buttons: [PikiAlertButton])
    }

    public var id: String
    public var style: Style
    public var content: RenderNode?
    public var onDismiss: () -> Void

    public init(id: String, style: Style, content: RenderNode? = nil, onDismiss: @escaping () -> Void) {
        self.id = id
        self.style = style
        self.content = content
        self.onDismiss = onDismiss
    }
}

public struct PikiAlertButton: @unchecked Sendable {
    public var title: String
    public var role: PikiButtonRole?
    public var action: () -> Void

    public init(title: String, role: PikiButtonRole? = nil, action: @escaping () -> Void) {
        self.title = title
        self.role = role
        self.action = action
    }
}

public struct PikiNavEntry: @unchecked Sendable {
    public var id: String
    public var title: String?
    public var builder: () -> RenderNode

    public init(id: String, title: String? = nil, builder: @escaping () -> RenderNode) {
        self.id = id
        self.title = title
        self.builder = builder
    }
}

public final class RenderContext: @unchecked Sendable {
    @TaskLocal public static var current: RenderContext?

    public let stateStore: StateStore
    public weak var host: ViewHost?
    public var environment: PikiEnvironmentStorage
    public var device: DeviceProfile
    public var colorScheme: ColorSchemeMode

    // Inherited styling defaults along the render tree
    public var inheritedFont: PikiFontSpec
    public var inheritedForegroundColor: PikiColor?
    public var inheritedButtonStyle: PikiButtonStyleKind
    public var inheritedCustomButtonStyle: ((_ labelBuilder: @escaping (RenderContext, String) -> RenderNode, _ isPressed: Bool, _ role: PikiButtonRole?, _ context: RenderContext, _ path: String) -> RenderNode)?
    public var inheritedCustomToggleStyle: ((_ labelBuilder: @escaping (RenderContext, String) -> RenderNode, _ getIsOn: @escaping () -> Bool, _ setIsOn: @escaping (Bool) -> Void, _ context: RenderContext, _ path: String) -> RenderNode)?
    public var inheritedLabelsHidden: Bool
    public var inToolbar: Bool
    public var inheritedTextAlignment: TextAlignmentMode
    public var inheritedLineLimit: Int?
    public var inheritedDisabled: Bool
    public var inheritedTextFieldRounded: Bool
    public var inheritedLabelStyle: PikiLabelStyleMode
    public var inheritedTintColor: PikiColor?
    public var inheritedImageScale: Double? = nil

    // Collected during a render pass
    public var presentations: [PikiPresentationSpec] = []
    public var preferences: [ObjectIdentifier: Any] = [:]
    public var activePaths: Set<String> = []
    public var onAppearHandlers: [String: () -> Void] = [:]
    public var onDisappearHandlers: [String: () -> Void] = [:]
    public var taskHandlers: [String: (idKey: String, action: @Sendable () async -> Void)] = [:]
    public var onChangeRecords: [String: (value: AnyHashable?, equalCheck: (Any) -> Bool, rawValue: Any, initial: Bool, fire: (Any, Any) -> Void)] = [:]

    // Active navigation stack push helper for NavigationLinks inside this NavigationStack
    public var activeNavStackPath: String?
    public var activeNavDestinations: [ObjectIdentifier: (Any) -> RenderNode] = [:]

    public init(
        stateStore: StateStore,
        host: ViewHost?,
        device: DeviceProfile,
        colorScheme: ColorSchemeMode,
        environment: PikiEnvironmentStorage = PikiEnvironmentStorage()
    ) {
        self.stateStore = stateStore
        self.host = host
        self.device = device
        self.colorScheme = colorScheme
        self.environment = environment
        self.inheritedFont = .body
        self.inheritedForegroundColor = nil
        self.inheritedButtonStyle = .automatic
        self.inheritedCustomButtonStyle = nil
        self.inheritedCustomToggleStyle = nil
        self.inheritedLabelsHidden = false
        self.inToolbar = false
        self.inheritedTextAlignment = .leading
        self.inheritedLineLimit = nil
        self.inheritedDisabled = false
        self.inheritedTextFieldRounded = false
        self.inheritedLabelStyle = .automatic
        self.inheritedTintColor = nil
    }

    public func installProperties(of value: Any, at path: String) {
        let mirror = Mirror(reflecting: value)
        var slotIndex = 0
        for child in mirror.children {
            if let dynamicProp = child.value as? PikiDynamicProperty {
                dynamicProp._pikiInstall(context: self, path: path, slotIndex: &slotIndex)
            }
        }
    }

    public func withChildEnvironment<T>(
        _ mutate: (PikiEnvironmentStorage) -> Void,
        body: () -> T
    ) -> T {
        let saved = environment
        let next = environment.copy()
        mutate(next)
        environment = next
        defer { environment = saved }
        return body()
    }

    public func registerAppear(path: String, action: @escaping () -> Void) {
        activePaths.insert(path)
        onAppearHandlers[path] = action
    }

    public func registerDisappear(path: String, action: @escaping () -> Void) {
        activePaths.insert(path)
        onDisappearHandlers[path] = action
    }

    public func registerTask(path: String, idKey: String, action: @escaping @Sendable () async -> Void) {
        activePaths.insert(path)
        taskHandlers[path] = (idKey: idKey, action: action)
    }

    public func registerOnChange<V: Equatable>(
        path: String,
        value: V,
        initial: Bool,
        action: @escaping (V, V) -> Void
    ) {
        activePaths.insert(path)
        onChangeRecords[path] = (
            value: nil,
            equalCheck: { prev in
                guard let prevTyped = prev as? V else { return false }
                return prevTyped == value
            },
            rawValue: value,
            initial: initial,
            fire: { oldAny, newAny in
                if let o = oldAny as? V, let n = newAny as? V {
                    action(o, n)
                }
            }
        )
    }

    public func defaultPrimaryColor() -> PikiColor {
        colorScheme == .dark ? .white : .black
    }

    public func defaultSecondaryColor() -> PikiColor {
        colorScheme == .dark
            ? PikiColor(r: 0.65, g: 0.65, b: 0.68, a: 1.0)
            : .secondary
    }

    public func effectiveForegroundColor() -> PikiColor {
        inheritedForegroundColor ?? defaultPrimaryColor()
    }
}
