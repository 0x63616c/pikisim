import Foundation
import PikiProtocol
#if PIKI_SDK_BUILD
import UIKit
#else
import PikiUIKit
#endif

// MARK: - AppStore

public enum AppStore {
    public struct Environment: RawRepresentable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let production = Environment(rawValue: "Production")
        public static let sandbox = Environment(rawValue: "Sandbox")
        public static let xcode = Environment(rawValue: "Xcode")
    }

    public static func sync() async throws {}

    @MainActor
    public static func requestReview(in scene: UIWindowScene) {}

    @MainActor
    public static func showManageSubscriptions(in scene: UIWindowScene) async throws {}
}

// MARK: - VerificationResult & AppTransaction

public enum VerificationResult<SignedType> {
    public enum VerificationError: Error, Sendable {
        case revokedCertificate
        case invalidCertificateChain
        case invalidDeviceVerification
        case invalidEncoding
        case invalidSignature
        case missingRequiredProperties
    }

    case unverified(SignedType, VerificationError)
    case verified(SignedType)

    public var payloadValue: SignedType {
        get throws {
            switch self {
            case .verified(let value): return value
            case .unverified(_, let error): throw error
            }
        }
    }

    public var unsafePayloadValue: SignedType {
        switch self {
        case .verified(let value), .unverified(let value, _):
            return value
        }
    }
}

extension VerificationResult: Sendable where SignedType: Sendable {}

public struct AppTransaction: Sendable, Hashable {
    public let environment: AppStore.Environment
    public let bundleID: String
    public let appVersion: String
    public let originalAppVersion: String

    public init(
        environment: AppStore.Environment = .sandbox,
        bundleID: String = Bundle.main.bundleIdentifier ?? "com.piki.app",
        appVersion: String = "1.0",
        originalAppVersion: String = "1.0"
    ) {
        self.environment = environment
        self.bundleID = bundleID
        self.appVersion = appVersion
        self.originalAppVersion = originalAppVersion
    }

    public static var shared: VerificationResult<AppTransaction> {
        get async throws {
            .verified(AppTransaction())
        }
    }
}

// MARK: - Product & Transaction

public struct Product: Identifiable, Hashable, Sendable {
    public enum PurchaseResult: Sendable {
        case success(VerificationResult<Transaction>)
        case userCancelled
        case pending
    }

    public let id: String
    public let displayName: String
    public let description: String
    public let price: Decimal
    public let displayPrice: String

    public init(
        id: String,
        displayName: String = "",
        description: String = "",
        price: Decimal = 0,
        displayPrice: String = "$0.00"
    ) {
        self.id = id
        self.displayName = displayName
        self.description = description
        self.price = price
        self.displayPrice = displayPrice
    }

    public static func products<Identifiers: Collection>(
        for identifiers: Identifiers
    ) async throws -> [Product] where Identifiers.Element == String {
        identifiers.map { Product(id: $0, displayName: $0) }
    }

    public func purchase() async throws -> PurchaseResult {
        .userCancelled
    }
}

public struct Transaction: Identifiable, Hashable, Sendable {
    public let id: UInt64
    public let originalID: UInt64
    public let productID: String
    public let purchaseDate: Date
    public let environment: AppStore.Environment

    public init(
        id: UInt64 = 1,
        originalID: UInt64 = 1,
        productID: String = "",
        purchaseDate: Date = Date(),
        environment: AppStore.Environment = .sandbox
    ) {
        self.id = id
        self.originalID = originalID
        self.productID = productID
        self.purchaseDate = purchaseDate
        self.environment = environment
    }

    public func finish() async {}

    public static var currentEntitlements: AsyncStream<VerificationResult<Transaction>> {
        AsyncStream { $0.finish() }
    }

    public static var updates: AsyncStream<VerificationResult<Transaction>> {
        AsyncStream { _ in }
    }
}

// MARK: - SKStoreReviewController

@MainActor
open class SKStoreReviewController: NSObject {
    public static func requestReview() {}
    public static func requestReview(in windowScene: UIWindowScene) {}
}
