import Foundation
import PikiProtocol
import PikiRuntime

#if PIKI_SDK_BUILD
import UIKit
#else
import PikiUIKit
#endif

// MARK: - Color & ShapeStyle

public protocol ShapeStyle {
    func _pikiResolveColor(context: RenderContext) -> PikiColor
}

public struct Color: View, ShapeStyle, Hashable, Sendable, _PikiRenderable {
    public typealias Body = Never

    public enum RGBColorSpace: Hashable, Sendable {
        case sRGB
        case sRGBLinear
        case displayP3
    }

    public struct Resolved: Hashable, Sendable {
        public var red: Float
        public var green: Float
        public var blue: Float
        public var opacity: Float

        public init(red: Float, green: Float, blue: Float, opacity: Float = 1) {
            self.red = red
            self.green = green
            self.blue = blue
            self.opacity = opacity
        }

        public var cgColor: CGColor {
            CGColor(red: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(opacity))
        }

        private static func srgbToLinear(_ c: Float) -> Float {
            let v = max(0, c)
            return v <= 0.04045 ? (v / 12.92) : pow((v + 0.055) / 1.055, 2.4)
        }

        public var linearRed: Float { Self.srgbToLinear(red) }
        public var linearGreen: Float { Self.srgbToLinear(green) }
        public var linearBlue: Float { Self.srgbToLinear(blue) }
    }

    enum Storage: Hashable, Sendable {
        case fixed(PikiColor)
        case semanticPrimary(opacity: Double)
        case semanticSecondary(opacity: Double)
        case accent(opacity: Double)
    }

    let storage: Storage

    init(storage: Storage) {
        self.storage = storage
    }

    public init(_ colorSpace: RGBColorSpace = .sRGB, red: Double, green: Double, blue: Double, opacity: Double = 1.0) {
        self.storage = .fixed(PikiColor(r: red, g: green, b: blue, a: opacity))
    }

    public init(_ colorSpace: RGBColorSpace = .sRGB, white: Double, opacity: Double = 1.0) {
        self.storage = .fixed(PikiColor(r: white, g: white, b: white, a: opacity))
    }

