import CPikiRaster
import Foundation
import PikiProtocol

/// High-quality software 2D rasterizer that renders a `DisplayList` into an RGBA8888 buffer or Retina PNG.
public struct PikiRasterizer: Sendable {
    public let resourceDirs: [String]

    public init(resourceDirs: [String] = []) {
        self.resourceDirs = resourceDirs
    }

    /// Returns the intrinsic point size of a native SF Symbol on macOS (or `nil` on Linux / unknown symbols).
    public static func measureSystemSymbol(named symbolName: String, pointSize: Double) -> PikiSize? {
        NativeSFSymbolCache.shared.measure(symbolName: symbolName, pointSize: pointSize)
    }

    public func renderPNG(
        displayList: DisplayList,
        scaleOverride: Double? = nil
    ) -> (data: Data, width: Int, height: Int) {
        let (pixels, width, height) = renderRGBA(displayList: displayList, scaleOverride: scaleOverride)
        guard width > 0, height > 0, !pixels.isEmpty else {
            return (Data(), width, height)
        }

        var outLen: Int32 = 0
        let encoded: UnsafeMutablePointer<UInt8>? = pixels.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return nil }
            return piki_encode_png_rgba(base, Int32(width), Int32(height), Int32(width * 4), &outLen)
        }

        guard let ptr = encoded, outLen > 0 else {
            if let ptr = encoded {
                piki_free(ptr)
            }
            return (Data(), width, height)
        }
        defer { piki_free(ptr) }

        let data = Data(bytes: ptr, count: Int(outLen))
        return (data, width, height)
    }

    public func renderRGBA(
        displayList: DisplayList,
        scaleOverride: Double? = nil,
        backgroundOverride: PikiColor? = nil
    ) -> (pixels: [UInt8], width: Int, height: Int) {
        let scale = max(scaleOverride ?? displayList.scale, 1.0)
        let width = max(1, Int((displayList.width * scale).rounded()))
        let height = max(1, Int((displayList.height * scale).rounded()))

        let bg = backgroundOverride ?? (displayList.colorScheme == .dark
            ? PikiColor.systemBackgroundDark
            : PikiColor.systemBackgroundLight)

        var canvas = RasterCanvas(
            width: width,
            height: height,
            scale: scale,
            colorScheme: displayList.colorScheme,
            background: bg,
            resourceDirs: resourceDirs
        )

        for command in displayList.commands {
            canvas.execute(command)
        }

        if let tap = displayList.lastTap {
            let age = abs(Date().timeIntervalSince1970 - tap.timestamp)
            if age < 2.0 {
                canvas.drawTapIndicator(x: tap.x, y: tap.y)
            }
        }

        return (canvas.pixels, width, height)
    }

    public func measureText(
        _ text: String,
        fontFamily: String?,
        fontSize: Double,
        weight: FontWeightName,
        maxWidth: Double?
    ) -> PikiSize {
        let layout = FontManager.shared.layoutText(
            text,
            fontFamily: fontFamily,
            fontSize: fontSize,
            weight: weight,
            italic: false,
            maxWidth: maxWidth,
            lineLimit: nil,
            resourceDirs: resourceDirs
        )
        return PikiSize(
            width: ceil(layout.maxWidth),
            height: ceil(layout.totalHeight)
        )
    }

    /// Returns the intrinsic point size of a bundled SVG/PNG/JPEG asset or base64 image (cached).
    public func measureImageSize(assetName: String?, base64PNG: String?) -> PikiSize? {
        if let base64PNG, !base64PNG.isEmpty {
            let key = "b64:\(base64PNG.prefix(48)):\(base64PNG.count)"
            if let cached = ImageSizeCache.shared.get(key) {
                return cached
            }
            guard let data = Data(base64Encoded: base64PNG), !data.isEmpty else {
                ImageSizeCache.shared.set(key, size: nil)
                return nil
            }
            let sz = Self.decodeIntrinsicSize(from: data)
            ImageSizeCache.shared.set(key, size: sz)
            return sz
        }

        guard let assetName, !assetName.isEmpty else { return nil }
        let cacheKey = "asset:\(assetName):\(resourceDirs.joined(separator: "|"))"
        if let cached = ImageSizeCache.shared.get(cacheKey) {
            return cached
        }

        let probe = RasterCanvas(
            width: 1,
            height: 1,
            scale: 1,
            colorScheme: .light,
            background: .clear,
            resourceDirs: resourceDirs
        )
        if let svgAsset = probe.loadAssetSVGData(named: assetName),
           let doc = SVGAssetCache.shared.parseDocument(for: svgAsset.data),
           doc.viewBox.width > 0, doc.viewBox.height > 0
        {
            let sz = PikiSize(width: doc.viewBox.width, height: doc.viewBox.height)
            ImageSizeCache.shared.set(cacheKey, size: sz)
            return sz
        }

        if let data = probe.loadAssetImageData(named: assetName), !data.isEmpty {
            let sz = Self.decodeIntrinsicSize(from: data)
            ImageSizeCache.shared.set(cacheKey, size: sz)
            return sz
        }

        ImageSizeCache.shared.set(cacheKey, size: nil)
        return nil
    }

    private static func decodeIntrinsicSize(from data: Data) -> PikiSize? {
        if SVGRasterizer.isSVGData(data),
           let doc = SVGAssetCache.shared.parseDocument(for: data),
           doc.viewBox.width > 0, doc.viewBox.height > 0
        {
            return PikiSize(width: doc.viewBox.width, height: doc.viewBox.height)
        }
        var w: Int32 = 0
        var h: Int32 = 0
        let decoded: UnsafeMutablePointer<UInt8>? = data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            return piki_decode_image_rgba(base, Int32(raw.count), &w, &h)
        }
        if let ptr = decoded {
            piki_free(ptr)
        }
        guard w > 0, h > 0 else { return nil }
        return PikiSize(width: Double(w), height: Double(h))
    }
}

private final class ImageSizeCache: @unchecked Sendable {
    static let shared = ImageSizeCache()
    private let lock = NSLock()
    private var entries: [String: PikiSize?] = [:]

    func get(_ key: String) -> PikiSize?? {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]
    }

    func set(_ key: String, size: PikiSize?) {
        lock.lock()
        entries[key] = size
        lock.unlock()
    }
}

// MARK: - Internal Raster Canvas

private struct ClipEntry {
    let minX: Int
    let minY: Int
    let maxX: Int
    let maxY: Int
    let rx: Float
    let ry: Float
    let rw: Float
    let rh: Float
    let cr: Float
}

private struct RasterCanvas {
    let width: Int
    let height: Int
    let scale: Double
    let scaleF: Float
    let colorScheme: ColorSchemeMode
    let resourceDirs: [String]

    var pixels: [UInt8]
    private var clipStack: [ClipEntry] = []
    private var roundedClips: [ClipEntry] = []
    private var clipMinX: Int
    private var clipMinY: Int
    private var clipMaxX: Int
    private var clipMaxY: Int

    private var opacityStack: [Float] = []
    private var currentOpacity: Float = 1.0

    init(
        width: Int,
        height: Int,
        scale: Double,
        colorScheme: ColorSchemeMode,
        background: PikiColor,
        resourceDirs: [String]
    ) {
        self.width = width
        self.height = height
        self.scale = scale
        self.scaleF = Float(scale)
        self.colorScheme = colorScheme
        self.resourceDirs = resourceDirs
        self.clipMinX = 0
        self.clipMinY = 0
        self.clipMaxX = width
        self.clipMaxY = height

        let r = Self.toByte(background.r)
        let g = Self.toByte(background.g)
        let b = Self.toByte(background.b)
        let a = Self.toByte(background.a)

        var buf = [UInt8](repeating: 0, count: width * height * 4)
        var i = 0
        let total = buf.count
        while i < total {
            buf[i] = r
            buf[i + 1] = g
            buf[i + 2] = b
            buf[i + 3] = a
            i += 4
        }
        self.pixels = buf
    }

    // MARK: - Command Dispatch

    mutating func execute(_ command: DrawCommand) {
        switch command {
        case .fillRect(let rect, let color, let cornerRadius):
            drawFillRect(rect: rect, color: color, cornerRadius: cornerRadius)

        case .strokeRect(let rect, let color, let lineWidth, let cornerRadius):
            drawStrokeRect(rect: rect, color: color, lineWidth: lineWidth, cornerRadius: cornerRadius)

        case .linearGradient(let rect, let colors, let startPoint, let endPoint, let cornerRadius):
            drawLinearGradient(
                rect: rect,
                colors: colors,
                startPoint: startPoint,
                endPoint: endPoint,
                cornerRadius: cornerRadius
            )

        case .text(let rect, let text, let fontFamily, let fontSize, let weight, let italic, let color, let alignment, let lineLimit):
            drawText(
                rect: rect,
                text: text,
                fontFamily: fontFamily,
                fontSize: fontSize,
                weight: weight,
                italic: italic,
                color: color,
                alignment: alignment,
                lineLimit: lineLimit
            )

        case .image(let rect, let assetName, let base64PNG, let contentMode, let tintColor):
            drawImage(
                rect: rect,
                assetName: assetName,
                base64PNG: base64PNG,
                contentMode: contentMode,
                tintColor: tintColor
            )

        case .shadow(let rect, let color, let radius, let x, let y, let cornerRadius):
            drawShadow(
                rect: rect,
                color: color,
                radius: radius,
                offsetX: x,
                offsetY: y,
                cornerRadius: cornerRadius
            )

        case .pushClip(let rect, let cornerRadius):
            pushClip(rect: rect, cornerRadius: cornerRadius)

        case .popClip:
            popClip()

        case .pushOpacity(let opacity):
            opacityStack.append(Self.clamp01(Float(opacity)))
            recomputeOpacity()

        case .popOpacity:
            if !opacityStack.isEmpty {
                opacityStack.removeLast()
                recomputeOpacity()
            }
        }
    }

    // MARK: - Clip & Opacity State

