@_exported import Foundation
import PikiProtocol

#if !canImport(Darwin)
public typealias CFString = NSString
public typealias CFDictionary = NSDictionary
public typealias CFTypeRef = AnyObject
public typealias CFData = NSData
public typealias CFMutableData = NSMutableData
public typealias CFURL = NSURL
public typealias CFError = NSError
public typealias CFIndex = Int

public func CFErrorGetCode(_ err: CFError) -> CFIndex {
    err.code
}

public final class CGFont: @unchecked Sendable {
    public let fullName: String?
    public init(fullName: String? = nil) {
        self.fullName = fullName
    }
}

public extension CGPoint {
    func applying(_ t: CGAffineTransform) -> CGPoint {
        CGPoint(
            x: t.a * x + t.c * y + t.tx,
            y: t.b * x + t.d * y + t.ty
        )
    }
}

public struct CGVector: Hashable, Codable, Sendable {
    public var dx: CGFloat
    public var dy: CGFloat

    public static let zero = CGVector(dx: 0, dy: 0)

    public init() {
        self.dx = 0
        self.dy = 0
    }

    public init(dx: CGFloat, dy: CGFloat) {
        self.dx = dx
        self.dy = dy
    }

    public init(dx: Int, dy: Int) {
        self.dx = CGFloat(dx)
        self.dy = CGFloat(dy)
    }
}

public extension CGSize {
    func applying(_ t: CGAffineTransform) -> CGSize {
        CGSize(
            width: t.a * width + t.c * height,
            height: t.b * width + t.d * height
        )
    }
}

public extension CGRect {
    func applying(_ t: CGAffineTransform) -> CGRect {
        guard !isNull else { return .null }
        let p1 = CGPoint(x: minX, y: minY).applying(t)
        let p2 = CGPoint(x: maxX, y: minY).applying(t)
        let p3 = CGPoint(x: minX, y: maxY).applying(t)
        let p4 = CGPoint(x: maxX, y: maxY).applying(t)
        let xs = [p1.x, p2.x, p3.x, p4.x]
        let ys = [p1.y, p2.y, p3.y, p4.y]
        let x0 = xs.min() ?? 0
        let y0 = ys.min() ?? 0
        let x1 = xs.max() ?? 0
        let y1 = ys.max() ?? 0
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
}

public struct CGAffineTransform: Hashable, Codable, Sendable {
    public var a: CGFloat
    public var b: CGFloat
    public var c: CGFloat
    public var d: CGFloat
    public var tx: CGFloat
    public var ty: CGFloat

    public static let identity = CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    public init() {
        self = .identity
    }

    public init(a: CGFloat, b: CGFloat, c: CGFloat, d: CGFloat, tx: CGFloat, ty: CGFloat) {
        self.a = a
        self.b = b
        self.c = c
        self.d = d
        self.tx = tx
        self.ty = ty
    }

    public init(translationX tx: CGFloat, y ty: CGFloat) {
        self.init(a: 1, b: 0, c: 0, d: 1, tx: tx, ty: ty)
    }

    public init(scaleX sx: CGFloat, y sy: CGFloat) {
        self.init(a: sx, b: 0, c: 0, d: sy, tx: 0, ty: 0)
    }

    public init(rotationAngle angle: CGFloat) {
        let cs = cos(angle)
        let sn = sin(angle)
        self.init(a: cs, b: sn, c: -sn, d: cs, tx: 0, ty: 0)
    }

    public var isIdentity: Bool { self == .identity }

    public func translatedBy(x tx: CGFloat, y ty: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: tx, y: ty).concatenating(self)
    }

    public func scaledBy(x sx: CGFloat, y sy: CGFloat) -> CGAffineTransform {
        CGAffineTransform(scaleX: sx, y: sy).concatenating(self)
    }

    public func rotated(by angle: CGFloat) -> CGAffineTransform {
        CGAffineTransform(rotationAngle: angle).concatenating(self)
    }

    public func concatenating(_ t2: CGAffineTransform) -> CGAffineTransform {
        CGAffineTransform(
            a: a * t2.a + b * t2.c,
            b: a * t2.b + b * t2.d,
            c: c * t2.a + d * t2.c,
            d: c * t2.b + d * t2.d,
            tx: tx * t2.a + ty * t2.c + t2.tx,
            ty: tx * t2.b + ty * t2.d + t2.ty
        )
    }

    public func inverted() -> CGAffineTransform {
        let det = a * d - b * c
        guard det != 0 else { return self }
        return CGAffineTransform(
            a: d / det,
            b: -b / det,
            c: -c / det,
            d: a / det,
            tx: (c * ty - d * tx) / det,
            ty: (b * tx - a * ty) / det
        )
    }
}

public enum CGImageAlphaInfo: UInt32, Sendable {
    case none = 0
    case premultipliedLast = 1
    case premultipliedFirst = 2
    case last = 3
    case first = 4
    case noneSkipLast = 5
    case noneSkipFirst = 6
    case alphaOnly = 7
}

public struct CGBitmapInfo: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let alphaInfoMask = CGBitmapInfo(rawValue: 0x1F)
    public static let floatComponents = CGBitmapInfo(rawValue: 1 << 8)
    public static let byteOrderMask = CGBitmapInfo(rawValue: 0x7000)
    public static let byteOrderDefault = CGBitmapInfo(rawValue: 0 << 12)
    public static let byteOrder16Little = CGBitmapInfo(rawValue: 1 << 12)
    public static let byteOrder32Little = CGBitmapInfo(rawValue: 2 << 12)
    public static let byteOrder16Big = CGBitmapInfo(rawValue: 3 << 12)
    public static let byteOrder32Big = CGBitmapInfo(rawValue: 4 << 12)
}

public enum CGInterpolationQuality: Int32, Sendable {
    case `default` = 0
    case none = 1
    case low = 2
    case medium = 4
    case high = 3
}

public enum CGBlendMode: Int32, Sendable {
    case normal = 0
    case multiply = 1
    case screen = 2
    case overlay = 3
    case copy = 17
    case sourceIn = 18
    case sourceOut = 19
    case destinationIn = 22
    case destinationOut = 23
    case clear = 16
}

public enum CGLineCap: Int32, Sendable {
    case butt = 0
    case round = 1
    case square = 2
}

