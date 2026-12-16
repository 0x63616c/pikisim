import Foundation

// MARK: - Geometry & Color Primitives

public struct PikiColor: Codable, Sendable, Equatable, Hashable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public static let clear = PikiColor(r: 0, g: 0, b: 0, a: 0)
    public static let black = PikiColor(r: 0, g: 0, b: 0, a: 1)
    public static let white = PikiColor(r: 1, g: 1, b: 1, a: 1)
    public static let red = PikiColor(r: 1.0, g: 0.231, b: 0.188, a: 1)
    public static let green = PikiColor(r: 0.204, g: 0.780, b: 0.349, a: 1)
    public static let blue = PikiColor(r: 0.0, g: 0.478, b: 1.0, a: 1)
    public static let orange = PikiColor(r: 1.0, g: 0.584, b: 0.0, a: 1)
    public static let yellow = PikiColor(r: 1.0, g: 0.800, b: 0.0, a: 1)
    public static let purple = PikiColor(r: 0.686, g: 0.322, b: 0.871, a: 1)
    public static let pink = PikiColor(r: 1.0, g: 0.176, b: 0.333, a: 1)
    public static let gray = PikiColor(r: 0.557, g: 0.557, b: 0.576, a: 1)
    public static let secondary = PikiColor(r: 0.42, g: 0.42, b: 0.45, a: 1)
    public static let systemBackgroundLight = PikiColor(r: 1.0, g: 1.0, b: 1.0, a: 1)
    public static let systemBackgroundDark = PikiColor(r: 0, g: 0, b: 0, a: 1)
    public static let secondaryBackgroundLight = PikiColor(r: 0.949, g: 0.949, b: 0.969, a: 1)
    public static let secondaryBackgroundDark = PikiColor(r: 0.11, g: 0.11, b: 0.12, a: 1)
}

public struct PikiPoint: Codable, Sendable, Equatable, Hashable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = PikiPoint(x: 0, y: 0)
}

public struct PikiSize: Codable, Sendable, Equatable, Hashable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }

    public static let zero = PikiSize(width: 0, height: 0)
}

public struct PikiRect: Codable, Sendable, Equatable, Hashable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public static let zero = PikiRect(x: 0, y: 0, width: 0, height: 0)

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    public func contains(_ point: PikiPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }
}

public struct PikiEdgeInsets: Codable, Sendable, Equatable, Hashable {
    public var top: Double
    public var leading: Double
    public var bottom: Double
    public var trailing: Double

    public init(top: Double = 0, leading: Double = 0, bottom: Double = 0, trailing: Double = 0) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    public static let zero = PikiEdgeInsets()
}

// MARK: - Device Profiles & Appearance

public enum ColorSchemeMode: String, Codable, Sendable, Equatable {
    case light
    case dark
}

public enum OrientationMode: String, Codable, Sendable, Equatable {
    case portrait
    case landscape
}