    private mutating func pushClip(rect: PikiRect, cornerRadius: Double) {
        let rx = Float(rect.x * scale)
        let ry = Float(rect.y * scale)
        let rw = Float(max(rect.width * scale, 0))
        let rh = Float(max(rect.height * scale, 0))
        let cr = min(Float(max(cornerRadius * scale, 0)), min(rw, rh) * 0.5)

        let entryMinX = max(0, Int(floor(rx)))
        let entryMinY = max(0, Int(floor(ry)))
        let entryMaxX = min(width, Int(ceil(rx + rw)))
        let entryMaxY = min(height, Int(ceil(ry + rh)))

        let entry = ClipEntry(
            minX: entryMinX,
            minY: entryMinY,
            maxX: entryMaxX,
            maxY: entryMaxY,
            rx: rx,
            ry: ry,
            rw: rw,
            rh: rh,
            cr: cr
        )
        clipStack.append(entry)
        recomputeClips()
    }

    private mutating func popClip() {
        if !clipStack.isEmpty {
            clipStack.removeLast()
            recomputeClips()
        }
    }

    private mutating func recomputeClips() {
        var minX = 0
        var minY = 0
        var maxX = width
        var maxY = height
        roundedClips.removeAll(keepingCapacity: true)
        for entry in clipStack {
            minX = max(minX, entry.minX)
            minY = max(minY, entry.minY)
            maxX = min(maxX, entry.maxX)
            maxY = min(maxY, entry.maxY)
            if entry.cr > 0.001 {
                roundedClips.append(entry)
            }
        }
        clipMinX = minX
        clipMinY = minY
        clipMaxX = maxX
        clipMaxY = maxY
    }

    private mutating func recomputeOpacity() {
        var prod: Float = 1.0
        for op in opacityStack {
            prod *= op
        }
        currentOpacity = prod
    }

    @inline(__always)
    private func clipMask(px: Float, py: Float) -> Float {
        if roundedClips.isEmpty { return 1.0 }
        var cov: Float = 1.0
        for c in roundedClips {
            let d = Self.roundedRectSDF(px: px, py: py, rx: c.rx, ry: c.ry, rw: c.rw, rh: c.rh, cr: c.cr)
            let cc = Self.clamp01(0.5 - d)
            cov *= cc
            if cov <= 0.0001 { return 0 }
        }
        return cov
    }

    // MARK: - SDF & Blending Helpers

    @inline(__always)
    private static func roundedRectSDF(
        px: Float,
        py: Float,
        rx: Float,
        ry: Float,
        rw: Float,
        rh: Float,
        cr: Float
    ) -> Float {
        let hx = rw * 0.5
        let hy = rh * 0.5
        let cx = rx + hx
        let cy = ry + hy
        let qx = abs(px - cx) - (hx - cr)
        let qy = abs(py - cy) - (hy - cr)
        let ox = max(qx, 0)
        let oy = max(qy, 0)
        let outside = sqrt(ox * ox + oy * oy)
        let inside = min(max(qx, qy), 0)
        return outside + inside - cr
    }

    @inline(__always)
    private mutating func blendPixel(
        x: Int,
        y: Int,
        sr: Float,
        sg: Float,
        sb: Float,
        sa: Float
    ) {
        if sa <= 0.0005 { return }
        let idx = (y * width + x) * 4
        if sa >= 0.9995 {
            pixels[idx] = Self.toByteF(sr)
            pixels[idx + 1] = Self.toByteF(sg)
            pixels[idx + 2] = Self.toByteF(sb)
            pixels[idx + 3] = 255
            return
        }

        let dr = Float(pixels[idx]) * (1.0 / 255.0)
        let dg = Float(pixels[idx + 1]) * (1.0 / 255.0)
        let db = Float(pixels[idx + 2]) * (1.0 / 255.0)
        let da = Float(pixels[idx + 3]) * (1.0 / 255.0)

        let invSA = 1.0 - sa
        let outA = sa + da * invSA
        if outA <= 0.0001 { return }

        let dstWeight = da * invSA
        let invOutA = 1.0 / outA
        let outR = (sr * sa + dr * dstWeight) * invOutA
        let outG = (sg * sa + dg * dstWeight) * invOutA
        let outB = (sb * sa + db * dstWeight) * invOutA

        pixels[idx] = Self.toByteF(outR)
        pixels[idx + 1] = Self.toByteF(outG)
        pixels[idx + 2] = Self.toByteF(outB)
        pixels[idx + 3] = Self.toByteF(outA)
    }

    @inline(__always)
    private static func clamp01(_ v: Float) -> Float {
        if v <= 0 { return 0 }
        if v >= 1 { return 1 }
        return v
    }

    @inline(__always)
    private static func toByte(_ v: Double) -> UInt8 {
        if v <= 0 { return 0 }
        if v >= 1 { return 255 }
        return UInt8(v * 255.0 + 0.5)
    }

    @inline(__always)
    private static func toByteF(_ v: Float) -> UInt8 {
        if v <= 0 { return 0 }
        if v >= 1 { return 255 }
        return UInt8(v * 255.0 + 0.5)
    }

    // MARK: - Fill Rect (Anti-Aliased Rounded SDF)

    private mutating func drawFillRect(rect: PikiRect, color: PikiColor, cornerRadius: Double) {
        let baseAlpha = Float(color.a) * currentOpacity
        guard baseAlpha > 0.0005, rect.width > 0, rect.height > 0 else { return }

        let rx = Float(rect.x * scale)
        let ry = Float(rect.y * scale)
        let rw = Float(rect.width * scale)
        let rh = Float(rect.height * scale)
        let cr = min(Float(max(cornerRadius * scale, 0)), min(rw, rh) * 0.5)

        let startX = max(clipMinX, Int(floor(rx - 1)))
        let startY = max(clipMinY, Int(floor(ry - 1)))
        let endX = min(clipMaxX, Int(ceil(rx + rw + 1)))
        let endY = min(clipMaxY, Int(ceil(ry + rh + 1)))
        guard startX < endX, startY < endY else { return }

        let sr = Float(color.r)
        let sg = Float(color.g)
        let sb = Float(color.b)
        let hasRoundedClips = !roundedClips.isEmpty

        // Fast path for sharp axis-aligned interior rectangles when no rounded clips are active
        if cr <= 0.001 && !hasRoundedClips {
            let rx2 = rx + rw
            let ry2 = ry + rh
            for y in startY..<endY {
                let py = Float(y) + 0.5
                let covY = Self.clamp01(min(py - ry + 0.5, ry2 - py + 0.5))
                if covY <= 0.0005 { continue }
                for x in startX..<endX {
                    let px = Float(x) + 0.5
                    let covX = Self.clamp01(min(px - rx + 0.5, rx2 - px + 0.5))
                    let sa = baseAlpha * covX * covY
                    if sa > 0.0005 {
                        blendPixel(x: x, y: y, sr: sr, sg: sg, sb: sb, sa: sa)
                    }
                }
            }
            return
        }

        for y in startY..<endY {
            let py = Float(y) + 0.5
            for x in startX..<endX {
                let px = Float(x) + 0.5
                let d = Self.roundedRectSDF(px: px, py: py, rx: rx, ry: ry, rw: rw, rh: rh, cr: cr)
                let cov = Self.clamp01(0.5 - d)
                if cov <= 0.0005 { continue }
                let cm = hasRoundedClips ? clipMask(px: px, py: py) : 1.0
                let sa = baseAlpha * cov * cm
                if sa > 0.0005 {
                    blendPixel(x: x, y: y, sr: sr, sg: sg, sb: sb, sa: sa)
                }
            }
        }
    }

    // MARK: - Stroke Rect (Anti-Aliased Rounded SDF)

    private mutating func drawStrokeRect(
        rect: PikiRect,
        color: PikiColor,
        lineWidth: Double,
        cornerRadius: Double
    ) {
        let baseAlpha = Float(color.a) * currentOpacity
        guard baseAlpha > 0.0005, lineWidth > 0, rect.width > 0, rect.height > 0 else { return }

        let rx = Float(rect.x * scale)
        let ry = Float(rect.y * scale)
        let rw = Float(rect.width * scale)
        let rh = Float(rect.height * scale)
        let cr = min(Float(max(cornerRadius * scale, 0)), min(rw, rh) * 0.5)
        let rawLW = Float(lineWidth * scale)
        let effectiveLW = max(rawLW, 1.0)
        let alphaAttenuation = rawLW < 1.0 ? rawLW : 1.0
        let halfStroke = effectiveLW * 0.5
        let effectiveAlpha = baseAlpha * alphaAttenuation

        let pad = Int(ceil(halfStroke + 1.5))
        let startX = max(clipMinX, Int(floor(rx)) - pad)
        let startY = max(clipMinY, Int(floor(ry)) - pad)
        let endX = min(clipMaxX, Int(ceil(rx + rw)) + pad)
        let endY = min(clipMaxY, Int(ceil(ry + rh)) + pad)
        guard startX < endX, startY < endY else { return }

        let sr = Float(color.r)
        let sg = Float(color.g)
        let sb = Float(color.b)
        let hasRoundedClips = !roundedClips.isEmpty

        for y in startY..<endY {
            let py = Float(y) + 0.5
            for x in startX..<endX {
                let px = Float(x) + 0.5
                let d = Self.roundedRectSDF(px: px, py: py, rx: rx, ry: ry, rw: rw, rh: rh, cr: cr)
                let strokeDist = abs(d) - halfStroke
                let cov = Self.clamp01(0.5 - strokeDist)
                if cov <= 0.0005 { continue }
                let cm = hasRoundedClips ? clipMask(px: px, py: py) : 1.0
                let sa = effectiveAlpha * cov * cm
                if sa > 0.0005 {
                    blendPixel(x: x, y: y, sr: sr, sg: sg, sb: sb, sa: sa)
                }
            }
        }
    }

    // MARK: - Linear Gradient