public enum CGColorRenderingIntent: Int32, Sendable, Hashable {
    case defaultIntent = 0
    case absoluteColorimetric = 1
    case relativeColorimetric = 2
    case perceptual = 3
    case saturation = 4
}

public enum CGLineJoin: Int32, Sendable {
    case miter = 0
    case round = 1
    case bevel = 2
}

public class CGPath: @unchecked Sendable {
    internal enum Segment: Sendable {
        case move(CGPoint)
        case line(CGPoint)
        case roundedRect(CGRect, CGFloat, CGFloat)
        case close
    }

    internal var segments: [Segment] = []

    public init() {}

    public convenience init(rect: CGRect, transform: UnsafePointer<CGAffineTransform>?) {
        self.init()
        let r = transform.map { rect.applying($0.pointee) } ?? rect
        segments.append(.roundedRect(r, 0, 0))
    }

    public convenience init(
        roundedRect rect: CGRect,
        cornerWidth: CGFloat,
        cornerHeight: CGFloat,
        transform: UnsafePointer<CGAffineTransform>?
    ) {
        self.init()
        let r = transform.map { rect.applying($0.pointee) } ?? rect
        segments.append(.roundedRect(r, cornerWidth, cornerHeight))
    }

    public var isEmpty: Bool { segments.isEmpty }

    public var boundingBoxOfPath: CGRect {
        guard !segments.isEmpty else { return .null }
        var minX = CGFloat.infinity
        var minY = CGFloat.infinity
        var maxX = -CGFloat.infinity
        var maxY = -CGFloat.infinity
        var any = false

        func include(_ p: CGPoint) {
            minX = min(minX, p.x)
            minY = min(minY, p.y)
            maxX = max(maxX, p.x)
            maxY = max(maxY, p.y)
            any = true
        }

        for seg in segments {
            switch seg {
            case .move(let p), .line(let p):
                include(p)
            case .roundedRect(let r, _, _):
                let s = r.standardized
                include(CGPoint(x: s.minX, y: s.minY))
                include(CGPoint(x: s.maxX, y: s.maxY))
            case .close:
                break
            }
        }
        return any ? CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY) : .null
    }

    public var boundingBox: CGRect { boundingBoxOfPath }

    public func copy() -> CGPath? {
        let c = CGPath()
        c.segments = segments
        return c
    }
}

public final class CGMutablePath: CGPath, @unchecked Sendable {
    public override init() {
        super.init()
    }

    public func move(to point: CGPoint, transform: CGAffineTransform = .identity) {
        let p = transform.isIdentity ? point : point.applying(transform)
        segments.append(.move(p))
    }

    public func addLine(to point: CGPoint, transform: CGAffineTransform = .identity) {
        let p = transform.isIdentity ? point : point.applying(transform)
        segments.append(.line(p))
    }

    public func addLines(between points: [CGPoint], transform: CGAffineTransform = .identity) {
        guard let first = points.first else { return }
        move(to: first, transform: transform)
        for pt in points.dropFirst() {
            addLine(to: pt, transform: transform)
        }
    }

    public func addRect(_ rect: CGRect, transform: CGAffineTransform = .identity) {
        let r = transform.isIdentity ? rect : rect.applying(transform)
        segments.append(.roundedRect(r, 0, 0))
    }

    public func addRoundedRect(
        in rect: CGRect,
        cornerWidth: CGFloat,
        cornerHeight: CGFloat,
        transform: CGAffineTransform = .identity
    ) {
        let r = transform.isIdentity ? rect : rect.applying(transform)
        segments.append(.roundedRect(r, cornerWidth, cornerHeight))
    }

    public func closeSubpath() {
        segments.append(.close)
    }
}

public final class CGColorSpace: @unchecked Sendable, Equatable {
    public static let sRGB = "kCGColorSpaceSRGB"
    public static let displayP3 = "kCGColorSpaceDisplayP3"
    public static let genericGrayGamma2_2 = "kCGColorSpaceGenericGrayGamma2_2"
    public static let linearSRGB = "kCGColorSpaceLinearSRGB"

    public let name: String
    public let numberOfComponents: Int

    public init?(name: String) {
        self.name = name
        self.numberOfComponents = name.lowercased().contains("gray") ? 1 : 3
    }

    public static func createDeviceRGB() -> CGColorSpace {
        CGColorSpace(name: sRGB)!
    }

    public static func createDeviceGray() -> CGColorSpace {
        CGColorSpace(name: genericGrayGamma2_2)!
    }

    public static func == (lhs: CGColorSpace, rhs: CGColorSpace) -> Bool {
        lhs.name == rhs.name
    }
}

public func CGColorSpaceCreateDeviceRGB() -> CGColorSpace {
    CGColorSpace.createDeviceRGB()
}

public func CGColorSpaceCreateDeviceGray() -> CGColorSpace {
    CGColorSpace.createDeviceGray()
}

public final class CGColor: @unchecked Sendable, Equatable {
    public let colorSpace: CGColorSpace
    public let components: [CGFloat]?
    public var alpha: CGFloat { components?.last ?? 1.0 }
    public var numberOfComponents: Int { components?.count ?? 0 }

    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.colorSpace = .createDeviceRGB()
        self.components = [red, green, blue, alpha]
    }

    public convenience init(srgbRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        self.init(red: red, green: green, blue: blue, alpha: alpha)
    }

    public init(gray: CGFloat, alpha: CGFloat) {
        self.colorSpace = .createDeviceGray()
        self.components = [gray, alpha]
    }

    public init?(colorSpace: CGColorSpace, components: [CGFloat]) {
        self.colorSpace = colorSpace
        self.components = components
    }

    public func copy(alpha: CGFloat) -> CGColor? {
        var comps = components ?? [0, 0, 0, 1]
        if !comps.isEmpty { comps[comps.count - 1] = alpha }
        return CGColor(colorSpace: colorSpace, components: comps)
    }

    public static func == (lhs: CGColor, rhs: CGColor) -> Bool {
        lhs.colorSpace == rhs.colorSpace && lhs.components == rhs.components
    }
}

public final class CGDataProvider: @unchecked Sendable {
    public let data: CFData?

    public init?(data: CFData) {
        self.data = data
    }

    public init(data: Data) {
        self.data = data as NSData
    }
}

