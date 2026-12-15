import Foundation
import PikiProtocol
import PikiRuntime

// MARK: - OSLogType & OSLogPrivacy

public struct OSLogType: RawRepresentable, Hashable, Sendable {
    public var rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let `default` = OSLogType(rawValue: 0x00)
    public static let info = OSLogType(rawValue: 0x01)
    public static let debug = OSLogType(rawValue: 0x02)
    public static let error = OSLogType(rawValue: 0x10)
    public static let fault = OSLogType(rawValue: 0x11)

    internal var levelName: String {
        switch self {
        case .debug: "debug"
        case .info: "info"
        case .error: "error"
        case .fault: "fault"
        default: "notice"
        }
    }
}

public struct OSLogPrivacy: Sendable, Hashable {
    public enum Mask: Sendable, Hashable {
        case none
        case hash
    }

    public let kind: String
    public let mask: Mask

    private init(kind: String, mask: Mask = .none) {
        self.kind = kind
        self.mask = mask
    }

    public static let auto = OSLogPrivacy(kind: "auto")
    public static let `public` = OSLogPrivacy(kind: "public")
    public static let `private` = OSLogPrivacy(kind: "private")
    public static let sensitive = OSLogPrivacy(kind: "sensitive")

    public static func auto(mask: Mask) -> OSLogPrivacy { OSLogPrivacy(kind: "auto", mask: mask) }
    public static func `private`(mask: Mask) -> OSLogPrivacy { OSLogPrivacy(kind: "private", mask: mask) }
    public static func sensitive(mask: Mask) -> OSLogPrivacy { OSLogPrivacy(kind: "sensitive", mask: mask) }
}

// MARK: - OSLogMessage (Interpolation)

public struct OSLogStringInterpolation: StringInterpolationProtocol, Sendable {
    internal var storage: String

    public init(literalCapacity: Int, interpolationCount: Int) {
        self.storage = ""
        self.storage.reserveCapacity(literalCapacity + interpolationCount * 16)
    }

    public mutating func appendLiteral(_ literal: String) {
        storage.append(literal)
    }

    public mutating func appendInterpolation<T>(_ value: T, privacy: OSLogPrivacy = .auto) {
        storage.append(String(describing: value))
    }

    public mutating func appendInterpolation(_ value: String, privacy: OSLogPrivacy = .auto) {
        storage.append(value)
    }

    public mutating func appendInterpolation(_ value: any CustomStringConvertible, privacy: OSLogPrivacy = .auto) {
        storage.append(value.description)
    }

    public mutating func appendInterpolation(_ value: Int, privacy: OSLogPrivacy = .auto) {
        storage.append(String(value))
    }

    public mutating func appendInterpolation(_ value: Int32, privacy: OSLogPrivacy = .auto) {
        storage.append(String(value))
    }

    public mutating func appendInterpolation(_ value: Double, privacy: OSLogPrivacy = .auto) {
        storage.append(String(value))
    }

    public mutating func appendInterpolation(_ value: Bool, privacy: OSLogPrivacy = .auto) {
        storage.append(value ? "true" : "false")
    }
}

public struct OSLogMessage: ExpressibleByStringLiteral, ExpressibleByStringInterpolation, Sendable {
    public let rawMessage: String

    public init(stringLiteral value: String) {
        self.rawMessage = value
    }

    public init(stringInterpolation: OSLogStringInterpolation) {
        self.rawMessage = stringInterpolation.storage
    }
}

// MARK: - OSLog & Logger

public final class OSLog: @unchecked Sendable {
    public static let `default` = OSLog(subsystem: "", category: "default")
    public static let disabled = OSLog(subsystem: "", category: "disabled")

    public let subsystem: String
    public let category: String

    public init(subsystem: String, category: String) {
        self.subsystem = subsystem
        self.category = category
    }
}

public struct Logger: Sendable {
    public let subsystem: String
    public let category: String

    public init() {
        self.subsystem = Bundle.main.bundleIdentifier ?? ""
        self.category = "default"
    }

    public init(subsystem: String, category: String) {
        self.subsystem = subsystem
        self.category = category
    }

    public init(_ log: OSLog) {
        self.subsystem = log.subsystem
        self.category = log.category
    }

    public func log(_ message: OSLogMessage) {
        emit(level: "notice", message: message)
    }

    public func log(level: OSLogType, _ message: OSLogMessage) {
        emit(level: level.levelName, message: message)
    }

    public func trace(_ message: OSLogMessage) {
        emit(level: "trace", message: message)
    }

    public func debug(_ message: OSLogMessage) {
        emit(level: "debug", message: message)
    }

    public func info(_ message: OSLogMessage) {
        emit(level: "info", message: message)
    }

    public func notice(_ message: OSLogMessage) {
        emit(level: "notice", message: message)
    }

    public func warning(_ message: OSLogMessage) {
        emit(level: "warning", message: message)
    }

    public func error(_ message: OSLogMessage) {
        emit(level: "error", message: message)
    }

    public func critical(_ message: OSLogMessage) {
        emit(level: "critical", message: message)
    }

    public func fault(_ message: OSLogMessage) {
        emit(level: "fault", message: message)
    }

    private func emit(level: String, message: OSLogMessage) {
        PikiRuntime.PikiLogStore.shared.append(
            subsystem: subsystem,
            category: category,
            level: level,
            message: message.rawMessage
        )
    }
}