    private mutating func drawLinearGradient(
        rect: PikiRect,
        colors: [PikiColor],
        startPoint: PikiPoint,
        endPoint: PikiPoint,
        cornerRadius: Double
    ) {
        guard !colors.isEmpty, currentOpacity > 0.0005, rect.width > 0, rect.height > 0 else { return }
        if colors.count == 1 {
            drawFillRect(rect: rect, color: colors[0], cornerRadius: cornerRadius)
            return
        }

        let rx = Float(rect.x * scale)
        let ry = Float(rect.y * scale)
        let rw = Float(rect.width * scale)
        let rh = Float(rect.height * scale)
        let cr = min(Float(max(cornerRadius * scale, 0)), min(rw, rh) * 0.5)

        let startX = max(clipMinX, Int(floor(rx - 1)))
        let startY = max(clipMinY, Int(floor(ry - 1)))
        let endX = min(clipMaxX, Int(ceil(rx + rw + 1)))
        let endY = min(clipMaxY, Int(ceil(ry + rh + 1)))
        guard startX < endX, startY < endY else { return }

        let gx0 = rx + Float(startPoint.x) * rw
        let gy0 = ry + Float(startPoint.y) * rh
        let gx1 = rx + Float(endPoint.x) * rw
        let gy1 = ry + Float(endPoint.y) * rh
        let dx = gx1 - gx0
        let dy = gy1 - gy0
        let lenSq = dx * dx + dy * dy
        let invLenSq: Float = lenSq > 1e-6 ? (1.0 / lenSq) : 0.0

        let stops: [(r: Float, g: Float, b: Float, a: Float)] = colors.map {
            (Float($0.r), Float($0.g), Float($0.b), Float($0.a))
        }
        let segCount = Float(stops.count - 1)
        let hasRoundedClips = !roundedClips.isEmpty

        for y in startY..<endY {
            let py = Float(y) + 0.5
            for x in startX..<endX {
                let px = Float(x) + 0.5
                let d = Self.roundedRectSDF(px: px, py: py, rx: rx, ry: ry, rw: rw, rh: rh, cr: cr)
                let cov = Self.clamp01(0.5 - d)
                if cov <= 0.0005 { continue }

                let t: Float = invLenSq > 0
                    ? Self.clamp01(((px - gx0) * dx + (py - gy0) * dy) * invLenSq)
                    : 0.0
                let scaledT = t * segCount
                let idx0 = min(Int(scaledT), stops.count - 2)
                let frac = scaledT - Float(idx0)
                let c0 = stops[idx0]
                let c1 = stops[idx0 + 1]

                let sr = c0.r + (c1.r - c0.r) * frac
                let sg = c0.g + (c1.g - c0.g) * frac
                let sb = c0.b + (c1.b - c0.b) * frac
                let ca = c0.a + (c1.a - c0.a) * frac

                let cm = hasRoundedClips ? clipMask(px: px, py: py) : 1.0
                let sa = ca * currentOpacity * cov * cm
                if sa > 0.0005 {
                    blendPixel(x: x, y: y, sr: sr, sg: sg, sb: sb, sa: sa)
                }
            }
        }
    }

    // MARK: - Soft Drop Shadow (Analytical SDF Gaussian Falloff)

    private mutating func drawShadow(
        rect: PikiRect,
        color: PikiColor,
        radius: Double,
        offsetX: Double,
        offsetY: Double,
        cornerRadius: Double
    ) {
        let baseAlpha = Float(color.a) * currentOpacity
        guard baseAlpha > 0.0005, rect.width > 0, rect.height > 0 else { return }

        let rx = Float((rect.x + offsetX) * scale)
        let ry = Float((rect.y + offsetY) * scale)
        let rw = Float(rect.width * scale)
        let rh = Float(rect.height * scale)
        let cr = min(Float(max(cornerRadius * scale, 0)), min(rw, rh) * 0.5)
        let blur = max(Float(radius * scale), 0.5)

        let sigma = max(blur * 0.55, 0.5)
        let invSigmaSqrt2: Double = 1.0 / (Double(sigma) * 1.41421356237)
        let pad = Int(ceil(blur * 2.5))

        let startX = max(clipMinX, Int(floor(rx)) - pad)
        let startY = max(clipMinY, Int(floor(ry)) - pad)
        let endX = min(clipMaxX, Int(ceil(rx + rw)) + pad)
        let endY = min(clipMaxY, Int(ceil(ry + rh)) + pad)
        guard startX < endX, startY < endY else { return }

        let sr = Float(color.r)
        let sg = Float(color.g)
        let sb = Float(color.b)
        let hasRoundedClips = !roundedClips.isEmpty

        for y in startY..<endY {
            let py = Float(y) + 0.5
            for x in startX..<endX {
                let px = Float(x) + 0.5
                let d = Self.roundedRectSDF(px: px, py: py, rx: rx, ry: ry, rw: rw, rh: rh, cr: cr)
                // Smooth Gaussian falloff via erfc(d / (sigma * sqrt(2))) * 0.5
                let falloff = Float(0.5 * erfc(Double(d) * invSigmaSqrt2))
                if falloff <= 0.002 { continue }
                let cm = hasRoundedClips ? clipMask(px: px, py: py) : 1.0
                let sa = baseAlpha * falloff * cm
                if sa > 0.0005 {
                    blendPixel(x: x, y: y, sr: sr, sg: sg, sb: sb, sa: sa)
                }
            }
        }
    }

    // MARK: - Text Rendering (TrueType + 5x7 Fallback)

    private mutating func drawText(
        rect: PikiRect,
        text: String,
        fontFamily: String?,
        fontSize: Double,
        weight: FontWeightName,
        italic: Bool,
        color: PikiColor,
        alignment: TextAlignmentMode,
        lineLimit: Int?
    ) {
        let baseAlpha = Float(color.a) * currentOpacity
        guard baseAlpha > 0.0005, !text.isEmpty else { return }

        let pxFontSize = max(fontSize * scale, 1.0)
        let pxFontSizeF = Float(pxFontSize)
        let rx = rect.x * scale
        let ry = rect.y * scale
        let rw = rect.width * scale
        let rh = rect.height * scale
        let maxW: Double? = rw > 0 ? rw : nil

        let font = FontManager.shared.resolveFont(
            family: fontFamily,
            weight: weight,
            italic: italic,
            resourceDirs: resourceDirs
        )

        let layout = FontManager.shared.layoutText(
            text,
            fontFamily: fontFamily,
            fontSize: pxFontSize,
            weight: weight,
            italic: italic,
            maxWidth: maxW,
            lineLimit: lineLimit,
            resourceDirs: resourceDirs
        )

        // Vertically center within rect if rect is taller than text block
        let startY: Double
        if rh > layout.totalHeight + 1.0 {
            startY = ry + (rh - layout.totalHeight) * 0.5
        } else {
            startY = ry
        }

        let sr = Float(color.r)
        let sg = Float(color.g)
        let sb = Float(color.b)
        let hasRoundedClips = !roundedClips.isEmpty

        for (lineIndex, line) in layout.lines.enumerated() {
            let lineTop = startY + Double(lineIndex) * layout.lineHeight
            let baselineY = lineTop + layout.ascent

            let emboldenX: Int
            let emboldenY: Int
            if let font {
                let wantsBold = (weight == .semibold || weight == .bold || weight == .heavy || weight == .black)
                let pathLower = (font.path as NSString).lastPathComponent.lowercased()
                let alreadyBold = pathLower.contains("bold") || pathLower.contains("semibold") || pathLower.contains("heavy") || pathLower.contains("black")
                if wantsBold && !alreadyBold {
                    let ratioX: Float = (weight == .semibold) ? 0.045 : 0.060
                    let ratioY: Float = (weight == .semibold) ? 0.025 : 0.036
                    emboldenX = max(1, Int((pxFontSizeF * ratioX).rounded()))
                    emboldenY = max(1, Int((pxFontSizeF * ratioY).rounded()))
                } else {
                    emboldenX = 0
                    emboldenY = 0
                }
            } else {
                emboldenX = 0
                emboldenY = 0
            }

            let emboldenAdvance = Double(emboldenX) * 1.08
            let extraLineW = emboldenX > 0
                ? Double(max(0, line.text.unicodeScalars.count - 1)) * emboldenAdvance + Double(emboldenX)
                : 0.0
            let effectiveWidth = line.width + extraLineW

            let lineX: Double
            switch alignment {
            case .leading:
                lineX = rx
            case .center:
                lineX = rw > 0 ? rx + (rw - effectiveWidth) * 0.5 : rx
            case .trailing:
                lineX = rw > 0 ? rx + (rw - effectiveWidth) : rx
            }

            if let font {
                renderTrueTypeLine(
                    line.text,
                    font: font,
                    pixelHeight: pxFontSizeF,
                    emboldenX: emboldenX,
                    emboldenY: emboldenY,
                    startX: lineX,
                    baselineY: baselineY,
                    sr: sr,
                    sg: sg,
                    sb: sb,
                    baseAlpha: baseAlpha,
                    hasRoundedClips: hasRoundedClips
                )
            } else {
                renderFallbackLine(
                    line.text,
                    pixelHeight: pxFontSize,
                    startX: lineX,
                    topY: lineTop,
                    sr: sr,
                    sg: sg,
                    sb: sb,
                    baseAlpha: baseAlpha,
                    hasRoundedClips: hasRoundedClips
                )
            }
        }
    }

