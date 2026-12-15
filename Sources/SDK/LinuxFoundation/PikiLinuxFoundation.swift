import Foundation
#if canImport(FoundationNetworking)
@_exported import FoundationNetworking
#endif
#if canImport(FoundationXML)
@_exported import FoundationXML
#endif

#if !canImport(Darwin)

// MARK: - ProcessInfo Apple Platform Extensions

public extension ProcessInfo {
    var isiOSAppOnMac: Bool { false }
    var isMacCatalystApp: Bool { false }
    var isiOSAppOnVision: Bool { false }
}

// MARK: - URL Apple Directory Helpers

public extension URL {
    static var documentsDirectory: URL {
        if let sandbox = ProcessInfo.processInfo.environment["PIKI_SANDBOX_DIR"], !sandbox.isEmpty {
            let dir = URL(fileURLWithPath: sandbox).appendingPathComponent("Documents", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("piki-documents", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var cachesDirectory: URL {
        if let sandbox = ProcessInfo.processInfo.environment["PIKI_SANDBOX_DIR"], !sandbox.isEmpty {
            let dir = URL(fileURLWithPath: sandbox).appendingPathComponent("Caches", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("piki-caches", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var applicationSupportDirectory: URL {
        if let sandbox = ProcessInfo.processInfo.environment["PIKI_SANDBOX_DIR"], !sandbox.isEmpty {
            let dir = URL(fileURLWithPath: sandbox).appendingPathComponent("ApplicationSupport", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("piki-app-support", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

// MARK: - LocalizedStringResource (Linux Clean-Room Shim)

public struct LocalizedStringResource: ExpressibleByStringLiteral, ExpressibleByStringInterpolation, Hashable, Equatable, Sendable, CustomStringConvertible {
    public enum BundleDescription: Hashable, Sendable {
        case main
        case forClass(String)
        case atURL(URL)
    }

    public struct StringInterpolation: StringInterpolationProtocol, Sendable {
        public var storage: String = ""

        public init(literalCapacity: Int, interpolationCount: Int) {
            storage.reserveCapacity(literalCapacity + interpolationCount * 8)
        }

        public mutating func appendLiteral(_ literal: String) {
            storage.append(literal)
        }

        public mutating func appendInterpolation<T>(_ value: T) {
            storage.append(String(describing: value))
        }

        public mutating func appendInterpolation(_ value: String) {
            storage.append(value)
        }

        public mutating func appendInterpolation(_ value: Int) {
            storage.append(String(value))
        }

        public mutating func appendInterpolation(_ value: Double) {
            storage.append(String(value))
        }

        public mutating func appendInterpolation(_ value: LocalizedStringResource) {
            storage.append(value.defaultValue)
        }
    }

    public var key: String
    public var defaultValue: String
    public var table: String?
    public var locale: Locale
    public var bundle: BundleDescription
    public var _pikiLocalizations: [String: String]?

    public init(
        _ keyAndValue: StaticString,
        table: String? = nil,
        locale: Locale = .current,
        bundle: BundleDescription = .main,
        comment: StaticString? = nil
    ) {
        let s = "\(keyAndValue)"
        self.key = s
        self.defaultValue = s
        self.table = table
        self.locale = locale
        self.bundle = bundle
        self._pikiLocalizations = nil
    }

    public init(
        _ key: String,
        defaultValue: String? = nil,
        table: String? = nil,
        locale: Locale = .current,
        bundle: BundleDescription = .main,
        comment: StaticString? = nil,
        _pikiLocalizations: [String: String]? = nil
    ) {
        self.key = key
        self.defaultValue = defaultValue ?? key
        self.table = table
        self.locale = locale
        self.bundle = bundle
        self._pikiLocalizations = _pikiLocalizations
    }

    public init(stringLiteral value: String) {
        self.key = value
        self.defaultValue = value
        self.table = nil
        self.locale = .current
        self.bundle = .main
        self._pikiLocalizations = nil
    }

    public init(stringInterpolation: StringInterpolation) {
        self.key = stringInterpolation.storage
        self.defaultValue = stringInterpolation.storage
        self.table = nil
        self.locale = .current
        self.bundle = .main
        self._pikiLocalizations = nil
    }

    public func _pikiResolvedString() -> String {
        if let localizations = _pikiLocalizations, !localizations.isEmpty {
            let id = locale.identifier
            if let exact = localizations[id] { return exact }
            let normalized = id.replacingOccurrences(of: "_", with: "-")
            if let norm = localizations[normalized] { return norm }
            let lang = String(normalized.split(separator: "-").first ?? "")
            if !lang.isEmpty, let byLang = localizations[lang] { return byLang }
            if let en = localizations["en"] { return en }
        }
        return defaultValue
    }

    public var description: String { _pikiResolvedString() }

    public static func == (lhs: LocalizedStringResource, rhs: LocalizedStringResource) -> Bool {
        lhs.key == rhs.key
            && lhs.defaultValue == rhs.defaultValue
            && lhs.table == rhs.table
            && lhs._pikiLocalizations == rhs._pikiLocalizations
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(key)
        hasher.combine(defaultValue)
        hasher.combine(table)
        hasher.combine(_pikiLocalizations)
    }
}

public extension String {
    init(localized resource: LocalizedStringResource) {
        self = resource._pikiResolvedString()
    }

    init(
        localized keyAndValue: StaticString,
        table: String? = nil,
        bundle: Bundle? = nil,
        locale: Locale = .current,
        comment: StaticString? = nil
    ) {
        self = "\(keyAndValue)"
    }
}

public extension AttributedString {
    init(localized resource: LocalizedStringResource) {
        self = Self._pikiParseInlineMarkdown(resource._pikiResolvedString())
    }

    init(markdown string: String) throws {
        self = Self._pikiParseInlineMarkdown(string)
    }

    private static func _pikiParseInlineMarkdown(_ source: String) -> AttributedString {
        var result = AttributedString()
        var idx = source.startIndex
        var literal = ""

        func flushLiteral() {
            if !literal.isEmpty {
                result.append(AttributedString(literal))
                literal = ""
            }
        }

        while idx < source.endIndex {
            let ch = source[idx]
            if ch == "[",
               let closeBracket = source[source.index(after: idx)...].firstIndex(of: "]"),
               source.index(after: closeBracket) < source.endIndex,
               source[source.index(after: closeBracket)] == "(",
               let closeParen = source[source.index(after: source.index(after: closeBracket))...].firstIndex(of: ")")
            {
                let linkText = String(source[source.index(after: idx)..<closeBracket])
                let urlStart = source.index(after: source.index(after: closeBracket))
                let urlString = String(source[urlStart..<closeParen])
                flushLiteral()
                var segment = AttributedString(linkText)
                if let url = URL(string: urlString) {
                    segment.link = url
                }
                result.append(segment)
                idx = source.index(after: closeParen)
                continue
            }
            literal.append(ch)
            idx = source.index(after: idx)
        }
        flushLiteral()
        return result
    }
}

// MARK: - Selector & NotificationCenter ObjC Compat Shims (Linux)

public struct Selector: Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let name: String

    public init(_ name: String) {
        self.name = name
    }

    public init(stringLiteral value: String) {
        self.name = value
    }

    public var description: String { name }
}

public extension NotificationCenter {
    func addObserver(
        _ observer: Any,
        selector aSelector: Selector,
        name aName: Notification.Name?,
        object anObject: Any?
    ) {
        // On Linux without ObjC runtime, selector-based observers are accepted as compile-compatible no-ops.
        _ = (observer, aSelector, aName, anObject)
    }
}

// MARK: - CoreFoundation RunLoop Shims (Linux)

public final class CFRunLoop: @unchecked Sendable {
    public static let _main = CFRunLoop()
    private init() {}
}

public typealias CFRunLoopRef = CFRunLoop

public struct CFRunLoopActivity: OptionSet, Hashable, Sendable {
    public var rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }

    public static let entry = CFRunLoopActivity(rawValue: 1 << 0)
    public static let beforeTimers = CFRunLoopActivity(rawValue: 1 << 1)
    public static let beforeSources = CFRunLoopActivity(rawValue: 1 << 2)
    public static let beforeWaiting = CFRunLoopActivity(rawValue: 1 << 5)
    public static let afterWaiting = CFRunLoopActivity(rawValue: 1 << 6)
    public static let exit = CFRunLoopActivity(rawValue: 1 << 7)
    public static let allActivities = CFRunLoopActivity(rawValue: 0x0FFFFFFF)
}

public struct CFRunLoopMode: RawRepresentable, Hashable, Sendable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }

    public static let defaultMode = CFRunLoopMode(rawValue: "kCFRunLoopDefaultMode")
    public static let commonModes = CFRunLoopMode(rawValue: "kCFRunLoopCommonModes")
}

public final class CFRunLoopObserver: @unchecked Sendable {
    public let activities: CFRunLoopActivity
    public let repeats: Bool
    public let order: Int
    fileprivate let handler: (CFRunLoopObserver?, CFRunLoopActivity) -> Void
    private let lock = NSLock()
    private var isInvalidated = false

    fileprivate init(
        activities: CFRunLoopActivity,
        repeats: Bool,
        order: Int,
        handler: @escaping (CFRunLoopObserver?, CFRunLoopActivity) -> Void
    ) {
        self.activities = activities
        self.repeats = repeats
        self.order = order
        self.handler = handler
    }

    fileprivate func fireIfValid() {
        lock.lock()
        if isInvalidated {
            lock.unlock()
            return
        }
        if !repeats {
            isInvalidated = true
        }
        lock.unlock()
        handler(self, activities.contains(.beforeWaiting) ? .beforeWaiting : activities)
    }

    public func invalidate() {
        lock.lock()
        isInvalidated = true
        lock.unlock()
    }
}

public func CFRunLoopGetMain() -> CFRunLoop {
    CFRunLoop._main
}

public func CFRunLoopGetCurrent() -> CFRunLoop {
    CFRunLoop._main
}

public func CFRunLoopObserverCreateWithHandler(
    _ allocator: Any?,
    _ activities: UInt,
    _ repeats: Bool,
    _ order: Int,
    _ block: @escaping (CFRunLoopObserver?, CFRunLoopActivity) -> Void
) -> CFRunLoopObserver? {
    _ = allocator
    return CFRunLoopObserver(
        activities: CFRunLoopActivity(rawValue: activities),
        repeats: repeats,
        order: order,
        handler: block
    )
}

public func CFRunLoopAddObserver(
    _ rl: CFRunLoop?,
    _ observer: CFRunLoopObserver?,
    _ mode: CFRunLoopMode?
) {
    _ = (rl, mode)
    guard let observer else { return }
    Task { @MainActor in
        await Task.yield()
        observer.fireIfValid()
    }
}

public func CFRunLoopRemoveObserver(
    _ rl: CFRunLoop?,
    _ observer: CFRunLoopObserver?,
    _ mode: CFRunLoopMode?
) {
    _ = (rl, mode)
    observer?.invalidate()
}

public func CFRunLoopObserverInvalidate(_ observer: CFRunLoopObserver?) {
    observer?.invalidate()
}

// MARK: - URLSession & URLSessionConfiguration Apple Helpers

public extension URLSession {
    var allTasks: [URLSessionTask] {
        get async {
            await withCheckedContinuation { continuation in
                self.getAllTasks { tasks in
                    continuation.resume(returning: tasks)
                }
            }
        }
    }
}

private final class URLSessionConfigExtras: @unchecked Sendable {
    static let shared = URLSessionConfigExtras()
    private let lock = NSLock()
    private var launchEvents: [ObjectIdentifier: Bool] = [:]

    func getLaunchEvents(for config: URLSessionConfiguration) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return launchEvents[ObjectIdentifier(config)] ?? false
    }

    func setLaunchEvents(_ value: Bool, for config: URLSessionConfiguration) {
        lock.lock()
        defer { lock.unlock() }
        launchEvents[ObjectIdentifier(config)] = value
    }
}

public extension URLSessionConfiguration {
    static func background(withIdentifier identifier: String) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.default
        config.identifier = identifier
        URLSessionConfigExtras.shared.setLaunchEvents(true, for: config)
        return config
    }

    var sessionSendsLaunchEvents: Bool {
        get { URLSessionConfigExtras.shared.getLaunchEvents(for: self) }
        set { URLSessionConfigExtras.shared.setLaunchEvents(newValue, for: self) }
    }
}

public extension URLCache {
    convenience init(memoryCapacity: Int, diskCapacity: Int, directory: URL?) {
        self.init(memoryCapacity: memoryCapacity, diskCapacity: diskCapacity, diskPath: directory?.path)
    }
}

// MARK: - RelativeDateTimeFormatter (Linux Clean-Room Shim)

open class RelativeDateTimeFormatter: Formatter, @unchecked Sendable {
    public enum DateTimeStyle: Int, Sendable, Hashable {
        case numeric = 0
        case named = 1
    }

    public enum UnitsStyle: Int, Sendable, Hashable {
        case full = 0
        case spellOut = 1
        case short = 2
        case abbreviated = 3
    }

    open var locale: Locale! = .current
    open var calendar: Calendar! = .current
    open var dateTimeStyle: DateTimeStyle = .numeric
    open var unitsStyle: UnitsStyle = .full
    open var formattingContext: Formatter.Context = .unknown

    public override init() {
        super.init()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    open func localizedString(from dateComponents: DateComponents) -> String {
        let lang = (locale?.identifier ?? "en").lowercased()
        let isSpanish = lang.hasPrefix("es")

        func capitalizeIfNeeded(_ s: String) -> String {
            guard formattingContext == .beginningOfSentence || formattingContext == .standalone else { return s }
            guard let first = s.first else { return s }
            return first.uppercased() + s.dropFirst()
        }

        if let day = dateComponents.day, dateTimeStyle == .named {
            if day == 0 {
                return capitalizeIfNeeded(isSpanish ? "hoy" : "today")
            } else if day == -1 {
                return capitalizeIfNeeded(isSpanish ? "ayer" : "yesterday")
            } else if day == 1 {
                return capitalizeIfNeeded(isSpanish ? "mañana" : "tomorrow")
            }
        }

        let unit: (value: Int, enOne: String, enOther: String, esOne: String, esOther: String)
        if let y = dateComponents.year {
            unit = (y, "year", "years", "año", "años")
        } else if let mo = dateComponents.month {
            unit = (mo, "month", "months", "mes", "meses")
        } else if let w = dateComponents.weekOfMonth ?? dateComponents.weekOfYear {
            unit = (w, "week", "weeks", "semana", "semanas")
        } else if let d = dateComponents.day {
            unit = (d, "day", "days", "día", "días")
        } else if let h = dateComponents.hour {
            unit = (h, "hour", "hours", "hora", "horas")
        } else if let m = dateComponents.minute {
            unit = (m, "minute", "minutes", "minuto", "minutos")
        } else {
            let s = dateComponents.second ?? 0
            unit = (s, "second", "seconds", "segundo", "segundos")
        }

        let count = abs(unit.value)
        let isPast = unit.value < 0
        if isSpanish {
            let name = (count == 1) ? unit.esOne : unit.esOther
            let phrase = isPast ? "hace \(count) \(name)" : "dentro de \(count) \(name)"
            return capitalizeIfNeeded(phrase)
        } else {
            let name = (count == 1) ? unit.enOne : unit.enOther
            let phrase = isPast ? "\(count) \(name) ago" : "in \(count) \(name)"
            return capitalizeIfNeeded(phrase)
        }
    }

    open func localizedString(for date: Date, relativeTo referenceDate: Date) -> String {
        let cal = calendar ?? .current
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: referenceDate, to: date)
        if let y = comps.year, y != 0 { return localizedString(from: DateComponents(year: y)) }
        if let mo = comps.month, mo != 0 { return localizedString(from: DateComponents(month: mo)) }
        if let d = comps.day, d != 0 { return localizedString(from: DateComponents(day: d)) }
        if let h = comps.hour, h != 0 { return localizedString(from: DateComponents(hour: h)) }
        if let m = comps.minute, m != 0 { return localizedString(from: DateComponents(minute: m)) }
        return localizedString(from: DateComponents(second: comps.second ?? 0))
    }
}

#endif