public final class CGImage: @unchecked Sendable, Equatable, Hashable {
    public static func == (lhs: CGImage, rhs: CGImage) -> Bool {
        lhs === rhs
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }

    public let width: Int
    public let height: Int
    public let bitsPerComponent: Int
    public let bitsPerPixel: Int
    public let bytesPerRow: Int
    public let colorSpace: CGColorSpace?
    public let bitmapInfo: CGBitmapInfo
    public let alphaInfo: CGImageAlphaInfo
    public let pixelData: Data
    public var dataProvider: CGDataProvider? {
        CGDataProvider(data: pixelData)
    }

    public init(
        width: Int,
        height: Int,
        bitsPerComponent: Int = 8,
        bitsPerPixel: Int = 32,
        bytesPerRow: Int? = nil,
        colorSpace: CGColorSpace? = .createDeviceRGB(),
        bitmapInfo: CGBitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        pixelData: Data? = nil
    ) {
        let safeW = max(0, width)
        let safeH = max(0, height)
        let bpr = bytesPerRow ?? (safeW * (bitsPerPixel / 8))
        self.width = safeW
        self.height = safeH
        self.bitsPerComponent = bitsPerComponent
        self.bitsPerPixel = bitsPerPixel
        self.bytesPerRow = bpr
        self.colorSpace = colorSpace
        self.bitmapInfo = bitmapInfo
        self.alphaInfo = CGImageAlphaInfo(rawValue: bitmapInfo.rawValue & CGBitmapInfo.alphaInfoMask.rawValue) ?? .premultipliedLast
        self.pixelData = pixelData ?? Data(count: bpr * safeH)
    }

    public convenience init?(
        width: Int,
        height: Int,
        bitsPerComponent: Int,
        bitsPerPixel: Int,
        bytesPerRow: Int,
        space: CGColorSpace,
        bitmapInfo: CGBitmapInfo,
        provider: CGDataProvider,
        decode: UnsafePointer<CGFloat>?,
        shouldInterpolate: Bool,
        intent: CGColorRenderingIntent
    ) {
        _ = (decode, shouldInterpolate, intent)
        guard width > 0, height > 0 else { return nil }
        let rawData: Data? = provider.data.map { Data(referencing: $0) }
        self.init(
            width: width,
            height: height,
            bitsPerComponent: bitsPerComponent,
            bitsPerPixel: bitsPerPixel,
            bytesPerRow: bytesPerRow,
            colorSpace: space,
            bitmapInfo: bitmapInfo,
            pixelData: rawData
        )
    }

    public func cropping(to rect: CGRect) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let cropped = rect.integral.intersection(bounds)
        guard !cropped.isNull, !cropped.isEmpty else { return nil }
        let cw = Int(cropped.width)
        let ch = Int(cropped.height)
        let sx = Int(cropped.minX)
        let sy = Int(cropped.minY)
        let bpp = max(1, bitsPerPixel / 8)
        let newBpr = cw * bpp
        var out = Data(count: newBpr * ch)
        if !pixelData.isEmpty && bytesPerRow >= (sx + cw) * bpp && pixelData.count >= (sy + ch) * bytesPerRow {
            pixelData.withUnsafeBytes { src in
                out.withUnsafeMutableBytes { dst in
                    guard let srcBase = src.baseAddress, let dstBase = dst.baseAddress else { return }
                    for row in 0..<ch {
                        let srcOffset = (sy + row) * bytesPerRow + sx * bpp
                        let dstOffset = row * newBpr
                        memcpy(dstBase + dstOffset, srcBase + srcOffset, newBpr)
                    }
                }
            }
        }
        return CGImage(
            width: cw,
            height: ch,
            bitsPerComponent: bitsPerComponent,
            bitsPerPixel: bitsPerPixel,
            bytesPerRow: newBpr,
            colorSpace: colorSpace,
            bitmapInfo: bitmapInfo,
            pixelData: out
        )
    }
}

public final class CGContext: @unchecked Sendable {
    public let width: Int
    public let height: Int
    public let bitsPerComponent: Int
    public let bytesPerRow: Int
    public let colorSpace: CGColorSpace?
    public let bitmapInfo: CGBitmapInfo
    public var interpolationQuality: CGInterpolationQuality = .default
    public private(set) var ctm: CGAffineTransform = .identity
    public var data: UnsafeMutableRawPointer? {
        bufferPtr
    }

    private let bufferPtr: UnsafeMutableRawPointer
    private let ownsBuffer: Bool
    private let bufferByteCount: Int
    private let bytesPerPixel: Int
    private var fillColor: (r: UInt8, g: UInt8, b: UInt8, a: UInt8) = (0, 0, 0, 255)
    private var strokeColor: (r: UInt8, g: UInt8, b: UInt8, a: UInt8) = (0, 0, 0, 255)
    private var lineWidth: CGFloat = 1.0
    private var lineCap: CGLineCap = .butt
    private var lineJoin: CGLineJoin = .miter
    private var alpha: CGFloat = 1.0
    private var blendMode: CGBlendMode = .normal
    private var currentPath: [CGPath.Segment] = []
    private var clipMask: (rect: CGRect, image: CGImage, ctm: CGAffineTransform)?

    private struct GState {
        var ctm: CGAffineTransform
        var alpha: CGFloat
        var blendMode: CGBlendMode
        var fillColor: (r: UInt8, g: UInt8, b: UInt8, a: UInt8)
        var strokeColor: (r: UInt8, g: UInt8, b: UInt8, a: UInt8)
        var lineWidth: CGFloat
        var lineCap: CGLineCap
        var lineJoin: CGLineJoin
        var clipMask: (rect: CGRect, image: CGImage, ctm: CGAffineTransform)?
    }
    private var stateStack: [GState] = []