    private mutating func renderTrueTypeLine(
        _ lineText: String,
        font: LoadedFont,
        pixelHeight: Float,
        emboldenX: Int = 0,
        emboldenY: Int = 0,
        startX: Double,
        baselineY: Double,
        sr: Float,
        sg: Float,
        sb: Float,
        baseAlpha: Float,
        hasRoundedClips: Bool
    ) {
        let scalars = Array(lineText.unicodeScalars)
        var penX = startX
        let baseYInt = Int(baselineY.rounded())

        for i in 0..<scalars.count {
            let cp = Int32(scalars[i].value)
            let nextCP: Int32 = (i + 1 < scalars.count) ? Int32(scalars[i + 1].value) : 0

            var gw: Int32 = 0
            var gh: Int32 = 0
            var xoff: Int32 = 0
            var yoff: Int32 = 0

            if let bitmap = piki_font_render_glyph(
                font.handle,
                pixelHeight,
                cp,
                &gw,
                &gh,
                &xoff,
                &yoff
            ) {
                defer { piki_free(bitmap) }
                let w = Int(gw)
                let h = Int(gh)
                let dilatedW = w + emboldenX
                let dilatedH = h + emboldenY
                let dstX0 = Int(penX.rounded()) + Int(xoff)
                // Optically center ":" vertically between digits (matching SF Pro OpenType `case` feature for times like "9:41")
                let isDigitCenteredColon: Bool = {
                    guard cp == 58, i > 0, i + 1 < scalars.count else { return false }
                    let prev = scalars[i - 1].value
                    let next = scalars[i + 1].value
                    return (prev >= 48 && prev <= 57) && (next >= 48 && next <= 57)
                }()
                let opticalYShift = isDigitCenteredColon ? Int((Double(pixelHeight) * 0.118).rounded()) : 0
                let dstY0 = baseYInt + Int(yoff) - (emboldenY / 2) - opticalYShift

                let minGX = max(0, clipMinX - dstX0)
                let maxGX = min(dilatedW, clipMaxX - dstX0)
                let minGY = max(0, clipMinY - dstY0)
                let maxGY = min(dilatedH, clipMaxY - dstY0)

                if minGX < maxGX && minGY < maxGY {
                    for gy in minGY..<maxGY {
                        let py = dstY0 + gy
                        for gx in minGX..<maxGX {
                            var alphaByte: UInt8 = 0
                            if emboldenX == 0 && emboldenY == 0 {
                                alphaByte = bitmap[gy * w + gx]
                            } else {
                                let loX = max(0, gx - emboldenX)
                                let hiX = min(w - 1, gx)
                                let loY = max(0, gy - emboldenY)
                                let hiY = min(h - 1, gy)
                                if loX <= hiX && loY <= hiY {
                                    for sy in loY...hiY {
                                        let row = sy * w
                                        for sx in loX...hiX {
                                            let a = bitmap[row + sx]
                                            if a > alphaByte { alphaByte = a }
                                        }
                                    }
                                }
                            }
                            if alphaByte == 0 { continue }
                            let px = dstX0 + gx
                            let glyphAlpha = Float(alphaByte) * (1.0 / 255.0)
                            let cm = hasRoundedClips ? clipMask(px: Float(px) + 0.5, py: Float(py) + 0.5) : 1.0
                            let sa = baseAlpha * glyphAlpha * cm
                            if sa > 0.0005 {
                                blendPixel(x: px, y: py, sr: sr, sg: sg, sb: sb, sa: sa)
                            }
                        }
                    }
                }
            }

            let adv = font.measureCodepoint(cp, next: nextCP, pixelHeight: pixelHeight)
            penX += Double(adv) + Double(emboldenX) * 1.08
        }
    }

    private mutating func renderFallbackLine(
        _ lineText: String,
        pixelHeight: Double,
        startX: Double,
        topY: Double,
        sr: Float,
        sg: Float,
        sb: Float,
        baseAlpha: Float,
        hasRoundedClips: Bool
    ) {
        let cellScale = max(pixelHeight / 8.0, 1.0)
        let cellPx = max(1, Int(cellScale.rounded()))
        let advance = 6.0 * cellScale
        var penX = startX
        let dstYBase = Int((topY + pixelHeight * 0.1).rounded())

        for scalar in lineText.unicodeScalars {
            let rows = FontManager.fallbackGlyph5x7(for: scalar.value)
            let dstXBase = Int(penX.rounded())
            for r in 0..<7 {
                let bits = rows[r]
                if bits == 0 { continue }
                for c in 0..<5 {
                    if (bits & (1 << (4 - c))) == 0 { continue }
                    let px0 = dstXBase + c * cellPx
                    let py0 = dstYBase + r * cellPx
                    let xStart = max(clipMinX, px0)
                    let xEnd = min(clipMaxX, px0 + cellPx)
                    let yStart = max(clipMinY, py0)
                    let yEnd = min(clipMaxY, py0 + cellPx)
                    guard xStart < xEnd, yStart < yEnd else { continue }
                    for py in yStart..<yEnd {
                        for px in xStart..<xEnd {
                            let cm = hasRoundedClips ? clipMask(px: Float(px) + 0.5, py: Float(py) + 0.5) : 1.0
                            let sa = baseAlpha * cm
                            if sa > 0.0005 {
                                blendPixel(x: px, y: py, sr: sr, sg: sg, sb: sb, sa: sa)
                            }
                        }
                    }
                }
            }
            penX += advance
        }
    }

    // MARK: - Image Rendering (SVG Vector + Bilinear Bitmap Sampling + Tint)

    internal enum AssetRenderingIntent {
        case template
        case original
    }

    internal struct LoadedSVGAsset {
        let data: Data
        let renderingIntent: AssetRenderingIntent?
    }

