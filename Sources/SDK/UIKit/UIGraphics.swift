import Foundation
import PikiProtocol
#if canImport(CoreGraphics)
import CoreGraphics
#elseif PIKI_SDK_BUILD
import CoreGraphics
#else
import PikiCoreGraphics
#endif

// MARK: - NSAttributedString.Key UIKit Extensions

public extension NSAttributedString.Key {
    static let foregroundColor = NSAttributedString.Key("NSColor")
    static let backgroundColor = NSAttributedString.Key("NSBackgroundColor")
    static let font = NSAttributedString.Key("NSFont")
    static let kern = NSAttributedString.Key("NSKern")
    static let underlineStyle = NSAttributedString.Key("NSUnderline")
    static let strikethroughStyle = NSAttributedString.Key("NSStrikethrough")
    static let paragraphStyle = NSAttributedString.Key("NSParagraphStyle")
}

// MARK: - UIBezierPath

open class UIBezierPath: NSObject, @unchecked Sendable {
    private var _bounds: CGRect = .zero
    private var points: [CGPoint] = []

    open var bounds: CGRect { _bounds }
    open var lineWidth: CGFloat = 1.0

    public override init() {
        super.init()
    }

    public init(rect: CGRect) {
        self._bounds = rect.standardized
        self.points = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY),
        ]
        super.init()
    }

    public convenience init(roundedRect rect: CGRect, cornerRadius: CGFloat) {
        self.init(rect: rect)
    }

    public convenience init(ovalIn rect: CGRect) {
        self.init(rect: rect)
    }

    open func move(to point: CGPoint) {
        points.append(point)
        recomputeBounds()
    }

    open func addLine(to point: CGPoint) {
        points.append(point)
        recomputeBounds()
    }

    open func close() {}

    open func apply(_ transform: CGAffineTransform) {
        if points.isEmpty {
            _bounds = _bounds.applying(transform)
        } else {
            points = points.map { $0.applying(transform) }
            recomputeBounds()
        }
    }

    private func recomputeBounds() {
        guard !points.isEmpty else {
            _bounds = .zero
            return
        }
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        let minX = xs.min() ?? 0
        let maxX = xs.max() ?? 0
        let minY = ys.min() ?? 0
        let maxY = ys.max() ?? 0
        _bounds = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

// MARK: - UIColor

open class UIColor: NSObject, @unchecked Sendable {
    public let pikiColor: PikiColor

    public init(pikiColor: PikiColor) {
        self.pikiColor = pikiColor
        super.init()
    }

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.pikiColor = PikiColor(r: Double(red), g: Double(green), b: Double(blue), a: Double(alpha))
        super.init()
    }

    public init(white: CGFloat, alpha: CGFloat) {
        self.pikiColor = PikiColor(r: Double(white), g: Double(white), b: Double(white), a: Double(alpha))
        super.init()
    }

    public convenience init(cgColor: CGColor) {
        let comps = cgColor.components ?? [0, 0, 0, 1]
        if comps.count >= 4 {
            self.init(red: comps[0], green: comps[1], blue: comps[2], alpha: comps[3])
        } else if comps.count == 2 {
            self.init(white: comps[0], alpha: comps[1])
        } else {
            self.init(red: 0, green: 0, blue: 0, alpha: 1)
        }
    }

    open var cgColor: CGColor {
        CGColor(
            red: CGFloat(pikiColor.r),
            green: CGFloat(pikiColor.g),
            blue: CGFloat(pikiColor.b),
            alpha: CGFloat(pikiColor.a)
        )
    }

    open func withAlphaComponent(_ alpha: CGFloat) -> UIColor {
        UIColor(pikiColor: PikiColor(r: pikiColor.r, g: pikiColor.g, b: pikiColor.b, a: Double(alpha)))
    }

    open func resolvedColor(with traitCollection: UITraitCollection) -> UIColor {
        self
    }

    @discardableResult
    open func getRed(
        _ red: UnsafeMutablePointer<CGFloat>?,
        green: UnsafeMutablePointer<CGFloat>?,
        blue: UnsafeMutablePointer<CGFloat>?,
        alpha: UnsafeMutablePointer<CGFloat>?
    ) -> Bool {
        red?.pointee = CGFloat(pikiColor.r)
        green?.pointee = CGFloat(pikiColor.g)
        blue?.pointee = CGFloat(pikiColor.b)
        alpha?.pointee = CGFloat(pikiColor.a)
        return true
    }

    open func setFill() {
        UIGraphicsGetCurrentContext()?.setFillColor(cgColor)
    }

    open func setStroke() {
        UIGraphicsGetCurrentContext()?.setStrokeColor(cgColor)
    }

    open func set() {
        setFill()
        setStroke()
    }

    open override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? UIColor else { return false }
        return pikiColor == other.pikiColor
    }

    open override var hash: Int {
        pikiColor.hashValue
    }

    // Standard colors
    public static let clear = UIColor(pikiColor: .clear)
    public static let black = UIColor(pikiColor: .black)
    public static let white = UIColor(pikiColor: .white)
    public static let red = UIColor(pikiColor: .red)
    public static let green = UIColor(pikiColor: .green)
    public static let blue = UIColor(pikiColor: .blue)
    public static let orange = UIColor(pikiColor: .orange)
    public static let yellow = UIColor(pikiColor: .yellow)
    public static let purple = UIColor(pikiColor: .purple)
    public static let pink = UIColor(pikiColor: .pink)
    public static let gray = UIColor(pikiColor: .gray)
    public static let lightGray = UIColor(white: 0.667, alpha: 1)
    public static let darkGray = UIColor(white: 0.333, alpha: 1)
    public static let cyan = UIColor(red: 0, green: 1, blue: 1, alpha: 1)
    public static let magenta = UIColor(red: 1, green: 0, blue: 1, alpha: 1)
    public static let brown = UIColor(red: 0.6, green: 0.4, blue: 0.2, alpha: 1)

    // System semantic colors
    public static let label = UIColor(pikiColor: .black)
    public static let secondaryLabel = UIColor(pikiColor: .secondary)
    public static let tertiaryLabel = UIColor(white: 0.235, alpha: 0.3)
    public static let quaternaryLabel = UIColor(white: 0.235, alpha: 0.18)
    public static let placeholderText = UIColor(white: 0.235, alpha: 0.3)
    public static let systemBackground = UIColor(pikiColor: .systemBackgroundLight)
    public static let secondarySystemBackground = UIColor(pikiColor: .secondaryBackgroundLight)
    public static let tertiarySystemBackground = UIColor(white: 1.0, alpha: 1.0)
    public static let systemGroupedBackground = UIColor(pikiColor: .secondaryBackgroundLight)
    public static let secondarySystemGroupedBackground = UIColor(pikiColor: .systemBackgroundLight)
    public static let systemFill = UIColor(red: 0.47, green: 0.47, blue: 0.50, alpha: 0.20)
    public static let secondarySystemFill = UIColor(red: 0.47, green: 0.47, blue: 0.50, alpha: 0.16)
    public static let separator = UIColor(red: 0.235, green: 0.235, blue: 0.263, alpha: 0.29)
    public static let opaqueSeparator = UIColor(red: 0.776, green: 0.776, blue: 0.784, alpha: 1.0)
    public static let link = UIColor(pikiColor: .blue)
    public static let tintColor = UIColor(pikiColor: .blue)

    // System palette colors
    public static let systemRed = UIColor(pikiColor: .red)
    public static let systemGreen = UIColor(pikiColor: .green)
    public static let systemBlue = UIColor(pikiColor: .blue)
    public static let systemOrange = UIColor(pikiColor: .orange)
    public static let systemYellow = UIColor(pikiColor: .yellow)
    public static let systemPink = UIColor(pikiColor: .pink)
    public static let systemPurple = UIColor(pikiColor: .purple)
    public static let systemTeal = UIColor(red: 0.188, green: 0.690, blue: 0.780, alpha: 1.0)
    public static let systemIndigo = UIColor(red: 0.345, green: 0.337, blue: 0.839, alpha: 1.0)
    public static let systemGray = UIColor(pikiColor: .gray)
    public static let systemGray2 = UIColor(red: 0.682, green: 0.682, blue: 0.698, alpha: 1.0)
    public static let systemGray3 = UIColor(red: 0.780, green: 0.780, blue: 0.800, alpha: 1.0)
    public static let systemGray4 = UIColor(red: 0.820, green: 0.820, blue: 0.839, alpha: 1.0)
    public static let systemGray5 = UIColor(red: 0.898, green: 0.898, blue: 0.918, alpha: 1.0)
    public static let systemGray6 = UIColor(red: 0.949, green: 0.949, blue: 0.969, alpha: 1.0)
}