    public init(hue: Double, saturation: Double, brightness: Double, opacity: Double = 1.0) {
        let h = ((hue.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0) * 6.0
        let c = brightness * saturation
        let x = c * (1.0 - abs(h.truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = brightness - c
        let (r, g, b): (Double, Double, Double)
        switch Int(h) {
        case 0: (r, g, b) = (c, x, 0)
        case 1: (r, g, b) = (x, c, 0)
        case 2: (r, g, b) = (0, c, x)
        case 3: (r, g, b) = (0, x, c)
        case 4: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        self.storage = .fixed(PikiColor(r: r + m, g: g + m, b: b + m, a: opacity))
    }

    public init(_ name: String, bundle: Bundle? = nil) {
        // Fallback deterministic color for named asset colors
        switch name.lowercased() {
        case "accentcolor": self.storage = .accent(opacity: 1.0)
        default: self.storage = .fixed(.blue)
        }
    }

    public init(uiColor: UIColor) {
        self.storage = .fixed(uiColor.pikiColor)
    }

    public init(_ uiColor: UIColor) {
        self.storage = .fixed(uiColor.pikiColor)
    }

    public static let clear = Color(storage: .fixed(.clear))
    public static let black = Color(storage: .fixed(.black))
    public static let white = Color(storage: .fixed(.white))
    public static let red = Color(storage: .fixed(.red))
    public static let green = Color(storage: .fixed(.green))
    public static let blue = Color(storage: .fixed(.blue))
    public static let orange = Color(storage: .fixed(.orange))
    public static let yellow = Color(storage: .fixed(.yellow))
    public static let purple = Color(storage: .fixed(.purple))
    public static let pink = Color(storage: .fixed(.pink))
    public static let gray = Color(storage: .fixed(.gray))
    public static let mint = Color(red: 0.0, green: 0.78, blue: 0.745)
    public static let teal = Color(red: 0.188, green: 0.69, blue: 0.78)
    public static let cyan = Color(red: 0.196, green: 0.678, blue: 0.902)
    public static let indigo = Color(red: 0.345, green: 0.337, blue: 0.839)
    public static let brown = Color(red: 0.635, green: 0.518, blue: 0.369)
    public static let primary = Color(storage: .semanticPrimary(opacity: 1.0))
    public static let secondary = Color(storage: .semanticSecondary(opacity: 1.0))
    public static let accentColor = Color(storage: .accent(opacity: 1.0))

    public func opacity(_ opacity: Double) -> Color {
        switch storage {
        case .fixed(let c):
            return Color(storage: .fixed(PikiColor(r: c.r, g: c.g, b: c.b, a: c.a * opacity)))
        case .semanticPrimary(let o):
            return Color(storage: .semanticPrimary(opacity: o * opacity))
        case .semanticSecondary(let o):
            return Color(storage: .semanticSecondary(opacity: o * opacity))
        case .accent(let o):
            return Color(storage: .accent(opacity: o * opacity))
        }
    }

    public func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        switch storage {
        case .fixed(let c):
            return Resolved(red: Float(c.r), green: Float(c.g), blue: Float(c.b), opacity: Float(c.a))
        case .semanticPrimary(let o):
            let v: Float = environment.colorScheme == .dark ? 1.0 : 0.0
            return Resolved(red: v, green: v, blue: v, opacity: Float(o))
        case .semanticSecondary(let o):
            let v: Float = environment.colorScheme == .dark ? 0.65 : 0.45
            return Resolved(red: v, green: v, blue: v, opacity: Float(o))
        case .accent(let o):
            return Resolved(red: 0.0, green: 0.478, blue: 1.0, opacity: Float(o))
        }
    }

    public func _pikiResolveColor(context: RenderContext) -> PikiColor {
        switch storage {
        case .fixed(let c):
            return c
        case .semanticPrimary(let o):
            let base = context.defaultPrimaryColor()
            return PikiColor(r: base.r, g: base.g, b: base.b, a: base.a * o)
        case .semanticSecondary(let o):
            let base = context.defaultSecondaryColor()
            return PikiColor(r: base.r, g: base.g, b: base.b, a: base.a * o)
        case .accent(let o):
            let base = context.inheritedTintColor ?? .blue
            return PikiColor(r: base.r, g: base.g, b: base.b, a: base.a * o)
        }
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(path: path, kind: .color(_pikiResolveColor(context: context)))
    }
}

public extension UIColor {
    convenience init(_ color: Color) {
        let resolved = color.resolve(in: EnvironmentValues())
        self.init(
            red: CGFloat(resolved.red),
            green: CGFloat(resolved.green),
            blue: CGFloat(resolved.blue),
            alpha: CGFloat(resolved.opacity)
        )
    }
}

public extension ShapeStyle where Self == Color {
    static var clear: Color { .clear }
    static var black: Color { .black }
    static var white: Color { .white }
    static var red: Color { .red }
    static var green: Color { .green }
    static var blue: Color { .blue }
    static var orange: Color { .orange }
    static var yellow: Color { .yellow }
    static var purple: Color { .purple }
    static var pink: Color { .pink }
    static var gray: Color { .gray }
    static var mint: Color { .mint }
    static var teal: Color { .teal }
    static var cyan: Color { .cyan }
    static var indigo: Color { .indigo }
    static var brown: Color { .brown }
    static var primary: Color { .primary }
    static var secondary: Color { .secondary }
    static var accentColor: Color { .accentColor }
}

public struct Material: ShapeStyle, Sendable, Equatable {
    private let alpha: Double
    private init(alpha: Double) { self.alpha = alpha }

    public static let ultraThinMaterial = Material(alpha: 0.65)
    public static let thinMaterial = Material(alpha: 0.75)
    public static let regularMaterial = Material(alpha: 0.85)
    public static let thickMaterial = Material(alpha: 0.92)
    public static let ultraThickMaterial = Material(alpha: 0.96)
    public static let bar = Material(alpha: 0.92)

    public func _pikiResolveColor(context: RenderContext) -> PikiColor {
        let base: PikiColor = context.colorScheme == .dark ? .secondaryBackgroundDark : .secondaryBackgroundLight
        return PikiColor(r: base.r, g: base.g, b: base.b, a: alpha)
    }
}

public extension ShapeStyle where Self == Material {
    static var ultraThinMaterial: Material { .ultraThinMaterial }
    static var thinMaterial: Material { .thinMaterial }
    static var regularMaterial: Material { .regularMaterial }
    static var thickMaterial: Material { .thickMaterial }
    static var ultraThickMaterial: Material { .ultraThickMaterial }
    static var bar: Material { .bar }
}

// MARK: - Gradient & LinearGradient

public struct Gradient: Hashable, Sendable {
    public struct Stop: Hashable, Sendable {
        public var color: Color
        public var location: CGFloat

        public init(color: Color, location: CGFloat) {
            self.color = color
            self.location = location
        }
    }

    public var stops: [Stop]

    public init(stops: [Stop]) {
        self.stops = stops
    }

    public init(colors: [Color]) {
        if colors.count <= 1 {
            self.stops = colors.map { Stop(color: $0, location: 0) }
        } else {
            self.stops = colors.enumerated().map { i, c in
                Stop(color: c, location: CGFloat(i) / CGFloat(colors.count - 1))
            }
        }
    }
}

public struct LinearGradient: View, ShapeStyle, Sendable, _PikiRenderable {
    public typealias Body = Never
    public let colors: [Color]
    public let startPoint: UnitPoint
    public let endPoint: UnitPoint

    public init(colors: [Color], startPoint: UnitPoint, endPoint: UnitPoint) {
        self.colors = colors
        self.startPoint = startPoint
        self.endPoint = endPoint
    }

    public init(gradient: Gradient, startPoint: UnitPoint, endPoint: UnitPoint) {
        self.colors = gradient.stops.map(\.color)
        self.startPoint = startPoint
        self.endPoint = endPoint
    }

    public func _pikiResolveColor(context: RenderContext) -> PikiColor {
        colors.first?._pikiResolveColor(context: context) ?? .clear
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let resolved = colors.map { $0._pikiResolveColor(context: context) }
        return RenderNode(
            path: path,
            kind: .linearGradient(
                colors: resolved,
                startPoint: PikiPoint(x: Double(startPoint.x), y: Double(startPoint.y)),
                endPoint: PikiPoint(x: Double(endPoint.x), y: Double(endPoint.y))
            )
        )
    }
}

#if canImport(CoreText)
import CoreText
#endif

// MARK: - Font

#if !canImport(CoreText)
public final class CTFont: Hashable, @unchecked Sendable {
    public let postScriptName: String
    public let size: CGFloat

    public init(postScriptName: String, size: CGFloat) {
        self.postScriptName = postScriptName
        self.size = size
    }

    public static func == (lhs: CTFont, rhs: CTFont) -> Bool {
        lhs.postScriptName == rhs.postScriptName && lhs.size == rhs.size
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(postScriptName)
        hasher.combine(size)
    }
}

public func CTFontCopyPostScriptName(_ font: CTFont) -> String {
    font.postScriptName
}
#endif

public struct Font: Hashable, Sendable {
    public enum Weight: Hashable, Sendable {
        case ultraLight
        case thin
        case light
        case regular
        case medium
        case semibold
        case bold
        case heavy
        case black

        var pikiWeight: FontWeightName {
            switch self {
            case .ultraLight: return .ultraLight
            case .thin: return .thin
            case .light: return .light
            case .regular: return .regular
            case .medium: return .medium
            case .semibold: return .semibold
            case .bold: return .bold
            case .heavy: return .heavy
            case .black: return .black
            }
        }
    }

    public enum Design: Hashable, Sendable {
        case `default`
        case serif
        case rounded
        case monospaced
    }

    public enum Leading: Hashable, Sendable {
        case standard
        case tight
        case loose
    }

    public enum TextStyle: Hashable, Sendable, CaseIterable {
        case largeTitle
        case title
        case title2
        case title3
        case headline
        case subheadline
        case body
        case callout
        case footnote
        case caption
        case caption2
    }

    var spec: PikiFontSpec

    init(spec: PikiFontSpec) {
        self.spec = spec
    }

    public static let largeTitle = Font(spec: .largeTitle)
    public static let title = Font(spec: .title)
    public static let title2 = Font(spec: .title2)
    public static let title3 = Font(spec: .title3)
    public static let headline = Font(spec: .headline)
    public static let subheadline = Font(spec: .subheadline)
    public static let body = Font(spec: .body)
    public static let callout = Font(spec: .callout)
    public static let footnote = Font(spec: .footnote)
    public static let caption = Font(spec: .caption)
    public static let caption2 = Font(spec: .caption2)

    public static func system(size: CGFloat, weight: Weight = .regular, design: Design = .default) -> Font {
        let family: String? = (design == .monospaced) ? "Menlo" : nil
        return Font(spec: PikiFontSpec(family: family, size: Double(size), weight: weight.pikiWeight, italic: false))
    }

    public static func system(_ style: TextStyle, design: Design? = nil, weight: Weight? = nil) -> Font {
        var base: Font
        switch style {
        case .largeTitle: base = .largeTitle
        case .title: base = .title
        case .title2: base = .title2
        case .title3: base = .title3
        case .headline: base = .headline
        case .subheadline: base = .subheadline
        case .body: base = .body
        case .callout: base = .callout
        case .footnote: base = .footnote
        case .caption: base = .caption
        case .caption2: base = .caption2
        }
        if let weight {
            base.spec.weight = weight.pikiWeight
        }
        if design == .monospaced {
            base.spec.family = "Menlo"
        }
        return base
    }

    public static func custom(_ name: String, size: CGFloat) -> Font {
        Font(spec: PikiFontSpec(family: name, size: Double(size), weight: .regular, italic: false))
    }

    public static func custom(_ name: String, size: CGFloat, relativeTo textStyle: TextStyle) -> Font {
        Font(spec: PikiFontSpec(family: name, size: Double(size), weight: .regular, italic: false))
    }

    public static func custom(_ name: String, fixedSize: CGFloat) -> Font {
        custom(name, size: fixedSize)
    }

    public func leading(_ leading: Leading) -> Font { self }

    public func weight(_ weight: Weight) -> Font {
        var copy = self
        copy.spec.weight = weight.pikiWeight
        return copy
    }

    public func bold() -> Font {
        weight(.bold)
    }

    public func italic() -> Font {
        var copy = self
        copy.spec.italic = true
        return copy
    }

    public func monospaced() -> Font {
        var copy = self
        copy.spec.family = "Menlo"
        return copy
    }

    public func monospacedDigit() -> Font { self }

    public struct Context: Hashable, Sendable {
        public var dynamicTypeSize: DynamicTypeSize
        public init(dynamicTypeSize: DynamicTypeSize = .large) {
            self.dynamicTypeSize = dynamicTypeSize
        }
    }

    public struct Resolved: Hashable, @unchecked Sendable {
        public let ctFont: CTFont
        public let pointSize: CGFloat

        public init(ctFont: CTFont, pointSize: CGFloat) {
            self.ctFont = ctFont
            self.pointSize = pointSize
        }
    }

    public func resolve(in context: Context) -> Resolved {
        let baseName = spec.family ?? ".SFUI-Regular"
        let resolvedName: String
        if spec.italic {
            if baseName.hasSuffix("-Regular") {
                resolvedName = String(baseName.dropLast("-Regular".count)) + "-Italic"
            } else if !baseName.lowercased().contains("italic") {
                resolvedName = baseName + "-Italic"
            } else {
                resolvedName = baseName
            }
        } else {
            resolvedName = baseName
        }
        let scaledSize = CGFloat(spec.size) * context.dynamicTypeSize.pikiScaleFactor
        #if canImport(CoreText)
        let ct = CTFontCreateWithName(resolvedName as CFString, scaledSize, nil)
        return Resolved(ctFont: ct, pointSize: scaledSize)
        #else
        return Resolved(ctFont: CTFont(postScriptName: resolvedName, size: scaledSize), pointSize: scaledSize)
        #endif
    }
}

// MARK: - Geometry, Alignment, Axis, Edge, Scheme

public enum Axis: Int8, CaseIterable, Hashable, Sendable {
    case horizontal
    case vertical

    public struct Set: OptionSet, Sendable, Hashable {
        public let rawValue: Int8
        public init(rawValue: Int8) { self.rawValue = rawValue }

        public static let horizontal = Set(rawValue: 1 << 0)
        public static let vertical = Set(rawValue: 1 << 1)

        var pikiAxes: PikiAxisSet {
            var out: PikiAxisSet = []
            if contains(.horizontal) { out.insert(.horizontal) }
            if contains(.vertical) { out.insert(.vertical) }
            return out
        }
    }
}

public struct HorizontalAlignment: Hashable, Sendable {
    let piki: PikiHorizontalAlignment

    public static let leading = HorizontalAlignment(piki: .leading)
    public static let center = HorizontalAlignment(piki: .center)
    public static let trailing = HorizontalAlignment(piki: .trailing)
    public static let listRowSeparatorLeading = HorizontalAlignment(piki: .leading)
    public static let listRowSeparatorTrailing = HorizontalAlignment(piki: .trailing)
}

public struct VerticalAlignment: Hashable, Sendable {
    let piki: PikiVerticalAlignment

    public static let top = VerticalAlignment(piki: .top)
    public static let center = VerticalAlignment(piki: .center)
    public static let bottom = VerticalAlignment(piki: .bottom)
    public static let firstTextBaseline = VerticalAlignment(piki: .center)
    public static let lastTextBaseline = VerticalAlignment(piki: .center)
}

public struct Alignment: Hashable, Sendable {
    public var horizontal: HorizontalAlignment
    public var vertical: VerticalAlignment

    public init(horizontal: HorizontalAlignment, vertical: VerticalAlignment) {
        self.horizontal = horizontal
        self.vertical = vertical
    }

    var piki: PikiAlignment {
        PikiAlignment(horizontal: horizontal.piki, vertical: vertical.piki)
    }

    public static let center = Alignment(horizontal: .center, vertical: .center)
    public static let leading = Alignment(horizontal: .leading, vertical: .center)
    public static let trailing = Alignment(horizontal: .trailing, vertical: .center)
    public static let top = Alignment(horizontal: .center, vertical: .top)
    public static let bottom = Alignment(horizontal: .center, vertical: .bottom)
    public static let topLeading = Alignment(horizontal: .leading, vertical: .top)
    public static let topTrailing = Alignment(horizontal: .trailing, vertical: .top)
    public static let bottomLeading = Alignment(horizontal: .leading, vertical: .bottom)
    public static let bottomTrailing = Alignment(horizontal: .trailing, vertical: .bottom)
}

public enum Edge: Int8, CaseIterable, Hashable, Sendable {
    case top
    case leading
    case bottom
    case trailing

    public struct Set: OptionSet, Sendable, Hashable {
        public let rawValue: Int8
        public init(rawValue: Int8) { self.rawValue = rawValue }

        public static let top = Set(rawValue: 1 << 0)
        public static let leading = Set(rawValue: 1 << 1)
        public static let bottom = Set(rawValue: 1 << 2)
        public static let trailing = Set(rawValue: 1 << 3)
        public static let horizontal: Set = [.leading, .trailing]
        public static let vertical: Set = [.top, .bottom]
        public static let all: Set = [.top, .leading, .bottom, .trailing]
    }
}

public struct EdgeInsets: Equatable, Hashable, Sendable {
    public var top: CGFloat
    public var leading: CGFloat
    public var bottom: CGFloat
    public var trailing: CGFloat

    public init(top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    var piki: PikiEdgeInsets {
        PikiEdgeInsets(top: Double(top), leading: Double(leading), bottom: Double(bottom), trailing: Double(trailing))
    }
}

public enum TextAlignment: Hashable, CaseIterable, Sendable {
    case leading
    case center
    case trailing

    var piki: TextAlignmentMode {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

public enum ColorScheme: Hashable, CaseIterable, Sendable {
    case light
    case dark
}

public struct UnitPoint: Hashable, Sendable {
    public var x: CGFloat
    public var y: CGFloat

    public init(x: CGFloat = 0, y: CGFloat = 0) {
        self.x = x
        self.y = y
    }

    public static let zero = UnitPoint(x: 0, y: 0)
    public static let center = UnitPoint(x: 0.5, y: 0.5)
    public static let leading = UnitPoint(x: 0, y: 0.5)
    public static let trailing = UnitPoint(x: 1, y: 0.5)
    public static let top = UnitPoint(x: 0.5, y: 0)
    public static let bottom = UnitPoint(x: 0.5, y: 1)
    public static let topLeading = UnitPoint(x: 0, y: 0)
    public static let topTrailing = UnitPoint(x: 1, y: 0)
    public static let bottomLeading = UnitPoint(x: 0, y: 1)
    public static let bottomTrailing = UnitPoint(x: 1, y: 1)
}

public typealias ScrollAnchor = UnitPoint

public enum ContentMode: Hashable, CaseIterable, Sendable {
    case fit
    case fill

    var pikiString: String {
        switch self {
        case .fit: return "fit"
        case .fill: return "fill"
        }
    }
}

public enum RoundedCornerStyle: Hashable, Sendable {
    case circular
    case continuous
}

// MARK: - ButtonRole

public struct ButtonRole: Hashable, Sendable {
    let piki: PikiButtonRole

    public static let destructive = ButtonRole(piki: .destructive)
    public static let cancel = ButtonRole(piki: .cancel)
}

// MARK: - DynamicTypeSize, LayoutDirection, RedactionReasons, SubmitLabel, Scroll Types

public enum DynamicTypeSize: Int, CaseIterable, Hashable, Comparable, Sendable {
    case xSmall = 0
    case small = 1
    case medium = 2
    case large = 3
    case xLarge = 4
    case xxLarge = 5
    case xxxLarge = 6
    case accessibility1 = 7
    case accessibility2 = 8
    case accessibility3 = 9
    case accessibility4 = 10
    case accessibility5 = 11

    public var isAccessibilitySize: Bool {
        rawValue >= Self.accessibility1.rawValue
    }

    public var pikiScaleFactor: CGFloat {
        switch self {
        case .xSmall: return 0.82
        case .small: return 0.88
        case .medium: return 0.94
        case .large: return 1.0
        case .xLarge: return 1.12
        case .xxLarge: return 1.24
        case .xxxLarge: return 1.35
        case .accessibility1: return 1.65
        case .accessibility2: return 1.94
        case .accessibility3: return 2.35
        case .accessibility4: return 2.76
        case .accessibility5: return 3.12
        }
    }

    public static func < (lhs: DynamicTypeSize, rhs: DynamicTypeSize) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum LayoutDirection: Hashable, CaseIterable, Sendable {
    case leftToRight
    case rightToLeft
}

public struct RedactionReasons: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let placeholder = RedactionReasons(rawValue: 1 << 0)
    public static let privacy = RedactionReasons(rawValue: 1 << 1)
    public static let invalidated = RedactionReasons(rawValue: 1 << 2)
}

public struct SubmitLabel: Hashable, Sendable {
    let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let done = SubmitLabel("done")
    public static let go = SubmitLabel("go")
    public static let send = SubmitLabel("send")
    public static let join = SubmitLabel("join")
    public static let route = SubmitLabel("route")
    public static let search = SubmitLabel("search")
    public static let `return` = SubmitLabel("return")
    public static let next = SubmitLabel("next")
    public static let `continue` = SubmitLabel("continue")
}

public struct TextInputAutocapitalization: Hashable, Sendable {
    let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let never = TextInputAutocapitalization("never")
    public static let words = TextInputAutocapitalization("words")
    public static let sentences = TextInputAutocapitalization("sentences")
    public static let characters = TextInputAutocapitalization("characters")
}

public struct ContentTransition: Equatable, Sendable {
    let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let identity = ContentTransition("identity")
    public static let opacity = ContentTransition("opacity")
    public static let interpolate = ContentTransition("interpolate")
    public static let symbolEffect = ContentTransition("symbolEffect")
    public static func numericText(countsDown: Bool = false) -> ContentTransition {
        ContentTransition("numericText(\(countsDown))")
    }
}

public struct AnyTransition: Sendable {
    public static let identity = AnyTransition()
    public static let opacity = AnyTransition()
    public static let slide = AnyTransition()
    public static let scale = AnyTransition()

    public static func scale(scale: CGFloat, anchor: UnitPoint = .center) -> AnyTransition { AnyTransition() }
    public static func move(edge: Edge) -> AnyTransition { AnyTransition() }
    public static func offset(_ offset: CGSize) -> AnyTransition { AnyTransition() }
    public static func offset(x: CGFloat = 0, y: CGFloat = 0) -> AnyTransition { AnyTransition() }
    public static func push(from edge: Edge) -> AnyTransition { AnyTransition() }
    public static func asymmetric(insertion: AnyTransition, removal: AnyTransition) -> AnyTransition { AnyTransition() }

    public func combined(with other: AnyTransition) -> AnyTransition { self }
    public func animation(_ animation: Animation?) -> AnyTransition { self }
}

public struct ScrollBounceBehavior: Hashable, Sendable {
    let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let automatic = ScrollBounceBehavior("automatic")
    public static let always = ScrollBounceBehavior("always")
    public static let basedOnSize = ScrollBounceBehavior("basedOnSize")
}

public struct ScrollDismissesKeyboardMode: Hashable, Sendable {
    let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let automatic = ScrollDismissesKeyboardMode("automatic")
    public static let immediately = ScrollDismissesKeyboardMode("immediately")
    public static let interactively = ScrollDismissesKeyboardMode("interactively")
    public static let never = ScrollDismissesKeyboardMode("never")
}

public struct ScrollIndicatorVisibility: Hashable, Sendable {
    let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let automatic = ScrollIndicatorVisibility("automatic")
    public static let visible = ScrollIndicatorVisibility("visible")
    public static let hidden = ScrollIndicatorVisibility("hidden")
    public static let never = ScrollIndicatorVisibility("never")
}

public struct ScrollAnchorRole: Hashable, Sendable {
    let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let initialOffset = ScrollAnchorRole("initialOffset")
    public static let sizeChanges = ScrollAnchorRole("sizeChanges")
    public static let alignment = ScrollAnchorRole("alignment")
}

public struct ContentMarginPlacement: Hashable, Sendable {
    let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let automatic = ContentMarginPlacement("automatic")
    public static let scrollContent = ContentMarginPlacement("scrollContent")
    public static let scrollIndicators = ContentMarginPlacement("scrollIndicators")
}

public struct ScrollPosition: Equatable {
    public private(set) var edge: Edge?
    public private(set) var point: CGPoint?
    public private(set) var isPositionedByUser: Bool = false
    private var viewID: AnyHashable?

    public init(idType: Any.Type = Never.self, edge: Edge? = nil) {
        self.edge = edge
    }

    public init<ID: Hashable>(id: ID?, anchor: UnitPoint? = nil) {
        self.viewID = id.map { AnyHashable($0) }
        _ = anchor
    }

    public init(x: CGFloat, y: CGFloat) {
        self.point = CGPoint(x: x, y: y)
    }

    public init(point: CGPoint) {
        self.point = point
    }

    public mutating func scrollTo(edge: Edge) {
        self.edge = edge
        self.point = nil
        self.viewID = nil
    }

    public mutating func scrollTo(point: CGPoint) {
        self.point = point
        self.edge = nil
        self.viewID = nil
    }

    public mutating func scrollTo(x: CGFloat? = nil, y: CGFloat? = nil) {
        let cur = self.point ?? .zero
        self.point = CGPoint(x: x ?? cur.x, y: y ?? cur.y)
        self.edge = nil
        self.viewID = nil
    }

    public mutating func scrollTo<ID: Hashable>(id: ID, anchor: UnitPoint? = nil) {
        self.viewID = AnyHashable(id)
        self.edge = nil
    }

    public func viewID<ID: Hashable>(type: ID.Type = ID.self) -> ID? {
        viewID?.base as? ID
    }
}

// MARK: - Transaction, VectorArithmetic, Animatable

public struct Transaction {
    public var animation: Animation?
    public var disablesAnimations: Bool = false
    public var isContinuous: Bool = false

    public init() {
        self.animation = nil
    }

    public init(animation: Animation?) {
        self.animation = animation
    }
}

public func withTransaction<Result>(_ transaction: Transaction, _ body: () throws -> Result) rethrows -> Result {
    try body()
}

public protocol VectorArithmetic: AdditiveArithmetic {
    mutating func scale(by rhs: Double)
    var magnitudeSquared: Double { get }
}

public extension VectorArithmetic {
    func scaled(by rhs: Double) -> Self {
        var copy = self
        copy.scale(by: rhs)
        return copy
    }
}

public struct EmptyAnimatableData: VectorArithmetic, Hashable, Sendable {
    public static let zero = EmptyAnimatableData()
    public init() {}
    public mutating func scale(by rhs: Double) {}
    public var magnitudeSquared: Double { 0 }
    public static func + (lhs: Self, rhs: Self) -> Self { .zero }
    public static func - (lhs: Self, rhs: Self) -> Self { .zero }
}

extension Float: VectorArithmetic {
    public mutating func scale(by rhs: Double) { self = Float(Double(self) * rhs) }
    public var magnitudeSquared: Double { Double(self) * Double(self) }
}

extension Double: VectorArithmetic {
    public mutating func scale(by rhs: Double) { self *= rhs }
    public var magnitudeSquared: Double { self * self }
}

extension CGFloat: VectorArithmetic {
    public mutating func scale(by rhs: Double) { self = CGFloat(Double(self) * rhs) }
    public var magnitudeSquared: Double { Double(self) * Double(self) }
}

public struct AnimatablePair<First: VectorArithmetic, Second: VectorArithmetic>: VectorArithmetic {
    public var first: First
    public var second: Second

    public init(_ first: First, _ second: Second) {
        self.first = first
        self.second = second
    }

    public static var zero: Self {
        AnimatablePair(First.zero, Second.zero)
    }

    public mutating func scale(by rhs: Double) {
        first.scale(by: rhs)
        second.scale(by: rhs)
    }

    public var magnitudeSquared: Double {
        first.magnitudeSquared + second.magnitudeSquared
    }

    public static func + (lhs: Self, rhs: Self) -> Self {
        AnimatablePair(lhs.first + rhs.first, lhs.second + rhs.second)
    }

    public static func - (lhs: Self, rhs: Self) -> Self {
        AnimatablePair(lhs.first - rhs.first, lhs.second - rhs.second)
    }
}

extension AnimatablePair: Sendable where First: Sendable, Second: Sendable {}

public protocol Animatable {
    associatedtype AnimatableData: VectorArithmetic = EmptyAnimatableData
    var animatableData: Self.AnimatableData { get set }
}

public extension Animatable where AnimatableData == EmptyAnimatableData {
    var animatableData: EmptyAnimatableData {
        get { .zero }
        set {}
    }
}

// MARK: - Misc SwiftUI Enums & Stubs

public struct Animation: Equatable, Sendable {
    public static let `default` = Animation()
    public static let linear = Animation()
    public static let easeIn = Animation()
    public static let easeOut = Animation()
    public static let easeInOut = Animation()
    public static let spring = Animation()
    public static let bouncy = Animation()
    public static let snappy = Animation()
    public static let smooth = Animation()

    public static func linear(duration: Double) -> Animation { Animation() }
    public static func easeIn(duration: Double) -> Animation { Animation() }
    public static func easeOut(duration: Double) -> Animation { Animation() }
    public static func easeInOut(duration: Double) -> Animation { Animation() }
    public static func spring(response: Double = 0.55, dampingFraction: Double = 0.825, blendDuration: Double = 0) -> Animation { Animation() }
    public static func spring(duration: Double = 0.5, bounce: Double = 0.0) -> Animation { Animation() }

    public func delay(_ delay: Double) -> Animation { self }
    public func speed(_ speed: Double) -> Animation { self }
    public func repeatForever(autoreverses: Bool = true) -> Animation { self }
    public func repeatCount(_ count: Int, autoreverses: Bool = true) -> Animation { self }
}

public func withAnimation<Result>(_ animation: Animation? = .default, _ body: () throws -> Result) rethrows -> Result {
    try body()
}

public enum NavigationBarItem {
    public enum TitleDisplayMode: Hashable, Sendable {
        case automatic
        case inline
        case large
    }
}

public struct SubmitTriggers: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let text = SubmitTriggers(rawValue: 1 << 0)
    public static let search = SubmitTriggers(rawValue: 1 << 1)
}

public protocol ListStyle {}
public struct PlainListStyle: ListStyle, Sendable { public init() {} }
public struct InsetGroupedListStyle: ListStyle, Sendable { public init() {} }
public struct GroupedListStyle: ListStyle, Sendable { public init() {} }
public struct AutomaticListStyle: ListStyle, Sendable { public init() {} }

public extension ListStyle where Self == PlainListStyle { static var plain: PlainListStyle { .init() } }
public extension ListStyle where Self == InsetGroupedListStyle { static var insetGrouped: InsetGroupedListStyle { .init() } }
public extension ListStyle where Self == GroupedListStyle { static var grouped: GroupedListStyle { .init() } }
public extension ListStyle where Self == AutomaticListStyle { static var automatic: AutomaticListStyle { .init() } }

public struct Angle: Hashable, Comparable, Sendable {
    public var radians: Double
    public var degrees: Double {
        get { radians * 180.0 / .pi }
        set { radians = newValue * .pi / 180.0 }
    }

    public static let zero = Angle(radians: 0)

    public init() { self.radians = 0 }
    public init(radians: Double) { self.radians = radians }
    public init(degrees: Double) { self.radians = degrees * .pi / 180.0 }

    public static func radians(_ radians: Double) -> Angle { Angle(radians: radians) }
    public static func degrees(_ degrees: Double) -> Angle { Angle(degrees: degrees) }

    public static func < (lhs: Angle, rhs: Angle) -> Bool { lhs.radians < rhs.radians }
    public static func + (lhs: Angle, rhs: Angle) -> Angle { Angle(radians: lhs.radians + rhs.radians) }
    public static func - (lhs: Angle, rhs: Angle) -> Angle { Angle(radians: lhs.radians - rhs.radians) }
    public static prefix func - (angle: Angle) -> Angle { Angle(radians: -angle.radians) }
    public static func * (lhs: Angle, rhs: Double) -> Angle { Angle(radians: lhs.radians * rhs) }
    public static func / (lhs: Angle, rhs: Double) -> Angle { Angle(radians: lhs.radians / rhs) }
}

// MARK: - SymbolRenderingMode, ScrollGeometry, ContentShapeKinds, TabViewStyle, SensoryFeedback

public struct SymbolRenderingMode: Hashable, Sendable {
    let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let monochrome = SymbolRenderingMode("monochrome")
    public static let multicolor = SymbolRenderingMode("multicolor")
    public static let hierarchical = SymbolRenderingMode("hierarchical")
    public static let palette = SymbolRenderingMode("palette")
}

public struct ScrollGeometry: Equatable, Sendable {
    public var contentOffset: CGPoint
    public var contentSize: CGSize
    public var contentInsets: EdgeInsets
    public var containerSize: CGSize

    public var visibleRect: CGRect {
        CGRect(origin: contentOffset, size: containerSize)
    }

    public var bounds: CGRect {
        CGRect(origin: .zero, size: containerSize)
    }

    public init(
        contentOffset: CGPoint = .zero,
        contentSize: CGSize = .zero,
        contentInsets: EdgeInsets = EdgeInsets(),
        containerSize: CGSize = .zero
    ) {
        self.contentOffset = contentOffset
        self.contentSize = contentSize
        self.contentInsets = contentInsets
        self.containerSize = containerSize
    }
}

public protocol ScrollTargetBehavior {}
public struct PagingScrollTargetBehavior: ScrollTargetBehavior, Sendable { public init() {} }
public struct ViewAlignedScrollTargetBehavior: ScrollTargetBehavior, Sendable {
    public enum LimitBehavior: Sendable { case automatic, always, alwaysByFew, alwaysByOne, never }
    public init(limitBehavior: LimitBehavior = .automatic) {}
}

public extension ScrollTargetBehavior where Self == PagingScrollTargetBehavior {
    static var paging: PagingScrollTargetBehavior { .init() }
}

public extension ScrollTargetBehavior where Self == ViewAlignedScrollTargetBehavior {
    static var viewAligned: ViewAlignedScrollTargetBehavior { .init() }
    static func viewAligned(limitBehavior: ViewAlignedScrollTargetBehavior.LimitBehavior) -> ViewAlignedScrollTargetBehavior {
        .init(limitBehavior: limitBehavior)
    }
}

public struct ContentShapeKinds: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let interaction = ContentShapeKinds(rawValue: 1 << 0)
    public static let dragPreview = ContentShapeKinds(rawValue: 1 << 1)
    public static let contextMenuPreview = ContentShapeKinds(rawValue: 1 << 2)
    public static let hoverEffect = ContentShapeKinds(rawValue: 1 << 3)
    public static let accessibility = ContentShapeKinds(rawValue: 1 << 4)
}

public protocol TextSelectability {}
public struct EnabledTextSelectability: TextSelectability, Sendable { public init() {} }
public struct DisabledTextSelectability: TextSelectability, Sendable { public init() {} }

public extension TextSelectability where Self == EnabledTextSelectability {
    static var enabled: EnabledTextSelectability { .init() }
}
public extension TextSelectability where Self == DisabledTextSelectability {
    static var disabled: DisabledTextSelectability { .init() }
}

public protocol TabViewStyle {}
public struct DefaultTabViewStyle: TabViewStyle, Sendable { public init() {} }
public struct PageTabViewStyle: TabViewStyle, Sendable {
    public struct IndexDisplayMode: Hashable, Sendable {
        let rawValue: String
        private init(_ rawValue: String) { self.rawValue = rawValue }
        public static let automatic = IndexDisplayMode("automatic")
        public static let always = IndexDisplayMode("always")
        public static let never = IndexDisplayMode("never")
    }
    public let indexDisplayMode: IndexDisplayMode
    public init(indexDisplayMode: IndexDisplayMode = .automatic) {
        self.indexDisplayMode = indexDisplayMode
    }
}

public extension TabViewStyle where Self == DefaultTabViewStyle {
    static var automatic: DefaultTabViewStyle { .init() }
}
public extension TabViewStyle where Self == PageTabViewStyle {
    static var page: PageTabViewStyle { .init() }
    static func page(indexDisplayMode: PageTabViewStyle.IndexDisplayMode) -> PageTabViewStyle {
        .init(indexDisplayMode: indexDisplayMode)
    }
}

public struct SensoryFeedback: Equatable, Sendable {
    public enum Weight: Equatable, Sendable { case light, medium, heavy }
    public enum Flexibility: Equatable, Sendable { case rigid, solid, soft }

    let rawValue: String
    private init(_ rawValue: String) { self.rawValue = rawValue }

    public static let success = SensoryFeedback("success")
    public static let warning = SensoryFeedback("warning")
    public static let error = SensoryFeedback("error")
    public static let selection = SensoryFeedback("selection")
    public static let increase = SensoryFeedback("increase")
    public static let decrease = SensoryFeedback("decrease")
    public static let start = SensoryFeedback("start")
    public static let stop = SensoryFeedback("stop")
    public static let alignment = SensoryFeedback("alignment")
    public static let levelChange = SensoryFeedback("levelChange")
    public static let pathComplete = SensoryFeedback("pathComplete")
    public static let impact = SensoryFeedback("impact")

    public static func impact(weight: Weight = .medium, intensity: Double = 1.0) -> SensoryFeedback {
        SensoryFeedback("impact-\(weight)-\(intensity)")
    }

    public static func impact(flexibility: Flexibility, intensity: Double = 1.0) -> SensoryFeedback {
        SensoryFeedback("impact-\(flexibility)-\(intensity)")
    }
}

public enum AccessibilityAdjustmentDirection: Hashable, Sendable {
    case increment
    case decrement
}

// MARK: - AttributedString SwiftUI Attributes

public enum PikiSwiftUIFontAttribute: AttributedStringKey {
    public typealias Value = Font
    public static let name = "SwiftUI.Font"
}

public enum PikiSwiftUIForegroundColorAttribute: AttributedStringKey {
    public typealias Value = Color
    public static let name = "SwiftUI.ForegroundColor"
}

public enum PikiSwiftUIBackgroundColorAttribute: AttributedStringKey {
    public typealias Value = Color
    public static let name = "SwiftUI.BackgroundColor"
}

public enum PikiSwiftUIUnderlineStyleAttribute: AttributedStringKey {
    public typealias Value = Text.LineStyle
    public static let name = "SwiftUI.UnderlineStyle"
}

public extension AttributedString {
    var font: Font? {
        get { self[PikiSwiftUIFontAttribute.self] }
        set { self[PikiSwiftUIFontAttribute.self] = newValue }
    }

    var foregroundColor: Color? {
        get { self[PikiSwiftUIForegroundColorAttribute.self] }
        set { self[PikiSwiftUIForegroundColorAttribute.self] = newValue }
    }

    var backgroundColor: Color? {
        get { self[PikiSwiftUIBackgroundColorAttribute.self] }
        set { self[PikiSwiftUIBackgroundColorAttribute.self] = newValue }
    }

    var underlineStyle: Text.LineStyle? {
        get { self[PikiSwiftUIUnderlineStyleAttribute.self] }
        set { self[PikiSwiftUIUnderlineStyleAttribute.self] = newValue }
    }
}

public extension AttributedSubstring {
    var font: Font? {
        get { self[PikiSwiftUIFontAttribute.self] }
        set { self[PikiSwiftUIFontAttribute.self] = newValue }
    }

    var foregroundColor: Color? {
        get { self[PikiSwiftUIForegroundColorAttribute.self] }
        set { self[PikiSwiftUIForegroundColorAttribute.self] = newValue }
    }

    var backgroundColor: Color? {
        get { self[PikiSwiftUIBackgroundColorAttribute.self] }
        set { self[PikiSwiftUIBackgroundColorAttribute.self] = newValue }
    }

    var underlineStyle: Text.LineStyle? {
        get { self[PikiSwiftUIUnderlineStyleAttribute.self] }
        set { self[PikiSwiftUIUnderlineStyleAttribute.self] = newValue }
    }
}

public extension AttributedString.Runs.Run {
    var font: Font? { self[PikiSwiftUIFontAttribute.self] }
    var foregroundColor: Color? { self[PikiSwiftUIForegroundColorAttribute.self] }
    var backgroundColor: Color? { self[PikiSwiftUIBackgroundColorAttribute.self] }
    var underlineStyle: Text.LineStyle? { self[PikiSwiftUIUnderlineStyleAttribute.self] }
}
