import Foundation
import PikiProtocol

// MARK: - PikiLogStore

public final class PikiLogStore: @unchecked Sendable {
    public static let shared = PikiLogStore()

    private let lock = NSLock()
    private var storage: [LogEntry] = []
    private var nextId: Int = 1

    public init() {}

    @discardableResult
    public func append(
        subsystem: String,
        category: String,
        level: String,
        message: String
    ) -> LogEntry {
        lock.lock()
        defer { lock.unlock() }
        let entry = LogEntry(
            id: nextId,
            timestamp: Date().timeIntervalSince1970,
            subsystem: subsystem,
            category: category,
            level: level,
            message: message
        )
        nextId += 1
        storage.append(entry)
        if storage.count > 5000 {
            storage.removeFirst(storage.count - 5000)
        }
        return entry
    }

    public func entries(sinceId: Int? = nil) -> [LogEntry] {
        lock.lock()
        defer { lock.unlock() }
        guard let sinceId else { return storage }
        return storage.filter { $0.id > sinceId }
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
        nextId = 1
    }
}

// MARK: - PikiNetworkStore

public final class PikiNetworkStore: @unchecked Sendable {
    public static let shared = PikiNetworkStore()

    private let lock = NSLock()
    private var storage: [NetworkEntry] = []
    private var nextId: Int = 1

    public init() {}

    @discardableResult
    public func record(
        method: String,
        url: String,
        statusCode: Int? = nil,
        durationMs: Double? = nil,
        error: String? = nil
    ) -> NetworkEntry {
        lock.lock()
        defer { lock.unlock() }
        let entry = NetworkEntry(
            id: nextId,
            timestamp: Date().timeIntervalSince1970,
            method: method,
            url: url,
            statusCode: statusCode,
            durationMs: durationMs,
            error: error
        )
        nextId += 1
        storage.append(entry)
        if storage.count > 2000 {
            storage.removeFirst(storage.count - 2000)
        }
        return entry
    }

    public func entries(sinceId: Int? = nil) -> [NetworkEntry] {
        lock.lock()
        defer { lock.unlock() }
        guard let sinceId else { return storage }
        return storage.filter { $0.id > sinceId }
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
        nextId = 1
    }
}

// MARK: - PikiDeviceStateStore

public final class PikiDeviceStateStore: @unchecked Sendable {
    public static let shared = PikiDeviceStateStore()

    private let lock = NSLock()
    private var state: DeviceState
    private var listeners: [UUID: @Sendable (DeviceState) -> Void] = [:]

    public init(initialState: DeviceState = DeviceState()) {
        self.state = initialState
    }

    public func currentState() -> DeviceState {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    public var isOffline: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return state.isOffline
        }
        set {
            setOffline(newValue)
        }
    }

    public var colorScheme: ColorSchemeMode {
        get {
            lock.lock()
            defer { lock.unlock() }
            return state.colorScheme
        }
        set {
            setAppearance(newValue)
        }
    }

    public var deviceId: String {
        get {
            lock.lock()
            defer { lock.unlock() }
            return state.deviceId
        }
        set {
            _ = setDevice(newValue)
        }
    }

    public var orientation: OrientationMode {
        get {
            lock.lock()
            defer { lock.unlock() }
            return state.orientation
        }
        set {
            _ = setOrientation(newValue)
        }
    }

    public var deviceProfile: DeviceProfile {
        DeviceProfile.named(deviceId) ?? .iPhone16Pro
    }

    public var effectiveDeviceProfile: DeviceProfile {
        lock.lock()
        let id = state.deviceId
        let currentOrientation = state.orientation
        lock.unlock()
        let base = DeviceProfile.named(id) ?? .iPhone16Pro
        return base.oriented(for: currentOrientation)
    }

    @discardableResult
    public func setOffline(_ offline: Bool) -> DeviceState {
        mutate { $0.isOffline = offline }
    }

    @discardableResult
    public func setAppearance(_ scheme: ColorSchemeMode) -> DeviceState {
        mutate { $0.colorScheme = scheme }
    }

    @discardableResult
    public func setOrientation(_ orientation: OrientationMode) -> DeviceState {
        mutate { $0.orientation = orientation }
    }

    @discardableResult
    public func setDevice(_ deviceId: String) -> Bool {
        guard let profile = DeviceProfile.named(deviceId) else {
            return false
        }
        _ = mutate {
            $0.deviceId = profile.id
            $0.orientation = profile.defaultOrientation
        }
        return true
    }

    @discardableResult
    public func injectPhoto(_ path: String) -> DeviceState {
        mutate { $0.injectedPhotos.append(path) }
    }

    @discardableResult
    public func sendPush(title: String, body: String, userInfo: [String: String] = [:]) -> DeviceState {
        let payload = PushPayload(title: title, body: body, userInfo: userInfo)
        return mutate { $0.pendingPushes.append(payload) }
    }

    @discardableResult
    public func addChangeListener(_ listener: @escaping @Sendable (DeviceState) -> Void) -> UUID {
        lock.lock()
        let id = UUID()
        listeners[id] = listener
        lock.unlock()
        return id
    }

    public func removeChangeListener(_ id: UUID) {
        lock.lock()
        listeners.removeValue(forKey: id)
        lock.unlock()
    }

    public func reset() {
        _ = mutate { $0 = DeviceState() }
    }

    private func mutate(_ body: (inout DeviceState) -> Void) -> DeviceState {
        lock.lock()
        body(&state)
        let snapshot = state
        let currentListeners = Array(listeners.values)
        lock.unlock()

        for listener in currentListeners {
            listener(snapshot)
        }
        return snapshot
    }
}