// MARK: - UIFont & UIFontMetrics

open class UIFont: NSObject, @unchecked Sendable {
    public struct TextStyle: RawRepresentable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let largeTitle = TextStyle(rawValue: "UICTFontTextStyleTitle0")
        public static let title1 = TextStyle(rawValue: "UICTFontTextStyleTitle1")
        public static let title2 = TextStyle(rawValue: "UICTFontTextStyleTitle2")
        public static let title3 = TextStyle(rawValue: "UICTFontTextStyleTitle3")
        public static let headline = TextStyle(rawValue: "UICTFontTextStyleHeadline")
        public static let subheadline = TextStyle(rawValue: "UICTFontTextStyleSubhead")
        public static let body = TextStyle(rawValue: "UICTFontTextStyleBody")
        public static let callout = TextStyle(rawValue: "UICTFontTextStyleCallout")
        public static let footnote = TextStyle(rawValue: "UICTFontTextStyleFootnote")
        public static let caption1 = TextStyle(rawValue: "UICTFontTextStyleCaption1")
        public static let caption2 = TextStyle(rawValue: "UICTFontTextStyleCaption2")

        internal var defaultPointSize: CGFloat {
            switch self {
            case .largeTitle: 34
            case .title1: 28
            case .title2: 22
            case .title3: 20
            case .headline: 17
            case .body: 17
            case .callout: 16
            case .subheadline: 15
            case .footnote: 13
            case .caption1: 12
            case .caption2: 11
            default: 17
            }
        }
    }

    public struct Weight: RawRepresentable, Hashable, Comparable, Sendable {
        public var rawValue: CGFloat
        public init(rawValue: CGFloat) { self.rawValue = rawValue }

        public static let ultraLight = Weight(rawValue: -0.8)
        public static let thin = Weight(rawValue: -0.6)
        public static let light = Weight(rawValue: -0.4)
        public static let regular = Weight(rawValue: 0.0)
        public static let medium = Weight(rawValue: 0.23)
        public static let semibold = Weight(rawValue: 0.3)
        public static let bold = Weight(rawValue: 0.4)
        public static let heavy = Weight(rawValue: 0.56)
        public static let black = Weight(rawValue: 0.62)

        public static func < (lhs: Weight, rhs: Weight) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    public let familyName: String
    public let fontName: String
    public let pointSize: CGFloat
    public let weight: Weight
    public let isItalic: Bool

    public var ascender: CGFloat { pointSize * 0.85 }
    public var descender: CGFloat { -pointSize * 0.22 }
    public var capHeight: CGFloat { pointSize * 0.72 }
    public var xHeight: CGFloat { pointSize * 0.52 }
    public var leading: CGFloat { 0 }
    public var lineHeight: CGFloat { (pointSize * 1.2).rounded(.up) }

    internal init(familyName: String, fontName: String, pointSize: CGFloat, weight: Weight = .regular, isItalic: Bool = false) {
        self.familyName = familyName
        self.fontName = fontName
        self.pointSize = pointSize
        self.weight = weight
        self.isItalic = isItalic
        super.init()
    }

    public convenience init?(name fontName: String, size fontSize: CGFloat) {
        guard !fontName.isEmpty, fontSize > 0 else { return nil }
        self.init(familyName: fontName, fontName: fontName, pointSize: fontSize)
    }

    public static func systemFont(ofSize fontSize: CGFloat) -> UIFont {
        UIFont(familyName: ".AppleSystemUIFont", fontName: ".SFUI-Regular", pointSize: fontSize, weight: .regular)
    }

    public static func systemFont(ofSize fontSize: CGFloat, weight: UIFont.Weight) -> UIFont {
        UIFont(familyName: ".AppleSystemUIFont", fontName: ".SFUI-Regular", pointSize: fontSize, weight: weight)
    }

    public static func boldSystemFont(ofSize fontSize: CGFloat) -> UIFont {
        UIFont(familyName: ".AppleSystemUIFont", fontName: ".SFUI-Bold", pointSize: fontSize, weight: .bold)
    }

    public static func italicSystemFont(ofSize fontSize: CGFloat) -> UIFont {
        UIFont(familyName: ".AppleSystemUIFont", fontName: ".SFUI-RegularItalic", pointSize: fontSize, weight: .regular, isItalic: true)
    }

    public static func monospacedSystemFont(ofSize fontSize: CGFloat, weight: UIFont.Weight) -> UIFont {
        UIFont(familyName: ".AppleSystemUIFontMonospaced", fontName: ".SFUIMono-Regular", pointSize: fontSize, weight: weight)
    }

    public static func monospacedDigitSystemFont(ofSize fontSize: CGFloat, weight: UIFont.Weight) -> UIFont {
        UIFont(familyName: ".AppleSystemUIFont", fontName: ".SFUI-Regular", pointSize: fontSize, weight: weight)
    }

    public static func preferredFont(forTextStyle style: UIFont.TextStyle) -> UIFont {
        preferredFont(forTextStyle: style, compatibleWith: nil)
    }

    public static func preferredFont(
        forTextStyle style: UIFont.TextStyle,
        compatibleWith traitCollection: UITraitCollection?
    ) -> UIFont {
        let category = traitCollection?.preferredContentSizeCategory ?? UITraitCollection.current.preferredContentSizeCategory
        let scale = Self.scaleFactor(for: category)
        let size = (style.defaultPointSize * scale).rounded()
        let weight: Weight = style == .headline ? .semibold : .regular
        return UIFont(familyName: ".AppleSystemUIFont", fontName: ".SFUI-Regular", pointSize: size, weight: weight)
    }

    open func withSize(_ fontSize: CGFloat) -> UIFont {
        UIFont(familyName: familyName, fontName: fontName, pointSize: fontSize, weight: weight, isItalic: isItalic)
    }

    internal static func scaleFactor(for category: UIContentSizeCategory) -> CGFloat {
        switch category {
        case .extraSmall: 0.82
        case .small: 0.88
        case .medium: 0.94
        case .large, .unspecified: 1.0
        case .extraLarge: 1.12
        case .extraExtraLarge: 1.24
        case .extraExtraExtraLarge: 1.35
        case .accessibilityMedium: 1.65
        case .accessibilityLarge: 1.95
        case .accessibilityExtraLarge: 2.35
        case .accessibilityExtraExtraLarge: 2.75
        case .accessibilityExtraExtraExtraLarge: 3.10
        default: 1.0
        }
    }
}