    public init?(
        data: UnsafeMutableRawPointer?,
        width: Int,
        height: Int,
        bitsPerComponent: Int,
        bytesPerRow: Int,
        space: CGColorSpace,
        bitmapInfo: UInt32
    ) {
        guard width > 0, height > 0, bitsPerComponent > 0 else { return nil }
        let alphaInfoRaw = bitmapInfo & CGBitmapInfo.alphaInfoMask.rawValue
        let hasAlpha = alphaInfoRaw != CGImageAlphaInfo.none.rawValue
        let components = space.numberOfComponents + (hasAlpha ? 1 : 0)
        let bpp = max(1, components * (bitsPerComponent / 8))
        let computedBpr = bytesPerRow > 0 ? bytesPerRow : width * bpp
        let totalBytes = computedBpr * height
        guard totalBytes > 0 else { return nil }
        self.width = width
        self.height = height
        self.bitsPerComponent = bitsPerComponent
        self.bytesPerRow = computedBpr
        self.bytesPerPixel = bpp
        self.colorSpace = space
        self.bitmapInfo = CGBitmapInfo(rawValue: bitmapInfo)
        self.bufferByteCount = totalBytes
        if let data {
            self.bufferPtr = data
            self.ownsBuffer = false
        } else {
            let alloc = UnsafeMutableRawPointer.allocate(byteCount: totalBytes, alignment: 8)
            memset(alloc, 0, totalBytes)
            self.bufferPtr = alloc
            self.ownsBuffer = true
        }
    }

    deinit {
        if ownsBuffer {
            bufferPtr.deallocate()
        }
    }

    public func saveGState() {
        stateStack.append(GState(
            ctm: ctm,
            alpha: alpha,
            blendMode: blendMode,
            fillColor: fillColor,
            strokeColor: strokeColor,
            lineWidth: lineWidth,
            lineCap: lineCap,
            lineJoin: lineJoin,
            clipMask: clipMask
        ))
    }

    public func restoreGState() {
        guard let prev = stateStack.popLast() else { return }
        ctm = prev.ctm
        alpha = prev.alpha
        blendMode = prev.blendMode
        fillColor = prev.fillColor
        strokeColor = prev.strokeColor
        lineWidth = prev.lineWidth
        lineCap = prev.lineCap
        lineJoin = prev.lineJoin
        clipMask = prev.clipMask
    }

    public func translateBy(x tx: CGFloat, y ty: CGFloat) {
        ctm = ctm.translatedBy(x: tx, y: ty)
    }

    public func scaleBy(x sx: CGFloat, y sy: CGFloat) {
        ctm = ctm.scaledBy(x: sx, y: sy)
    }

    public func rotate(by angle: CGFloat) {
        ctm = ctm.rotated(by: angle)
    }

    public func concatenate(_ transform: CGAffineTransform) {
        ctm = transform.concatenating(ctm)
    }

    public func setAlpha(_ alpha: CGFloat) {
        self.alpha = max(0, min(1, alpha))
    }

    public func setBlendMode(_ mode: CGBlendMode) {
        self.blendMode = mode
    }

    public func setLineWidth(_ width: CGFloat) {
        self.lineWidth = width
    }

    public func setLineCap(_ cap: CGLineCap) {
        self.lineCap = cap
    }

    public func setLineJoin(_ join: CGLineJoin) {
        self.lineJoin = join
    }

    public func setFillColor(gray: CGFloat, alpha: CGFloat) {
        setFillColor(red: gray, green: gray, blue: gray, alpha: alpha)
    }

    public func setStrokeColor(gray: CGFloat, alpha: CGFloat) {
        setStrokeColor(red: gray, green: gray, blue: gray, alpha: alpha)
    }

    public func addPath(_ path: CGPath) {
        currentPath.append(contentsOf: path.segments)
    }

    public func beginPath() {
        currentPath.removeAll(keepingCapacity: true)
    }

    public func move(to point: CGPoint) {
        currentPath.append(.move(point))
    }

    public func addLine(to point: CGPoint) {
        currentPath.append(.line(point))
    }

    public func closePath() {
        currentPath.append(.close)
    }

    public func setFillColor(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        fillColor = (
            UInt8(max(0, min(255, (red * 255).rounded()))),
            UInt8(max(0, min(255, (green * 255).rounded()))),
            UInt8(max(0, min(255, (blue * 255).rounded()))),
            UInt8(max(0, min(255, (alpha * 255).rounded())))
        )
    }

    public func setFillColor(_ color: CGColor) {
        let comps = color.components ?? []
        if comps.count >= 4 {
            setFillColor(red: comps[0], green: comps[1], blue: comps[2], alpha: comps[3])
        } else if comps.count == 2 {
            setFillColor(red: comps[0], green: comps[0], blue: comps[0], alpha: comps[1])
        }
    }

    public func setStrokeColor(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
        strokeColor = (
            UInt8(max(0, min(255, (red * 255).rounded()))),
            UInt8(max(0, min(255, (green * 255).rounded()))),
            UInt8(max(0, min(255, (blue * 255).rounded()))),
            UInt8(max(0, min(255, (alpha * 255).rounded())))
        )
    }

    public func setStrokeColor(_ color: CGColor) {
        let comps = color.components ?? []
        if comps.count >= 4 {
            setStrokeColor(red: comps[0], green: comps[1], blue: comps[2], alpha: comps[3])
        } else if comps.count == 2 {
            setStrokeColor(red: comps[0], green: comps[0], blue: comps[0], alpha: comps[1])
        }
    }

    @inline(__always)
    private static func compositePixel(
        dst: UnsafeMutablePointer<UInt8>,
        sr: UInt8, sg: UInt8, sb: UInt8, sa: UInt8,
        mode: CGBlendMode
    ) {
        switch mode {
        case .clear:
            dst[0] = 0
            dst[1] = 0
            dst[2] = 0
            dst[3] = 0
        case .copy:
            dst[0] = sr
            dst[1] = sg
            dst[2] = sb
            dst[3] = sa
        default:
            if sa == 255 {
                dst[0] = sr
                dst[1] = sg
                dst[2] = sb
                dst[3] = 255
            } else if sa == 0 {
                return
            } else {
                let invA = 255 - Int(sa)
                let r = Int(sr) + (Int(dst[0]) * invA + 127) / 255
                let g = Int(sg) + (Int(dst[1]) * invA + 127) / 255
                let b = Int(sb) + (Int(dst[2]) * invA + 127) / 255
                let a = Int(sa) + (Int(dst[3]) * invA + 127) / 255
                dst[0] = UInt8(min(255, r))
                dst[1] = UInt8(min(255, g))
                dst[2] = UInt8(min(255, b))
                dst[3] = UInt8(min(255, a))
            }
        }
    }