// MARK: - PikiSandbox

public final class PikiSandbox: @unchecked Sendable {
    public static let shared = PikiSandbox()

    private let lock = NSLock()
    private var _rootDir: String
    private var userDefaultsCache: [String: String]?
    private var keychainCache: [String: String]?

    public init(rootDir: String? = nil) {
        if let rootDir, !rootDir.isEmpty {
            self._rootDir = rootDir
        } else if let env = ProcessInfo.processInfo.environment["PIKI_SANDBOX_DIR"], !env.isEmpty {
            self._rootDir = env
        } else {
            let tmp = NSTemporaryDirectory()
            self._rootDir = (tmp as NSString).appendingPathComponent("piki-sandbox-\(ProcessInfo.processInfo.processIdentifier)")
        }
    }

    public var rootDir: String {
        lock.lock()
        defer { lock.unlock() }
        return _rootDir
    }

    public func configure(rootDir: String) {
        lock.lock()
        _rootDir = rootDir
        userDefaultsCache = nil
        keychainCache = nil
        lock.unlock()
        ensureDirectory(rootDir)
    }

    public var documentsDir: String {
        let path = (rootDir as NSString).appendingPathComponent("Documents")
        ensureDirectory(path)
        return path
    }

    public var cachesDir: String {
        let path = (rootDir as NSString).appendingPathComponent("Library/Caches")
        ensureDirectory(path)
        return path
    }

    public var tmpDir: String {
        let path = (rootDir as NSString).appendingPathComponent("tmp")
        ensureDirectory(path)
        return path
    }

    // MARK: UserDefaults Persistence

    public func userDefaultsGet(_ key: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        let dict = loadUserDefaultsLocked()
        guard let b64 = dict[key] else { return nil }
        return Data(base64Encoded: b64)
    }

    public func userDefaultsSet(_ data: Data?, forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        var dict = loadUserDefaultsLocked()
        if let data {
            dict[key] = data.base64EncodedString()
        } else {
            dict.removeValue(forKey: key)
        }
        userDefaultsCache = dict
        saveMapLocked(dict, filename: "userdefaults.json")
    }

    public func userDefaultsAll() -> [String: Data] {
        lock.lock()
        defer { lock.unlock() }
        let dict = loadUserDefaultsLocked()
        var result: [String: Data] = [:]
        for (k, v) in dict {
            if let data = Data(base64Encoded: v) {
                result[k] = data
            }
        }
        return result
    }

    public func userDefaultsClear() {
        lock.lock()
        defer { lock.unlock() }
        userDefaultsCache = [:]
        saveMapLocked([:], filename: "userdefaults.json")
    }

    // MARK: Keychain Persistence

    public func keychainGet(service: String, account: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        let dict = loadKeychainLocked()
        let composite = "\(service)::\(account)"
        guard let b64 = dict[composite] else { return nil }
        return Data(base64Encoded: b64)
    }

    public func keychainSet(_ data: Data?, service: String, account: String) {
        lock.lock()
        defer { lock.unlock() }
        var dict = loadKeychainLocked()
        let composite = "\(service)::\(account)"
        if let data {
            dict[composite] = data.base64EncodedString()
        } else {
            dict.removeValue(forKey: composite)
        }
        keychainCache = dict
        saveMapLocked(dict, filename: "keychain.json")
    }

    public func keychainClear() {
        lock.lock()
        defer { lock.unlock() }
        keychainCache = [:]
        saveMapLocked([:], filename: "keychain.json")
    }

    // MARK: Private Helpers

    private func ensureDirectory(_ path: String) {
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    }

    private func loadUserDefaultsLocked() -> [String: String] {
        if let cached = userDefaultsCache { return cached }
        let loaded = loadMapLocked(filename: "userdefaults.json")
        userDefaultsCache = loaded
        return loaded
    }

    private func loadKeychainLocked() -> [String: String] {
        if let cached = keychainCache { return cached }
        let loaded = loadMapLocked(filename: "keychain.json")
        keychainCache = loaded
        return loaded
    }

    private func loadMapLocked(filename: String) -> [String: String] {
        let path = (_rootDir as NSString).appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data)
        else {
            return [:]
        }
        return decoded
    }

    private func saveMapLocked(_ map: [String: String], filename: String) {
        ensureDirectory(_rootDir)
        let path = (_rootDir as NSString).appendingPathComponent(filename)
        if let data = try? JSONEncoder().encode(map) {
            try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
        }
    }
}