open class UIFontMetrics: NSObject, @unchecked Sendable {
    public static let `default` = UIFontMetrics(forTextStyle: .body)

    public let textStyle: UIFont.TextStyle

    public init(forTextStyle textStyle: UIFont.TextStyle) {
        self.textStyle = textStyle
        super.init()
    }

    open func scaledFont(for font: UIFont) -> UIFont {
        scaledFont(for: font, compatibleWith: nil)
    }

    open func scaledFont(for font: UIFont, maximumPointSize: CGFloat) -> UIFont {
        let scaled = scaledFont(for: font)
        return scaled.pointSize > maximumPointSize ? font.withSize(maximumPointSize) : scaled
    }

    open func scaledFont(for font: UIFont, compatibleWith traitCollection: UITraitCollection?) -> UIFont {
        let category = traitCollection?.preferredContentSizeCategory ?? UITraitCollection.current.preferredContentSizeCategory
        let scale = UIFont.scaleFactor(for: category)
        return font.withSize((font.pointSize * scale).rounded())
    }

    open func scaledValue(for value: CGFloat) -> CGFloat {
        scaledValue(for: value, compatibleWith: nil)
    }

    open func scaledValue(for value: CGFloat, compatibleWith traitCollection: UITraitCollection?) -> CGFloat {
        let category = traitCollection?.preferredContentSizeCategory ?? UITraitCollection.current.preferredContentSizeCategory
        return (value * UIFont.scaleFactor(for: category)).rounded()
    }
}

// MARK: - C Raster FFI (provided by CPikiRaster / libPikiRaster)

@_silgen_name("piki_decode_image_rgba")
private func piki_uikit_decode_image_rgba(
    _ data: UnsafePointer<UInt8>,
    _ dataLen: Int32,
    _ outWidth: UnsafeMutablePointer<Int32>,
    _ outHeight: UnsafeMutablePointer<Int32>
) -> UnsafeMutablePointer<UInt8>?

@_silgen_name("piki_encode_png_rgba")
private func piki_uikit_encode_png_rgba(
    _ rgba: UnsafePointer<UInt8>,
    _ width: Int32,
    _ height: Int32,
    _ strideBytes: Int32,
    _ outLen: UnsafeMutablePointer<Int32>
) -> UnsafeMutablePointer<UInt8>?