    public func fill(_ rect: CGRect) {
        guard !rect.isNull, !rect.isEmpty else { return }
        let stdRect = rect.standardized
        let effA = (Double(fillColor.a) / 255.0) * Double(alpha)
        let sa = UInt8(max(0, min(255, (effA * 255.0).rounded())))
        let sr = UInt8(max(0, min(255, (Double(fillColor.r) * effA).rounded())))
        let sg = UInt8(max(0, min(255, (Double(fillColor.g) * effA).rounded())))
        let sb = UInt8(max(0, min(255, (Double(fillColor.b) * effA).rounded())))

        let base = bufferPtr.assumingMemoryBound(to: UInt8.self)
        let bpr = bytesPerRow
        let h = height
        let w = width
        let mode = blendMode

        // Fast path for axis-aligned CTM (no rotation/shear)
        if abs(ctm.b) < 1e-9 && abs(ctm.c) < 1e-9 {
            let devRect = stdRect.applying(ctm)
            let col0 = max(0, Int(floor(Double(devRect.minX) + 0.5)))
            let col1 = min(w, Int(floor(Double(devRect.maxX) + 0.5)))
            let row0 = max(0, Int(floor(Double(h) - Double(devRect.maxY) + 0.5)))
            let row1 = min(h, Int(floor(Double(h) - Double(devRect.minY) + 0.5)))
            guard col0 < col1, row0 < row1 else { return }

            // Fast path for 1-byte grayscale contexts
            if bytesPerPixel == 1 {
                for memRow in row0..<row1 {
                    let rowStart = base + memRow * bpr + col0
                    let count = col1 - col0
                    if mode == .clear {
                        memset(rowStart, 0, count)
                    } else if sa == 255 || mode == .copy {
                        memset(rowStart, Int32(fillColor.r), count)
                    } else if sa > 0 {
                        let aF = Double(sa) / 255.0
                        for i in 0..<count {
                            let blended = Double(fillColor.r) * aF + Double(rowStart[i]) * (1.0 - aF)
                            rowStart[i] = UInt8(max(0, min(255, blended.rounded())))
                        }
                    }
                }
                return
            }

            if mode == .clear {
                let countBytes = (col1 - col0) * 4
                for memRow in row0..<row1 {
                    memset(base + memRow * bpr + col0 * 4, 0, countBytes)
                }
                return
            }

            if sa == 255 || mode == .copy {
                // Pack 4 RGBA bytes into UInt32 in native byte order
                var packed: UInt32 = 0
                withUnsafeMutableBytes(of: &packed) { ptr in
                    ptr[0] = sr
                    ptr[1] = sg
                    ptr[2] = sb
                    ptr[3] = sa
                }
                for memRow in row0..<row1 {
                    let rowStart = base + memRow * bpr + col0 * 4
                    let count = col1 - col0
                    if (Int(bitPattern: rowStart) & 3) == 0 {
                        let ptr32 = UnsafeMutableRawPointer(rowStart).assumingMemoryBound(to: UInt32.self)
                        for i in 0..<count {
                            ptr32[i] = packed
                        }
                    } else {
                        for i in 0..<count {
                            let p = rowStart + i * 4
                            p[0] = sr; p[1] = sg; p[2] = sb; p[3] = sa
                        }
                    }
                }
                return
            }

            if sa == 0 { return }

            for memRow in row0..<row1 {
                let rowBase = base + memRow * bpr
                for col in col0..<col1 {
                    Self.compositePixel(dst: rowBase + col * 4, sr: sr, sg: sg, sb: sb, sa: sa, mode: mode)
                }
            }
            return
        }

        // General affine transform path
        let det = ctm.a * ctm.d - ctm.b * ctm.c
        guard abs(det) > 1e-12 else { return }
        let inv = ctm.inverted()
        let p1 = CGPoint(x: stdRect.minX, y: stdRect.minY).applying(ctm)
        let p2 = CGPoint(x: stdRect.maxX, y: stdRect.minY).applying(ctm)
        let p3 = CGPoint(x: stdRect.minX, y: stdRect.maxY).applying(ctm)
        let p4 = CGPoint(x: stdRect.maxX, y: stdRect.maxY).applying(ctm)
        let minDevX = min(min(p1.x, p2.x), min(p3.x, p4.x))
        let maxDevX = max(max(p1.x, p2.x), max(p3.x, p4.x))
        let minDevY = min(min(p1.y, p2.y), min(p3.y, p4.y))
        let maxDevY = max(max(p1.y, p2.y), max(p3.y, p4.y))

        let col0 = max(0, Int(floor(Double(minDevX))))
        let col1 = min(w, Int(ceil(Double(maxDevX))))
        let row0 = max(0, Int(floor(Double(h) - Double(maxDevY))))
        let row1 = min(h, Int(ceil(Double(h) - Double(minDevY))))
        guard col0 < col1, row0 < row1 else { return }

        let minX = Double(stdRect.minX) - 1e-6
        let maxX = Double(stdRect.maxX) + 1e-6
        let minY = Double(stdRect.minY) - 1e-6
        let maxY = Double(stdRect.maxY) + 1e-6

        for memRow in row0..<row1 {
            let devY = Double(h) - (Double(memRow) + 0.5)
            let rowBase = base + memRow * bpr
            for col in col0..<col1 {
                let devX = Double(col) + 0.5
                let ux = Double(inv.a) * devX + Double(inv.c) * devY + Double(inv.tx)
                let uy = Double(inv.b) * devX + Double(inv.d) * devY + Double(inv.ty)
                if ux >= minX && ux < maxX && uy >= minY && uy < maxY {
                    Self.compositePixel(dst: rowBase + col * 4, sr: sr, sg: sg, sb: sb, sa: sa, mode: mode)
                }
            }
        }
    }

    public func clear(_ rect: CGRect) {
        let prevMode = blendMode
        blendMode = .clear
        fill(rect)
        blendMode = prevMode
    }

    public func stroke(_ rect: CGRect) {}
    public func clip(to rect: CGRect) {}

    public func clip(to rect: CGRect, mask: CGImage) {
        clipMask = (rect: rect.standardized, image: mask, ctm: ctm)
    }

    public func fillPath() {
        let segs = currentPath
        currentPath.removeAll(keepingCapacity: true)
        for seg in segs {
            if case .roundedRect(let rect, let cw, let ch) = seg {
                if cw <= 0.5 && ch <= 0.5 {
                    fill(rect)
                } else {
                    fillRoundedRect(rect, cornerWidth: cw, cornerHeight: ch)
                }
            }
        }
    }

