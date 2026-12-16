@_exported import Foundation
import PikiProtocol

// MARK: - Authorization & Settings

public struct UNAuthorizationOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let badge = UNAuthorizationOptions(rawValue: 1 << 0)
    public static let sound = UNAuthorizationOptions(rawValue: 1 << 1)
    public static let alert = UNAuthorizationOptions(rawValue: 1 << 2)
    public static let carPlay = UNAuthorizationOptions(rawValue: 1 << 3)
    public static let criticalAlert = UNAuthorizationOptions(rawValue: 1 << 4)
    public static let providesAppNotificationSettings = UNAuthorizationOptions(rawValue: 1 << 5)
    public static let provisional = UNAuthorizationOptions(rawValue: 1 << 6)
}

public enum UNAuthorizationStatus: Int, Sendable, Hashable {
    case notDetermined = 0
    case denied = 1
    case authorized = 2
    case provisional = 3
    case ephemeral = 4
}

public enum UNNotificationSetting: Int, Sendable, Hashable {
    case notSupported = 0
    case disabled = 1
    case enabled = 2
}

public struct UNNotificationPresentationOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let badge = UNNotificationPresentationOptions(rawValue: 1 << 0)
    public static let sound = UNNotificationPresentationOptions(rawValue: 1 << 1)
    public static let alert = UNNotificationPresentationOptions(rawValue: 1 << 2)
    public static let list = UNNotificationPresentationOptions(rawValue: 1 << 3)
    public static let banner = UNNotificationPresentationOptions(rawValue: 1 << 4)
}

public let UNNotificationDefaultActionIdentifier: String = "com.apple.UNNotificationDefaultActionIdentifier"
public let UNNotificationDismissActionIdentifier: String = "com.apple.UNNotificationDismissActionIdentifier"

open class UNNotificationSettings: NSObject, @unchecked Sendable {
    public let authorizationStatus: UNAuthorizationStatus
    public let soundSetting: UNNotificationSetting
    public let badgeSetting: UNNotificationSetting
    public let alertSetting: UNNotificationSetting
    public let notificationCenterSetting: UNNotificationSetting
    public let lockScreenSetting: UNNotificationSetting

    public init(
        authorizationStatus: UNAuthorizationStatus = .notDetermined,
        soundSetting: UNNotificationSetting = .enabled,
        badgeSetting: UNNotificationSetting = .enabled,
        alertSetting: UNNotificationSetting = .enabled,
        notificationCenterSetting: UNNotificationSetting = .enabled,
        lockScreenSetting: UNNotificationSetting = .enabled
    ) {
        self.authorizationStatus = authorizationStatus
        self.soundSetting = soundSetting
        self.badgeSetting = badgeSetting
        self.alertSetting = alertSetting
        self.notificationCenterSetting = notificationCenterSetting
        self.lockScreenSetting = lockScreenSetting
        super.init()
    }
}

// MARK: - Notification Content, Request, Notification & Response

open class UNNotificationContent: NSObject, @unchecked Sendable {
    open var title: String
    open var subtitle: String
    open var body: String
    open var badge: NSNumber?
    open var categoryIdentifier: String
    open var threadIdentifier: String
    open var userInfo: [AnyHashable: Any]

    public init(
        title: String = "",
        subtitle: String = "",
        body: String = "",
        badge: NSNumber? = nil,
        categoryIdentifier: String = "",
        threadIdentifier: String = "",
        userInfo: [AnyHashable: Any] = [:]
    ) {
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.badge = badge
        self.categoryIdentifier = categoryIdentifier
        self.threadIdentifier = threadIdentifier
        self.userInfo = userInfo
        super.init()
    }
}

open class UNMutableNotificationContent: UNNotificationContent, @unchecked Sendable {}

open class UNNotificationTrigger: NSObject, @unchecked Sendable {
    public let repeats: Bool
    public init(repeats: Bool = false) {
        self.repeats = repeats
        super.init()
    }
}

open class UNTimeIntervalNotificationTrigger: UNNotificationTrigger, @unchecked Sendable {
    public let timeInterval: TimeInterval
    public init(timeInterval: TimeInterval, repeats: Bool) {
        self.timeInterval = timeInterval
        super.init(repeats: repeats)
    }
}

open class UNNotificationRequest: NSObject, @unchecked Sendable {
    public let identifier: String
    public let content: UNNotificationContent
    public let trigger: UNNotificationTrigger?

    public init(identifier: String, content: UNNotificationContent, trigger: UNNotificationTrigger? = nil) {
        self.identifier = identifier
        self.content = content
        self.trigger = trigger
        super.init()
    }
}

open class UNNotification: NSObject, @unchecked Sendable {
    public let date: Date
    public let request: UNNotificationRequest

    public init(date: Date = Date(), request: UNNotificationRequest) {
        self.date = date
        self.request = request
        super.init()
    }
}

open class UNNotificationResponse: NSObject, @unchecked Sendable {
    public let notification: UNNotification
    public let actionIdentifier: String