public struct DeviceProfile: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var width: Double
    public var height: Double
    public var scale: Double
    public var safeArea: PikiEdgeInsets
    public var cornerRadius: Double
    public var hasDynamicIsland: Bool
    public var isFoldable: Bool
    public var foldMode: String?
    public var hingeEdge: String?

    public init(
        id: String,
        name: String,
        width: Double,
        height: Double,
        scale: Double = 2.0,
        safeArea: PikiEdgeInsets,
        cornerRadius: Double,
        hasDynamicIsland: Bool,
        isFoldable: Bool = false,
        foldMode: String? = nil,
        hingeEdge: String? = nil
    ) {
        self.id = id
        self.name = name
        self.width = width
        self.height = height
        self.scale = scale
        self.safeArea = safeArea
        self.cornerRadius = cornerRadius
        self.hasDynamicIsland = hasDynamicIsland
        self.isFoldable = isFoldable
        self.foldMode = foldMode
        self.hingeEdge = hingeEdge
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, width, height, scale, safeArea, cornerRadius, hasDynamicIsland
        case isFoldable, foldMode, hingeEdge
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.width = try c.decode(Double.self, forKey: .width)
        self.height = try c.decode(Double.self, forKey: .height)
        self.scale = try c.decodeIfPresent(Double.self, forKey: .scale) ?? 2.0
        self.safeArea = try c.decode(PikiEdgeInsets.self, forKey: .safeArea)
        self.cornerRadius = try c.decode(Double.self, forKey: .cornerRadius)
        self.hasDynamicIsland = try c.decode(Bool.self, forKey: .hasDynamicIsland)
        self.isFoldable = try c.decodeIfPresent(Bool.self, forKey: .isFoldable) ?? false
        self.foldMode = try c.decodeIfPresent(String.self, forKey: .foldMode)
        self.hingeEdge = try c.decodeIfPresent(String.self, forKey: .hingeEdge)
    }

    public var defaultOrientation: OrientationMode {
        width > height ? .landscape : .portrait
    }

    /// True on regular-width displays (iPad, iPhone Duo inner display).
    public var isRegularHorizontalSizeClass: Bool {
        foldMode == "inside" || id.hasPrefix("ipad") || width >= 660
    }

    /// True on compact-height phone landscapes.
    public var isCompactVerticalSizeClass: Bool {
        !isRegularHorizontalSizeClass && width > height
    }

    /// Apple iOS 27 iPhone Duo places navigation & tab bars along a vertical trailing edge
    /// on its outer display and on its inner display in landscape (horizontal on inner portrait).
    public var usesVerticalBar: Bool {
        guard isFoldable else { return false }
        if foldMode == "outside" { return true }
        return width > height
    }

    public func oriented(for orientation: OrientationMode) -> DeviceProfile {
        var copy = self
        switch orientation {
        case .landscape:
            if width < height {
                copy.width = height
                copy.height = width
                if isFoldable && foldMode == "inside" {
                    copy.safeArea = PikiEdgeInsets(top: 0, leading: 0, bottom: 21, trailing: 84)
                } else if isFoldable && foldMode == "outside" {
                    copy.safeArea = PikiEdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 84)
                } else if hasDynamicIsland {
                    copy.safeArea = PikiEdgeInsets(top: 20, leading: 59, bottom: 21, trailing: 59)
                }
            }
        case .portrait:
            if width > height {
                copy.width = height
                copy.height = width
                if isFoldable && foldMode == "inside" {
                    copy.safeArea = PikiEdgeInsets(top: 24, leading: 0, bottom: 21, trailing: 0)
                } else if isFoldable && foldMode == "outside" {
                    copy.safeArea = PikiEdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 84)
                } else if hasDynamicIsland && (safeArea.leading > 0 || safeArea.trailing > 0) {
                    if let canonical = DeviceProfile.named(id), canonical.width <= canonical.height {
                        copy.safeArea = canonical.safeArea
                    } else {
                        copy.safeArea = PikiEdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0)
                    }
                }
            }
        }
        return copy
    }

    public static let iPhone18Pro = DeviceProfile(
        id: "iphone-18-pro",
        name: "iPhone 18 Pro",
        width: 402,
        height: 874,
        scale: 3.0,
        safeArea: PikiEdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0),
        cornerRadius: 55,
        hasDynamicIsland: true
    )

    public static let iPhone17Pro = DeviceProfile(
        id: "iphone-17-pro",
        name: "iPhone 17 Pro",
        width: 402,
        height: 874,
        scale: 3.0,
        safeArea: PikiEdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0),
        cornerRadius: 55,
        hasDynamicIsland: true
    )

    public static let iPhone16Pro = DeviceProfile(
        id: "iphone-16-pro",
        name: "iPhone 16 Pro",
        width: 402,
        height: 874,
        scale: 3.0,
        safeArea: PikiEdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0),
        cornerRadius: 55,
        hasDynamicIsland: true
    )

    public static let iPhone16 = DeviceProfile(
        id: "iphone-16",
        name: "iPhone 16",
        width: 393,
        height: 852,
        scale: 3.0,
        safeArea: PikiEdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0),
        cornerRadius: 48,
        hasDynamicIsland: true
    )

    public static let iPhoneSE = DeviceProfile(
        id: "iphone-se",
        name: "iPhone SE",
        width: 375,
        height: 667,
        scale: 2.0,
        safeArea: PikiEdgeInsets(top: 20, leading: 0, bottom: 0, trailing: 0),
        cornerRadius: 0,
        hasDynamicIsland: false
    )

    public static let iPhoneDuoOutside = DeviceProfile(
        id: "iphone-duo-outside",
        name: "iPhone Duo (Outside)",
        width: 466,
        height: 678,
        scale: 3.0,
        safeArea: PikiEdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 84),
        cornerRadius: 59,
        hasDynamicIsland: false,
        isFoldable: true,
        foldMode: "outside",
        hingeEdge: "leading"
    )

    public static let iPhoneDuoInside = DeviceProfile(
        id: "iphone-duo-inside",
        name: "iPhone Duo (Inside)",
        width: 951,
        height: 669,
        scale: 3.0,
        safeArea: PikiEdgeInsets(top: 0, leading: 0, bottom: 21, trailing: 84),
        cornerRadius: 55,
        hasDynamicIsland: false,
        isFoldable: true,
        foldMode: "inside",
        hingeEdge: "center"
    )

    public static let iPadPro13 = DeviceProfile(
        id: "ipad-pro-13",
        name: "iPad Pro 13\"",
        width: 1032,
        height: 1376,
        scale: 2.0,
        safeArea: PikiEdgeInsets(top: 24, leading: 0, bottom: 20, trailing: 0),
        cornerRadius: 18,
        hasDynamicIsland: false
    )

    public static let allPresets: [DeviceProfile] = [
        .iPhone18Pro,
        .iPhone17Pro,
        .iPhone16Pro,
        .iPhone16,
        .iPhoneSE,
        .iPhoneDuoOutside,
        .iPhoneDuoInside,
        .iPadPro13,
    ]

    public static func named(_ id: String) -> DeviceProfile? {
        let normalized = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "iphone-duo", "duo", "duo-outside":
            return .iPhoneDuoOutside
        case "duo-inside":
            return .iPhoneDuoInside
        default:
            return allPresets.first { $0.id.lowercased() == normalized }
        }
    }
}