    private func fillRoundedRect(_ rect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat) {
        guard !rect.isNull, !rect.isEmpty else { return }
        let stdRect = rect.standardized
        let effA = (Double(fillColor.a) / 255.0) * Double(alpha)
        guard effA > 0 else { return }
        let det = ctm.a * ctm.d - ctm.b * ctm.c
        guard abs(det) > 1e-12 else { return }
        let inv = ctm.inverted()
        let p1 = CGPoint(x: stdRect.minX, y: stdRect.minY).applying(ctm)
        let p2 = CGPoint(x: stdRect.maxX, y: stdRect.minY).applying(ctm)
        let p3 = CGPoint(x: stdRect.minX, y: stdRect.maxY).applying(ctm)
        let p4 = CGPoint(x: stdRect.maxX, y: stdRect.maxY).applying(ctm)
        let col0 = max(0, Int(floor(Double(min(min(p1.x, p2.x), min(p3.x, p4.x))))))
        let col1 = min(width, Int(ceil(Double(max(max(p1.x, p2.x), max(p3.x, p4.x))))))
        let row0 = max(0, Int(floor(Double(height) - Double(max(max(p1.y, p2.y), max(p3.y, p4.y))))))
        let row1 = min(height, Int(ceil(Double(height) - Double(min(min(p1.y, p2.y), min(p3.y, p4.y))))))
        guard col0 < col1, row0 < row1 else { return }

        let halfW = Double(stdRect.width) * 0.5
        let halfH = Double(stdRect.height) * 0.5
        let cx = Double(stdRect.midX)
        let cy = Double(stdRect.midY)
        let cr = min(Double(min(cornerWidth, cornerHeight)), min(halfW, halfH))
        let base = bufferPtr.assumingMemoryBound(to: UInt8.self)

        for memRow in row0..<row1 {
            let devY = Double(height) - (Double(memRow) + 0.5)
            let rowBase = base + memRow * bytesPerRow
            for col in col0..<col1 {
                let devX = Double(col) + 0.5
                let ux = Double(inv.a) * devX + Double(inv.c) * devY + Double(inv.tx)
                let uy = Double(inv.b) * devX + Double(inv.d) * devY + Double(inv.ty)
                let qx = abs(ux - cx) - (halfW - cr)
                let qy = abs(uy - cy) - (halfH - cr)
                let dist = hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - cr
                let cov = max(0.0, min(1.0, 0.5 - dist))
                if cov <= 0.001 { continue }
                let a = effA * cov
                if bytesPerPixel == 1 {
                    let p = rowBase + col
                    let blended = Double(fillColor.r) * a + Double(p[0]) * (1.0 - a)
                    p[0] = UInt8(max(0, min(255, blended.rounded())))
                } else if bytesPerPixel == 4 {
                    let sa = UInt8(max(0, min(255, (a * 255.0).rounded())))
                    let sr = UInt8(max(0, min(255, (Double(fillColor.r) * a).rounded())))
                    let sg = UInt8(max(0, min(255, (Double(fillColor.g) * a).rounded())))
                    let sb = UInt8(max(0, min(255, (Double(fillColor.b) * a).rounded())))
                    Self.compositePixel(dst: rowBase + col * 4, sr: sr, sg: sg, sb: sb, sa: sa, mode: blendMode)
                }
            }
        }
    }

