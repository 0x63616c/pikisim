@_exported import Foundation
#if !canImport(Darwin) && PIKI_SDK_BUILD
@_exported import PikiLinuxFoundation
#elseif !canImport(ObjectiveC)
public struct Selector: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let name: String
    public init(_ name: String) { self.name = name }
    public init(stringLiteral value: String) { self.name = value }
    public var description: String { name }
}
#endif
import PikiProtocol
#if canImport(CoreGraphics)
@_exported import CoreGraphics
#elseif PIKI_SDK_BUILD
@_exported import CoreGraphics
#else
@_exported import PikiCoreGraphics
#endif

// MARK: - UIBackgroundTaskIdentifier

public struct UIBackgroundTaskIdentifier: RawRepresentable, Hashable, Sendable {
    public var rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let invalid = UIBackgroundTaskIdentifier(rawValue: 0)
}

// MARK: - UIInterfaceOrientation

public enum UIInterfaceOrientation: Int, Sendable, Hashable {
    case unknown = 0
    case portrait = 1
    case portraitUpsideDown = 2
    case landscapeLeft = 4
    case landscapeRight = 3

    public var isPortrait: Bool {
        self == .portrait || self == .portraitUpsideDown
    }

    public var isLandscape: Bool {
        self == .landscapeLeft || self == .landscapeRight
    }
}

// MARK: - UIScreen

@MainActor
open class UIScreen: NSObject {
    public static let main = UIScreen()

    nonisolated private static let _lock = NSLock()
    private nonisolated(unsafe) static var _sharedBounds = CGRect(x: 0, y: 0, width: 402, height: 874)
    private nonisolated(unsafe) static var _sharedScale: CGFloat = 3.0

    public nonisolated static func pikiUpdateMain(width: Double, height: Double, scale: Double) {
        _lock.lock()
        _sharedBounds = CGRect(x: 0, y: 0, width: width, height: height)
        _sharedScale = CGFloat(scale)
        _lock.unlock()
    }

    open var bounds: CGRect {
        get { Self._lock.withLock { Self._sharedBounds } }
        set { Self._lock.withLock { Self._sharedBounds = newValue } }
    }
    open var scale: CGFloat {
        get { Self._lock.withLock { Self._sharedScale } }
        set { Self._lock.withLock { Self._sharedScale = newValue } }
    }
    open var nativeScale: CGFloat { scale }
    open var nativeBounds: CGRect {
        CGRect(x: 0, y: 0, width: bounds.width * scale, height: bounds.height * scale)
    }
    open var traitCollection: UITraitCollection {
        get { UITraitCollection.current }
        set { UITraitCollection.current = newValue }
    }

    public override init() {
        super.init()
    }
}

// MARK: - UIScene & UIWindowScene

public enum UISceneActivationState: Int, Sendable {
    case unattached = -1
    case foregroundActive = 0
    case foregroundInactive = 1
    case background = 2
}

@MainActor
open class UISceneSession: NSObject {
    open var persistentIdentifier: String = UUID().uuidString
}

@MainActor
open class UISceneConnectionOptions: NSObject {
    open var urlContexts: Set<NSObject> = []
}

@MainActor
open class UIScene: UIResponder {
    public typealias ActivationState = UISceneActivationState

    open var session: UISceneSession = UISceneSession()
    open var activationState: UIScene.ActivationState = .foregroundActive
    open var title: String = ""

    public override init() {
        super.init()
    }
}

@MainActor
open class UIStatusBarManager: NSObject {
    open var statusBarFrame: CGRect = CGRect(x: 0, y: 0, width: 402, height: 54)
    open var isStatusBarHidden: Bool = false
}

@MainActor
open class UIWindowScene: UIScene {
    open var screen: UIScreen = .main
    open var interfaceOrientation: UIInterfaceOrientation = .portrait
    open var windows: [UIWindow] = []
    open var keyWindow: UIWindow? {
        windows.last(where: { $0.isKeyWindow }) ?? windows.first
    }
    open var statusBarManager: UIStatusBarManager? = UIStatusBarManager()

    public override init() {
        super.init()
    }
}

// MARK: - UIApplicationDelegate

@MainActor
public protocol UIApplicationDelegate: AnyObject {
    #if !canImport(ObjectiveC)
    init()
    #endif

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    )

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: any Error
    )

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    )

    func applicationDidBecomeActive(_ application: UIApplication)
    func applicationWillResignActive(_ application: UIApplication)
    func applicationDidEnterBackground(_ application: UIApplication)
    func applicationWillEnterForeground(_ application: UIApplication)
    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any]
    ) -> Bool
}

public extension UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool { true }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {}

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: any Error
    ) {}

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }

    func applicationDidBecomeActive(_ application: UIApplication) {}
    func applicationWillResignActive(_ application: UIApplication) {}
    func applicationDidEnterBackground(_ application: UIApplication) {}
    func applicationWillEnterForeground(_ application: UIApplication) {}
    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool { false }
}

// MARK: - UIApplication

@MainActor
open class UIApplication: UIResponder {
    public enum State: Int, Sendable, Hashable {
        case active = 0
        case inactive = 1
        case background = 2
    }