// MARK: - Display List

public enum TextAlignmentMode: String, Codable, Sendable, Equatable {
    case leading
    case center
    case trailing
}

public enum FontWeightName: String, Codable, Sendable, Equatable {
    case ultraLight
    case thin
    case light
    case regular
    case medium
    case semibold
    case bold
    case heavy
    case black
}

public struct TapIndicator: Codable, Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var timestamp: Double

    public init(x: Double, y: Double, timestamp: Double) {
        self.x = x
        self.y = y
        self.timestamp = timestamp
    }
}

public enum DrawCommand: Codable, Sendable, Equatable {
    case fillRect(rect: PikiRect, color: PikiColor, cornerRadius: Double)
    case strokeRect(rect: PikiRect, color: PikiColor, lineWidth: Double, cornerRadius: Double)
    case linearGradient(
        rect: PikiRect,
        colors: [PikiColor],
        startPoint: PikiPoint,
        endPoint: PikiPoint,
        cornerRadius: Double
    )
    case text(
        rect: PikiRect,
        text: String,
        fontFamily: String?,
        fontSize: Double,
        weight: FontWeightName,
        italic: Bool,
        color: PikiColor,
        alignment: TextAlignmentMode,
        lineLimit: Int?
    )
    case image(
        rect: PikiRect,
        assetName: String?,
        base64PNG: String?,
        contentMode: String,
        tintColor: PikiColor?
    )
    case shadow(
        rect: PikiRect,
        color: PikiColor,
        radius: Double,
        x: Double,
        y: Double,
        cornerRadius: Double
    )
    case pushClip(rect: PikiRect, cornerRadius: Double)
    case popClip
    case pushOpacity(Double)
    case popOpacity
}