@_silgen_name("piki_encode_jpeg_rgba")
private func piki_uikit_encode_jpeg_rgba(
    _ rgba: UnsafePointer<UInt8>,
    _ width: Int32,
    _ height: Int32,
    _ strideBytes: Int32,
    _ quality: Int32,
    _ outLen: UnsafeMutablePointer<Int32>
) -> UnsafeMutablePointer<UInt8>?

@_silgen_name("piki_free")
private func piki_uikit_free(_ ptr: UnsafeMutableRawPointer?)

// MARK: - Thread-Local UIKit Graphics Context Stack

private final class _UIGraphicsContextStack: NSObject {
    var contexts: [CGContext] = []
}

private let _uiGraphicsStackKey = "com.piki.uikit.graphicsContextStack"

public func UIGraphicsPushContext(_ context: CGContext) {
    let dict = Thread.current.threadDictionary
    let stack: _UIGraphicsContextStack
    if let existing = dict[_uiGraphicsStackKey] as? _UIGraphicsContextStack {
        stack = existing
    } else {
        stack = _UIGraphicsContextStack()
        dict[_uiGraphicsStackKey] = stack
    }
    stack.contexts.append(context)
}

public func UIGraphicsPopContext() {
    let dict = Thread.current.threadDictionary
    if let stack = dict[_uiGraphicsStackKey] as? _UIGraphicsContextStack {
        _ = stack.contexts.popLast()
    }
}

public func UIGraphicsGetCurrentContext() -> CGContext? {
    let dict = Thread.current.threadDictionary
    return (dict[_uiGraphicsStackKey] as? _UIGraphicsContextStack)?.contexts.last
}

// MARK: - UIImage

open class UIImage: NSObject, @unchecked Sendable {
    public enum Orientation: Int, Sendable, Hashable {
        case up = 0
        case down = 1
        case left = 2
        case right = 3
        case upMirrored = 4
        case downMirrored = 5
        case leftMirrored = 6
        case rightMirrored = 7
    }

    public enum RenderingMode: Int, Sendable, Hashable {
        case automatic = 0
        case alwaysOriginal = 1
        case alwaysTemplate = 2
    }

    open class Configuration: NSObject, @unchecked Sendable {}

    open class SymbolConfiguration: Configuration, @unchecked Sendable {
        public let pointSize: CGFloat?
        public let weight: UIFont.Weight?

        public init(pointSize: CGFloat, weight: UIFont.Weight = .regular) {
            self.pointSize = pointSize
            self.weight = weight
            super.init()
        }
    }

    public let size: CGSize
    public let scale: CGFloat
    public let imageOrientation: Orientation
    public let renderingMode: RenderingMode
    public let systemName: String?
    public let assetName: String?
    private let rawData: Data?
    private let _cgImage: CGImage?
    open var cgImage: CGImage? { _cgImage }

    public init?(data: Data, scale: CGFloat = 1.0) {
        guard !data.isEmpty else { return nil }
        let safeScale = max(1.0, scale)
        let decoded = Self.decodeCGImage(from: data)
        guard let cg = decoded else { return nil }
        let orientation = Self.parseEXIFOrientation(from: data) ?? .up
        self.rawData = data
        self.scale = safeScale
        self.imageOrientation = orientation
        self.renderingMode = .automatic
        self.systemName = nil
        self.assetName = nil
        self._cgImage = cg
        self.size = Self.logicalSize(pixelWidth: cg.width, pixelHeight: cg.height, scale: safeScale, orientation: orientation)
        super.init()
    }

    public init?(named name: String, in bundle: Bundle? = nil, compatibleWith traitCollection: UITraitCollection? = nil) {
        guard !name.isEmpty else { return nil }
        self.assetName = name
        self.systemName = nil
        self.rawData = nil
        self.scale = traitCollection?.displayScale ?? 2.0
        self.size = CGSize(width: 64, height: 64)
        self.imageOrientation = .up
        self.renderingMode = .automatic
        self._cgImage = Self.makePlaceholderCGImage(width: 64, height: 64)
        super.init()
    }

    public init?(systemName name: String, withConfiguration configuration: Configuration? = nil) {
        guard !name.isEmpty else { return nil }
        self.systemName = name
        self.assetName = nil
        self.rawData = nil
        self.scale = 2.0
        let pt = (configuration as? SymbolConfiguration)?.pointSize ?? 20
        self.size = CGSize(width: pt, height: pt)
        self.imageOrientation = .up
        self.renderingMode = .alwaysTemplate
        self._cgImage = Self.makePlaceholderCGImage(width: Int(pt * 2), height: Int(pt * 2))
        super.init()
    }

    public init(cgImage: CGImage, scale: CGFloat = 1.0, orientation: Orientation = .up) {
        let safeScale = max(1.0, scale)
        self._cgImage = cgImage
        self.scale = safeScale
        self.imageOrientation = orientation
        self.renderingMode = .automatic
        self.systemName = nil
        self.assetName = nil
        self.rawData = nil
        self.size = Self.logicalSize(pixelWidth: cgImage.width, pixelHeight: cgImage.height, scale: safeScale, orientation: orientation)
        super.init()
    }

    open func byPreparingForDisplay() async -> UIImage? {
        self
    }

    private init(
        size: CGSize,
        scale: CGFloat,
        orientation: Orientation,
        renderingMode: RenderingMode,
        systemName: String?,
        assetName: String?,
        rawData: Data?,
        cgImage: CGImage?
    ) {
        self.size = size
        self.scale = scale
        self.imageOrientation = orientation
        self.renderingMode = renderingMode
        self.systemName = systemName
        self.assetName = assetName
        self.rawData = rawData
        self._cgImage = cgImage ?? Self.makePlaceholderCGImage(
            width: max(1, Int((size.width * scale).rounded())),
            height: max(1, Int((size.height * scale).rounded()))
        )
        super.init()
    }