    public struct LaunchOptionsKey: RawRepresentable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let url = LaunchOptionsKey(rawValue: "UIApplicationLaunchOptionsURLKey")
        public static let remoteNotification = LaunchOptionsKey(rawValue: "UIApplicationLaunchOptionsRemoteNotificationKey")
        public static let sourceApplication = LaunchOptionsKey(rawValue: "UIApplicationLaunchOptionsSourceApplicationKey")
    }

    public struct OpenURLOptionsKey: RawRepresentable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let sourceApplication = OpenURLOptionsKey(rawValue: "UIApplicationOpenURLOptionsSourceApplicationKey")
        public static let openInPlace = OpenURLOptionsKey(rawValue: "UIApplicationOpenURLOptionsOpenInPlaceKey")
    }

    public struct OpenExternalURLOptionsKey: RawRepresentable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let universalLinksOnly = OpenExternalURLOptionsKey(rawValue: "UIApplicationOpenExternalURLOptionUniversalLinksOnly")
    }

    // Standard URL strings
    public static let openSettingsURLString: String = "app-settings:"
    public static let openNotificationSettingsURLString: String = "app-settings:NOTIFICATIONS_ID"

    // Lifecycle notification names
    public static let didFinishLaunchingNotification = Notification.Name("UIApplicationDidFinishLaunchingNotification")
    public static let didBecomeActiveNotification = Notification.Name("UIApplicationDidBecomeActiveNotification")
    public static let willResignActiveNotification = Notification.Name("UIApplicationWillResignActiveNotification")
    public static let didEnterBackgroundNotification = Notification.Name("UIApplicationDidEnterBackgroundNotification")
    public static let willEnterForegroundNotification = Notification.Name("UIApplicationWillEnterForegroundNotification")
    public static let willTerminateNotification = Notification.Name("UIApplicationWillTerminateNotification")
    public static let didReceiveMemoryWarningNotification = Notification.Name("UIApplicationDidReceiveMemoryWarningNotification")
    public static let userDidTakeScreenshotNotification = Notification.Name("UIApplicationUserDidTakeScreenshotNotification")
    public static let significantTimeChangeNotification = Notification.Name("UIApplicationSignificantTimeChangeNotification")

    public static let shared = UIApplication()

    open weak var delegate: (any UIApplicationDelegate)?
    open var applicationState: UIApplication.State = .active
    open var connectedScenes: Set<UIScene> = []
    open var isIdleTimerDisabled: Bool = false
    open var applicationIconBadgeNumber: Int = 0
    open private(set) var isRegisteredForRemoteNotifications: Bool = false

    /// Records URLs opened via `open(_:options:completionHandler:)` for test/runtime inspection.
    public private(set) var lastOpenedURL: URL?

    private var nextBackgroundTaskID: Int = 1
    private var activeBackgroundTasks: [UIBackgroundTaskIdentifier: () -> Void] = [:]

    public override init() {
        super.init()
        let defaultScene = UIWindowScene()
        connectedScenes.insert(defaultScene)
    }

    open func canOpenURL(_ url: URL) -> Bool {
        true
    }

    open func open(
        _ url: URL,
        options: [OpenExternalURLOptionsKey: Any] = [:],
        completionHandler completion: (@MainActor @Sendable (Bool) -> Void)? = nil
    ) {
        lastOpenedURL = url
        completion?(true)
    }

    @discardableResult
    open func open(
        _ url: URL,
        options: [OpenExternalURLOptionsKey: Any] = [:]
    ) async -> Bool {
        lastOpenedURL = url
        return true
    }

    open func registerForRemoteNotifications() {
        isRegisteredForRemoteNotifications = true
        let tokenData = Data("piki-sim-apns-token".utf8)
        delegate?.application(self, didRegisterForRemoteNotificationsWithDeviceToken: tokenData)
    }

    open func unregisterForRemoteNotifications() {
        isRegisteredForRemoteNotifications = false
    }

    @discardableResult
    open func beginBackgroundTask(
        withName taskName: String? = nil,
        expirationHandler handler: (@MainActor @Sendable () -> Void)? = nil
    ) -> UIBackgroundTaskIdentifier {
        let id = UIBackgroundTaskIdentifier(rawValue: nextBackgroundTaskID)
        nextBackgroundTaskID += 1
        if let handler {
            activeBackgroundTasks[id] = handler
        }
        return id
    }

    @discardableResult
    open func beginBackgroundTask(
        expirationHandler handler: (@MainActor @Sendable () -> Void)? = nil
    ) -> UIBackgroundTaskIdentifier {
        beginBackgroundTask(withName: nil, expirationHandler: handler)
    }

    open func endBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        activeBackgroundTasks.removeValue(forKey: identifier)
    }

    @discardableResult
    open func sendAction(
        _ action: Selector,
        to target: Any?,
        from sender: Any?,
        for event: UIEvent?
    ) -> Bool {
        #if canImport(ObjectiveC)
        if let obj = target as? NSObject, obj.responds(to: action) {
            obj.perform(action, with: sender)
            return true
        }
        return false
        #else
        _ = (action, target, sender, event)
        return false
        #endif
    }
}