public struct DisplayList: Codable, Sendable, Equatable {
    public var width: Double
    public var height: Double
    public var scale: Double
    public var colorScheme: ColorSchemeMode
    public var revision: Int
    public var commands: [DrawCommand]
    public var lastTap: TapIndicator?

    public init(
        width: Double,
        height: Double,
        scale: Double,
        colorScheme: ColorSchemeMode,
        revision: Int,
        commands: [DrawCommand],
        lastTap: TapIndicator? = nil
    ) {
        self.width = width
        self.height = height
        self.scale = scale
        self.colorScheme = colorScheme
        self.revision = revision
        self.commands = commands
        self.lastTap = lastTap
    }
}

// MARK: - Semantic / Accessibility Tree

public enum SemanticRole: String, Codable, Sendable, Equatable {
    case app
    case window
    case group
    case stack
    case scrollView
    case list
    case navigationStack
    case tabView
    case sheet
    case alert
    case text
    case button
    case textField
    case secureField
    case toggle
    case image
    case shape
    case spacer
    case divider
    case other
}

public struct SemanticNode: Codable, Sendable, Equatable {
    public var ref: String
    public var role: SemanticRole
    public var label: String?
    public var value: String?
    public var placeholder: String?
    public var identifier: String?
    public var viewName: String?
    public var frame: PikiRect
    public var isInteractive: Bool
    public var isEnabled: Bool
    public var isFocused: Bool
    public var children: [SemanticNode]

    public init(
        ref: String,
        role: SemanticRole,
        label: String? = nil,
        value: String? = nil,
        placeholder: String? = nil,
        identifier: String? = nil,
        viewName: String? = nil,
        frame: PikiRect = .zero,
        isInteractive: Bool = false,
        isEnabled: Bool = true,
        isFocused: Bool = false,
        children: [SemanticNode] = []
    ) {
        self.ref = ref
        self.role = role
        self.label = label
        self.value = value
        self.placeholder = placeholder
        self.identifier = identifier
        self.viewName = viewName
        self.frame = frame
        self.isInteractive = isInteractive
        self.isEnabled = isEnabled
        self.isFocused = isFocused
        self.children = children
    }
}

public struct SemanticTree: Codable, Sendable, Equatable {
    public var device: DeviceProfile
    public var colorScheme: ColorSchemeMode
    public var revision: Int
    public var root: SemanticNode

    public init(
        device: DeviceProfile,
        colorScheme: ColorSchemeMode,
        revision: Int,
        root: SemanticNode
    ) {
        self.device = device
        self.colorScheme = colorScheme
        self.revision = revision
        self.root = root
    }

    public func find(ref: String) -> SemanticNode? {
        func walk(_ node: SemanticNode) -> SemanticNode? {
            if node.ref == ref { return node }
            for child in node.children {
                if let found = walk(child) { return found }
            }
            return nil
        }
        return walk(root)
    }

    public func formatCompact() -> String {
        var lines: [String] = []
        lines.append("Device: \(device.name) (\(Int(device.width))x\(Int(device.height)) @\(Int(device.scale))x, \(colorScheme.rawValue)) rev=\(revision)")

        func walk(_ node: SemanticNode, depth: Int) {
            let shouldPrint = node.isInteractive
                || node.role == .text
                || node.role == .sheet
                || node.role == .alert
                || node.role == .navigationStack
                || node.role == .tabView
                || node.identifier != nil
                || depth == 0

            if shouldPrint {
                let indent = String(repeating: "  ", count: depth)
                var parts: [String] = ["\(indent)\(node.ref) [\(node.role.rawValue)]"]
                if let label = node.label, !label.isEmpty {
                    parts.append("\"\(label)\"")
                }
                if let value = node.value, !value.isEmpty {
                    parts.append("value=\"\(value)\"")
                }
                if let placeholder = node.placeholder, !placeholder.isEmpty {
                    parts.append("placeholder=\"\(placeholder)\"")
                }
                if let id = node.identifier, !id.isEmpty {
                    parts.append("id=\(id)")
                }
                if node.isFocused { parts.append("[focused]") }
                if !node.isEnabled { parts.append("[disabled]") }
                let f = node.frame
                parts.append("(\(Int(f.x)),\(Int(f.y)) \(Int(f.width))x\(Int(f.height)))")
                lines.append(parts.joined(separator: " "))
            }
            let nextDepth = shouldPrint ? depth + 1 : depth
            for child in node.children {
                walk(child, depth: nextDepth)
            }
        }

        walk(root, depth: 0)
        return lines.joined(separator: "\n")
    }
}