    public init(notification: UNNotification, actionIdentifier: String = UNNotificationDefaultActionIdentifier) {
        self.notification = notification
        self.actionIdentifier = actionIdentifier
        super.init()
    }
}

// MARK: - UNUserNotificationCenterDelegate

@MainActor
public protocol UNUserNotificationCenterDelegate: AnyObject {
    @MainActor func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    )
    @MainActor func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    )
}

public extension UNUserNotificationCenterDelegate {
    @MainActor func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    @MainActor func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}

// MARK: - UNUserNotificationCenter

open class UNUserNotificationCenter: NSObject, @unchecked Sendable {
    private static let sharedCenter = UNUserNotificationCenter()

    public static func current() -> UNUserNotificationCenter {
        sharedCenter
    }

    private let lock = NSLock()
    private weak var _delegate: (any UNUserNotificationCenterDelegate)?
    private var _authorizationStatus: UNAuthorizationStatus = .notDetermined
    private var _badgeCount: Int = 0
    private var _pending: [UNNotificationRequest] = []
    private var _delivered: [UNNotification] = []

    open weak var delegate: (any UNUserNotificationCenterDelegate)? {
        get { lock.withLock { _delegate } }
        set { lock.withLock { _delegate = newValue } }
    }

    public var badgeCount: Int {
        lock.withLock { _badgeCount }
    }

    public func setSimulatedAuthorizationStatus(_ status: UNAuthorizationStatus) {
        lock.withLock { _authorizationStatus = status }
    }

    public func requestAuthorization(options: UNAuthorizationOptions = []) async throws -> Bool {
        lock.withLock {
            if _authorizationStatus == .notDetermined {
                _authorizationStatus = .authorized
            }
            return _authorizationStatus == .authorized || _authorizationStatus == .provisional
        }
    }

    public func requestAuthorization(
        options: UNAuthorizationOptions = [],
        completionHandler: @escaping @Sendable (Bool, (any Error)?) -> Void
    ) {
        let granted = lock.withLock { () -> Bool in
            if _authorizationStatus == .notDetermined {
                _authorizationStatus = .authorized
            }
            return _authorizationStatus == .authorized || _authorizationStatus == .provisional
        }
        completionHandler(granted, nil)
    }

    public func notificationSettings() async -> UNNotificationSettings {
        let status = lock.withLock { _authorizationStatus }
        return UNNotificationSettings(authorizationStatus: status)
    }

    public func getNotificationSettings(completionHandler: @escaping @Sendable (UNNotificationSettings) -> Void) {
        let status = lock.withLock { _authorizationStatus }
        completionHandler(UNNotificationSettings(authorizationStatus: status))
    }

    public func setBadgeCount(_ newBadgeCount: Int) async throws {
        lock.withLock { _badgeCount = max(0, newBadgeCount) }
    }

    public func setBadgeCount(
        _ newBadgeCount: Int,
        withCompletionHandler completionHandler: (@Sendable ((any Error)?) -> Void)? = nil
    ) {
        lock.withLock { _badgeCount = max(0, newBadgeCount) }
        completionHandler?(nil)
    }

    public func add(_ request: UNNotificationRequest) async throws {
        lock.withLock {
            _pending.removeAll { $0.identifier == request.identifier }
            _pending.append(request)
        }
    }

    public func add(
        _ request: UNNotificationRequest,
        withCompletionHandler completionHandler: (@Sendable ((any Error)?) -> Void)? = nil
    ) {
        lock.withLock {
            _pending.removeAll { $0.identifier == request.identifier }
            _pending.append(request)
        }
        completionHandler?(nil)
    }

    public func deliveredNotifications() async -> [UNNotification] {
        lock.withLock { _delivered }
    }

    public func getDeliveredNotifications(completionHandler: @escaping @Sendable ([UNNotification]) -> Void) {
        let list = lock.withLock { _delivered }
        completionHandler(list)
    }

    public func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        let set = Set(identifiers)
        lock.withLock { _delivered.removeAll { set.contains($0.request.identifier) } }
    }

    public func removeAllDeliveredNotifications() {
        lock.withLock { _delivered.removeAll() }
    }

    public func pendingNotificationRequests() async -> [UNNotificationRequest] {
        lock.withLock { _pending }
    }

    public func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        let set = Set(identifiers)
        lock.withLock { _pending.removeAll { set.contains($0.identifier) } }
    }

    public func removeAllPendingNotificationRequests() {
        lock.withLock { _pending.removeAll() }
    }

    /// Delivers a simulated push notification to the center and its delegate.
    @MainActor
    public func simulateIncomingPush(_ payload: PushPayload, tapped: Bool = false) {
        let content = UNNotificationContent(
            title: payload.title,
            body: payload.body,
            userInfo: payload.userInfo
        )
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content)
        let notification = UNNotification(date: Date(timeIntervalSince1970: payload.timestamp), request: request)
        lock.withLock { _delivered.append(notification) }
        if tapped {
            let response = UNNotificationResponse(notification: notification)
            delegate?.userNotificationCenter(self, didReceive: response) {}
        } else {
            delegate?.userNotificationCenter(self, willPresent: notification) { _ in }
        }
    }
}
