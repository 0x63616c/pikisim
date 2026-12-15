@_exported import Foundation
#if !canImport(Darwin) && PIKI_SDK_BUILD
@_exported import PikiLinuxFoundation
#endif
import PikiProtocol
#if PIKI_SDK_BUILD
import SwiftUI
import UIKit
#else
import PikiUIKit
#endif

// MARK: - ASPresentationAnchor

public typealias ASPresentationAnchor = UIWindow

// MARK: - ASAuthorizationError

public struct ASAuthorizationError: Error, Equatable, Sendable {
    public enum Code: Int, Sendable, Hashable {
        case unknown = 1000
        case canceled = 1001
        case invalidResponse = 1002
        case notHandled = 1003
        case failed = 1004
        case notInteractive = 1005
        case matchedExcludedCredential = 1006
        case credentialImport = 1007
        case credentialExport = 1008
    }

    public let code: Code
    public let userInfo: [String: String]

    public init(_ code: Code, userInfo: [String: String] = [:]) {
        self.code = code
        self.userInfo = userInfo
    }

    public static let unknown = Code.unknown
    public static let canceled = Code.canceled
    public static let invalidResponse = Code.invalidResponse
    public static let notHandled = Code.notHandled
    public static let failed = Code.failed
    public static let notInteractive = Code.notInteractive
}

// MARK: - Base Authorization Types

public protocol ASAuthorizationCredential: NSObjectProtocol, Sendable {}

public protocol ASAuthorizationProvider: NSObjectProtocol {}

open class ASAuthorizationRequest: NSObject, @unchecked Sendable {
    public let provider: any ASAuthorizationProvider

    public init(provider: any ASAuthorizationProvider) {
        self.provider = provider
        super.init()
    }
}

open class ASAuthorization: NSObject, @unchecked Sendable {
    public let provider: any ASAuthorizationProvider
    public let credential: any ASAuthorizationCredential

    public init(provider: any ASAuthorizationProvider, credential: any ASAuthorizationCredential) {
        self.provider = provider
        self.credential = credential
        super.init()
    }
}

// MARK: - Sign in with Apple

public extension ASAuthorization {
    struct Scope: RawRepresentable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let fullName = Scope(rawValue: "fullName")
        public static let email = Scope(rawValue: "email")
    }
}

public enum ASUserDetectionStatus: Int, Sendable, Hashable {
    case unsupported = 0
    case unknown = 1
    case likelyReal = 2
}

open class ASAuthorizationOpenIDRequest: ASAuthorizationRequest, @unchecked Sendable {
    open var requestedScopes: [ASAuthorization.Scope]?
    open var state: String?
    open var nonce: String?
}

open class ASAuthorizationAppleIDRequest: ASAuthorizationOpenIDRequest, @unchecked Sendable {
    open var user: String?
}

open class ASAuthorizationAppleIDProvider: NSObject, ASAuthorizationProvider, @unchecked Sendable {
    public enum CredentialState: Int, Sendable, Hashable {
        case revoked = 0
        case authorized = 1
        case notFound = 2
        case transferred = 3
    }

    public override init() {
        super.init()
    }

    open func createRequest() -> ASAuthorizationAppleIDRequest {
        ASAuthorizationAppleIDRequest(provider: self)
    }

    open func getCredentialState(
        forUserID userID: String,
        completion: @escaping @Sendable (CredentialState, (any Error)?) -> Void
    ) {
        completion(.authorized, nil)
    }

    open func credentialState(forUserID userID: String) async throws -> CredentialState {
        .authorized
    }
}

open class ASAuthorizationAppleIDCredential: NSObject, ASAuthorizationCredential, @unchecked Sendable {
    public let user: String
    public let fullName: PersonNameComponents?
    public let email: String?
    public let identityToken: Data?
    public let authorizationCode: Data?
    public let state: String?
    public let authorizedScopes: [ASAuthorization.Scope]
    public let realUserStatus: ASUserDetectionStatus

    public init(
        user: String = "piki-apple-user",
        fullName: PersonNameComponents? = nil,
        email: String? = "user@example.com",
        identityToken: Data? = Data("piki-identity-token".utf8),
        authorizationCode: Data? = Data("piki-auth-code".utf8),
        state: String? = nil,
        authorizedScopes: [ASAuthorization.Scope] = [.fullName, .email],
        realUserStatus: ASUserDetectionStatus = .likelyReal
    ) {
        self.user = user
        self.fullName = fullName
        self.email = email
        self.identityToken = identityToken
        self.authorizationCode = authorizationCode
        self.state = state
        self.authorizedScopes = authorizedScopes
        self.realUserStatus = realUserStatus
        super.init()
    }
}

