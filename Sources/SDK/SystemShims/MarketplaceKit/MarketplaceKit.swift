import Foundation
import PikiProtocol

// MARK: - AppDistributor

public enum AppDistributor: Hashable, Sendable {
    case appStore
    case testFlight
    case marketplace(String)
    case web
    case other(String)

    private static let lock = NSLock()
    nonisolated(unsafe) private static var _simulatedDistributor: AppDistributor = .testFlight

    public static var simulatedDistributor: AppDistributor {
        get { lock.withLock { _simulatedDistributor } }
        set { lock.withLock { _simulatedDistributor = newValue } }
    }

    public static var current: AppDistributor {
        get async throws {
            simulatedDistributor
        }
    }
}
