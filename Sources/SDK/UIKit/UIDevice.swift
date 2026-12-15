import Foundation
import PikiProtocol

// MARK: - UIUserInterfaceIdiom

public enum UIUserInterfaceIdiom: Int, Sendable, Hashable {
    case unspecified = -1
    case phone = 0
    case pad = 1
    case tv = 2
    case carPlay = 3
    case mac = 5
    case vision = 6
}

// MARK: - UIDevice

public enum UIDeviceBatteryState: Int, Sendable, Hashable {
    case unknown = 0
    case unplugged = 1
    case charging = 2
    case full = 3
}

public enum UIDeviceOrientation: Int, Sendable, Hashable {
    case unknown = 0
    case portrait = 1
    case portraitUpsideDown = 2
    case landscapeLeft = 3
    case landscapeRight = 4
    case faceUp = 5
    case faceDown = 6

    public var isPortrait: Bool {
        self == .portrait || self == .portraitUpsideDown
    }

    public var isLandscape: Bool {
        self == .landscapeLeft || self == .landscapeRight
    }
}

@MainActor
open class UIDevice: NSObject {
    public static let current = UIDevice()

    public static let orientationDidChangeNotification = Notification.Name("UIDeviceOrientationDidChangeNotification")
    public static let batteryStateDidChangeNotification = Notification.Name("UIDeviceBatteryStateDidChangeNotification")
    public static let batteryLevelDidChangeNotification = Notification.Name("UIDeviceBatteryLevelDidChangeNotification")

    open var name: String = "iPhone 16 Pro"
    open var model: String = "iPhone"
    open var localizedModel: String = "iPhone"
    open var systemName: String = "iOS"
    open var systemVersion: String = "18.0"
    open var identifierForVendor: UUID? = UUID()
    open var userInterfaceIdiom: UIUserInterfaceIdiom = .phone
    open var isBatteryMonitoringEnabled: Bool = false
    open var batteryState: UIDeviceBatteryState = .unknown
    open var batteryLevel: Float = -1.0
    open var orientation: UIDeviceOrientation = .portrait

    public override init() {
        super.init()
    }
}

// MARK: - UIPasteboard

open class UIPasteboard: NSObject, @unchecked Sendable {
    public static let general = UIPasteboard()

    private let lock = NSLock()
    private var _strings: [String]?
    private var _urls: [URL]?
    private var _images: [UIImage]?
    private var _changeCount: Int = 0

    public override init() {
        super.init()
    }

    open var changeCount: Int {
        lock.withLock { _changeCount }
    }

    open var string: String? {
        get { lock.withLock { _strings?.first } }
        set {
            lock.withLock {
                _strings = newValue.map { [$0] }
                _changeCount += 1
            }
        }
    }

    open var strings: [String]? {
        get { lock.withLock { _strings } }
        set {
            lock.withLock {
                _strings = newValue
                _changeCount += 1
            }
        }
    }

    open var hasStrings: Bool {
        lock.withLock { !(_strings?.isEmpty ?? true) }
    }

    open var url: URL? {
        get { lock.withLock { _urls?.first } }
        set {
            lock.withLock {
                _urls = newValue.map { [$0] }
                _changeCount += 1
            }
        }
    }

    open var urls: [URL]? {
        get { lock.withLock { _urls } }
        set {
            lock.withLock {
                _urls = newValue
                _changeCount += 1
            }
        }
    }

    open var hasURLs: Bool {
        lock.withLock { !(_urls?.isEmpty ?? true) }
    }

    open var image: UIImage? {
        get { lock.withLock { _images?.first } }
        set {
            lock.withLock {
                _images = newValue.map { [$0] }
                _changeCount += 1
            }
        }
    }

    open var images: [UIImage]? {
        get { lock.withLock { _images } }
        set {
            lock.withLock {
                _images = newValue
                _changeCount += 1
            }
        }
    }

    open var hasImages: Bool {
        lock.withLock { !(_images?.isEmpty ?? true) }
    }
}

// MARK: - UIAccessibility

public enum UIAccessibility {
    public struct Notification: RawRepresentable, Hashable, Sendable {
        public var rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }

        public static let screenChanged = Notification(rawValue: 1000)
        public static let layoutChanged = Notification(rawValue: 1001)
        public static let announcement = Notification(rawValue: 1008)
        public static let pageScrolled = Notification(rawValue: 1009)
        public static let pauseAssistiveTechnology = Notification(rawValue: 1011)
        public static let resumeAssistiveTechnology = Notification(rawValue: 1012)
    }

    public static let announcementDidFinishNotification = Foundation.Notification.Name("UIAccessibilityAnnouncementDidFinishNotification")
    public static let announcementStringValueUserInfoKey = "UIAccessibilityAnnouncementKeyStringValue"
    public static let announcementWasSuccessfulUserInfoKey = "UIAccessibilityAnnouncementKeyWasSuccessful"
    public static let voiceOverStatusDidChangeNotification = Foundation.Notification.Name("UIAccessibilityVoiceOverStatusDidChangeNotification")
    public static let reduceMotionStatusDidChangeNotification = Foundation.Notification.Name("UIAccessibilityReduceMotionStatusDidChangeNotification")

    private static let lock = NSLock()
    nonisolated(unsafe) private static var _isVoiceOverRunning: Bool = false
    nonisolated(unsafe) private static var _isReduceMotionEnabled: Bool = false
    nonisolated(unsafe) private static var _isReduceTransparencyEnabled: Bool = false
    nonisolated(unsafe) private static var _isBoldTextEnabled: Bool = false

    public static var isVoiceOverRunning: Bool {
        get { lock.withLock { _isVoiceOverRunning } }
        set { lock.withLock { _isVoiceOverRunning = newValue } }
    }

    public static var isReduceMotionEnabled: Bool {
        get { lock.withLock { _isReduceMotionEnabled } }
        set { lock.withLock { _isReduceMotionEnabled = newValue } }
    }

    public static var isReduceTransparencyEnabled: Bool {
        get { lock.withLock { _isReduceTransparencyEnabled } }
        set { lock.withLock { _isReduceTransparencyEnabled = newValue } }
    }

    public static var isBoldTextEnabled: Bool {
        get { lock.withLock { _isBoldTextEnabled } }
        set { lock.withLock { _isBoldTextEnabled = newValue } }
    }

    public static func post(notification: UIAccessibility.Notification, argument: Any?) {
        if notification == .announcement, let text = argument as? String {
            NotificationCenter.default.post(
                name: announcementDidFinishNotification,
                object: nil,
                userInfo: [
                    announcementStringValueUserInfoKey: text,
                    announcementWasSuccessfulUserInfoKey: NSNumber(value: true),
                ]
            )
        }
    }
}