// MARK: - Passkeys / Platform Public Key Credentials

public struct ASAuthorizationPublicKeyCredentialUserVerificationPreference: RawRepresentable, Hashable, Sendable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let preferred = ASAuthorizationPublicKeyCredentialUserVerificationPreference(rawValue: "preferred")
    public static let required = ASAuthorizationPublicKeyCredentialUserVerificationPreference(rawValue: "required")
    public static let discouraged = ASAuthorizationPublicKeyCredentialUserVerificationPreference(rawValue: "discouraged")
}

open class ASAuthorizationPlatformPublicKeyCredentialDescriptor: NSObject, @unchecked Sendable {
    public let credentialID: Data

    public init(credentialID: Data) {
        self.credentialID = credentialID
        super.init()
    }
}

open class ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest: ASAuthorizationRequest, @unchecked Sendable {
    open var challenge: Data
    open var name: String
    open var userID: Data
    open var userVerificationPreference: ASAuthorizationPublicKeyCredentialUserVerificationPreference = .preferred
    open var excludedCredentials: [ASAuthorizationPlatformPublicKeyCredentialDescriptor] = []

    public init(provider: any ASAuthorizationProvider, challenge: Data, name: String, userID: Data) {
        self.challenge = challenge
        self.name = name
        self.userID = userID
        super.init(provider: provider)
    }
}

open class ASAuthorizationPlatformPublicKeyCredentialAssertionRequest: ASAuthorizationRequest, @unchecked Sendable {
    open var challenge: Data
    open var userVerificationPreference: ASAuthorizationPublicKeyCredentialUserVerificationPreference = .preferred
    open var allowedCredentials: [ASAuthorizationPlatformPublicKeyCredentialDescriptor] = []

    public init(provider: any ASAuthorizationProvider, challenge: Data) {
        self.challenge = challenge
        super.init(provider: provider)
    }
}

open class ASAuthorizationPlatformPublicKeyCredentialProvider: NSObject, ASAuthorizationProvider, @unchecked Sendable {
    public let relyingPartyIdentifier: String

    public init(relyingPartyIdentifier: String) {
        self.relyingPartyIdentifier = relyingPartyIdentifier
        super.init()
    }

    open func createCredentialRegistrationRequest(
        challenge: Data,
        name: String,
        userID: Data
    ) -> ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest {
        ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest(
            provider: self,
            challenge: challenge,
            name: name,
            userID: userID
        )
    }

    open func createCredentialAssertionRequest(
        challenge: Data
    ) -> ASAuthorizationPlatformPublicKeyCredentialAssertionRequest {
        ASAuthorizationPlatformPublicKeyCredentialAssertionRequest(
            provider: self,
            challenge: challenge
        )
    }
}

open class ASAuthorizationPlatformPublicKeyCredentialRegistration: NSObject, ASAuthorizationCredential, @unchecked Sendable {
    public let credentialID: Data
    public let rawAttestationObject: Data?
    public let rawClientDataJSON: Data

    public init(
        credentialID: Data = Data("piki-passkey-id".utf8),
        rawAttestationObject: Data? = Data("piki-attestation".utf8),
        rawClientDataJSON: Data = Data("{}".utf8)
    ) {
        self.credentialID = credentialID
        self.rawAttestationObject = rawAttestationObject
        self.rawClientDataJSON = rawClientDataJSON
        super.init()
    }
}

open class ASAuthorizationPlatformPublicKeyCredentialAssertion: NSObject, ASAuthorizationCredential, @unchecked Sendable {
    public let credentialID: Data
    public let rawAuthenticatorData: Data
    public let rawClientDataJSON: Data
    public let signature: Data
    public let userID: Data

    public init(
        credentialID: Data = Data("piki-passkey-id".utf8),
        rawAuthenticatorData: Data = Data("piki-auth-data".utf8),
        rawClientDataJSON: Data = Data("{}".utf8),
        signature: Data = Data("piki-signature".utf8),
        userID: Data = Data("piki-user-handle".utf8)
    ) {
        self.credentialID = credentialID
        self.rawAuthenticatorData = rawAuthenticatorData
        self.rawClientDataJSON = rawClientDataJSON
        self.signature = signature
        self.userID = userID
        super.init()
    }
}

