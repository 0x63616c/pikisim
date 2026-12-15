import Foundation
import PikiProtocol
import PikiRuntime

// MARK: - NWInterface

public struct NWInterface: Hashable, Sendable {
    public enum InterfaceType: Sendable, Hashable {
        case other
        case wifi
        case cellular
        case wiredEthernet
        case loopback
    }

    public let type: InterfaceType
    public let name: String
    public let index: Int

    public init(type: InterfaceType, name: String = "en0", index: Int = 1) {
        self.type = type
        self.name = name
        self.index = index
    }
}

// MARK: - NWPath

public struct NWPath: Equatable, Sendable {
    public enum Status: Sendable, Equatable {
        case satisfied
        case unsatisfied
        case requiresConnection
    }

    public let status: Status
    public let availableInterfaces: [NWInterface]
    public let isExpensive: Bool
    public let isConstrained: Bool
    public let supportsIPv4: Bool
    public let supportsIPv6: Bool
    public let supportsDNS: Bool

    public init(
        status: Status = .satisfied,
        availableInterfaces: [NWInterface] = [NWInterface(type: .wifi)],
        isExpensive: Bool = false,
        isConstrained: Bool = false,
        supportsIPv4: Bool = true,
        supportsIPv6: Bool = true,
        supportsDNS: Bool = true
    ) {
        self.status = status
        self.availableInterfaces = availableInterfaces
        self.isExpensive = isExpensive
        self.isConstrained = isConstrained
        self.supportsIPv4 = supportsIPv4
        self.supportsIPv6 = supportsIPv6
        self.supportsDNS = supportsDNS
    }

    public func usesInterfaceType(_ type: NWInterface.InterfaceType) -> Bool {
        guard status != .unsatisfied else { return false }
        return availableInterfaces.contains { $0.type == type }
    }
}

// MARK: - PikiNetworkSimulation (Runtime Offline Hook)

public final class PikiNetworkSimulation: @unchecked Sendable {
    public static let shared: PikiNetworkSimulation = {
        let sim = PikiNetworkSimulation()
        sim.setOffline(PikiDeviceStateStore.shared.isOffline)
        PikiDeviceStateStore.shared.addChangeListener { [weak sim] state in
            sim?.setOffline(state.isOffline)
        }
        return sim
    }()

    private let lock = NSLock()
    private var _isOffline: Bool = false
    private var _interfaceType: NWInterface.InterfaceType = .wifi
    private var _isExpensive: Bool = false
    private var _isConstrained: Bool = false
    private var listeners: [UUID: @Sendable (NWPath) -> Void] = [:]

    public init() {}

    public var isOffline: Bool {
        lock.withLock { _isOffline }
    }

    public var currentPath: NWPath {
        lock.withLock { makePathLocked() }
    }

    public func setOffline(_ offline: Bool) {
        let (path, callbacks): (NWPath, [@Sendable (NWPath) -> Void]) = lock.withLock {
            _isOffline = offline
            return (makePathLocked(), Array(listeners.values))
        }
        for cb in callbacks { cb(path) }
    }

    public func setInterfaceType(_ type: NWInterface.InterfaceType, isExpensive: Bool = false, isConstrained: Bool = false) {
        let (path, callbacks): (NWPath, [@Sendable (NWPath) -> Void]) = lock.withLock {
            _interfaceType = type
            _isExpensive = isExpensive
            _isConstrained = isConstrained
            return (makePathLocked(), Array(listeners.values))
        }
        for cb in callbacks { cb(path) }
    }

    internal func addListener(_ callback: @escaping @Sendable (NWPath) -> Void) -> (UUID, NWPath) {
        let id = UUID()
        return lock.withLock {
            listeners[id] = callback
            return (id, makePathLocked())
        }
    }

    internal func removeListener(_ id: UUID) {
        lock.withLock { _ = listeners.removeValue(forKey: id) }
    }

    private func makePathLocked() -> NWPath {
        if _isOffline {
            return NWPath(
                status: .unsatisfied,
                availableInterfaces: [],
                isExpensive: false,
                isConstrained: false,
                supportsIPv4: false,
                supportsIPv6: false,
                supportsDNS: false
            )
        }
        return NWPath(
            status: .satisfied,
            availableInterfaces: [NWInterface(type: _interfaceType)],
            isExpensive: _isExpensive || _interfaceType == .cellular,
            isConstrained: _isConstrained,
            supportsIPv4: true,
            supportsIPv6: true,
            supportsDNS: true
        )
    }
}

// MARK: - NWPathMonitor

public final class NWPathMonitor: AsyncSequence, @unchecked Sendable {
    public typealias Element = NWPath

    private let lock = NSLock()
    private let requiredInterfaceType: NWInterface.InterfaceType?
    private let prohibitedInterfaceTypes: Set<NWInterface.InterfaceType>
    private var _pathUpdateHandler: (@Sendable (NWPath) -> Void)?
    private var _queue: DispatchQueue?
    private var listenerID: UUID?
    private var _currentPath: NWPath