    private mutating func drawImage(
        rect: PikiRect,
        assetName: String?,
        base64PNG: String?,
        contentMode: String,
        tintColor: PikiColor?
    ) {
        guard currentOpacity > 0.0005, rect.width > 0, rect.height > 0 else { return }

        // 0. SF Symbols ("sf:...") and calibrated Piki chrome icons ("piki:...") render directly without scanning asset catalogs
        if (base64PNG == nil || base64PNG?.isEmpty == true),
           let assetName, assetName.hasPrefix("sf:") || assetName.hasPrefix("piki:") {
            drawSymbolFallback(rect: rect, symbolName: assetName, tintColor: tintColor)
            return
        }

        // 1. Prefer crisp vector SVG rasterization when an SVG asset exists
        if (base64PNG == nil || base64PNG?.isEmpty == true),
           let assetName, !assetName.isEmpty,
           let svgAsset = loadAssetSVGData(named: assetName) {
            drawSVGImage(
                svgAsset: svgAsset,
                rect: rect,
                contentMode: contentMode,
                tintColor: tintColor
            )
            return
        }

        var imageData: Data?
        if let base64PNG, !base64PNG.isEmpty {
            imageData = Data(base64Encoded: base64PNG)
        }
        if imageData == nil, let assetName, !assetName.isEmpty {
            imageData = loadAssetImageData(named: assetName)
        }

        guard let data = imageData, !data.isEmpty else {
            // If no bitmap file exists, render a crisp SF Symbol glyph fallback if assetName is provided
            if let assetName, !assetName.isEmpty {
                drawSymbolFallback(rect: rect, symbolName: assetName, tintColor: tintColor)
            }
            return
        }

        // Handle raw SVG bytes supplied via base64 or direct file path
        if SVGRasterizer.isSVGData(data) {
            drawSVGImage(
                svgAsset: LoadedSVGAsset(data: data, renderingIntent: nil),
                rect: rect,
                contentMode: contentMode,
                tintColor: tintColor
            )
            return
        }

        var imgW: Int32 = 0
        var imgH: Int32 = 0
        let decoded: UnsafeMutablePointer<UInt8>? = data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return nil }
            return piki_decode_image_rgba(base, Int32(rawBuf.count), &imgW, &imgH)
        }

        guard let imgPtr = decoded, imgW > 0, imgH > 0 else {
            if let imgPtr = decoded {
                piki_free(imgPtr)
            }
            return
        }
        defer { piki_free(imgPtr) }

        let srcW = Int(imgW)
        let srcH = Int(imgH)
        drawRGBAImage(
            imgPtr: imgPtr,
            srcW: srcW,
            srcH: srcH,
            rect: rect,
            contentMode: contentMode,
            tintColor: tintColor
        )
    }

    private mutating func drawRGBAImage(
        imgPtr: UnsafePointer<UInt8>,
        srcW: Int,
        srcH: Int,
        rect: PikiRect,
        contentMode: String,
        tintColor: PikiColor?
    ) {
        let dstX = Float(rect.x * scale)
        let dstY = Float(rect.y * scale)
        let dstW = Float(rect.width * scale)
        let dstH = Float(rect.height * scale)

        let drawRectX: Float
        let drawRectY: Float
        let drawRectW: Float
        let drawRectH: Float

        let mode = contentMode.lowercased()
        if mode == "fill" || mode == "aspectfill" {
            let s = max(dstW / Float(srcW), dstH / Float(srcH))
            drawRectW = Float(srcW) * s
            drawRectH = Float(srcH) * s
            drawRectX = dstX + (dstW - drawRectW) * 0.5
            drawRectY = dstY + (dstH - drawRectH) * 0.5
        } else if mode == "stretch" || mode == "scaletofill" {
            drawRectX = dstX
            drawRectY = dstY
            drawRectW = dstW
            drawRectH = dstH
        } else {
            // aspectFit (default)
            let s = min(dstW / Float(srcW), dstH / Float(srcH))
            drawRectW = Float(srcW) * s
            drawRectH = Float(srcH) * s
            drawRectX = dstX + (dstW - drawRectW) * 0.5
            drawRectY = dstY + (dstH - drawRectH) * 0.5
        }

        // Clip destination to rect bounds intersected with active clip bounds
        let rectMinX = max(clipMinX, Int(floor(dstX)))
        let rectMinY = max(clipMinY, Int(floor(dstY)))
        let rectMaxX = min(clipMaxX, Int(ceil(dstX + dstW)))
        let rectMaxY = min(clipMaxY, Int(ceil(dstY + dstH)))

        let startX = max(rectMinX, Int(floor(drawRectX)))
        let startY = max(rectMinY, Int(floor(drawRectY)))
        let endX = min(rectMaxX, Int(ceil(drawRectX + drawRectW)))
        let endY = min(rectMaxY, Int(ceil(drawRectY + drawRectH)))
        guard startX < endX, startY < endY, drawRectW > 0, drawRectH > 0 else { return }

        let hasRoundedClips = !roundedClips.isEmpty
        let invW = Float(srcW) / drawRectW
        let invH = Float(srcH) / drawRectH

        for y in startY..<endY {
            let py = Float(y) + 0.5
            let sy = (py - drawRectY) * invH - 0.5
            let y0 = max(0, min(srcH - 1, Int(floor(sy))))
            let y1 = max(0, min(srcH - 1, y0 + 1))
            let fy = Self.clamp01(sy - Float(y0))
            let invFY = 1.0 - fy

            for x in startX..<endX {
                let px = Float(x) + 0.5
                let sx = (px - drawRectX) * invW - 0.5
                let x0 = max(0, min(srcW - 1, Int(floor(sx))))
                let x1 = max(0, min(srcW - 1, x0 + 1))
                let fx = Self.clamp01(sx - Float(x0))
                let invFX = 1.0 - fx

                let i00 = (y0 * srcW + x0) * 4
                let i10 = (y0 * srcW + x1) * 4
                let i01 = (y1 * srcW + x0) * 4
                let i11 = (y1 * srcW + x1) * 4

                let w00 = invFX * invFY
                let w10 = fx * invFY
                let w01 = invFX * fy
                let w11 = fx * fy

                let a = (Float(imgPtr[i00 + 3]) * w00 + Float(imgPtr[i10 + 3]) * w10 +
                         Float(imgPtr[i01 + 3]) * w01 + Float(imgPtr[i11 + 3]) * w11) * (1.0 / 255.0)
                if a <= 0.001 { continue }

                let sr: Float
                let sg: Float
                let sb: Float
                let finalA: Float

                if let tint = tintColor {
                    sr = Float(tint.r)
                    sg = Float(tint.g)
                    sb = Float(tint.b)
                    finalA = a * Float(tint.a) * currentOpacity
                } else {
                    sr = (Float(imgPtr[i00]) * w00 + Float(imgPtr[i10]) * w10 +
                          Float(imgPtr[i01]) * w01 + Float(imgPtr[i11]) * w11) * (1.0 / 255.0)
                    sg = (Float(imgPtr[i00 + 1]) * w00 + Float(imgPtr[i10 + 1]) * w10 +
                          Float(imgPtr[i01 + 1]) * w01 + Float(imgPtr[i11 + 1]) * w11) * (1.0 / 255.0)
                    sb = (Float(imgPtr[i00 + 2]) * w00 + Float(imgPtr[i10 + 2]) * w10 +
                          Float(imgPtr[i01 + 2]) * w01 + Float(imgPtr[i11 + 2]) * w11) * (1.0 / 255.0)
                    finalA = a * currentOpacity
                }

                let cm = hasRoundedClips ? clipMask(px: px, py: py) : 1.0
                let sa = finalA * cm
                if sa > 0.0005 {
                    blendPixel(x: x, y: y, sr: sr, sg: sg, sb: sb, sa: sa)
                }
            }
        }
    }

    private mutating func drawSVGImage(
        svgAsset: LoadedSVGAsset,
        rect: PikiRect,
        contentMode: String,
        tintColor: PikiColor?
    ) {
        guard let doc = SVGAssetCache.shared.parseDocument(for: svgAsset.data) else { return }

        let effectiveTint: PikiColor?
        switch svgAsset.renderingIntent {
        case .original:
            effectiveTint = nil
        case .template:
            effectiveTint = tintColor
        case nil:
            // Preserve multi-color SVG palettes (e.g. brand logos), tint single-color/template icons
            effectiveTint = doc.isMonochrome ? tintColor : nil
        }

        let targetW = max(1, Int(ceil(rect.width * scale)))
        let targetH = max(1, Int(ceil(rect.height * scale)))
        guard targetW <= 8192, targetH <= 8192 else { return }

        let svgPixels = SVGAssetCache.shared.renderRGBA(
            svgData: svgAsset.data,
            document: doc,
            width: targetW,
            height: targetH,
            contentMode: contentMode,
            tintColor: effectiveTint
        )
        guard svgPixels.count == targetW * targetH * 4 else { return }

        let dstOriginX = Int((rect.x * scale).rounded())
        let dstOriginY = Int((rect.y * scale).rounded())
        let startX = max(clipMinX, dstOriginX)
        let startY = max(clipMinY, dstOriginY)
        let endX = min(clipMaxX, dstOriginX + targetW)
        let endY = min(clipMaxY, dstOriginY + targetH)
        guard startX < endX, startY < endY else { return }

        let hasRoundedClips = !roundedClips.isEmpty
        for y in startY..<endY {
            let sy = y - dstOriginY
            let py = Float(y) + 0.5
            let srcRowOffset = sy * targetW
            for x in startX..<endX {
                let sx = x - dstOriginX
                let srcIdx = (srcRowOffset + sx) * 4
                let alphaByte = svgPixels[srcIdx + 3]
                if alphaByte == 0 { continue }

                let a = Float(alphaByte) * (1.0 / 255.0)
                let cm = hasRoundedClips ? clipMask(px: Float(x) + 0.5, py: py) : 1.0
                let sa = a * currentOpacity * cm
                if sa > 0.0005 {
                    let sr = Float(svgPixels[srcIdx]) * (1.0 / 255.0)
                    let sg = Float(svgPixels[srcIdx + 1]) * (1.0 / 255.0)
                    let sb = Float(svgPixels[srcIdx + 2]) * (1.0 / 255.0)
                    blendPixel(x: x, y: y, sr: sr, sg: sg, sb: sb, sa: sa)
                }
            }
        }
    }

    internal func loadAssetSVGData(named name: String) -> LoadedSVGAsset? {
        if name.hasPrefix("sf:") { return nil }
        let fm = FileManager.default

        // 1. Exact file path
        if name.lowercased().hasSuffix(".svg"), fm.fileExists(atPath: name),
           let data = try? Data(contentsOf: URL(fileURLWithPath: name)), !data.isEmpty {
            return LoadedSVGAsset(data: data, renderingIntent: nil)
        }

        return AssetResourceCache.shared.loadSVG(
            named: name,
            colorScheme: colorScheme,
            resourceDirs: resourceDirs
        ) { setDir in
            self.loadSVGFromImageset(at: setDir)
        }
    }

    private func loadSVGFromImageset(at setDir: String) -> LoadedSVGAsset? {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: setDir) else { return nil }
        let svgFiles = items.filter { $0.lowercased().hasSuffix(".svg") }.sorted()
        guard !svgFiles.isEmpty else { return nil }

        var intent: AssetRenderingIntent?
        var preferredFilename: String?

        let contentsPath = (setDir as NSString).appendingPathComponent("Contents.json")
        if let jsonData = try? Data(contentsOf: URL(fileURLWithPath: contentsPath)),
           let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
            if let props = root["properties"] as? [String: Any],
               let rawIntent = props["template-rendering-intent"] as? String {
                switch rawIntent.lowercased() {
                case "template": intent = .template
                case "original": intent = .original
                default: break
                }
            }

            if let images = root["images"] as? [[String: Any]] {
                var universalSVG: String?
                var darkSVG: String?
                var lightSVG: String?

                for entry in images {
                    guard let filename = entry["filename"] as? String,
                          filename.lowercased().hasSuffix(".svg") else {
                        continue
                    }
                    if let appearances = entry["appearances"] as? [[String: Any]], !appearances.isEmpty {
                        let isDark = appearances.contains {
                            ($0["appearance"] as? String)?.lowercased() == "luminosity"
                                && ($0["value"] as? String)?.lowercased() == "dark"
                        }
                        let isLight = appearances.contains {
                            ($0["appearance"] as? String)?.lowercased() == "luminosity"
                                && ($0["value"] as? String)?.lowercased() == "light"
                        }
                        if isDark && darkSVG == nil { darkSVG = filename }
                        else if isLight && lightSVG == nil { lightSVG = filename }
                    } else if universalSVG == nil {
                        universalSVG = filename
                    }
                }

                if colorScheme == .dark {
                    preferredFilename = darkSVG ?? universalSVG ?? lightSVG
                } else {
                    preferredFilename = lightSVG ?? universalSVG ?? darkSVG
                }
            }
        }

        let chosen = preferredFilename ?? svgFiles.first!
        let filePath = (setDir as NSString).appendingPathComponent(chosen)
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: filePath)), !data.isEmpty else {
            return nil
        }
        return LoadedSVGAsset(data: data, renderingIntent: intent)
    }

    internal func loadAssetImageData(named name: String) -> Data? {
        if name.hasPrefix("sf:") { return nil }
        let fm = FileManager.default
        if fm.fileExists(atPath: name) {
            return try? Data(contentsOf: URL(fileURLWithPath: name))
        }

        return AssetResourceCache.shared.loadImageData(
            named: name,
            resourceDirs: resourceDirs
        )
    }

    private mutating func drawSymbolFallback(rect: PikiRect, symbolName: String, tintColor: PikiColor?) {
        let color = tintColor ?? PikiColor(r: 0.55, g: 0.55, b: 0.6, a: 1.0)

        // Calibrated status-bar Wi-Fi icon bypasses SF Symbol optical padding so it matches iOS status bar pixels exactly.
        if symbolName == "piki:statusbar-wifi", let svg = Self.builtInSFSymbolSVG(for: "wifi") {
            let asset = LoadedSVGAsset(data: Data(svg.utf8), renderingIntent: .template)
            drawSVGImage(svgAsset: asset, rect: rect, contentMode: "aspectFit", tintColor: color)
            return
        }

        let stripped = symbolName.hasPrefix("sf:") ? String(symbolName.dropFirst(3)) : symbolName
        let lower = stripped.lowercased()

        let pointSize = max(10.0, min(rect.width, rect.height) * 0.86)
        if let native = NativeSFSymbolCache.shared.render(symbolName: stripped, pointSize: pointSize, scale: scale) {
            native.rgba.withUnsafeBufferPointer { buf in
                if let ptr = buf.baseAddress {
                    drawRGBAImage(
                        imgPtr: ptr,
                        srcW: native.width,
                        srcH: native.height,
                        rect: rect,
                        contentMode: "aspectFit",
                        tintColor: color
                    )
                }
            }
            return
        }

        if let svg = Self.builtInSFSymbolSVG(for: lower) {
            let asset = LoadedSVGAsset(data: Data(svg.utf8), renderingIntent: .template)
            drawSVGImage(svgAsset: asset, rect: rect, contentMode: "aspectFit", tintColor: color)
            return
        }

        let glyph: String
        if lower.contains("plus") { glyph = "+" }
        else if lower.contains("minus") { glyph = "-" }
        else if lower.contains("xmark") || lower.contains("close") { glyph = "x" }
        else if lower.contains("checkmark") || lower.contains("check") { glyph = "v" }
        else if lower.contains("chevron.right") || lower.contains("arrow.right") { glyph = ">" }
        else if lower.contains("chevron.left") || lower.contains("arrow.left") { glyph = "<" }
        else if lower.contains("star") { glyph = "*" }
        else if lower.contains("magnifyingglass") || lower.contains("search") { glyph = "O" }
        else if lower.contains("info") { glyph = "i" }
        else if lower.contains("question") { glyph = "?" }
        else {
            let cr = min(rect.width, rect.height) * 0.25
            drawStrokeRect(rect: rect, color: color, lineWidth: 1.5, cornerRadius: cr)
            return
        }

        let size = max(min(rect.width, rect.height) * 0.72, 10.0)
        drawText(
            rect: rect,
            text: glyph,
            fontFamily: nil,
            fontSize: size,
            weight: .semibold,
            italic: false,
            color: color,
            alignment: .center,
            lineLimit: 1
        )
    }

    private static func builtInSFSymbolSVG(for lower: String) -> String? {
        switch lower {
        case "eye.slash", "eye.slash.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">
              <path d="M2 12 C4.8 7.5 8.2 5.5 12 5.5 C15.8 5.5 19.2 7.5 22 12 C19.2 16.5 15.8 18.5 12 18.5 C8.2 18.5 4.8 16.5 2 12 Z"/>
              <circle cx="12" cy="12" r="3.1"/>
              <line x1="3.5" y1="3.5" x2="20.5" y2="20.5"/>
            </svg>
            """
        case "eye", "eye.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">
              <path d="M2 12 C4.8 7.5 8.2 5.5 12 5.5 C15.8 5.5 19.2 7.5 22 12 C19.2 16.5 15.8 18.5 12 18.5 C8.2 18.5 4.8 16.5 2 12 Z"/>
              <circle cx="12" cy="12" r="3.2"/>
            </svg>
            """
        case "applelogo", "apple.logo":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#000">
              <path d="M16.4 12.6 C16.4 10.2 18.4 9.0 18.5 8.9 C17.4 7.3 15.6 7.0 15.0 7.0 C13.5 6.8 12.1 7.9 11.4 7.9 C10.6 7.9 9.5 7.0 8.3 7.0 C6.7 7.0 5.3 7.9 4.5 9.4 C2.8 12.3 4.1 16.5 5.7 18.8 C6.5 19.9 7.5 21.2 8.7 21.1 C9.9 21.1 10.4 20.3 11.8 20.3 C13.2 20.3 13.7 21.1 14.9 21.1 C16.2 21.1 17.0 19.9 17.8 18.8 C18.7 17.4 19.1 16.1 19.1 16.0 C19.1 16.0 16.4 15.0 16.4 12.6 Z"/>
              <path d="M14.1 5.4 C14.8 4.6 15.2 3.5 15.1 2.4 C14.1 2.4 12.9 3.0 12.2 3.9 C11.6 4.6 11.1 5.7 11.2 6.8 C12.3 6.9 13.4 6.2 14.1 5.4 Z"/>
            </svg>
            """
        case "chevron.left":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
              <polyline points="15 5 8 12 15 19"/>
            </svg>
            """
        case "chevron.right":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
              <polyline points="9 5 16 12 9 19"/>
            </svg>
            """
        case "xmark":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.1" stroke-linecap="round">
              <line x1="6" y1="6" x2="18" y2="18"/><line x1="18" y1="6" x2="6" y2="18"/>
            </svg>
            """
        case "checkmark":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
              <polyline points="4.5 12.5 9.5 17.5 19.5 6.5"/>
            </svg>
            """
        case "plus":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.1" stroke-linecap="round">
              <line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/>
            </svg>
            """
        case "magnifyingglass":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.0" stroke-linecap="round">
              <circle cx="10.5" cy="10.5" r="6.5"/><line x1="15.5" y1="15.5" x2="20.5" y2="20.5"/>
            </svg>
            """
        case "arrow.left", "arrow.backward":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round">
              <line x1="19" y1="12" x2="5" y2="12"/><polyline points="11 6 5 12 11 18"/>
            </svg>
            """
        case "arrow.right", "arrow.forward":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round">
              <line x1="5" y1="12" x2="19" y2="12"/><polyline points="13 6 19 12 13 18"/>
            </svg>
            """
        case "arrow.up":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round">
              <line x1="12" y1="19" x2="12" y2="5"/><polyline points="6 11 12 5 18 11"/>
            </svg>
            """
        case "arrow.down":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round">
              <line x1="12" y1="5" x2="12" y2="19"/><polyline points="6 13 12 19 18 13"/>
            </svg>
            """
        case "chevron.up":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
              <polyline points="5 15 12 8 19 15"/>
            </svg>
            """
        case "chevron.down":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
              <polyline points="5 9 12 16 19 9"/>
            </svg>
            """
        case "gear", "gearshape", "gearshape.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <circle cx="12" cy="12" r="3.2"/>
              <circle cx="12" cy="12" r="7.2"/>
              <line x1="12" y1="2.5" x2="12" y2="4.8"/><line x1="12" y1="19.2" x2="12" y2="21.5"/>
              <line x1="2.5" y1="12" x2="4.8" y2="12"/><line x1="19.2" y1="12" x2="21.5" y2="12"/>
              <line x1="5.2" y1="5.2" x2="6.9" y2="6.9"/><line x1="17.1" y1="17.1" x2="18.8" y2="18.8"/>
              <line x1="18.8" y1="5.2" x2="17.1" y2="6.9"/><line x1="6.9" y1="17.1" x2="5.2" y2="18.8"/>
            </svg>
            """
        case "bell", "bell.badge":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round">
              <path d="M18.2 14.8 V10.2 C18.2 6.6 15.5 3.8 12 3.8 C8.5 3.8 5.8 6.6 5.8 10.2 V14.8 L3.8 17.4 H20.2 L18.2 14.8 Z"/>
              <path d="M9.6 19.6 C10.3 21.0 13.7 21.0 14.4 19.6"/>
            </svg>
            """
        case "bell.fill", "bell.badge.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#000" stroke="#000" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round">
              <path d="M18.2 14.8 V10.2 C18.2 6.6 15.5 3.8 12 3.8 C8.5 3.8 5.8 6.6 5.8 10.2 V14.8 L3.8 17.4 H20.2 L18.2 14.8 Z"/>
              <path d="M9.6 19.4 C10.3 21.0 13.7 21.0 14.4 19.4 Z"/>
            </svg>
            """
        case "person", "person.crop.circle":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <circle cx="12" cy="8" r="3.6"/>
              <path d="M5 20 C5.5 16.2 8.2 14.2 12 14.2 C15.8 14.2 18.5 16.2 19 20"/>
            </svg>
            """
        case "person.fill", "person.crop.circle.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#000" stroke="none">
              <circle cx="12" cy="7.2" r="4.6"/>
              <path d="M2.2 21.0 C2.2 15.6 6.2 12.6 12 12.6 C17.8 12.6 21.8 15.6 21.8 21.0 C21.8 21.8 21.1 22.4 20.2 22.4 H3.8 C2.9 22.4 2.2 21.8 2.2 21.0 Z"/>
            </svg>
            """
        case "person.2", "person.2.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <circle cx="9.2" cy="8.2" r="3.2"/>
              <path d="M3.5 19.5 C4 16.2 6.3 14.5 9.2 14.5 C12.1 14.5 14.4 16.2 14.9 19.5"/>
              <circle cx="16.5" cy="9.2" r="2.5"/>
              <path d="M16.5 14.5 C18.8 14.7 20.4 16.1 20.8 18.8"/>
            </svg>
            """
        case "house", "house.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <polyline points="3.5 11.5 12 4 20.5 11.5"/>
              <path d="M6 10.5 V19.5 H18 V10.5"/>
            </svg>
            """
        case "hanger":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <path d="M12 10 V8.5 C12 7.2 13.8 6.8 13.8 5.4 C13.8 4.3 13 3.5 12 3.5 C11 3.5 10.2 4.3 10.2 5.2"/>
              <path d="M12 10 L3.5 16.5 C2.8 17 3.2 18.2 4.1 18.2 H19.9 C20.8 18.2 21.2 17 20.5 16.5 L12 10 Z"/>
            </svg>
            """
        case "tshirt", "tshirt.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <path d="M8.5 4.5 L4 7 L5.8 11 L8 10 V19.5 H16 V10 L18.2 11 L20 7 L15.5 4.5 C14.5 6.2 9.5 6.2 8.5 4.5 Z"/>
            </svg>
            """
        case "camera", "camera.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <path d="M4 8.5 H7.2 L8.8 6 H15.2 L16.8 8.5 H20 V19 H4 Z"/>
              <circle cx="12" cy="13.5" r="3.2"/>
            </svg>
            """
        case "photo", "photo.fill", "photo.on.rectangle", "photo.on.rectangle.angled":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <rect x="3.5" y="5" width="17" height="14" rx="2"/>
              <circle cx="8.5" cy="9.5" r="1.4"/>
              <polyline points="4.5 17 9.5 12.5 13 15.5 16 12.5 19.5 16.5"/>
            </svg>
            """
        case "ellipsis", "ellipsis.circle":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#000">
              <circle cx="6" cy="12" r="1.8"/><circle cx="12" cy="12" r="1.8"/><circle cx="18" cy="12" r="1.8"/>
            </svg>
            """
        case "slider.horizontal.3":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.55" stroke-linecap="round" stroke-linejoin="round">
              <line x1="3.1" y1="6.4" x2="13.0" y2="6.4"/><circle cx="15.1" cy="6.4" r="2.05"/><line x1="17.2" y1="6.4" x2="20.9" y2="6.4"/>
              <line x1="3.1" y1="12.0" x2="6.8" y2="12.0"/><circle cx="8.9" cy="12.0" r="2.05"/><line x1="11.0" y1="12.0" x2="20.9" y2="12.0"/>
              <line x1="3.1" y1="17.6" x2="13.0" y2="17.6"/><circle cx="15.1" cy="17.6" r="2.05"/><line x1="17.2" y1="17.6" x2="20.9" y2="17.6"/>
            </svg>
            """
        case "line.3.horizontal.decrease", "line.3.horizontal.decrease.circle":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round">
              <line x1="3.5" y1="7" x2="20.5" y2="7"/>
              <line x1="6.5" y1="12" x2="17.5" y2="12"/>
              <line x1="9.5" y1="17" x2="14.5" y2="17"/>
            </svg>
            """
        case "heart":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <path d="M12 20 C12 20 4 14.8 4 9.2 C4 6.5 6.1 4.5 8.5 4.5 C10.1 4.5 11.4 5.4 12 6.6 C12.6 5.4 13.9 4.5 15.5 4.5 C17.9 4.5 20 6.5 20 9.2 C20 14.8 12 20 12 20 Z"/>
            </svg>
            """
        case "heart.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#000">
              <path d="M12 20 C12 20 4 14.8 4 9.2 C4 6.5 6.1 4.5 8.5 4.5 C10.1 4.5 11.4 5.4 12 6.6 C12.6 5.4 13.9 4.5 15.5 4.5 C17.9 4.5 20 6.5 20 9.2 C20 14.8 12 20 12 20 Z"/>
            </svg>
            """
        case "bubble.right", "bubble.left", "message", "message.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <path d="M4.5 6.5 C4.5 5.4 5.4 4.5 6.5 4.5 H17.5 C18.6 4.5 19.5 5.4 19.5 6.5 V14.5 C19.5 15.6 18.6 16.5 17.5 16.5 H9.5 L5.5 19.5 V16.5 H6.5 C5.4 16.5 4.5 15.6 4.5 14.5 Z"/>
            </svg>
            """
        case "sparkles", "sparkle", "wand.and.stars":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <path d="M12 3 L13.8 9.2 L20 11 L13.8 12.8 L12 19 L10.2 12.8 L4 11 L10.2 9.2 Z"/>
            </svg>
            """
        case "star":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <polygon points="12 3.5 14.6 9 20.5 9.7 16.1 13.8 17.3 19.7 12 16.8 6.7 19.7 7.9 13.8 3.5 9.7 9.4 9"/>
            </svg>
            """
        case "star.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#000">
              <polygon points="12 3.5 14.6 9 20.5 9.7 16.1 13.8 17.3 19.7 12 16.8 6.7 19.7 7.9 13.8 3.5 9.7 9.4 9"/>
            </svg>
            """
        case "line.3.horizontal":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.0" stroke-linecap="round">
              <line x1="4" y1="7" x2="20" y2="7"/><line x1="4" y1="12" x2="20" y2="12"/><line x1="4" y1="17" x2="20" y2="17"/>
            </svg>
            """
        case "square.on.square", "square.fill.on.square.fill", "rectangle.on.rectangle", "square.stack", "square.stack.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <rect x="4" y="4" width="11.5" height="11.5" rx="2"/>
              <path d="M9.5 19.5 H17.5 C18.6 19.5 19.5 18.6 19.5 17.5 V9.5"/>
            </svg>
            """
        case "square.grid.2x2", "square.grid.2x2.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <rect x="4" y="4" width="6.5" height="6.5" rx="1.5"/>
              <rect x="13.5" y="4" width="6.5" height="6.5" rx="1.5"/>
              <rect x="4" y="13.5" width="6.5" height="6.5" rx="1.5"/>
              <rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.5"/>
            </svg>
            """
        case "lock", "lock.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <rect x="5" y="11" width="14" height="9.5" rx="2"/>
              <path d="M8.5 11 V7.8 C8.5 5.8 10.1 4.2 12 4.2 C13.9 4.2 15.5 5.8 15.5 7.8 V11"/>
            </svg>
            """
        case "key", "key.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <circle cx="8" cy="12" r="3.5"/>
              <line x1="11.5" y1="12" x2="20" y2="12"/>
              <line x1="17" y1="12" x2="17" y2="15.2"/>
              <line x1="20" y1="12" x2="20" y2="14.5"/>
            </svg>
            """
        case "trash":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round">
              <line x1="3.5" y1="6.2" x2="20.5" y2="6.2"/>
              <path d="M8.8 6.2 V4.2 C8.8 3.5 9.3 3 10 3 H14 C14.7 3 15.2 3.5 15.2 4.2 V6.2"/>
              <path d="M5.6 6.2 L6.7 19.6 C6.8 20.5 7.5 21.2 8.4 21.2 H15.6 C16.5 21.2 17.2 20.5 17.3 19.6 L18.4 6.2"/>
              <line x1="9.6" y1="9.6" x2="10.0" y2="17.8"/>
              <line x1="12.0" y1="9.6" x2="12.0" y2="17.8"/>
              <line x1="14.4" y1="9.6" x2="14.0" y2="17.8"/>
            </svg>
            """
        case "trash.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
              <path d="M3.5 6.2 H20.5" stroke="#000" stroke-width="1.7" stroke-linecap="round"/>
              <path d="M8.8 6.2 V4.2 C8.8 3.5 9.3 3 10 3 H14 C14.7 3 15.2 3.5 15.2 4.2 V6.2" fill="none" stroke="#000" stroke-width="1.7"/>
              <path d="M5.6 7.4 L6.7 19.6 C6.8 20.5 7.5 21.2 8.4 21.2 H15.6 C16.5 21.2 17.2 20.5 17.3 19.6 L18.4 7.4 Z" fill="#000"/>
            </svg>
            """
        case "pencil", "square.and.pencil":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <path d="M4.5 19.5 L5.5 15.5 L16.2 4.8 L19.2 7.8 L8.5 18.5 Z"/>
            </svg>
            """
        case "checkmark.circle", "checkmark.circle.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <circle cx="12" cy="12" r="8.5"/><polyline points="8.2 12.2 10.8 14.8 16 9.4"/>
            </svg>
            """
        case "xmark.circle", "xmark.circle.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round">
              <circle cx="12" cy="12" r="8.5"/><line x1="9" y1="9" x2="15" y2="15"/><line x1="15" y1="9" x2="9" y2="15"/>
            </svg>
            """
        case "plus.circle", "plus.circle.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round">
              <circle cx="12" cy="12" r="8.5"/><line x1="12" y1="8" x2="12" y2="16"/><line x1="8" y1="12" x2="16" y2="12"/>
            </svg>
            """
        case "info.circle", "info.circle.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round">
              <circle cx="12" cy="12" r="8.5"/><line x1="12" y1="11" x2="12" y2="16"/><circle cx="12" cy="8" r="0.9" fill="#000"/>
            </svg>
            """
        case "exclamationmark.triangle", "exclamationmark.triangle.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <path d="M12 4 L21 19.5 H3 Z"/><line x1="12" y1="10" x2="12" y2="14.2"/><circle cx="12" cy="16.8" r="0.8" fill="#000"/>
            </svg>
            """
        case "square.and.arrow.up", "square.and.arrow.up.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <line x1="12" y1="15" x2="12" y2="3.5"/><polyline points="8 7.5 12 3.5 16 7.5"/>
              <path d="M5.5 11.5 V19 C5.5 20.1 6.4 21 7.5 21 H16.5 C17.6 21 18.5 20.1 18.5 19 V11.5"/>
            </svg>
            """
        case "person.badge.plus", "person.crop.circle.badge.plus":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <circle cx="9.8" cy="7.6" r="3.6"/>
              <path d="M2.8 19.8 C3.3 15.8 6.2 13.6 9.8 13.6 C11.7 13.6 13.3 14.2 14.5 15.2"/>
              <line x1="18.2" y1="13.2" x2="18.2" y2="20.4"/><line x1="14.6" y1="16.8" x2="21.8" y2="16.8"/>
            </svg>
            """
        case "arrow.up.right":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.0" stroke-linecap="round" stroke-linejoin="round">
              <line x1="6.5" y1="17.5" x2="17.5" y2="6.5"/><polyline points="9 6.5 17.5 6.5 17.5 15"/>
            </svg>
            """
        case "envelope", "envelope.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <rect x="3.5" y="5.5" width="17" height="13" rx="2"/>
              <polyline points="4.5 6.8 12 13 19.5 6.8"/>
            </svg>
            """
        case "doc.text", "doc.text.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <path d="M6 3.5 H14 L18.5 8 V20.5 H6 Z"/>
              <line x1="9" y1="11.5" x2="15.5" y2="11.5"/><line x1="9" y1="15" x2="15.5" y2="15"/>
            </svg>
            """
        case "shield", "shield.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <path d="M12 3.5 L19 6.5 V12 C19 16.5 15.8 19.8 12 21 C8.2 19.8 5 16.5 5 12 V6.5 Z"/>
            </svg>
            """
        case "checkmark.square", "checkmark.square.fill":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <rect x="4" y="4" width="16" height="16" rx="3"/><polyline points="8.2 12.2 10.8 14.8 16 9.4"/>
            </svg>
            """
        case "square":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              <rect x="4" y="4" width="16" height="16" rx="3"/>
            </svg>
            """
        case "progress.spinner":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2.1" stroke-linecap="round">
              <line x1="12" y1="3.2" x2="12" y2="7.2" opacity="0.95"/>
              <line x1="18.2" y1="5.8" x2="15.4" y2="8.6" opacity="0.82"/>
              <line x1="20.8" y1="12" x2="16.8" y2="12" opacity="0.68"/>
              <line x1="18.2" y1="18.2" x2="15.4" y2="15.4" opacity="0.56"/>
              <line x1="12" y1="20.8" x2="12" y2="16.8" opacity="0.45"/>
              <line x1="5.8" y1="18.2" x2="8.6" y2="15.4" opacity="0.35"/>
              <line x1="3.2" y1="12" x2="7.2" y2="12" opacity="0.28"/>
              <line x1="5.8" y1="5.8" x2="8.6" y2="8.6" opacity="0.22"/>
            </svg>
            """
        case "wifi":
            return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 22 16" fill="none" stroke="#000" stroke-width="2.75" stroke-linecap="round">
              <path d="M1.6 5.2 C6.8 0.1 15.2 0.1 20.4 5.2"/>
              <path d="M5.0 8.8 C8.3 5.5 13.7 5.5 17.0 8.8"/>
              <path d="M8.3 12.6 C9.8 11.1 12.2 11.1 13.7 12.6 L11.5 15.1 C11.2 15.4 10.8 15.4 10.5 15.1 Z" fill="#000" stroke="#000" stroke-width="1.15" stroke-linejoin="round"/>
            </svg>
            """
        default:
            return nil
        }
    }

    // MARK: - Tap Indicator

    mutating func drawTapIndicator(x: Double, y: Double) {
        let r: Double = 18.0
        let indicatorRect = PikiRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
        drawFillRect(
            rect: indicatorRect,
            color: PikiColor(r: 0.23, g: 0.51, b: 0.96, a: 0.22),
            cornerRadius: r
        )
        drawStrokeRect(
            rect: indicatorRect,
            color: PikiColor(r: 0.23, g: 0.51, b: 0.96, a: 0.78),
            lineWidth: 2.0,
            cornerRadius: r
        )
    }
}