    public func strokePath() {
        let segs = currentPath
        currentPath.removeAll(keepingCapacity: true)
        guard !segs.isEmpty else { return }
        let effA = (Double(strokeColor.a) / 255.0) * Double(alpha)
        guard effA > 0, lineWidth > 0 else { return }

        // Transform line segments to memory-pixel coordinates (col, memRow)
        var lines: [(CGPoint, CGPoint)] = []
        var cur: CGPoint?
        var subpathStart: CGPoint?

        func toMem(_ pt: CGPoint) -> CGPoint {
            let dev = pt.applying(ctm)
            return CGPoint(x: dev.x, y: CGFloat(height) - dev.y)
        }

        for seg in segs {
            switch seg {
            case .move(let p):
                let mp = toMem(p)
                cur = mp
                subpathStart = mp
            case .line(let p):
                let mp = toMem(p)
                if let c = cur {
                    lines.append((c, mp))
                }
                cur = mp
            case .close:
                if let c = cur, let s = subpathStart {
                    lines.append((c, s))
                    cur = s
                }
            case .roundedRect:
                break
            }
        }
        guard !lines.isEmpty else { return }

        // Scale lineWidth by approximate CTM scale
        let scaleX = hypot(Double(ctm.a), Double(ctm.b))
        let scaleY = hypot(Double(ctm.c), Double(ctm.d))
        let scale = max(1e-6, (scaleX + scaleY) * 0.5)
        let halfW = Double(lineWidth) * scale * 0.5

        var minX = Double.infinity
        var minY = Double.infinity
        var maxX = -Double.infinity
        var maxY = -Double.infinity
        for (a, b) in lines {
            minX = min(minX, Double(min(a.x, b.x)))
            maxX = max(maxX, Double(max(a.x, b.x)))
            minY = min(minY, Double(min(a.y, b.y)))
            maxY = max(maxY, Double(max(a.y, b.y)))
        }
        let pad = halfW + 1.5
        let col0 = max(0, Int(floor(minX - pad)))
        let col1 = min(width, Int(ceil(maxX + pad)))
        let row0 = max(0, Int(floor(minY - pad)))
        let row1 = min(height, Int(ceil(maxY + pad)))
        guard col0 < col1, row0 < row1 else { return }

        let base = bufferPtr.assumingMemoryBound(to: UInt8.self)
        for memRow in row0..<row1 {
            let py = Double(memRow) + 0.5
            let rowBase = base + memRow * bytesPerRow
            for col in col0..<col1 {
                let px = Double(col) + 0.5
                var minDist = Double.infinity
                for (a, b) in lines {
                    let ax = Double(a.x), ay = Double(a.y)
                    let dx = Double(b.x) - ax, dy = Double(b.y) - ay
                    let lenSq = dx * dx + dy * dy
                    let t: Double
                    if lenSq > 1e-12 {
                        t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / lenSq))
                    } else {
                        t = 0.0
                    }
                    let d = hypot(px - (ax + t * dx), py - (ay + t * dy))
                    if d < minDist { minDist = d }
                }
                let cov = max(0.0, min(1.0, halfW + 0.5 - minDist))
                if cov <= 0.001 { continue }
                let a = effA * cov
                if bytesPerPixel == 1 {
                    let p = rowBase + col
                    let blended = Double(strokeColor.r) * a + Double(p[0]) * (1.0 - a)
                    p[0] = UInt8(max(0, min(255, blended.rounded())))
                } else if bytesPerPixel == 4 {
                    let sa = UInt8(max(0, min(255, (a * 255.0).rounded())))
                    let sr = UInt8(max(0, min(255, (Double(strokeColor.r) * a).rounded())))
                    let sg = UInt8(max(0, min(255, (Double(strokeColor.g) * a).rounded())))
                    let sb = UInt8(max(0, min(255, (Double(strokeColor.b) * a).rounded())))
                    Self.compositePixel(dst: rowBase + col * 4, sr: sr, sg: sg, sb: sb, sa: sa, mode: blendMode)
                }
            }
        }
    }

    public func draw(_ image: CGImage, in rect: CGRect, byTiling: Bool = false) {
        let srcW = image.width
        let srcH = image.height
        guard srcW > 0, srcH > 0, !rect.isNull, !rect.isEmpty else { return }
        let stdRect = rect.standardized
        let rw = Double(stdRect.width)
        let rh = Double(stdRect.height)
        guard rw > 0, rh > 0 else { return }

        let det = ctm.a * ctm.d - ctm.b * ctm.c
        guard abs(det) > 1e-12 else { return }
        let inv = ctm.inverted()

        let h = height
        let w = width
        let dstBpr = bytesPerRow
        let srcBpr = image.bytesPerRow
        let srcBpp = max(1, image.bitsPerPixel / 8)
        guard (srcBpp == 4 || srcBpp == 1), image.pixelData.count >= srcH * srcBpr else { return }

        // Compute destination bounding box in memory coordinates (col, memRow)
        let p1 = CGPoint(x: stdRect.minX, y: stdRect.minY).applying(ctm)
        let p2 = CGPoint(x: stdRect.maxX, y: stdRect.minY).applying(ctm)
        let p3 = CGPoint(x: stdRect.minX, y: stdRect.maxY).applying(ctm)
        let p4 = CGPoint(x: stdRect.maxX, y: stdRect.maxY).applying(ctm)
        let minDevX = min(min(p1.x, p2.x), min(p3.x, p4.x))
        let maxDevX = max(max(p1.x, p2.x), max(p3.x, p4.x))
        let minDevY = min(min(p1.y, p2.y), min(p3.y, p4.y))
        let maxDevY = max(max(p1.y, p2.y), max(p3.y, p4.y))

        let col0 = max(0, Int(floor(Double(minDevX))))
        let col1 = min(w, Int(ceil(Double(maxDevX))))
        let row0 = max(0, Int(floor(Double(h) - Double(maxDevY))))
        let row1 = min(h, Int(ceil(Double(h) - Double(minDevY))))
        guard col0 < col1, row0 < row1 else { return }

        // Affine mapping from destination memory pixel (col, memRow) -> source memory pixel (srcX, srcY)
        let invA = Double(inv.a), invB = Double(inv.b), invC = Double(inv.c), invD = Double(inv.d)
        let invTx = Double(inv.tx), invTy = Double(inv.ty)
        let rMinX = Double(stdRect.minX), rMinY = Double(stdRect.minY)
        let dSrcW = Double(srcW), dSrcH = Double(srcH)
        let dH = Double(h)

        @inline(__always)
        func mapToSrc(_ col: Double, _ memRow: Double) -> (Double, Double) {
            let devX = col + 0.5
            let devY = dH - (memRow + 0.5)
            let ux = invA * devX + invC * devY + invTx
            let uy = invB * devX + invD * devY + invTy
            let u = (ux - rMinX) / rw
            let v = 1.0 - (uy - rMinY) / rh
            return (u * dSrcW, v * dSrcH)
        }

        let (c0, f0) = mapToSrc(0.0, 0.0)
        let (x1, y1) = mapToSrc(1.0, 0.0)
        let (x2, y2) = mapToSrc(0.0, 1.0)
        let stepX_dx = x1 - c0
        let stepY_dx = y1 - f0
        let stepX_dy = x2 - c0
        let stepY_dy = y2 - f0

        let isOpaqueSource = (image.alphaInfo == .none || image.alphaInfo == .noneSkipLast || image.alphaInfo == .noneSkipFirst)
        let isStraightAlpha = (image.alphaInfo == .last)
        let globalAlpha = Int((Double(self.alpha) * 255.0).rounded())
        let mode = blendMode
        let dstBase = bufferPtr.assumingMemoryBound(to: UInt8.self)

        image.pixelData.withUnsafeBytes { srcBuf in
            guard let srcRaw = srcBuf.baseAddress else { return }
            let srcBase = srcRaw.assumingMemoryBound(to: UInt8.self)

            // Fast 1:1 axis-aligned path
            let is1to1 = abs(stepX_dx - 1.0) < 1e-6 && abs(stepY_dx) < 1e-6
                && abs(stepX_dy) < 1e-6 && abs(stepY_dy - 1.0) < 1e-6
            if clipMask == nil && srcBpp == 4 && bytesPerPixel == 4 && is1to1 && globalAlpha == 255 && !isStraightAlpha && (mode == .normal || mode == .copy) {
                let startSx = Int(floor(Double(col0) + c0))
                let startSy = Int(floor(Double(row0) + f0))
                let copyW = min(col1 - col0, srcW - max(0, startSx))
                let copyH = min(row1 - row0, srcH - max(0, startSy))
                if startSx >= 0 && startSy >= 0 && copyW > 0 && copyH > 0 {
                    if mode == .copy || isOpaqueSource {
                        let byteLen = copyW * 4
                        for r in 0..<copyH {
                            let dstPtr = dstBase + (row0 + r) * dstBpr + col0 * 4
                            let srcPtr = srcBase + (startSy + r) * srcBpr + startSx * 4
                            memcpy(dstPtr, srcPtr, byteLen)
                            if isOpaqueSource {
                                for i in 0..<copyW {
                                    dstPtr[i * 4 + 3] = 255
                                }
                            }
                        }
                        return
                    } else {
                        for r in 0..<copyH {
                            let dstRow = dstBase + (row0 + r) * dstBpr + col0 * 4
                            let srcRow = srcBase + (startSy + r) * srcBpr + startSx * 4
                            for i in 0..<copyW {
                                let sp = srcRow + i * 4
                                let sa = sp[3]
                                if sa == 0 { continue }
                                let dp = dstRow + i * 4
                                if sa == 255 {
                                    dp[0] = sp[0]; dp[1] = sp[1]; dp[2] = sp[2]; dp[3] = 255
                                } else {
                                    let invA = 255 - Int(sa)
                                    dp[0] = UInt8(min(255, Int(sp[0]) + (Int(dp[0]) * invA + 127) / 255))
                                    dp[1] = UInt8(min(255, Int(sp[1]) + (Int(dp[1]) * invA + 127) / 255))
                                    dp[2] = UInt8(min(255, Int(sp[2]) + (Int(dp[2]) * invA + 127) / 255))
                                    dp[3] = UInt8(min(255, Int(sa) + (Int(dp[3]) * invA + 127) / 255))
                                }
                            }
                        }
                        return
                    }
                }
            }

            // General affine sampling path
            let activeMask = clipMask
            let maskInv = activeMask?.ctm.inverted()
            let maskW = activeMask?.image.width ?? 0
            let maskH = activeMask?.image.height ?? 0
            let maskBpr = activeMask?.image.bytesPerRow ?? 0
            let maskBpp = max(1, (activeMask?.image.bitsPerPixel ?? 8) / 8)
            let maskBytes: [UInt8]? = activeMask.map { Array($0.image.pixelData) }

            let maxSx = dSrcW + 1e-6
            let maxSy = dSrcH + 1e-6
            for memRow in row0..<row1 {
                let dRow = Double(memRow)
                let dCol0 = Double(col0)
                var sx = stepX_dx * dCol0 + stepX_dy * dRow + c0
                var sy = stepY_dx * dCol0 + stepY_dy * dRow + f0
                let dstRow = dstBase + memRow * dstBpr
                for col in col0..<col1 {
                    if sx >= -1e-6 && sx < maxSx && sy >= -1e-6 && sy < maxSy {
                        var ix = Int(sx)
                        if ix < 0 { ix = 0 } else if ix >= srcW { ix = srcW - 1 }
                        var iy = Int(sy)
                        if iy < 0 { iy = 0 } else if iy >= srcH { iy = srcH - 1 }

                        var sr: UInt8
                        var sg: UInt8
                        var sb: UInt8
                        var sa: UInt8
                        if srcBpp == 1 {
                            let g = srcBase[iy * srcBpr + ix]
                            sr = g; sg = g; sb = g; sa = 255
                        } else {
                            let sp = srcBase + iy * srcBpr + ix * 4
                            sr = sp[0]
                            sg = sp[1]
                            sb = sp[2]
                            sa = isOpaqueSource ? 255 : sp[3]
                        }

                        if isStraightAlpha && sa < 255 {
                            sr = UInt8((Int(sr) * Int(sa) + 127) / 255)
                            sg = UInt8((Int(sg) * Int(sa) + 127) / 255)
                            sb = UInt8((Int(sb) * Int(sa) + 127) / 255)
                        }
                        if globalAlpha < 255 {
                            sr = UInt8((Int(sr) * globalAlpha + 127) / 255)
                            sg = UInt8((Int(sg) * globalAlpha + 127) / 255)
                            sb = UInt8((Int(sb) * globalAlpha + 127) / 255)
                            sa = UInt8((Int(sa) * globalAlpha + 127) / 255)
                        }
                        if let activeMask, let maskInv, let maskBytes, maskW > 0, maskH > 0 {
                            let devX = Double(col) + 0.5
                            let devY = dH - (dRow + 0.5)
                            let mux = Double(maskInv.a) * devX + Double(maskInv.c) * devY + Double(maskInv.tx)
                            let muy = Double(maskInv.b) * devX + Double(maskInv.d) * devY + Double(maskInv.ty)
                            let mr = activeMask.rect
                            let mu = (mux - Double(mr.minX)) / max(1e-6, Double(mr.width))
                            let mv = 1.0 - (muy - Double(mr.minY)) / max(1e-6, Double(mr.height))
                            let mAlpha: Int
                            if mu >= 0 && mu < 1 && mv >= 0 && mv < 1 {
                                let mx = min(maskW - 1, max(0, Int(mu * Double(maskW))))
                                let my = min(maskH - 1, max(0, Int(mv * Double(maskH))))
                                let idx = my * maskBpr + mx * maskBpp
                                mAlpha = idx < maskBytes.count ? Int(maskBytes[idx]) : 0
                            } else {
                                mAlpha = 0
                            }
                            if mAlpha == 0 {
                                sx += stepX_dx; sy += stepY_dx; continue
                            } else if mAlpha < 255 {
                                sr = UInt8((Int(sr) * mAlpha + 127) / 255)
                                sg = UInt8((Int(sg) * mAlpha + 127) / 255)
                                sb = UInt8((Int(sb) * mAlpha + 127) / 255)
                                sa = UInt8((Int(sa) * mAlpha + 127) / 255)
                            }
                        }

                        if bytesPerPixel == 4 {
                            Self.compositePixel(dst: dstRow + col * 4, sr: sr, sg: sg, sb: sb, sa: sa, mode: mode)
                        } else if bytesPerPixel == 1 {
                            let p = dstRow + col
                            let aF = Double(sa) / 255.0
                            let blended = Double(sr) * aF + Double(p[0]) * (1.0 - aF)
                            p[0] = UInt8(max(0, min(255, blended.rounded())))
                        }
                    }
                    sx += stepX_dx
                    sy += stepY_dx
                }
            }
        }
    }

    public func makeImage() -> CGImage? {
        let snapshot = Data(bytes: bufferPtr, count: bufferByteCount)
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: bitsPerComponent,
            bitsPerPixel: bytesPerPixel * 8,
            bytesPerRow: bytesPerRow,
            colorSpace: colorSpace,
            bitmapInfo: bitmapInfo,
            pixelData: snapshot
        )
    }
}

#endif