    private static func logicalSize(pixelWidth: Int, pixelHeight: Int, scale: CGFloat, orientation: Orientation) -> CGSize {
        let swapped: Bool
        switch orientation {
        case .left, .right, .leftMirrored, .rightMirrored:
            swapped = true
        case .up, .down, .upMirrored, .downMirrored:
            swapped = false
        }
        let w = CGFloat(swapped ? pixelHeight : pixelWidth) / scale
        let h = CGFloat(swapped ? pixelWidth : pixelHeight) / scale
        return CGSize(width: w, height: h)
    }

    open func withRenderingMode(_ renderingMode: RenderingMode) -> UIImage {
        UIImage(
            size: size,
            scale: scale,
            orientation: imageOrientation,
            renderingMode: renderingMode,
            systemName: systemName,
            assetName: assetName,
            rawData: rawData,
            cgImage: _cgImage
        )
    }

    open func withTintColor(_ color: UIColor, renderingMode: RenderingMode = .alwaysOriginal) -> UIImage {
        withRenderingMode(renderingMode)
    }

    // MARK: - Drawing

    open func draw(at point: CGPoint) {
        draw(in: CGRect(origin: point, size: size), blendMode: .normal, alpha: 1.0)
    }

    open func draw(at point: CGPoint, blendMode: CGBlendMode, alpha: CGFloat) {
        draw(in: CGRect(origin: point, size: size), blendMode: blendMode, alpha: alpha)
    }

    open func draw(in rect: CGRect) {
        draw(in: rect, blendMode: .normal, alpha: 1.0)
    }