    public var pathUpdateHandler: (@Sendable (NWPath) -> Void)? {
        get { lock.withLock { _pathUpdateHandler } }
        set { lock.withLock { _pathUpdateHandler = newValue } }
    }

    public var currentPath: NWPath {
        lock.withLock { _currentPath }
    }

    public var queue: DispatchQueue? {
        lock.withLock { _queue }
    }

    public init() {
        self.requiredInterfaceType = nil
        self.prohibitedInterfaceTypes = []
        self._currentPath = PikiNetworkSimulation.shared.currentPath
    }

    public init(requiredInterfaceType: NWInterface.InterfaceType) {
        self.requiredInterfaceType = requiredInterfaceType
        self.prohibitedInterfaceTypes = []
        self._currentPath = Self.filterPath(
            PikiNetworkSimulation.shared.currentPath,
            required: requiredInterfaceType,
            prohibited: []
        )
    }

    public init(prohibitedInterfaceTypes: [NWInterface.InterfaceType]) {
        self.requiredInterfaceType = nil
        self.prohibitedInterfaceTypes = Set(prohibitedInterfaceTypes)
        self._currentPath = Self.filterPath(
            PikiNetworkSimulation.shared.currentPath,
            required: nil,
            prohibited: Set(prohibitedInterfaceTypes)
        )
    }

    deinit {
        cancel()
    }

    public func start(queue: DispatchQueue) {
        let (id, initial) = PikiNetworkSimulation.shared.addListener { [weak self] rawPath in
            guard let self else { return }
            let filtered = Self.filterPath(
                rawPath,
                required: self.requiredInterfaceType,
                prohibited: self.prohibitedInterfaceTypes
            )
            let (handler, targetQueue) = self.lock.withLock { () -> ((@Sendable (NWPath) -> Void)?, DispatchQueue?) in
                self._currentPath = filtered
                return (self._pathUpdateHandler, self._queue)
            }
            if let handler {
                if let targetQueue {
                    targetQueue.async { handler(filtered) }
                } else {
                    handler(filtered)
                }
            }
        }
        let filteredInitial = Self.filterPath(
            initial,
            required: requiredInterfaceType,
            prohibited: prohibitedInterfaceTypes
        )
        let handler: (@Sendable (NWPath) -> Void)? = lock.withLock {
            if let oldID = listenerID {
                PikiNetworkSimulation.shared.removeListener(oldID)
            }
            listenerID = id
            _queue = queue
            _currentPath = filteredInitial
            return _pathUpdateHandler
        }
        if let handler {
            queue.async { handler(filteredInitial) }
        }
    }

    public func cancel() {
        let id = lock.withLock { () -> UUID? in
            let current = listenerID
            listenerID = nil
            return current
        }
        if let id {
            PikiNetworkSimulation.shared.removeListener(id)
        }
    }

    public struct AsyncIterator: AsyncIteratorProtocol {
        private var streamIterator: AsyncStream<NWPath>.AsyncIterator

        internal init(_ streamIterator: AsyncStream<NWPath>.AsyncIterator) {
            self.streamIterator = streamIterator
        }

        public mutating func next() async -> NWPath? {
            await streamIterator.next()
        }
    }

    public func makeAsyncIterator() -> AsyncIterator {
        let required = requiredInterfaceType
        let prohibited = prohibitedInterfaceTypes
        let stream = AsyncStream<NWPath> { continuation in
            let (id, initial) = PikiNetworkSimulation.shared.addListener { rawPath in
                continuation.yield(Self.filterPath(rawPath, required: required, prohibited: prohibited))
            }
            continuation.yield(Self.filterPath(initial, required: required, prohibited: prohibited))
            continuation.onTermination = { _ in
                PikiNetworkSimulation.shared.removeListener(id)
            }
        }
        return AsyncIterator(stream.makeAsyncIterator())
    }

    private static func filterPath(
        _ path: NWPath,
        required: NWInterface.InterfaceType?,
        prohibited: Set<NWInterface.InterfaceType>
    ) -> NWPath {
        guard path.status != .unsatisfied else { return path }
        let kept = path.availableInterfaces.filter { iface in
            if let required, iface.type != required { return false }
            if prohibited.contains(iface.type) { return false }
            return true
        }
        if kept.isEmpty {
            return NWPath(status: .unsatisfied, availableInterfaces: [], supportsIPv4: false, supportsIPv6: false, supportsDNS: false)
        }
        return NWPath(
            status: path.status,
            availableInterfaces: kept,
            isExpensive: path.isExpensive,
            isConstrained: path.isConstrained,
            supportsIPv4: path.supportsIPv4,
            supportsIPv6: path.supportsIPv6,
            supportsDNS: path.supportsDNS
        )
    }
}