// MARK: - ASAuthorizationResult & SwiftUI AuthorizationController

public enum ASAuthorizationResult: Sendable {
    case appleID(ASAuthorizationAppleIDCredential)
    case passkeyRegistration(ASAuthorizationPlatformPublicKeyCredentialRegistration)
    case passkeyAssertion(ASAuthorizationPlatformPublicKeyCredentialAssertion)
}

public struct AuthorizationController: Sendable {
    public enum AutoFillBehavior: Sendable {
        case preferImmediatelyAvailableCredentials
    }

    public init() {}

    @MainActor
    public func performRequest(_ request: ASAuthorizationRequest) async throws -> ASAuthorizationResult {
        throw ASAuthorizationError(.canceled)
    }

    @MainActor
    public func performRequests(_ requests: [ASAuthorizationRequest]) async throws -> ASAuthorizationResult {
        throw ASAuthorizationError(.canceled)
    }

    @MainActor
    public func performAutoFillAssistedRequest(_ request: ASAuthorizationRequest) async throws -> ASAuthorizationResult {
        throw ASAuthorizationError(.canceled)
    }
}

#if PIKI_SDK_BUILD
private struct PikiAuthorizationControllerKey: EnvironmentKey {
    static var defaultValue: AuthorizationController { AuthorizationController() }
}

public extension EnvironmentValues {
    var authorizationController: AuthorizationController {
        get { self[PikiAuthorizationControllerKey.self] }
        set { self[PikiAuthorizationControllerKey.self] = newValue }
    }
}
#endif

// MARK: - ASAuthorizationController & Delegates

@MainActor
public protocol ASAuthorizationControllerDelegate: NSObjectProtocol {
    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    )
    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: any Error
    )
}

public extension ASAuthorizationControllerDelegate {
    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {}
    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: any Error
    ) {}
}

@MainActor
public protocol ASAuthorizationControllerPresentationContextProviding: NSObjectProtocol {
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor
}

@MainActor
open class ASAuthorizationController: NSObject {
    public let authorizationRequests: [ASAuthorizationRequest]
    open weak var delegate: (any ASAuthorizationControllerDelegate)?
    open weak var presentationContextProvider: (any ASAuthorizationControllerPresentationContextProviding)?

    public init(authorizationRequests: [ASAuthorizationRequest]) {
        self.authorizationRequests = authorizationRequests
        super.init()
    }

    open func performRequests() {
        delegate?.authorizationController(controller: self, didCompleteWithError: ASAuthorizationError(.canceled))
    }

    open func performAutoFillAssistedRequests() {
        delegate?.authorizationController(controller: self, didCompleteWithError: ASAuthorizationError(.canceled))
    }

    open func cancel() {
        delegate?.authorizationController(controller: self, didCompleteWithError: ASAuthorizationError(.canceled))
    }
}

// MARK: - ASWebAuthenticationSession

public struct ASWebAuthenticationSessionError: Error, Equatable, Sendable {
    public enum Code: Int, Sendable, Hashable {
        case canceledLogin = 1
        case presentationContextNotProvided = 2
        case presentationContextInvalid = 3
    }

    public let code: Code
    public init(_ code: Code) { self.code = code }
}

@MainActor
public protocol ASWebAuthenticationPresentationContextProviding: NSObjectProtocol {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor
}

@MainActor
open class ASWebAuthenticationSession: NSObject {
    public typealias CompletionHandler = @Sendable (URL?, (any Error)?) -> Void

    public let url: URL
    public let callbackURLScheme: String?
    private let completionHandler: CompletionHandler

    open weak var presentationContextProvider: (any ASWebAuthenticationPresentationContextProviding)?
    open var prefersEphemeralWebBrowserSession: Bool = false

    public init(
        url URL: URL,
        callbackURLScheme: String?,
        completionHandler: @escaping CompletionHandler
    ) {
        self.url = URL
        self.callbackURLScheme = callbackURLScheme
        self.completionHandler = completionHandler
        super.init()
    }

    @discardableResult
    open func start() -> Bool {
        completionHandler(nil, ASWebAuthenticationSessionError(.canceledLogin))
        return true
    }

    open func cancel() {
        completionHandler(nil, ASWebAuthenticationSessionError(.canceledLogin))
    }
}