    open func draw(in rect: CGRect, blendMode: CGBlendMode, alpha: CGFloat) {
        guard let ctx = UIGraphicsGetCurrentContext(), let cg = _cgImage else { return }
        let stdRect = rect.standardized
        let rw = stdRect.width
        let rh = stdRect.height
        guard rw > 0, rh > 0 else { return }

        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setBlendMode(blendMode)
        ctx.setAlpha(alpha)

        // Move into local bottom-left-origin CG space of `stdRect` (top-left of UIKit rect is (0, rh))
        ctx.translateBy(x: stdRect.minX, y: stdRect.maxY)
        ctx.scaleBy(x: 1, y: -1)

        let drawRect: CGRect
        let transform: CGAffineTransform
        switch imageOrientation {
        case .up:
            drawRect = CGRect(x: 0, y: 0, width: rw, height: rh)
            transform = .identity
        case .upMirrored:
            drawRect = CGRect(x: 0, y: 0, width: rw, height: rh)
            transform = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rw, ty: 0)
        case .down:
            drawRect = CGRect(x: 0, y: 0, width: rw, height: rh)
            transform = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: rw, ty: rh)
        case .downMirrored:
            drawRect = CGRect(x: 0, y: 0, width: rw, height: rh)
            transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: rh)
        case .leftMirrored:
            drawRect = CGRect(x: 0, y: 0, width: rh, height: rw)
            transform = CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: rw, ty: rh)
        case .right:
            drawRect = CGRect(x: 0, y: 0, width: rh, height: rw)
            transform = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: rh)
        case .rightMirrored:
            drawRect = CGRect(x: 0, y: 0, width: rh, height: rw)
            transform = CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        case .left:
            drawRect = CGRect(x: 0, y: 0, width: rh, height: rw)
            transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: rw, ty: 0)
        }

        if !transform.isIdentity {
            ctx.concatenate(transform)
        }
        ctx.draw(cg, in: drawRect)
    }

    // MARK: - Encoding

    open func pngData() -> Data? {
        if let cg = _cgImage {
            let sourceCG: CGImage
            if imageOrientation == .up {
                sourceCG = cg
            } else {
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1.0
                format.opaque = false
                let pixelSize = CGSize(width: size.width * scale, height: size.height * scale)
                let rendered = UIGraphicsImageRenderer(size: pixelSize, format: format).image { _ in
                    self.draw(in: CGRect(origin: .zero, size: pixelSize))
                }
                sourceCG = rendered.cgImage ?? cg
            }
            if let rgba = Self.extractRGBA(from: sourceCG, unpremultiply: true) {
                var outLen: Int32 = 0
                let encoded: Data? = rgba.bytes.withUnsafeBufferPointer { buf in
                    guard let base = buf.baseAddress else { return nil }
                    guard let ptr = piki_uikit_encode_png_rgba(
                        base,
                        Int32(rgba.width),
                        Int32(rgba.height),
                        Int32(rgba.width * 4),
                        &outLen
                    ) else { return nil }
                    defer { piki_uikit_free(ptr) }
                    guard outLen > 0 else { return nil }
                    return Data(bytes: ptr, count: Int(outLen))
                }
                if let encoded { return encoded }
            }
        }
        if let rawData, rawData.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            return rawData
        }
        return Self.minimalPNGData
    }

    open func jpegData(compressionQuality: CGFloat) -> Data? {
        if let cg = _cgImage, let rgba = Self.extractRGBA(from: cg, unpremultiply: false) {
            let quality = Int32(max(1, min(100, (Double(compressionQuality) * 100.0).rounded())))
            var outLen: Int32 = 0
            let encoded: Data? = rgba.bytes.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return nil }
                guard let ptr = piki_uikit_encode_jpeg_rgba(
                    base,
                    Int32(rgba.width),
                    Int32(rgba.height),
                    Int32(rgba.width * 4),
                    quality,
                    &outLen
                ) else { return nil }
                defer { piki_uikit_free(ptr) }
                guard outLen > 0 else { return nil }
                return Data(bytes: ptr, count: Int(outLen))
            }
            if let encoded {
                let exifOrientation = Self.exifOrientation(for: imageOrientation)
                if exifOrientation != 1 {
                    return Self.injectEXIFOrientation(exifOrientation, intoJPEG: encoded)
                }
                return encoded
            }
        }
        if let rawData, rawData.starts(with: [0xFF, 0xD8]) {
            return rawData
        }
        return Self.minimalJPEGData
    }

    open func byPreparingThumbnail(ofSize size: CGSize) async -> UIImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        if _cgImage != nil {
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.opaque = false
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                self.draw(in: CGRect(origin: .zero, size: size))
            }
        }
        return UIImage(
            size: size,
            scale: scale,
            orientation: imageOrientation,
            renderingMode: renderingMode,
            systemName: systemName,
            assetName: assetName,
            rawData: rawData,
            cgImage: _cgImage
        )
    }

    // MARK: - Pixel & EXIF Helpers

    private static func exifOrientation(for orientation: Orientation) -> UInt16 {
        switch orientation {
        case .up: return 1
        case .upMirrored: return 2
        case .down: return 3
        case .downMirrored: return 4
        case .leftMirrored: return 5
        case .right: return 6
        case .rightMirrored: return 7
        case .left: return 8
        }
    }

    private static func uiOrientation(fromEXIF exif: Int) -> Orientation {
        switch exif {
        case 1: return .up
        case 2: return .upMirrored
        case 3: return .down
        case 4: return .downMirrored
        case 5: return .leftMirrored
        case 6: return .right
        case 7: return .rightMirrored
        case 8: return .left
        default: return .up
        }
    }

    private static func injectEXIFOrientation(_ orientation: UInt16, intoJPEG jpeg: Data) -> Data {
        guard jpeg.count >= 2, jpeg[jpeg.startIndex] == 0xFF, jpeg[jpeg.startIndex + 1] == 0xD8 else {
            return jpeg
        }
        // Minimal valid APP1 EXIF segment with big-endian TIFF header + 1 IFD0 entry (Orientation 0x0112)
        let oriHi = UInt8((orientation >> 8) & 0xFF)
        let oriLo = UInt8(orientation & 0xFF)
        let payload: [UInt8] = [
            0x45, 0x78, 0x69, 0x66, 0x00, 0x00, // "Exif\0\0"
            0x4D, 0x4D, 0x00, 0x2A,             // "MM", magic 42
            0x00, 0x00, 0x00, 0x08,             // IFD0 offset = 8
            0x00, 0x01,                         // 1 entry
            0x01, 0x12,                         // Tag: Orientation (0x0112)
            0x00, 0x03,                         // Type: SHORT (3)
            0x00, 0x00, 0x00, 0x01,             // Count: 1
            oriHi, oriLo, 0x00, 0x00,           // Value (big-endian SHORT left-justified)
            0x00, 0x00, 0x00, 0x00,             // Next IFD offset = 0
        ]
        let segLen = payload.count + 2
        var out = Data(capacity: jpeg.count + segLen + 2)
        out.append(contentsOf: [0xFF, 0xD8])
        out.append(contentsOf: [0xFF, 0xE1, UInt8((segLen >> 8) & 0xFF), UInt8(segLen & 0xFF)])
        out.append(contentsOf: payload)
        out.append(jpeg.subdata(in: (jpeg.startIndex + 2)..<jpeg.endIndex))
        return out
    }

    private static func parseEXIFOrientation(from data: Data) -> Orientation? {
        let bytes = [UInt8](data)
        guard bytes.count >= 12, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }
        var i = 2
        while i + 4 <= bytes.count, bytes[i] == 0xFF {
            let marker = bytes[i + 1]
            if marker == 0xD9 || marker == 0xDA { break }
            if marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8) {
                i += 2
                continue
            }
            let segLen = Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
            let segEnd = i + 2 + segLen
            guard segLen >= 2, segEnd <= bytes.count else { break }
            if marker == 0xE1 && i + 18 <= segEnd {
                if bytes[i + 4] == 0x45 && bytes[i + 5] == 0x78 && bytes[i + 6] == 0x69
                    && bytes[i + 7] == 0x66 && bytes[i + 8] == 0x00 && bytes[i + 9] == 0x00
                {
                    let tiff = i + 10
                    let bigEndian: Bool
                    if bytes[tiff] == 0x4D && bytes[tiff + 1] == 0x4D {
                        bigEndian = true
                    } else if bytes[tiff] == 0x49 && bytes[tiff + 1] == 0x49 {
                        bigEndian = false
                    } else {
                        i = segEnd
                        continue
                    }
                    func readU16(_ off: Int) -> Int {
                        bigEndian
                            ? (Int(bytes[off]) << 8 | Int(bytes[off + 1]))
                            : (Int(bytes[off + 1]) << 8 | Int(bytes[off]))
                    }
                    func readU32(_ off: Int) -> Int {
                        bigEndian
                            ? (Int(bytes[off]) << 24 | Int(bytes[off + 1]) << 16 | Int(bytes[off + 2]) << 8 | Int(bytes[off + 3]))
                            : (Int(bytes[off + 3]) << 24 | Int(bytes[off + 2]) << 16 | Int(bytes[off + 1]) << 8 | Int(bytes[off]))
                    }
                    let ifd0Offset = readU32(tiff + 4)
                    let ifd0 = tiff + ifd0Offset
                    if ifd0 + 2 <= segEnd {
                        let count = readU16(ifd0)
                        for e in 0..<count {
                            let entry = ifd0 + 2 + e * 12
                            guard entry + 12 <= segEnd else { break }
                            let tag = readU16(entry)
                            if tag == 0x0112 {
                                let val = readU16(entry + 8)
                                if (1...8).contains(val) {
                                    return uiOrientation(fromEXIF: val)
                                }
                            }
                        }
                    }
                }
            }
            i = segEnd
        }
        return nil
    }

    private static func decodeCGImage(from data: Data) -> CGImage? {
        var w: Int32 = 0
        var h: Int32 = 0
        let decoded: (bytes: [UInt8], width: Int, height: Int)? = data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            guard let pixels = piki_uikit_decode_image_rgba(base, Int32(data.count), &w, &h) else { return nil }
            defer { piki_uikit_free(pixels) }
            let width = Int(w)
            let height = Int(h)
            guard width > 0, height > 0 else { return nil }
            let total = width * height * 4
            var bytes = [UInt8](repeating: 0, count: total)
            bytes.withUnsafeMutableBytes { dst in
                if let dstBase = dst.baseAddress {
                    memcpy(dstBase, pixels, total)
                }
            }
            // Premultiply RGB by alpha for premultipliedLast CGContext/CGImage
            var idx = 0
            while idx < total {
                let a = bytes[idx + 3]
                if a == 0 {
                    bytes[idx] = 0
                    bytes[idx + 1] = 0
                    bytes[idx + 2] = 0
                } else if a < 255 {
                    let ai = Int(a)
                    bytes[idx] = UInt8((Int(bytes[idx]) * ai + 127) / 255)
                    bytes[idx + 1] = UInt8((Int(bytes[idx + 1]) * ai + 127) / 255)
                    bytes[idx + 2] = UInt8((Int(bytes[idx + 2]) * ai + 127) / 255)
                }
                idx += 4
            }
            return (bytes, width, height)
        }
        guard var result = decoded else { return nil }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return result.bytes.withUnsafeMutableBytes { buf in
            guard let ptr = buf.baseAddress,
                  let ctx = CGContext(
                    data: ptr,
                    width: result.width,
                    height: result.height,
                    bitsPerComponent: 8,
                    bytesPerRow: result.width * 4,
                    space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return nil }
            return ctx.makeImage()
        }
    }

    private static func extractRGBA(from cgImage: CGImage, unpremultiply: Bool) -> (bytes: [UInt8], width: Int, height: Int)? {
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        #if !canImport(Darwin)
        if cgImage.bitsPerPixel == 32 && cgImage.bytesPerRow == w * 4 && cgImage.pixelData.count >= w * h * 4 {
            cgImage.pixelData.copyBytes(to: &bytes, count: w * h * 4)
        } else {
            let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: &bytes,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        #else
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        #endif

        if unpremultiply {
            var idx = 0
            let total = bytes.count
            while idx < total {
                let a = bytes[idx + 3]
                if a > 0 && a < 255 {
                    let ai = Int(a)
                    bytes[idx] = UInt8(min(255, (Int(bytes[idx]) * 255 + ai / 2) / ai))
                    bytes[idx + 1] = UInt8(min(255, (Int(bytes[idx + 1]) * 255 + ai / 2) / ai))
                    bytes[idx + 2] = UInt8(min(255, (Int(bytes[idx + 2]) * 255 + ai / 2) / ai))
                }
                idx += 4
            }
        }
        return (bytes, w, h)
    }

    private static func makePlaceholderCGImage(width: Int, height: Int) -> CGImage? {
        let w = max(1, min(width, 4096))
        let h = max(1, min(height, 4096))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: w,
                height: h,
                bitsPerComponent: 8,
                bytesPerRow: w * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        return ctx.makeImage()
    }

    // Valid 1x1 transparent PNG
    internal static let minimalPNGData = Data([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82,
    ])

    // Valid minimal 1x1 JPEG
    private static let minimalJPEGData = Data([
        0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01,
        0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0xFF, 0xDB, 0x00, 0x43,
        0x00, 0x08, 0x06, 0x06, 0x07, 0x06, 0x05, 0x08, 0x07, 0x07, 0x07, 0x09,
        0x09, 0x08, 0x0A, 0x0C, 0x14, 0x0D, 0x0C, 0x0B, 0x0B, 0x0C, 0x19, 0x12,
        0x13, 0x0F, 0x14, 0x1D, 0x1A, 0x1F, 0x1E, 0x1D, 0x1A, 0x1C, 0x1C, 0x20,
        0x24, 0x2E, 0x27, 0x20, 0x22, 0x2C, 0x23, 0x1C, 0x1C, 0x28, 0x37, 0x29,
        0x2C, 0x30, 0x31, 0x34, 0x34, 0x34, 0x1F, 0x27, 0x39, 0x3D, 0x38, 0x32,
        0x3C, 0x2E, 0x33, 0x34, 0x32, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x01,
        0x00, 0x01, 0x01, 0x01, 0x11, 0x00, 0xFF, 0xC4, 0x00, 0x1F, 0x00, 0x00,
        0x01, 0x05, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
        0x09, 0x0A, 0x0B, 0xFF, 0xC4, 0x00, 0xB5, 0x10, 0x00, 0x02, 0x01, 0x03,
        0x03, 0x02, 0x04, 0x03, 0x05, 0x05, 0x04, 0x04, 0x00, 0x00, 0x01, 0x7D,
        0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06,
        0x13, 0x51, 0x61, 0x07, 0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xA1, 0x08,
        0x23, 0x42, 0xB1, 0xC1, 0x15, 0x52, 0xD1, 0xF0, 0x24, 0x33, 0x62, 0x72,
        0x82, 0x09, 0x0A, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x25, 0x26, 0x27, 0x28,
        0x29, 0x2A, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3A, 0x43, 0x44, 0x45,
        0x46, 0x47, 0x48, 0x49, 0x4A, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59,
        0x5A, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6A, 0x73, 0x74, 0x75,
        0x76, 0x77, 0x78, 0x79, 0x7A, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89,
        0x8A, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9A, 0xA2, 0xA3,
        0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6,
        0xB7, 0xB8, 0xB9, 0xBA, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7, 0xC8, 0xC9,
        0xCA, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA, 0xE1, 0xE2,
        0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xF1, 0xF2, 0xF3, 0xF4,
        0xF5, 0xF6, 0xF7, 0xF8, 0xF9, 0xFA, 0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01,
        0x00, 0x00, 0x3F, 0x00, 0xFB, 0xD5, 0xDB, 0x20, 0xA8, 0xF1, 0x45, 0xFF, 0xD9,
    ])
}

