@_exported import Foundation
import PikiProtocol
#if canImport(CoreGraphics)
@_exported import CoreGraphics
#elseif PIKI_SDK_BUILD
@_exported import CoreGraphics
#else
@_exported import PikiCoreGraphics
#endif

// MARK: - CTFontManagerScope & CTFontManagerError

public enum CTFontManagerScope: UInt32, Sendable, Hashable {
    case none = 0
    case process = 1
    case persistent = 2
    case session = 3
}

public enum CTFontManagerError: Int, Error, Sendable, Hashable {
    case fileNotFound = 101
    case insufficientPermissions = 102
    case unrecognizedFormat = 103
    case invalidFontData = 104
    case alreadyRegistered = 105
    case exceededResourceLimit = 106
    case assetNotFound = 107
    case notRegistered = 201
    case inUse = 202
    case systemRequired = 203
    case registrationFailed = 301
    case missingEntitlement = 302
    case insufficientInfo = 303
    case cancelledByUser = 304
    case duplicatedName = 305
    case invalidFilePath = 306
    case unsupportedScope = 307
}

// MARK: - PikiFontRegistry

public final class PikiFontRegistry: @unchecked Sendable {
    public static let shared = PikiFontRegistry()

    private let lock = NSLock()
    private var registeredURLs: Set<URL> = []

    public init() {}

    public func register(url: URL) -> Bool {
        lock.withLock {
            registeredURLs.insert(url).inserted
        }
    }

    public func unregister(url: URL) -> Bool {
        lock.withLock {
            registeredURLs.remove(url) != nil
        }
    }

    public func registeredFontURLs() -> [URL] {
        lock.withLock { Array(registeredURLs) }
    }
}

// MARK: - CTFontManager Functions

#if canImport(CoreFoundation)
@discardableResult
public func CTFontManagerRegisterFontsForURL(
    _ fontURL: CFURL,
    _ scope: CTFontManagerScope,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> Bool {
    let url = fontURL as URL
    if PikiFontRegistry.shared.register(url: url) {
        return true
    }
    if let error {
        let cfErr = NSError(
            domain: "com.apple.CoreText.CTFontManagerErrorDomain",
            code: CTFontManagerError.alreadyRegistered.rawValue,
            userInfo: nil
        ) as CFError
        error.pointee = Unmanaged.passRetained(cfErr)
    }
    return false
}

@discardableResult
public func CTFontManagerUnregisterFontsForURL(
    _ fontURL: CFURL,
    _ scope: CTFontManagerScope,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> Bool {
    let url = fontURL as URL
    return PikiFontRegistry.shared.unregister(url: url)
}

#if canImport(CoreGraphics)
@discardableResult
public func CTFontManagerRegisterGraphicsFont(
    _ font: CGFont,
    _ error: UnsafeMutablePointer<Unmanaged<CFError>?>?
) -> Bool {
    true
}
#endif
#else
@discardableResult
public func CTFontManagerRegisterFontsForURL(
    _ fontURL: URL,
    _ scope: CTFontManagerScope,
    _ error: UnsafeMutablePointer<NSError?>?
) -> Bool {
    PikiFontRegistry.shared.register(url: fontURL)
}

@discardableResult
public func CTFontManagerUnregisterFontsForURL(
    _ fontURL: URL,
    _ scope: CTFontManagerScope,
    _ error: UnsafeMutablePointer<NSError?>?
) -> Bool {
    PikiFontRegistry.shared.unregister(url: fontURL)
}

@discardableResult
public func CTFontManagerRegisterGraphicsFont(
    _ font: AnyObject,
    _ error: UnsafeMutablePointer<NSError?>?
) -> Bool {
    true
}
#endif
