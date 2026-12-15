import CPikiRaster
import Foundation
import PikiProtocol

/// High-quality software 2D rasterizer that renders a `DisplayList` into an RGBA8888 buffer or Retina PNG.
public struct PikiRasterizer: Sendable {
    public let resourceDirs: [String]

    public init(resourceDirs: [String] = []) {
        self.resourceDirs = resourceDirs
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
        scaleOverride: Double? = nil
    ) -> (pixels: [UInt8], width: Int, height: Int) {
        let scale = max(scaleOverride ?? displayList.scale, 1.0)
        let width = max(1, Int((displayList.width * scale).rounded()))
        let height = max(1, Int((displayList.height * scale).rounded()))

        let bg = displayList.colorScheme == .dark
            ? PikiColor.systemBackgroundDark
            : PikiColor.systemBackgroundLight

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

            let lineX: Double
            switch alignment {
            case .leading:
                lineX = rx
            case .center:
                lineX = rw > 0 ? rx + (rw - line.width) * 0.5 : rx
            case .trailing:
                lineX = rw > 0 ? rx + (rw - line.width) : rx
            }

            if let font {
                let wantsBold = (weight == .semibold || weight == .bold || weight == .heavy || weight == .black)
                let pathLower = (font.path as NSString).lastPathComponent.lowercased()
                let alreadyBold = pathLower.contains("bold") || pathLower.contains("semibold") || pathLower.contains("heavy") || pathLower.contains("black")
                let emboldenPx: Int
                if wantsBold && !alreadyBold {
                    let ratio: Float = (weight == .semibold) ? 0.022 : 0.036
                    emboldenPx = max(1, Int((pxFontSizeF * ratio).rounded()))
                } else {
                    emboldenPx = 0
                }
                renderTrueTypeLine(
                    line.text,
                    font: font,
                    pixelHeight: pxFontSizeF,
                    emboldenPx: emboldenPx,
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
        emboldenPx: Int = 0,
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
                let dilatedW = w + emboldenPx
                let dstX0 = Int(penX.rounded()) + Int(xoff)
                let dstY0 = baseYInt + Int(yoff)

                let minGX = max(0, clipMinX - dstX0)
                let maxGX = min(dilatedW, clipMaxX - dstX0)
                let minGY = max(0, clipMinY - dstY0)
                let maxGY = min(h, clipMaxY - dstY0)

                if minGX < maxGX && minGY < maxGY {
                    for gy in minGY..<maxGY {
                        let py = dstY0 + gy
                        let rowOffset = gy * w
                        for gx in minGX..<maxGX {
                            var alphaByte: UInt8 = 0
                            if emboldenPx == 0 {
                                alphaByte = bitmap[rowOffset + gx]
                            } else {
                                let lo = max(0, gx - emboldenPx)
                                let hi = min(w - 1, gx)
                                if lo <= hi {
                                    for sx in lo...hi {
                                        let a = bitmap[rowOffset + sx]
                                        if a > alphaByte { alphaByte = a }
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
            penX += Double(adv) + Double(emboldenPx) * 0.45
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
        let fm = FileManager.default

        // 1. Exact file path
        if name.lowercased().hasSuffix(".svg"), fm.fileExists(atPath: name),
           let data = try? Data(contentsOf: URL(fileURLWithPath: name)), !data.isEmpty {
            return LoadedSVGAsset(data: data, renderingIntent: nil)
        }

        // 2. Direct file inside resourceDirs
        let directCandidates = name.lowercased().hasSuffix(".svg") ? [name] : [name, "\(name).svg"]
        for dir in resourceDirs {
            for candidate in directCandidates {
                guard candidate.lowercased().hasSuffix(".svg") else { continue }
                let full = (dir as NSString).appendingPathComponent(candidate)
                if fm.fileExists(atPath: full),
                   let data = try? Data(contentsOf: URL(fileURLWithPath: full)), !data.isEmpty {
                    return LoadedSVGAsset(data: data, renderingIntent: nil)
                }
            }
        }

        // 3. .xcassets <name>.imageset folders
        let targetDirName = "\(name.lowercased()).imageset"
        for dir in resourceDirs {
            if let enumerator = fm.enumerator(atPath: dir) {
                while let rel = enumerator.nextObject() as? String {
                    let lastComp = (rel as NSString).lastPathComponent.lowercased()
                    if lastComp == targetDirName {
                        let setDir = (dir as NSString).appendingPathComponent(rel)
                        if let asset = loadSVGFromImageset(at: setDir) {
                            return asset
                        }
                    }
                }
            }
        }
        return nil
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
        let fm = FileManager.default
        if fm.fileExists(atPath: name) {
            return try? Data(contentsOf: URL(fileURLWithPath: name))
        }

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
        for dir in resourceDirs {
            for candidate in candidates {
                let full = (dir as NSString).appendingPathComponent(candidate)
                if fm.fileExists(atPath: full), let data = try? Data(contentsOf: URL(fileURLWithPath: full)) {
                    return data
                }
            }
            // Check .xcassets imageset folders
            if let enumerator = fm.enumerator(atPath: dir) {
                while let rel = enumerator.nextObject() as? String {
                    let lastComp = (rel as NSString).lastPathComponent.lowercased()
                    if lastComp == targetDirName {
                        let setDir = (dir as NSString).appendingPathComponent(rel)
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
                                    return data
                                }
                            }
                        }
                    }
                }
            }
        }
        return nil
    }

    private mutating func drawSymbolFallback(rect: PikiRect, symbolName: String, tintColor: PikiColor?) {
        let glyph: String
        let lower = symbolName.lowercased()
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
            // Subtle rounded icon badge for unrecognized SF Symbols
            let color = tintColor ?? PikiColor(r: 0.55, g: 0.55, b: 0.6, a: 0.85)
            let cr = min(rect.width, rect.height) * 0.25
            drawStrokeRect(rect: rect, color: color, lineWidth: 1.5, cornerRadius: cr)
            return
        }

        let color = tintColor ?? PikiColor(r: 0.4, g: 0.4, b: 0.45, a: 1.0)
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