/// Thread-safe process-wide index and content cache for image & SVG assets inside `resourceDirs`.
/// Eliminates repeated recursive `FileManager.enumerator` directory walks on every rasterized frame.
private final class AssetResourceCache: @unchecked Sendable {
    static let shared = AssetResourceCache()

    private struct DirIndex {
        /// Lowercased `<name>.imageset` -> ordered full paths of matching `.imageset` folders.
        var imagesets: [String: [String]] = [:]
    }

    private let lock = NSLock()
    private var dirIndices: [String: DirIndex] = [:]
    private var svgCache: [String: RasterCanvas.LoadedSVGAsset?] = [:]
    private var imageDataCache: [String: Data?] = [:]

    private init() {}

    private func index(for dir: String) -> DirIndex {
        lock.lock()
        if let existing = dirIndices[dir] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        var built = DirIndex()
        let fm = FileManager.default
        if let enumerator = fm.enumerator(atPath: dir) {
            while let rel = enumerator.nextObject() as? String {
                let lastComp = (rel as NSString).lastPathComponent
                let lower = lastComp.lowercased()
                if lower == ".git" || lower == ".build" || lower == ".swiftpm" || lower == "node_modules" {
                    enumerator.skipDescendants()
                    continue
                }
                if lower.hasSuffix(".imageset") {
                    let full = (dir as NSString).appendingPathComponent(rel)
                    built.imagesets[lower, default: []].append(full)
                    enumerator.skipDescendants()
                }
            }
        }

        lock.lock()
        dirIndices[dir] = built
        lock.unlock()
        return built
    }