// MARK: - Device State, Logs, Network, State Snapshots

public struct PushPayload: Codable, Sendable, Equatable {
    public var title: String
    public var body: String
    public var userInfo: [String: String]
    public var timestamp: Double

    public init(title: String, body: String, userInfo: [String: String] = [:], timestamp: Double = Date().timeIntervalSince1970) {
        self.title = title
        self.body = body
        self.userInfo = userInfo
        self.timestamp = timestamp
    }
}

public struct DeviceState: Codable, Sendable, Equatable {
    public var isOffline: Bool
    public var colorScheme: ColorSchemeMode
    public var deviceId: String
    public var orientation: OrientationMode
    public var injectedPhotos: [String]
    public var pendingPushes: [PushPayload]

    public init(
        isOffline: Bool = false,
        colorScheme: ColorSchemeMode = .light,
        deviceId: String = DeviceProfile.iPhone16Pro.id,
        orientation: OrientationMode = .portrait,
        injectedPhotos: [String] = [],
        pendingPushes: [PushPayload] = []
    ) {
        self.isOffline = isOffline
        self.colorScheme = colorScheme
        self.deviceId = deviceId
        self.orientation = orientation
        self.injectedPhotos = injectedPhotos
        self.pendingPushes = pendingPushes
    }

    private enum CodingKeys: String, CodingKey {
        case isOffline, colorScheme, deviceId, orientation, injectedPhotos, pendingPushes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.isOffline = try c.decodeIfPresent(Bool.self, forKey: .isOffline) ?? false
        self.colorScheme = try c.decodeIfPresent(ColorSchemeMode.self, forKey: .colorScheme) ?? .light
        self.deviceId = try c.decodeIfPresent(String.self, forKey: .deviceId) ?? DeviceProfile.iPhone16Pro.id
        self.orientation = try c.decodeIfPresent(OrientationMode.self, forKey: .orientation) ?? .portrait
        self.injectedPhotos = try c.decodeIfPresent([String].self, forKey: .injectedPhotos) ?? []
        self.pendingPushes = try c.decodeIfPresent([PushPayload].self, forKey: .pendingPushes) ?? []
    }
}

public struct LogEntry: Codable, Sendable, Equatable {
    public var id: Int
    public var timestamp: Double
    public var subsystem: String
    public var category: String
    public var level: String
    public var message: String

    public init(
        id: Int,
        timestamp: Double = Date().timeIntervalSince1970,
        subsystem: String,
        category: String,
        level: String,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.subsystem = subsystem
        self.category = category
        self.level = level
        self.message = message
    }
}

public struct NetworkEntry: Codable, Sendable, Equatable {
    public var id: Int
    public var timestamp: Double
    public var method: String
    public var url: String
    public var statusCode: Int?
    public var durationMs: Double?
    public var error: String?

    public init(
        id: Int,
        timestamp: Double = Date().timeIntervalSince1970,
        method: String,
        url: String,
        statusCode: Int? = nil,
        durationMs: Double? = nil,
        error: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.method = method
        self.url = url
        self.statusCode = statusCode
        self.durationMs = durationMs
        self.error = error
    }
}

public struct StateSnapshot: Codable, Sendable, Equatable {
    public var version: Int
    public var entries: [String: String]

