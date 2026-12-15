import Foundation
import PikiProtocol

// MARK: - DCError

public struct DCError: Error, Equatable, Sendable {
    public enum Code: Int, Sendable, Hashable {
        case unknownSystemFailure = 0
        case featureUnsupported = 1
        case invalidInput = 2
        case invalidKey = 3
        case serverUnavailable = 4
    }

    public let code: Code

    public init(_ code: Code) {
        self.code = code
    }

    public static let unknownSystemFailure = Code.unknownSystemFailure
    public static let featureUnsupported = Code.featureUnsupported
    public static let invalidInput = Code.invalidInput
    public static let invalidKey = Code.invalidKey
    public static let serverUnavailable = Code.serverUnavailable
}

// MARK: - DCAppAttestService

open class DCAppAttestService: NSObject, @unchecked Sendable {
    public static let shared = DCAppAttestService()

    private let lock = NSLock()
    private var _isSupported: Bool = false

    open var isSupported: Bool {
        get { lock.withLock { _isSupported } }
        set { lock.withLock { _isSupported = newValue } }
    }

    public func generateKey() async throws -> String {
        guard isSupported else { throw DCError(.featureUnsupported) }
        return "piki-attest-key-\(UUID().uuidString)"
    }

    public func generateKey(completionHandler: @escaping @Sendable (String?, (any Error)?) -> Void) {
        Task {
            do {
                completionHandler(try await generateKey(), nil)
            } catch {
                completionHandler(nil, error)
            }
        }
    }

    public func attestKey(_ keyId: String, clientDataHash: Data) async throws -> Data {
        guard isSupported else { throw DCError(.featureUnsupported) }
        guard !keyId.isEmpty else { throw DCError(.invalidKey) }
        return Data("piki-attestation-\(keyId)".utf8)
    }

    public func attestKey(
        _ keyId: String,
        clientDataHash: Data,
        completionHandler: @escaping @Sendable (Data?, (any Error)?) -> Void
    ) {
        Task {
            do {
                completionHandler(try await attestKey(keyId, clientDataHash: clientDataHash), nil)
            } catch {
                completionHandler(nil, error)
            }
        }
    }

    public func generateAssertion(_ keyId: String, clientDataHash: Data) async throws -> Data {
        guard isSupported else { throw DCError(.featureUnsupported) }
        guard !keyId.isEmpty else { throw DCError(.invalidKey) }
        return Data("piki-assertion-\(keyId)".utf8)
    }

    public func generateAssertion(
        _ keyId: String,
        clientDataHash: Data,
        completionHandler: @escaping @Sendable (Data?, (any Error)?) -> Void
    ) {
        Task {
            do {
                completionHandler(try await generateAssertion(keyId, clientDataHash: clientDataHash), nil)
            } catch {
                completionHandler(nil, error)
            }
        }
    }
}

// MARK: - DCDevice

open class DCDevice: NSObject, @unchecked Sendable {
    public static let current = DCDevice()

    private let lock = NSLock()
    private var _isSupported: Bool = false

    open var isSupported: Bool {
        get { lock.withLock { _isSupported } }
        set { lock.withLock { _isSupported = newValue } }
    }

    public func generateToken() async throws -> Data {
        guard isSupported else { throw DCError(.featureUnsupported) }
        return Data("piki-device-check-token".utf8)
    }

    public func generateToken(completionHandler completion: @escaping @Sendable (Data?, (any Error)?) -> Void) {
        Task {
            do {
                completion(try await generateToken(), nil)
            } catch {
                completion(nil, error)
            }
        }
    }
}