// MARK: - UIGraphicsImageRenderer

open class UIGraphicsImageRendererFormat: NSObject, @unchecked Sendable {
    open var scale: CGFloat = 2.0
    open var opaque: Bool = false
    open var bounds: CGRect = .zero

    public override init() {
        super.init()
    }

    public static func `default`() -> UIGraphicsImageRendererFormat {
        UIGraphicsImageRendererFormat()
    }
}

open class UIGraphicsImageRendererContext: NSObject, @unchecked Sendable {
    public let format: UIGraphicsImageRendererFormat
    public let cgContext: CGContext

    public var currentImage: UIImage {
        if let cg = cgContext.makeImage() {
            return UIImage(cgImage: cg, scale: format.scale, orientation: .up)
        }
        return UIImage(data: UIImage.minimalPNGData)!
    }

    internal init(format: UIGraphicsImageRendererFormat, cgContext: CGContext) {
        self.format = format
        self.cgContext = cgContext
        super.init()
    }

    open func fill(_ rect: CGRect) {
        cgContext.fill(rect)
    }

    open func stroke(_ rect: CGRect) {
        cgContext.stroke(rect)
    }

    open func clip(to rect: CGRect) {
        cgContext.clip(to: rect)
    }
}

open class UIGraphicsImageRenderer: NSObject, @unchecked Sendable {
    public let bounds: CGRect
    public let format: UIGraphicsImageRendererFormat