    public init(version: Int = 1, entries: [String: String] = [:]) {
        self.version = version
        self.entries = entries
    }
}

// MARK: - Control RPC

public enum DeviceAction: Codable, Sendable, Equatable {
    case getState
    case setOffline(Bool)
    case setAppearance(ColorSchemeMode)
    case setDevice(String)
    case setOrientation(OrientationMode)
    case injectPhoto(String)
    case sendPush(title: String, body: String, userInfo: [String: String])
}

public enum ControlRequest: Codable, Sendable, Equatable {
    case ping
    case describe
    case displayList
    case screenshot(scale: Double?)
    case tap(ref: String?, x: Double?, y: Double?)
    case type(ref: String?, text: String, clearFirst: Bool?)
    case key(name: String)
    case scroll(ref: String?, dx: Double, dy: Double)
    case swipe(fromX: Double, fromY: Double, toX: Double, toY: Double)
    case back
    case logs(sinceId: Int?)
    case clearLogs
    case network(sinceId: Int?)
    case clearNetwork
    case device(DeviceAction)
    case snapshotState
    case restoreState(StateSnapshot)
    case shutdown
}

public enum ControlPayload: Codable, Sendable, Equatable {
    case ok(message: String?)
    case pong(simId: String, appName: String, revision: Int)
    case tree(SemanticTree)
    case displayList(DisplayList)
    case screenshot(pngBase64: String, width: Int, height: Int)
    case logs([LogEntry])
    case network([NetworkEntry])
    case deviceState(DeviceState)
    case stateSnapshot(StateSnapshot)
}

public struct ControlResponse: Codable, Sendable, Equatable {
    public var ok: Bool
    public var payload: ControlPayload?
    public var error: String?

    public init(ok: Bool, payload: ControlPayload? = nil, error: String? = nil) {
        self.ok = ok
        self.payload = payload
        self.error = error
    }

    public static func success(_ payload: ControlPayload) -> ControlResponse {
        ControlResponse(ok: true, payload: payload, error: nil)
    }

    public static func failure(_ message: String) -> ControlResponse {
        ControlResponse(ok: false, payload: nil, error: message)
    }
}

// MARK: - Compatibility Report

public struct MissingModuleEntry: Codable, Sendable, Equatable {
    public var moduleName: String
    public var importCount: Int
    public var files: [String]
    public var status: String // "supported", "shim", "missing"

    public init(moduleName: String, importCount: Int, files: [String], status: String) {
        self.moduleName = moduleName
        self.importCount = importCount
        self.files = files
        self.status = status
    }
}

public struct MissingSymbolEntry: Codable, Sendable, Equatable {
    public var symbol: String
    public var errorCount: Int
    public var sampleMessage: String
    public var files: [String]

    public init(symbol: String, errorCount: Int, sampleMessage: String, files: [String]) {
        self.symbol = symbol
        self.errorCount = errorCount
        self.sampleMessage = sampleMessage
        self.files = files
    }
}

public struct CompatReport: Codable, Sendable, Equatable {
    public var projectPath: String
    public var projectKind: String
    public var targetCount: Int
    public var swiftFileCount: Int
    public var localPackageCount: Int
    public var remotePackageCount: Int
    public var modules: [MissingModuleEntry]
    public var missingSymbols: [MissingSymbolEntry]

    public init(
        projectPath: String,
        projectKind: String,
        targetCount: Int,
        swiftFileCount: Int,
        localPackageCount: Int,
        remotePackageCount: Int,
        modules: [MissingModuleEntry],
        missingSymbols: [MissingSymbolEntry] = []
    ) {
        self.projectPath = projectPath
        self.projectKind = projectKind
        self.targetCount = targetCount
        self.swiftFileCount = swiftFileCount
        self.localPackageCount = localPackageCount
        self.remotePackageCount = remotePackageCount
        self.modules = modules
        self.missingSymbols = missingSymbols
    }
}