    func loadSVG(
        named name: String,
        colorScheme: ColorSchemeMode,
        resourceDirs: [String],
        imagesetLoader: (String) -> RasterCanvas.LoadedSVGAsset?
    ) -> RasterCanvas.LoadedSVGAsset? {
        guard !resourceDirs.isEmpty else { return nil }
        let cacheKey = "\(name)|\(colorScheme.rawValue)|\(resourceDirs.joined(separator: ":"))"

        lock.lock()
        if let hit = svgCache[cacheKey] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let fm = FileManager.default
        let lowerName = name.lowercased()
        let directCandidates = lowerName.hasSuffix(".svg") ? [name] : [name, "\(name).svg"]
        var resolved: RasterCanvas.LoadedSVGAsset?

        // 1. Direct SVG file in resourceDirs
        outerDirect: for dir in resourceDirs {
            for candidate in directCandidates {
                guard candidate.lowercased().hasSuffix(".svg") else { continue }
                let full = (dir as NSString).appendingPathComponent(candidate)
                if fm.fileExists(atPath: full),
                   let data = try? Data(contentsOf: URL(fileURLWithPath: full)), !data.isEmpty {
                    resolved = RasterCanvas.LoadedSVGAsset(data: data, renderingIntent: nil)
                    break outerDirect
                }
            }
        }

        // 2. Indexed .xcassets <name>.imageset folders
        if resolved == nil {
            let targetDirName = "\(lowerName).imageset"
            outerSet: for dir in resourceDirs {
                let idx = index(for: dir)
                if let setDirs = idx.imagesets[targetDirName] {
                    for setDir in setDirs {
                        if let asset = imagesetLoader(setDir) {
                            resolved = asset
                            break outerSet
                        }
                    }
                }
            }
        }

        lock.lock()
        svgCache[cacheKey] = resolved
        lock.unlock()
        return resolved
    }