    public init(bounds: CGRect, format: UIGraphicsImageRendererFormat = .default()) {
        self.bounds = bounds
        self.format = format
        super.init()
    }

    public convenience init(size: CGSize, format: UIGraphicsImageRendererFormat = .default()) {
        self.init(bounds: CGRect(origin: .zero, size: size), format: format)
    }

    open func image(actions: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
        let scale = format.scale > 0 ? format.scale : 1.0
        let w = max(1, Int((bounds.width * scale).rounded()))
        let h = max(1, Int((bounds.height * scale).rounded()))
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        if let cg = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            if format.opaque {
                cg.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
                cg.fill(CGRect(x: 0, y: 0, width: w, height: h))
            }
            // Establish UIKit top-left origin coordinate system scaled by format.scale
            cg.translateBy(x: 0, y: CGFloat(h))
            cg.scaleBy(x: scale, y: -scale)
            if bounds.origin != .zero {
                cg.translateBy(x: -bounds.origin.x, y: -bounds.origin.y)
            }
            UIGraphicsPushContext(cg)
            defer { UIGraphicsPopContext() }
            let ctx = UIGraphicsImageRendererContext(format: format, cgContext: cg)
            actions(ctx)
            if let img = cg.makeImage() {
                return UIImage(cgImage: img, scale: scale, orientation: .up)
            }
        }
        return UIImage(named: "piki-rendered")!
    }

    open func pngData(actions: (UIGraphicsImageRendererContext) -> Void) -> Data {
        image(actions: actions).pngData() ?? Data()
    }

    open func jpegData(withCompressionQuality compressionQuality: CGFloat, actions: (UIGraphicsImageRendererContext) -> Void) -> Data {
        image(actions: actions).jpegData(compressionQuality: compressionQuality) ?? Data()
    }
}

// MARK: - UIImagePickerController

@MainActor
public protocol UIImagePickerControllerDelegate: NSObjectProtocol {
    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    )
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController)
}

public extension UIImagePickerControllerDelegate {
    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {}
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {}
}

@MainActor
open class UIImagePickerController: UINavigationController {
    public enum SourceType: Int, Sendable, Hashable {
        case photoLibrary = 0
        case camera = 1
        case savedPhotosAlbum = 2
    }

    public enum CameraCaptureMode: Int, Sendable, Hashable {
        case photo = 0
        case video = 1
    }

    public enum CameraDevice: Int, Sendable, Hashable {
        case rear = 0
        case front = 1
    }

    public enum CameraFlashMode: Int, Sendable, Hashable {
        case off = -1
        case auto = 0
        case on = 1
    }

    public struct InfoKey: RawRepresentable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let mediaType = InfoKey(rawValue: "UIImagePickerControllerMediaType")
        public static let originalImage = InfoKey(rawValue: "UIImagePickerControllerOriginalImage")
        public static let editedImage = InfoKey(rawValue: "UIImagePickerControllerEditedImage")
        public static let imageURL = InfoKey(rawValue: "UIImagePickerControllerImageURL")
        public static let mediaURL = InfoKey(rawValue: "UIImagePickerControllerMediaURL")
    }

    /// Simulator toggle for whether camera source type is reported as available.
    public static var simulatedCameraAvailable: Bool = false

    public static func isSourceTypeAvailable(_ sourceType: SourceType) -> Bool {
        switch sourceType {
        case .camera: simulatedCameraAvailable
        case .photoLibrary, .savedPhotosAlbum: true
        }
    }

    open var sourceType: SourceType = .photoLibrary
    open var cameraCaptureMode: CameraCaptureMode = .photo
    open var cameraDevice: CameraDevice = .rear
    open var cameraFlashMode: CameraFlashMode = .auto
    open var allowsEditing: Bool = false
    open var mediaTypes: [String] = ["public.image"]
    open weak var imagePickerDelegate: (any UIImagePickerControllerDelegate & UINavigationControllerDelegate)?

    open override weak var delegate: (any UINavigationControllerDelegate)? {
        get { super.delegate }
        set {
            super.delegate = newValue
            imagePickerDelegate = newValue as? (any UIImagePickerControllerDelegate & UINavigationControllerDelegate)
        }
    }
}