    func loadImageData(named name: String, resourceDirs: [String]) -> Data? {
        guard !resourceDirs.isEmpty else { return nil }
        let cacheKey = "\(name)|\(resourceDirs.joined(separator: ":"))"

        lock.lock()
        if let hit = imageDataCache[cacheKey] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let fm = FileManager.default
        let candidates = [
            name,
            "\(name)@2x.png",
            "\(name)@3x.png",
            "\(name).png",
            "\(name).jpg",
            "\(name).jpeg",
            "\(name).svg",
        ]
        let targetDirName = "\(name.lowercased()).imageset"
        var resolved: Data?

        outer: for dir in resourceDirs {
            for candidate in candidates {
                let full = (dir as NSString).appendingPathComponent(candidate)
                if fm.fileExists(atPath: full), let data = try? Data(contentsOf: URL(fileURLWithPath: full)) {
                    resolved = data
                    break outer
                }
            }
            let idx = index(for: dir)
            if let setDirs = idx.imagesets[targetDirName] {
                for setDir in setDirs {
                    if let items = try? fm.contentsOfDirectory(atPath: setDir) {
                        let imgFiles = items.filter {
                            let l = $0.lowercased()
                            return l.hasSuffix(".png") || l.hasSuffix(".jpg") || l.hasSuffix(".jpeg") || l.hasSuffix(".svg")
                        }.sorted()
                        let preferred = imgFiles.first { $0.lowercased().hasSuffix(".svg") }
                            ?? imgFiles.first { $0.contains("@2x") }
                            ?? imgFiles.first
                        if let file = preferred {
                            let p = (setDir as NSString).appendingPathComponent(file)
                            if let data = try? Data(contentsOf: URL(fileURLWithPath: p)) {
                                resolved = data
                                break outer
                            }
                        }
                    }
                }
            }
        }

        lock.lock()
        imageDataCache[cacheKey] = resolved
        lock.unlock()
        return resolved
    }
}

private final class NativeSFSymbolCache: @unchecked Sendable {
    static let shared = NativeSFSymbolCache()

    struct CachedGlyph {
        let width: Int
        let height: Int
        let rgba: [UInt8]
    }

    private let lock = NSLock()
    private var cache: [String: CachedGlyph?] = [:]
    private var sizeCache: [String: PikiSize?] = [:]

    func measure(symbolName: String, pointSize: Double) -> PikiSize? {
        let stripped = symbolName.hasPrefix("sf:") ? String(symbolName.dropFirst(3)) : symbolName
        guard !stripped.isEmpty else { return nil }
        let clampedPt = max(8.0, min(128.0, (pointSize * 2.0).rounded() / 2.0))
        let key = "\(stripped)|\(clampedPt)"

        lock.lock()
        if let existing = sizeCache[key] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        var outW: Double = 0
        var outH: Double = 0
        let ok = stripped.withCString { cstr in
            piki_measure_system_symbol(cstr, clampedPt, &outW, &outH)
        }
        let measured: PikiSize? = (ok != 0 && outW > 0.5 && outH > 0.5)
            ? PikiSize(width: outW, height: outH)
            : nil

        lock.lock()
        sizeCache[key] = measured
        lock.unlock()
        return measured
    }

    func render(symbolName: String, pointSize: Double, scale: Double) -> CachedGlyph? {
        guard !symbolName.isEmpty else { return nil }
        let bucketPt = max(10.0, min(96.0, (pointSize / 2.0).rounded() * 2.0))
        let bucketScale = max(2.0, min(3.0, scale.rounded()))
        let key = "\(symbolName)|\(Int(bucketPt))|\(Int(bucketScale))"

        lock.lock()
        if let existing = cache[key] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        var outW: Int32 = 0
        var outH: Int32 = 0
        let rawPtr: UnsafeMutablePointer<UInt8>? = symbolName.withCString { cstr in
            piki_render_system_symbol_rgba(cstr, bucketPt, bucketScale, &outW, &outH)
        }

        let rendered: CachedGlyph?
        if let ptr = rawPtr, outW > 0, outH > 0 {
            let count = Int(outW) * Int(outH) * 4
            let rgba = Array(UnsafeBufferPointer(start: ptr, count: count))
            piki_free(ptr)
            rendered = CachedGlyph(width: Int(outW), height: Int(outH), rgba: rgba)
        } else {
            if let ptr = rawPtr {
                piki_free(ptr)
            }
            rendered = nil
        }

        lock.lock()
        cache[key] = rendered
        lock.unlock()
        return rendered
    }
}
