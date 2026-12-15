import Foundation
import PikiProtocol

// MARK: - Public Types

public enum SVGFillRule: String, Sendable, Equatable, Hashable {
    case nonZero
    case evenOdd
}

public enum SVGLineCap: String, Sendable, Equatable, Hashable {
    case butt
    case round
    case square
}

public struct SVGViewBox: Sendable, Equatable, Hashable {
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
}

public struct SVGDocument: Sendable {
    public let viewBox: SVGViewBox
    public let isMonochrome: Bool
    internal let shapes: [SVGShape]

    public var shapeCount: Int { shapes.count }
}

// MARK: - Internal Geometry & Paint Types

internal struct SVGVec2: Sendable, Equatable {
    var x: Double
    var y: Double
}

internal struct SVGColor: Sendable, Equatable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double

    static let black = SVGColor(r: 0, g: 0, b: 0, a: 1)
    static let white = SVGColor(r: 1, g: 1, b: 1, a: 1)
}

internal enum SVGPaint: Sendable, Equatable {
    case none
    case currentColor
    case color(SVGColor)
}

internal struct SVGTransform2D: Sendable, Equatable {
    // Affine matrix:
    // x' = a*x + c*y + e
    // y' = b*x + d*y + f
    var a: Double
    var b: Double
    var c: Double
    var d: Double
    var e: Double
    var f: Double

    static let identity = SVGTransform2D(a: 1, b: 0, c: 0, d: 1, e: 0, f: 0)

    func applying(to p: SVGVec2) -> SVGVec2 {
        SVGVec2(
            x: a * p.x + c * p.y + e,
            y: b * p.x + d * p.y + f
        )
    }

    /// Returns `self * rhs` (applies `rhs` first, then `self`).
    func concatenating(_ rhs: SVGTransform2D) -> SVGTransform2D {
        SVGTransform2D(
            a: a * rhs.a + c * rhs.b,
            b: b * rhs.a + d * rhs.b,
            c: a * rhs.c + c * rhs.d,
            d: b * rhs.c + d * rhs.d,
            e: a * rhs.e + c * rhs.f + e,
            f: b * rhs.e + d * rhs.f + f
        )
    }

    /// Approximate uniform scale factor (for stroke width scaling).
    var approximateScale: Double {
        let sx = hypot(a, b)
        let sy = hypot(c, d)
        return sqrt(max(sx * sy, 0))
    }
}

internal enum SVGPathSegment: Sendable {
    case lineTo(SVGVec2)
    case quadTo(SVGVec2, SVGVec2)
    case cubicTo(SVGVec2, SVGVec2, SVGVec2)
}

internal struct SVGSubpath: Sendable {
    var start: SVGVec2
    var segments: [SVGPathSegment]
    var isClosed: Bool
}

internal struct SVGShape: Sendable {
    var subpaths: [SVGSubpath]
    var fill: SVGColor?
    var fillRule: SVGFillRule
    var stroke: SVGColor?
    var strokeWidth: Double
    var strokeLineCap: SVGLineCap
    var transform: SVGTransform2D
}

// MARK: - Public SVGRasterizer API

public enum SVGRasterizer {
    /// Checks whether raw bytes appear to be an SVG XML document.
    public static func isSVGData(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        let sampleLen = min(data.count, 512)
        var bytes = [UInt8](repeating: 0, count: sampleLen)
        data.copyBytes(to: &bytes, count: sampleLen)

        var i = 0
        // Skip UTF-8 BOM if present
        if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF {
            i = 3
        }
        while i < bytes.count && isASCIIWhitespace(bytes[i]) {
            i += 1
        }
        guard i < bytes.count, bytes[i] == 0x3C /* '<' */ else { return false }

        let header = String(decoding: bytes[i..<bytes.count], as: UTF8.self).lowercased()
        if header.hasPrefix("<svg") {
            return true
        }
        if header.hasPrefix("<?xml") || header.hasPrefix("<!--") || header.hasPrefix("<!doctype") {
            return header.contains("<svg")
        }
        return false
    }

    /// Parses raw UTF-8 SVG bytes into a reusable `SVGDocument`.
    public static func parse(_ data: Data) -> SVGDocument? {
        guard !data.isEmpty else { return nil }
        return SVGParser.parse(data: data)
    }

    /// Parses an SVG string into a reusable `SVGDocument`.
    public static func parse(_ svgString: String) -> SVGDocument? {
        parse(Data(svgString.utf8))
    }

    /// Parses and rasterizes raw SVG data into a straight RGBA8888 `[UInt8]` buffer of `(width, height)` pixels.
    public static func renderRGBA(
        svgData: Data,
        width: Int,
        height: Int,
        contentMode: String = "aspectFit",
        tintColor: PikiColor? = nil
    ) -> [UInt8]? {
        guard width > 0, height > 0 else { return nil }
        guard let doc = SVGAssetCache.shared.parseDocument(for: svgData) else { return nil }
        return renderRGBA(
            document: doc,
            width: width,
            height: height,
            contentMode: contentMode,
            tintColor: tintColor
        )
    }

    /// Rasterizes a parsed `SVGDocument` into a straight RGBA8888 `[UInt8]` buffer of `(width, height)` pixels.
    public static func renderRGBA(
        document: SVGDocument,
        width: Int,
        height: Int,
        contentMode: String = "aspectFit",
        tintColor: PikiColor? = nil
    ) -> [UInt8] {
        guard width > 0, height > 0 else { return [] }
        let pixelCount = width * height
        guard !document.shapes.isEmpty else {
            return [UInt8](repeating: 0, count: pixelCount * 4)
        }

        let vb = document.viewBox
        let vbW = max(vb.width, 1e-6)
        let vbH = max(vb.height, 1e-6)
        let targetW = Double(width)
        let targetH = Double(height)

        let scaleX: Double
        let scaleY: Double
        let padX: Double
        let padY: Double

        let mode = contentMode.lowercased()
        if mode == "fill" || mode == "aspectfill" {
            let s = max(targetW / vbW, targetH / vbH)
            scaleX = s
            scaleY = s
            padX = (targetW - vbW * s) * 0.5
            padY = (targetH - vbH * s) * 0.5
        } else if mode == "stretch" || mode == "scaletofill" {
            scaleX = targetW / vbW
            scaleY = targetH / vbH
            padX = 0
            padY = 0
        } else {
            // aspectFit (default)
            let s = min(targetW / vbW, targetH / vbH)
            scaleX = s
            scaleY = s
            padX = (targetW - vbW * s) * 0.5
            padY = (targetH - vbH * s) * 0.5
        }

        let viewTransform = SVGTransform2D(
            a: scaleX,
            b: 0,
            c: 0,
            d: scaleY,
            e: padX - vb.x * scaleX,
            f: padY - vb.y * scaleY
        )

        // Premultiplied RGBA float accumulator for accurate multi-path compositing
        var accum = [Float](repeating: 0, count: pixelCount * 4)
        var rowCoverage = [Float](repeating: 0, count: width)
        var intersections: [(x: Float, dir: Int8)] = []
        intersections.reserveCapacity(64)

        for shape in document.shapes {
            let fullTransform = viewTransform.concatenating(shape.transform)

            // Flatten all subpaths into pixel-space polylines
            var polylines: [(points: [(x: Float, y: Float)], isClosed: Bool)] = []
            polylines.reserveCapacity(shape.subpaths.count)
            for subpath in shape.subpaths {
                let pts = flattenSubpath(subpath, transform: fullTransform, flatness: 0.2)
                if !pts.isEmpty {
                    polylines.append((pts, subpath.isClosed))
                }
            }
            if polylines.isEmpty { continue }

            // 1. Fill pass
            if let fillColor = shape.fill, fillColor.a > 0.0005 {
                rasterizeFill(
                    polylines: polylines,
                    fillRule: shape.fillRule,
                    color: fillColor,
                    width: width,
                    height: height,
                    accum: &accum,
                    rowCoverage: &rowCoverage,
                    intersections: &intersections
                )
            }

            // 2. Stroke pass
            if let strokeColor = shape.stroke, strokeColor.a > 0.0005, shape.strokeWidth > 0 {
                let strokeWidthPx = Float(shape.strokeWidth * fullTransform.approximateScale)
                if strokeWidthPx > 0.001 {
                    rasterizeStroke(
                        polylines: polylines,
                        strokeWidthPx: strokeWidthPx,
                        lineCap: shape.strokeLineCap,
                        color: strokeColor,
                        width: width,
                        height: height,
                        accum: &accum
                    )
                }
            }
        }

        // Convert premultiplied float buffer to straight RGBA8888 [UInt8] (applying tintColor if provided)
        var out = [UInt8](repeating: 0, count: pixelCount * 4)
        if let tint = tintColor {
            let tr = toByteF(Float(tint.r))
            let tg = toByteF(Float(tint.g))
            let tb = toByteF(Float(tint.b))
            let ta = Float(tint.a)
            var idx = 0
            let total = pixelCount * 4
            while idx < total {
                let a = accum[idx + 3]
                if a > 0.0005 {
                    let finalA = clamp01(a * ta)
                    if finalA > 0.0005 {
                        out[idx] = tr
                        out[idx + 1] = tg
                        out[idx + 2] = tb
                        out[idx + 3] = toByteF(finalA)
                    }
                }
                idx += 4
            }
        } else {
            var idx = 0
            let total = pixelCount * 4
            while idx < total {
                let a = accum[idx + 3]
                if a > 0.0005 {
                    let invA = 1.0 / a
                    out[idx] = toByteF(clamp01(accum[idx] * invA))
                    out[idx + 1] = toByteF(clamp01(accum[idx + 1] * invA))
                    out[idx + 2] = toByteF(clamp01(accum[idx + 2] * invA))
                    out[idx + 3] = toByteF(clamp01(a))
                }
                idx += 4
            }
        }
        return out
    }
}

// MARK: - Thread-Safe SVG Asset Cache

internal final class SVGAssetCache: @unchecked Sendable {
    static let shared = SVGAssetCache()

    private struct RenderKey: Hashable {
        let data: Data
        let width: Int
        let height: Int
        let contentMode: String
        let tintColor: PikiColor?
    }

    private let lock = NSLock()
    private var parsedDocs: [Data: SVGDocument] = [:]
    private var renderedBuffers: [RenderKey: [UInt8]] = [:]
    private let maxEntries = 128

    private init() {}

    func parseDocument(for data: Data) -> SVGDocument? {
        lock.lock()
        if let cached = parsedDocs[data] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let parsed = SVGParser.parse(data: data) else { return nil }

        lock.lock()
        if parsedDocs.count >= maxEntries {
            parsedDocs.removeAll(keepingCapacity: true)
        }
        parsedDocs[data] = parsed
        lock.unlock()
        return parsed
    }

    func renderRGBA(
        svgData: Data,
        document: SVGDocument,
        width: Int,
        height: Int,
        contentMode: String,
        tintColor: PikiColor?
    ) -> [UInt8] {
        let key = RenderKey(
            data: svgData,
            width: width,
            height: height,
            contentMode: contentMode.lowercased(),
            tintColor: tintColor
        )
        lock.lock()
        if let cached = renderedBuffers[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let rendered = SVGRasterizer.renderRGBA(
            document: document,
            width: width,
            height: height,
            contentMode: contentMode,
            tintColor: tintColor
        )

        // Avoid caching very large bitmaps (> 4MB)
        if rendered.count <= 4 * 1024 * 1024 {
            lock.lock()
            if renderedBuffers.count >= maxEntries {
                renderedBuffers.removeAll(keepingCapacity: true)
            }
            renderedBuffers[key] = rendered
            lock.unlock()
        }
        return rendered
    }
}

// MARK: - Curve Flattening (Adaptive De Casteljau in Pixel Space)

private func flattenSubpath(
    _ subpath: SVGSubpath,
    transform: SVGTransform2D,
    flatness: Double
) -> [(x: Float, y: Float)] {
    let start = transform.applying(to: subpath.start)
    var pts: [(x: Float, y: Float)] = [(Float(start.x), Float(start.y))]
    var current = start
    let tolSq16 = 16.0 * flatness * flatness

    for seg in subpath.segments {
        switch seg {
        case .lineTo(let p):
            let tp = transform.applying(to: p)
            if abs(tp.x - current.x) > 1e-6 || abs(tp.y - current.y) > 1e-6 {
                pts.append((Float(tp.x), Float(tp.y)))
                current = tp
            }

        case .quadTo(let c1, let p2):
            let tc1 = transform.applying(to: c1)
            let tp2 = transform.applying(to: p2)
            flattenQuad(
                p0: current,
                p1: tc1,
                p2: tp2,
                tolSq16: tolSq16,
                depth: 0,
                out: &pts
            )
            current = tp2

        case .cubicTo(let c1, let c2, let p3):
            let tc1 = transform.applying(to: c1)
            let tc2 = transform.applying(to: c2)
            let tp3 = transform.applying(to: p3)
            flattenCubic(
                p0: current,
                p1: tc1,
                p2: tc2,
                p3: tp3,
                tolSq16: tolSq16,
                depth: 0,
                out: &pts
            )
            current = tp3
        }
    }

    return pts
}

private func flattenQuad(
    p0: SVGVec2,
    p1: SVGVec2,
    p2: SVGVec2,
    tolSq16: Double,
    depth: Int,
    out: inout [(x: Float, y: Float)]
) {
    let dx = 2.0 * p1.x - p0.x - p2.x
    let dy = 2.0 * p1.y - p0.y - p2.y
    if depth >= 8 || (dx * dx + dy * dy <= tolSq16) {
        out.append((Float(p2.x), Float(p2.y)))
        return
    }
    let m01 = SVGVec2(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
    let m12 = SVGVec2(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5)
    let mid = SVGVec2(x: (m01.x + m12.x) * 0.5, y: (m01.y + m12.y) * 0.5)
    flattenQuad(p0: p0, p1: m01, p2: mid, tolSq16: tolSq16, depth: depth + 1, out: &out)
    flattenQuad(p0: mid, p1: m12, p2: p2, tolSq16: tolSq16, depth: depth + 1, out: &out)
}

private func flattenCubic(
    p0: SVGVec2,
    p1: SVGVec2,
    p2: SVGVec2,
    p3: SVGVec2,
    tolSq16: Double,
    depth: Int,
    out: inout [(x: Float, y: Float)]
) {
    let ux = 3.0 * p1.x - 2.0 * p0.x - p3.x
    let uy = 3.0 * p1.y - 2.0 * p0.y - p3.y
    let vx = 3.0 * p2.x - 2.0 * p3.x - p0.x
    let vy = 3.0 * p2.y - 2.0 * p3.y - p0.y
    let err = max(ux * ux, vx * vx) + max(uy * uy, vy * vy)
    if depth >= 8 || err <= tolSq16 {
        out.append((Float(p3.x), Float(p3.y)))
        return
    }
    let m01 = SVGVec2(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
    let m12 = SVGVec2(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5)
    let m23 = SVGVec2(x: (p2.x + p3.x) * 0.5, y: (p2.y + p3.y) * 0.5)
    let q0 = SVGVec2(x: (m01.x + m12.x) * 0.5, y: (m01.y + m12.y) * 0.5)
    let q1 = SVGVec2(x: (m12.x + m23.x) * 0.5, y: (m12.y + m23.y) * 0.5)
    let mid = SVGVec2(x: (q0.x + q1.x) * 0.5, y: (q0.y + q1.y) * 0.5)
    flattenCubic(p0: p0, p1: m01, p2: q0, p3: mid, tolSq16: tolSq16, depth: depth + 1, out: &out)
    flattenCubic(p0: mid, p1: q1, p2: m23, p3: p3, tolSq16: tolSq16, depth: depth + 1, out: &out)
}

// MARK: - Scanline Polygon Fill (4x Vertical Supersampling + Exact Analytical Horizontal Coverage)

private struct ScanEdge {
    let ymin: Float
    let ymax: Float
    let xAtYmin: Float
    let dxdy: Float
    let dir: Int8
}

private func rasterizeFill(
    polylines: [(points: [(x: Float, y: Float)], isClosed: Bool)],
    fillRule: SVGFillRule,
    color: SVGColor,
    width: Int,
    height: Int,
    accum: inout [Float],
    rowCoverage: inout [Float],
    intersections: inout [(x: Float, dir: Int8)]
) {
    var edges: [ScanEdge] = []
    var minYVal: Float = Float(height)
    var maxYVal: Float = 0
    var minXVal: Float = Float(width)
    var maxXVal: Float = 0
    let heightF = Float(height)
    let widthF = Float(width)

    @inline(__always)
    func appendEdge(_ a: (x: Float, y: Float), _ b: (x: Float, y: Float)) {
        let dy = b.y - a.y
        if abs(dy) < 1e-6 { return }
        let ymin: Float
        let ymax: Float
        let xAtYmin: Float
        let dir: Int8
        if dy > 0 {
            ymin = a.y
            ymax = b.y
            xAtYmin = a.x
            dir = 1
        } else {
            ymin = b.y
            ymax = a.y
            xAtYmin = b.x
            dir = -1
        }
        if ymax <= 0 || ymin >= heightF { return }
        let dxdy = (b.x - a.x) / dy
        edges.append(ScanEdge(ymin: ymin, ymax: ymax, xAtYmin: xAtYmin, dxdy: dxdy, dir: dir))
        if ymin < minYVal { minYVal = ymin }
        if ymax > maxYVal { maxYVal = ymax }
        let exMin = min(a.x, b.x)
        let exMax = max(a.x, b.x)
        if exMin < minXVal { minXVal = exMin }
        if exMax > maxXVal { maxXVal = exMax }
    }

    for poly in polylines {
        let pts = poly.points
        guard pts.count >= 3 else { continue }
        for i in 0..<(pts.count - 1) {
            appendEdge(pts[i], pts[i + 1])
        }
        // Fill implicitly closes every subpath
        appendEdge(pts[pts.count - 1], pts[0])
    }

    guard !edges.isEmpty else { return }

    let rowStart = max(0, Int(floor(minYVal)))
    let rowEnd = min(height, Int(ceil(maxYVal)))
    let colStart = max(0, Int(floor(minXVal)))
    let colEnd = min(width, Int(ceil(maxXVal)))
    guard rowStart < rowEnd, colStart < colEnd else { return }

    edges.sort { $0.ymin < $1.ymin }

    var active: [ScanEdge] = []
    active.reserveCapacity(32)
    var nextEdgeIdx = 0
    let totalEdges = edges.count

    let sr = Float(color.r)
    let sg = Float(color.g)
    let sb = Float(color.b)
    let baseAlpha = Float(color.a)
    let isEvenOdd = (fillRule == .evenOdd)

    for y in rowStart..<rowEnd {
        // Zero coverage slice for active columns
        for x in colStart..<colEnd {
            rowCoverage[x] = 0
        }

        let yBase = Float(y)
        for sy in 0..<4 {
            let ySample = yBase + (Float(sy) + 0.5) * 0.25

            while nextEdgeIdx < totalEdges && edges[nextEdgeIdx].ymin <= ySample {
                let e = edges[nextEdgeIdx]
                if e.ymax > ySample {
                    active.append(e)
                }
                nextEdgeIdx += 1
            }

            // Filter expired edges and compute intersections
            intersections.removeAll(keepingCapacity: true)
            var writeIdx = 0
            for readIdx in 0..<active.count {
                let e = active[readIdx]
                if e.ymax > ySample {
                    active[writeIdx] = e
                    writeIdx += 1
                    let ix = e.xAtYmin + (ySample - e.ymin) * e.dxdy
                    intersections.append((ix, e.dir))
                }
            }
            if writeIdx < active.count {
                active.removeSubrange(writeIdx..<active.count)
            }

            let count = intersections.count
            if count < 2 { continue }

            // Insertion sort intersections by x (fast for small per-scanline counts)
            for i in 1..<count {
                let key = intersections[i]
                var j = i - 1
                while j >= 0 && intersections[j].x > key.x {
                    intersections[j + 1] = intersections[j]
                    j -= 1
                }
                intersections[j + 1] = key
            }

            var winding = 0
            var parity = false
            var inside = false
            var spanStart: Float = 0

            for i in 0..<count {
                let hit = intersections[i]
                let nowInside: Bool
                if isEvenOdd {
                    parity.toggle()
                    nowInside = parity
                } else {
                    winding += Int(hit.dir)
                    nowInside = (winding != 0)
                }

                if !inside && nowInside {
                    spanStart = hit.x
                    inside = true
                } else if inside && !nowInside {
                    let s0 = max(0, spanStart)
                    let s1 = min(widthF, hit.x)
                    if s1 > s0 {
                        let px0 = Int(floor(s0))
                        let px1 = min(width - 1, Int(ceil(s1)) - 1)
                        if px0 == px1 {
                            rowCoverage[px0] += (s1 - s0) * 0.25
                        } else if px0 < px1 {
                            rowCoverage[px0] += (Float(px0 + 1) - s0) * 0.25
                            var px = px0 + 1
                            while px < px1 {
                                rowCoverage[px] += 0.25
                                px += 1
                            }
                            rowCoverage[px1] += (s1 - Float(px1)) * 0.25
                        }
                    }
                    inside = false
                }
            }
        }

        // Composite row into premultiplied RGBA accumulator
        let rowOffset = y * width
        for x in colStart..<colEnd {
            let cov = rowCoverage[x]
            if cov <= 0.0005 { continue }
            let sa = baseAlpha * min(cov, 1.0)
            if sa <= 0.0005 { continue }
            let idx = (rowOffset + x) * 4
            let invSA = 1.0 - sa
            accum[idx] = sr * sa + accum[idx] * invSA
            accum[idx + 1] = sg * sa + accum[idx + 1] * invSA
            accum[idx + 2] = sb * sa + accum[idx + 2] * invSA
            accum[idx + 3] = sa + accum[idx + 3] * invSA
        }
    }
}

// MARK: - Anti-Aliased Stroke Rasterization (Per-Shape SDF Coverage)

private func rasterizeStroke(
    polylines: [(points: [(x: Float, y: Float)], isClosed: Bool)],
    strokeWidthPx: Float,
    lineCap: SVGLineCap,
    color: SVGColor,
    width: Int,
    height: Int,
    accum: inout [Float]
) {
    let effectiveLW = max(strokeWidthPx, 1.0)
    let alphaAtten = strokeWidthPx < 1.0 ? strokeWidthPx : 1.0
    let halfW = effectiveLW * 0.5
    let baseAlpha = Float(color.a) * alphaAtten
    guard baseAlpha > 0.0005 else { return }

    // Compute tight pixel bounding box across all stroked polylines
    var minX = Float.greatestFiniteMagnitude
    var minY = Float.greatestFiniteMagnitude
    var maxX = -Float.greatestFiniteMagnitude
    var maxY = -Float.greatestFiniteMagnitude
    var hasPoints = false

    for poly in polylines {
        for p in poly.points {
            if p.x < minX { minX = p.x }
            if p.y < minY { minY = p.y }
            if p.x > maxX { maxX = p.x }
            if p.y > maxY { maxY = p.y }
            hasPoints = true
        }
    }
    guard hasPoints else { return }

    let pad = Int(ceil(halfW + 1.5))
    let bx0 = max(0, Int(floor(minX)) - pad)
    let by0 = max(0, Int(floor(minY)) - pad)
    let bx1 = min(width, Int(ceil(maxX)) + pad)
    let by1 = min(height, Int(ceil(maxY)) + pad)
    guard bx0 < bx1, by0 < by1 else { return }

    let bw = bx1 - bx0
    let bh = by1 - by0
    var covBuf = [Float](repeating: 0, count: bw * bh)

    @inline(__always)
    func drawSegment(
        a: (x: Float, y: Float),
        b: (x: Float, y: Float),
        startCap: SVGLineCap,
        endCap: SVGLineCap
    ) {
        let sx0 = max(bx0, Int(floor(min(a.x, b.x))) - pad)
        let sy0 = max(by0, Int(floor(min(a.y, b.y))) - pad)
        let sx1 = min(bx1, Int(ceil(max(a.x, b.x))) + pad)
        let sy1 = min(by1, Int(ceil(max(a.y, b.y))) + pad)
        guard sx0 < sx1, sy0 < sy1 else { return }

        let abx = b.x - a.x
        let aby = b.y - a.y
        let lenSq = abx * abx + aby * aby

        if lenSq < 1e-8 {
            if startCap == .round || endCap == .round {
                for py in sy0..<sy1 {
                    let cy = Float(py) + 0.5
                    let rowBase = (py - by0) * bw - bx0
                    for px in sx0..<sx1 {
                        let cx = Float(px) + 0.5
                        let d = hypot(cx - a.x, cy - a.y) - halfW
                        let c = clamp01(0.5 - d)
                        if c > covBuf[rowBase + px] {
                            covBuf[rowBase + px] = c
                        }
                    }
                }
            }
            return
        }

        if startCap == .round && endCap == .round {
            let invLenSq = 1.0 / lenSq
            for py in sy0..<sy1 {
                let cy = Float(py) + 0.5
                let rowBase = (py - by0) * bw - bx0
                for px in sx0..<sx1 {
                    let cx = Float(px) + 0.5
                    let t = clamp01(((cx - a.x) * abx + (cy - a.y) * aby) * invLenSq)
                    let dx = cx - (a.x + t * abx)
                    let dy = cy - (a.y + t * aby)
                    let d = sqrt(dx * dx + dy * dy) - halfW
                    let c = clamp01(0.5 - d)
                    if c > covBuf[rowBase + px] {
                        covBuf[rowBase + px] = c
                    }
                }
            }
        } else {
            let len = sqrt(lenSq)
            let ux = abx / len
            let uy = aby / len
            let startExt: Float = (startCap == .square) ? halfW : 0
            let endExt: Float = (endCap == .square) ? halfW : 0

            for py in sy0..<sy1 {
                let cy = Float(py) + 0.5
                let rowBase = (py - by0) * bw - bx0
                for px in sx0..<sx1 {
                    let cx = Float(px) + 0.5
                    let relX = cx - a.x
                    let relY = cy - a.y
                    let along = relX * ux + relY * uy
                    let perp = abs(-relX * uy + relY * ux)

                    let d: Float
                    if along < 0 && startCap == .round {
                        d = sqrt(relX * relX + relY * relY) - halfW
                    } else if along > len && endCap == .round {
                        let dx = cx - b.x
                        let dy = cy - b.y
                        d = sqrt(dx * dx + dy * dy) - halfW
                    } else {
                        let qAlong = max(-startExt - along, along - (len + endExt))
                        let qPerp = perp - halfW
                        let ox = max(qAlong, 0)
                        let oy = max(qPerp, 0)
                        d = sqrt(ox * ox + oy * oy) + min(max(qAlong, qPerp), 0)
                    }

                    let c = clamp01(0.5 - d)
                    if c > covBuf[rowBase + px] {
                        covBuf[rowBase + px] = c
                    }
                }
            }
        }
    }

    for poly in polylines {
        let pts = poly.points
        if pts.count == 1 {
            if lineCap == .round {
                drawSegment(a: pts[0], b: pts[0], startCap: .round, endCap: .round)
            }
            continue
        }
        let segCount = poly.isClosed ? pts.count : (pts.count - 1)
        for i in 0..<segCount {
            let a = pts[i]
            let b = pts[(i + 1) % pts.count]
            let isFirst = !poly.isClosed && i == 0
            let isLast = !poly.isClosed && i == segCount - 1
            let sCap: SVGLineCap = isFirst ? lineCap : .round
            let eCap: SVGLineCap = isLast ? lineCap : .round
            drawSegment(a: a, b: b, startCap: sCap, endCap: eCap)
        }
    }

    let sr = Float(color.r)
    let sg = Float(color.g)
    let sb = Float(color.b)
    for py in by0..<by1 {
        let rowOffset = py * width
        let localRow = (py - by0) * bw
        for px in bx0..<bx1 {
            let cov = covBuf[localRow + (px - bx0)]
            if cov <= 0.0005 { continue }
            let sa = baseAlpha * cov
            if sa <= 0.0005 { continue }
            let idx = (rowOffset + px) * 4
            let invSA = 1.0 - sa
            accum[idx] = sr * sa + accum[idx] * invSA
            accum[idx + 1] = sg * sa + accum[idx + 1] * invSA
            accum[idx + 2] = sb * sa + accum[idx + 2] * invSA
            accum[idx + 3] = sa + accum[idx + 3] * invSA
        }
    }
}

// MARK: - Zero-Dependency Pure-Swift SVG/XML Parser

private struct SVGStyleState {
    var fill: SVGPaint = .color(.black)
    var fillOpacity: Double = 1.0
    var fillRule: SVGFillRule = .nonZero
    var stroke: SVGPaint = .none
    var strokeOpacity: Double = 1.0
    var strokeWidth: Double = 1.0
    var strokeLineCap: SVGLineCap = .butt
    var opacity: Double = 1.0
    var color: SVGColor = .black
    var transform: SVGTransform2D = .identity
    var hidden: Bool = false
}

private enum SVGParser {
    private static let skippedContainers: Set<String> = [
        "defs", "clippath", "mask", "pattern", "filter",
        "title", "desc", "metadata", "script", "lineargradient", "radialgradient",
    ]

    static func parse(data: Data) -> SVGDocument? {
        let bytes = Array(data)
        guard !bytes.isEmpty else { return nil }

        var idx = 0
        // Skip UTF-8 BOM
        if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF {
            idx = 3
        }

        var foundSVG = false
        var viewBox: SVGViewBox?
        var rootWidth: Double?
        var rootHeight: Double?

        var styleStack: [SVGStyleState] = [SVGStyleState()]
        var tagStack: [String] = []
        var skipDepth = 0

        var cssClassRules: [String: [String: String]] = [:]
        var paintServers: [String: SVGColor] = [:]
        var activeGradientID: String?
        var shapes: [SVGShape] = []

        while idx < bytes.count {
            guard let lt = findByte(0x3C /* '<' */, in: bytes, from: idx) else {
                break
            }
            idx = lt + 1
            if idx >= bytes.count { break }

            let next = bytes[idx]

            // Processing instruction <? ... ?>
            if next == 0x3F /* '?' */ {
                idx = skipUntil(bytes, from: idx + 1, b0: 0x3F, b1: 0x3E)
                continue
            }

            // Comment <!-- ... -->, CDATA <![CDATA[ ... ]]>, or DOCTYPE <! ... >
            if next == 0x21 /* '!' */ {
                if idx + 2 < bytes.count && bytes[idx + 1] == 0x2D && bytes[idx + 2] == 0x2D {
                    idx = skipComment(bytes, from: idx + 3)
                } else if matchesASCII(bytes, at: idx + 1, literal: "[CDATA[") {
                    idx = skipCDATA(bytes, from: idx + 8)
                } else {
                    idx = skipDoctypeOrDecl(bytes, from: idx + 1)
                }
                continue
            }

            // Closing tag </tag>
            if next == 0x2F /* '/' */ {
                idx += 1
                let rawName = readTagName(bytes, idx: &idx)
                let name = normalizeTagName(rawName)
                if let gt = findByte(0x3E /* '>' */, in: bytes, from: idx) {
                    idx = gt + 1
                } else {
                    break
                }

                if name == "lineargradient" || name == "radialgradient" {
                    activeGradientID = nil
                }

                // Pop matching tag from stack
                if let matchPos = tagStack.lastIndex(of: name) {
                    let popCount = tagStack.count - matchPos
                    for _ in 0..<popCount {
                        let popped = tagStack.removeLast()
                        if styleStack.count > 1 {
                            styleStack.removeLast()
                        }
                        if skippedContainers.contains(popped) && skipDepth > 0 {
                            skipDepth -= 1
                        }
                    }
                }
                continue
            }

            // Opening or self-closing tag <tag attr="val" ... [/]>
            let rawName = readTagName(bytes, idx: &idx)
            let name = normalizeTagName(rawName)
            var attrs = readAttributes(bytes, idx: &idx)
            let selfClosing = consumeTagEnd(bytes, idx: &idx)
            if name.isEmpty { continue }

            // Handle <style> block text content
            if name == "style" {
                if !selfClosing {
                    let contentStart = idx
                    let contentEnd = findClosingTag(bytes, from: idx, tagName: "style")
                    let cssText = String(decoding: bytes[contentStart..<contentEnd.contentEnd], as: UTF8.self)
                    parseCSSClassRules(cssText, into: &cssClassRules)
                    idx = contentEnd.afterTag
                }
                continue
            }

            // Capture gradient first stop color for url(#id) fallback
            if name == "lineargradient" || name == "radialgradient" {
                if let id = attrs["id"], !id.isEmpty, !selfClosing {
                    activeGradientID = id
                }
            } else if name == "stop", let gradID = activeGradientID, paintServers[gradID] == nil {
                var stopAttrs = attrs
                if let styleAttr = attrs["style"] {
                    for (k, v) in parseInlineStyle(styleAttr) {
                        stopAttrs[k] = v
                    }
                }
                if let sc = stopAttrs["stop-color"], case .color(let c) = parsePaint(sc, paintServers: paintServers) {
                    paintServers[gradID] = c
                }
            }

            // Compute inherited style
            var currentStyle = styleStack.last ?? SVGStyleState()
            applyStyleAttributes(
                &currentStyle,
                attrs: &attrs,
                cssClassRules: cssClassRules,
                paintServers: paintServers
            )

            if name == "svg" {
                foundSVG = true
                if viewBox == nil, let vbStr = attrs["viewbox"] {
                    viewBox = parseViewBox(vbStr)
                }
                if rootWidth == nil, let wStr = attrs["width"] {
                    rootWidth = parseLength(wStr)
                }
                if rootHeight == nil, let hStr = attrs["height"] {
                    rootHeight = parseLength(hStr)
                }
            }

            let isSkipped = skippedContainers.contains(name)
            if !selfClosing {
                tagStack.append(name)
                styleStack.append(currentStyle)
                if isSkipped {
                    skipDepth += 1
                }
            }

            if skipDepth > 0 || isSkipped || currentStyle.hidden {
                continue
            }

            // Parse drawable geometry elements
            var subpaths: [SVGSubpath] = []
            switch name {
            case "path":
                if let d = attrs["d"], !d.isEmpty {
                    subpaths = parsePathData(d)
                }
            case "rect":
                if let sp = parseRectElement(attrs) {
                    subpaths = [sp]
                }
            case "circle":
                if let sp = parseCircleElement(attrs) {
                    subpaths = [sp]
                }
            case "ellipse":
                if let sp = parseEllipseElement(attrs) {
                    subpaths = [sp]
                }
            case "polygon":
                if let ptsStr = attrs["points"], let sp = parsePolyElement(ptsStr, closed: true) {
                    subpaths = [sp]
                }
            case "polyline":
                if let ptsStr = attrs["points"], let sp = parsePolyElement(ptsStr, closed: false) {
                    subpaths = [sp]
                }
            case "line":
                if let sp = parseLineElement(attrs) {
                    subpaths = [sp]
                }
            default:
                break
            }

            if !subpaths.isEmpty {
                let resolvedFill: SVGColor? = resolvePaint(
                    currentStyle.fill,
                    currentColor: currentStyle.color,
                    paintOpacity: currentStyle.fillOpacity * currentStyle.opacity
                )
                let resolvedStroke: SVGColor? = resolvePaint(
                    currentStyle.stroke,
                    currentColor: currentStyle.color,
                    paintOpacity: currentStyle.strokeOpacity * currentStyle.opacity
                )
                if resolvedFill != nil || (resolvedStroke != nil && currentStyle.strokeWidth > 0) {
                    shapes.append(
                        SVGShape(
                            subpaths: subpaths,
                            fill: resolvedFill,
                            fillRule: currentStyle.fillRule,
                            stroke: resolvedStroke,
                            strokeWidth: currentStyle.strokeWidth,
                            strokeLineCap: currentStyle.strokeLineCap,
                            transform: currentStyle.transform
                        )
                    )
                }
            }
        }

        guard foundSVG || !shapes.isEmpty else { return nil }

        let finalViewBox: SVGViewBox
        if let vb = viewBox, vb.width > 0, vb.height > 0 {
            finalViewBox = vb
        } else if let w = rootWidth, let h = rootHeight, w > 0, h > 0 {
            finalViewBox = SVGViewBox(x: 0, y: 0, width: w, height: h)
        } else if let computed = computeBoundingBox(shapes: shapes), computed.width > 0, computed.height > 0 {
            finalViewBox = computed
        } else {
            finalViewBox = SVGViewBox(x: 0, y: 0, width: 24, height: 24)
        }

        let isMono = detectMonochrome(shapes: shapes)
        return SVGDocument(viewBox: finalViewBox, isMonochrome: isMono, shapes: shapes)
    }

    private static func resolvePaint(
        _ paint: SVGPaint,
        currentColor: SVGColor,
        paintOpacity: Double
    ) -> SVGColor? {
        let clampedOp = max(0, min(1, paintOpacity))
        if clampedOp <= 0.0005 { return nil }
        switch paint {
        case .none:
            return nil
        case .currentColor:
            let a = currentColor.a * clampedOp
            return a > 0.0005 ? SVGColor(r: currentColor.r, g: currentColor.g, b: currentColor.b, a: a) : nil
        case .color(let c):
            let a = c.a * clampedOp
            return a > 0.0005 ? SVGColor(r: c.r, g: c.g, b: c.b, a: a) : nil
        }
    }

    private static func detectMonochrome(shapes: [SVGShape]) -> Bool {
        var reference: SVGColor?
        for shape in shapes {
            for colorOpt in [shape.fill, shape.stroke] {
                guard let c = colorOpt, c.a > 0.01 else { continue }
                if let ref = reference {
                    if abs(c.r - ref.r) > 0.02 || abs(c.g - ref.g) > 0.02 || abs(c.b - ref.b) > 0.02 {
                        return false
                    }
                } else {
                    reference = c
                }
            }
        }
        return true
    }

    private static func computeBoundingBox(shapes: [SVGShape]) -> SVGViewBox? {
        var minX = Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude
        var maxY = -Double.greatestFiniteMagnitude
        var any = false

        func include(_ p: SVGVec2) {
            if p.x < minX { minX = p.x }
            if p.y < minY { minY = p.y }
            if p.x > maxX { maxX = p.x }
            if p.y > maxY { maxY = p.y }
            any = true
        }

        for shape in shapes {
            let t = shape.transform
            for sp in shape.subpaths {
                include(t.applying(to: sp.start))
                for seg in sp.segments {
                    switch seg {
                    case .lineTo(let p):
                        include(t.applying(to: p))
                    case .quadTo(let c1, let p2):
                        include(t.applying(to: c1))
                        include(t.applying(to: p2))
                    case .cubicTo(let c1, let c2, let p3):
                        include(t.applying(to: c1))
                        include(t.applying(to: c2))
                        include(t.applying(to: p3))
                    }
                }
            }
        }

        guard any else { return nil }
        return SVGViewBox(x: minX, y: minY, width: max(maxX - minX, 1), height: max(maxY - minY, 1))
    }

    // MARK: - Style & Attribute Application

    private static func applyStyleAttributes(
        _ state: inout SVGStyleState,
        attrs: inout [String: String],
        cssClassRules: [String: [String: String]],
        paintServers: [String: SVGColor]
    ) {
        // Merge in cascade order: CSS class rules < XML presentation attributes < inline style="..."
        var merged: [String: String] = [:]

        if let classAttr = attrs["class"] {
            for cls in classAttr.split(whereSeparator: { $0.isWhitespace }) {
                if let rules = cssClassRules[String(cls)] {
                    for (k, v) in rules {
                        merged[k] = v
                    }
                }
            }
        }

        for (k, v) in attrs where k != "style" && k != "class" {
            merged[k] = v
        }

        if let styleAttr = attrs["style"] {
            for (k, v) in parseInlineStyle(styleAttr) {
                merged[k] = v
            }
        }

        if let display = merged["display"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           display == "none" {
            state.hidden = true
        }
        if let vis = merged["visibility"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            if vis == "hidden" || vis == "collapse" {
                state.hidden = true
            } else if vis == "visible" {
                state.hidden = false
            }
        }

        if let colorStr = merged["color"], case .color(let c) = parsePaint(colorStr, paintServers: paintServers) {
            state.color = c
        }
        if let fillStr = merged["fill"], let p = parsePaint(fillStr, paintServers: paintServers) {
            state.fill = p
        }
        if let fillOpStr = merged["fill-opacity"], let v = parseDoubleValue(fillOpStr) {
            state.fillOpacity = max(0, min(1, v))
        }
        if let fillRuleStr = merged["fill-rule"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            if fillRuleStr == "evenodd" {
                state.fillRule = .evenOdd
            } else if fillRuleStr == "nonzero" {
                state.fillRule = .nonZero
            }
        }
        if let strokeStr = merged["stroke"], let p = parsePaint(strokeStr, paintServers: paintServers) {
            state.stroke = p
        }
        if let strokeOpStr = merged["stroke-opacity"], let v = parseDoubleValue(strokeOpStr) {
            state.strokeOpacity = max(0, min(1, v))
        }
        if let strokeWStr = merged["stroke-width"], let v = parseLength(strokeWStr) {
            state.strokeWidth = max(0, v)
        }
        if let capStr = merged["stroke-linecap"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            switch capStr {
            case "round": state.strokeLineCap = .round
            case "square": state.strokeLineCap = .square
            case "butt": state.strokeLineCap = .butt
            default: break
            }
        }
        if let opStr = merged["opacity"], let v = parseDoubleValue(opStr) {
            state.opacity *= max(0, min(1, v))
        }
        if let transformStr = merged["transform"] {
            let local = parseTransform(transformStr)
            state.transform = state.transform.concatenating(local)
        }
    }

    private static func parseInlineStyle(_ style: String) -> [String: String] {
        var result: [String: String] = [:]
        for decl in style.split(separator: ";") {
            guard let colon = decl.firstIndex(of: ":") else { continue }
            let key = decl[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let val = decl[decl.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty && !val.isEmpty {
                result[key] = val
            }
        }
        return result
    }

    private static func parseCSSClassRules(_ css: String, into out: inout [String: [String: String]]) {
        var rest = css[...]
        while let openBrace = rest.firstIndex(of: "{") {
            let selectorPart = rest[..<openBrace]
            let afterOpen = rest.index(after: openBrace)
            guard let closeBrace = rest[afterOpen...].firstIndex(of: "}") else { break }
            let body = String(rest[afterOpen..<closeBrace])
            let decls = parseInlineStyle(body)
            for sel in selectorPart.split(separator: ",") {
                let trimmed = sel.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.hasPrefix(".") {
                    let clsName = String(trimmed.dropFirst())
                    var existing = out[clsName] ?? [:]
                    for (k, v) in decls {
                        existing[k] = v
                    }
                    out[clsName] = existing
                }
            }
            rest = rest[rest.index(after: closeBrace)...]
        }
    }

    // MARK: - Basic Shape Builders

    private static func parseRectElement(_ attrs: [String: String]) -> SVGSubpath? {
        let x = attrs["x"].flatMap(parseLength) ?? 0
        let y = attrs["y"].flatMap(parseLength) ?? 0
        guard let w = attrs["width"].flatMap(parseLength),
              let h = attrs["height"].flatMap(parseLength),
              w > 0, h > 0 else {
            return nil
        }

        var rx = attrs["rx"].flatMap(parseLength)
        var ry = attrs["ry"].flatMap(parseLength)
        if rx == nil && ry != nil { rx = ry }
        if ry == nil && rx != nil { ry = rx }

        let crx = min(max(rx ?? 0, 0), w * 0.5)
        let cry = min(max(ry ?? 0, 0), h * 0.5)

        if crx <= 1e-6 || cry <= 1e-6 {
            return SVGSubpath(
                start: SVGVec2(x: x, y: y),
                segments: [
                    .lineTo(SVGVec2(x: x + w, y: y)),
                    .lineTo(SVGVec2(x: x + w, y: y + h)),
                    .lineTo(SVGVec2(x: x, y: y + h)),
                ],
                isClosed: true
            )
        }

        let k = 0.5522847498307936
        let kx = crx * k
        let ky = cry * k
        let x0 = x, x1 = x + w
        let y0 = y, y1 = y + h

        return SVGSubpath(
            start: SVGVec2(x: x0 + crx, y: y0),
            segments: [
                .lineTo(SVGVec2(x: x1 - crx, y: y0)),
                .cubicTo(
                    SVGVec2(x: x1 - crx + kx, y: y0),
                    SVGVec2(x: x1, y: y0 + cry - ky),
                    SVGVec2(x: x1, y: y0 + cry)
                ),
                .lineTo(SVGVec2(x: x1, y: y1 - cry)),
                .cubicTo(
                    SVGVec2(x: x1, y: y1 - cry + ky),
                    SVGVec2(x: x1 - crx + kx, y: y1),
                    SVGVec2(x: x1 - crx, y: y1)
                ),
                .lineTo(SVGVec2(x: x0 + crx, y: y1)),
                .cubicTo(
                    SVGVec2(x: x0 + crx - kx, y: y1),
                    SVGVec2(x: x0, y: y1 - cry + ky),
                    SVGVec2(x: x0, y: y1 - cry)
                ),
                .lineTo(SVGVec2(x: x0, y: y0 + cry)),
                .cubicTo(
                    SVGVec2(x: x0, y: y0 + cry - ky),
                    SVGVec2(x: x0 + crx - kx, y: y0),
                    SVGVec2(x: x0 + crx, y: y0)
                ),
            ],
            isClosed: true
        )
    }

    private static func parseCircleElement(_ attrs: [String: String]) -> SVGSubpath? {
        let cx = attrs["cx"].flatMap(parseLength) ?? 0
        let cy = attrs["cy"].flatMap(parseLength) ?? 0
        guard let r = attrs["r"].flatMap(parseLength), r > 0 else { return nil }
        return buildEllipseSubpath(cx: cx, cy: cy, rx: r, ry: r)
    }

    private static func parseEllipseElement(_ attrs: [String: String]) -> SVGSubpath? {
        let cx = attrs["cx"].flatMap(parseLength) ?? 0
        let cy = attrs["cy"].flatMap(parseLength) ?? 0
        guard let rx = attrs["rx"].flatMap(parseLength),
              let ry = attrs["ry"].flatMap(parseLength),
              rx > 0, ry > 0 else {
            return nil
        }
        return buildEllipseSubpath(cx: cx, cy: cy, rx: rx, ry: ry)
    }

    private static func buildEllipseSubpath(cx: Double, cy: Double, rx: Double, ry: Double) -> SVGSubpath {
        let k = 0.5522847498307936
        let kx = rx * k
        let ky = ry * k
        return SVGSubpath(
            start: SVGVec2(x: cx + rx, y: cy),
            segments: [
                .cubicTo(
                    SVGVec2(x: cx + rx, y: cy + ky),
                    SVGVec2(x: cx + kx, y: cy + ry),
                    SVGVec2(x: cx, y: cy + ry)
                ),
                .cubicTo(
                    SVGVec2(x: cx - kx, y: cy + ry),
                    SVGVec2(x: cx - rx, y: cy + ky),
                    SVGVec2(x: cx - rx, y: cy)
                ),
                .cubicTo(
                    SVGVec2(x: cx - rx, y: cy - ky),
                    SVGVec2(x: cx - kx, y: cy - ry),
                    SVGVec2(x: cx, y: cy - ry)
                ),
                .cubicTo(
                    SVGVec2(x: cx + kx, y: cy - ry),
                    SVGVec2(x: cx + rx, y: cy - ky),
                    SVGVec2(x: cx + rx, y: cy)
                ),
            ],
            isClosed: true
        )
    }

    private static func parsePolyElement(_ pointsStr: String, closed: Bool) -> SVGSubpath? {
        let nums = parseNumberList(pointsStr)
        guard nums.count >= 4 else { return nil }
        let start = SVGVec2(x: nums[0], y: nums[1])
        var segs: [SVGPathSegment] = []
        segs.reserveCapacity(nums.count / 2)
        var i = 2
        while i + 1 < nums.count {
            segs.append(.lineTo(SVGVec2(x: nums[i], y: nums[i + 1])))
            i += 2
        }
        return SVGSubpath(start: start, segments: segs, isClosed: closed)
    }

    private static func parseLineElement(_ attrs: [String: String]) -> SVGSubpath? {
        let x1 = attrs["x1"].flatMap(parseLength) ?? 0
        let y1 = attrs["y1"].flatMap(parseLength) ?? 0
        let x2 = attrs["x2"].flatMap(parseLength) ?? 0
        let y2 = attrs["y2"].flatMap(parseLength) ?? 0
        return SVGSubpath(
            start: SVGVec2(x: x1, y: y1),
            segments: [.lineTo(SVGVec2(x: x2, y: y2))],
            isClosed: false
        )
    }

    // MARK: - SVG Path `d` Parser (M/m L/l H/h V/v C/c S/s Q/q T/t A/a Z/z)

    private static func parsePathData(_ d: String) -> [SVGSubpath] {
        var scanner = SVGNumberScanner(Array(d.utf8))
        var subpaths: [SVGSubpath] = []
        var currentSubpath: SVGSubpath?

        var cur = SVGVec2(x: 0, y: 0)
        var subStart = SVGVec2(x: 0, y: 0)
        var lastCubicCtrl = SVGVec2(x: 0, y: 0)
        var lastQuadCtrl = SVGVec2(x: 0, y: 0)
        var prevCmd: UInt8 = 0
        var activeCmd: UInt8 = 0

        func flushSubpath() {
            if let sp = currentSubpath {
                subpaths.append(sp)
                currentSubpath = nil
            }
        }

        func ensureSubpath() {
            if currentSubpath == nil {
                currentSubpath = SVGSubpath(start: cur, segments: [], isClosed: false)
                subStart = cur
            }
        }

        while true {
            scanner.skipSeparators()
            guard let b = scanner.peek() else { break }

            if isASCIILetter(b) {
                activeCmd = b
                scanner.advance()
            } else if activeCmd == 0 {
                // Unexpected character before any command
                scanner.advance()
                continue
            }

            switch activeCmd {
            case 0x4D /* 'M' */, 0x6D /* 'm' */:
                let isRel = (activeCmd == 0x6D)
                guard let x = scanner.readNumber(), let y = scanner.readNumber() else {
                    activeCmd = 0
                    continue
                }
                flushSubpath()
                let pt = isRel ? SVGVec2(x: cur.x + x, y: cur.y + y) : SVGVec2(x: x, y: y)
                cur = pt
                subStart = pt
                currentSubpath = SVGSubpath(start: pt, segments: [], isClosed: false)
                prevCmd = activeCmd
                // Subsequent coordinate pairs after M/m are implicit L/l
                activeCmd = isRel ? 0x6C /* 'l' */ : 0x4C /* 'L' */

            case 0x4C /* 'L' */, 0x6C /* 'l' */:
                let isRel = (activeCmd == 0x6C)
                guard let x = scanner.readNumber(), let y = scanner.readNumber() else {
                    activeCmd = 0
                    continue
                }
                ensureSubpath()
                let pt = isRel ? SVGVec2(x: cur.x + x, y: cur.y + y) : SVGVec2(x: x, y: y)
                currentSubpath?.segments.append(.lineTo(pt))
                cur = pt
                prevCmd = activeCmd

            case 0x48 /* 'H' */, 0x68 /* 'h' */:
                let isRel = (activeCmd == 0x68)
                guard let x = scanner.readNumber() else {
                    activeCmd = 0
                    continue
                }
                ensureSubpath()
                let pt = SVGVec2(x: isRel ? cur.x + x : x, y: cur.y)
                currentSubpath?.segments.append(.lineTo(pt))
                cur = pt
                prevCmd = activeCmd

            case 0x56 /* 'V' */, 0x76 /* 'v' */:
                let isRel = (activeCmd == 0x76)
                guard let y = scanner.readNumber() else {
                    activeCmd = 0
                    continue
                }
                ensureSubpath()
                let pt = SVGVec2(x: cur.x, y: isRel ? cur.y + y : y)
                currentSubpath?.segments.append(.lineTo(pt))
                cur = pt
                prevCmd = activeCmd

            case 0x43 /* 'C' */, 0x63 /* 'c' */:
                let isRel = (activeCmd == 0x63)
                guard let x1 = scanner.readNumber(), let y1 = scanner.readNumber(),
                      let x2 = scanner.readNumber(), let y2 = scanner.readNumber(),
                      let x = scanner.readNumber(), let y = scanner.readNumber() else {
                    activeCmd = 0
                    continue
                }
                ensureSubpath()
                let c1 = isRel ? SVGVec2(x: cur.x + x1, y: cur.y + y1) : SVGVec2(x: x1, y: y1)
                let c2 = isRel ? SVGVec2(x: cur.x + x2, y: cur.y + y2) : SVGVec2(x: x2, y: y2)
                let p3 = isRel ? SVGVec2(x: cur.x + x, y: cur.y + y) : SVGVec2(x: x, y: y)
                currentSubpath?.segments.append(.cubicTo(c1, c2, p3))
                lastCubicCtrl = c2
                cur = p3
                prevCmd = activeCmd

            case 0x53 /* 'S' */, 0x73 /* 's' */:
                let isRel = (activeCmd == 0x73)
                guard let x2 = scanner.readNumber(), let y2 = scanner.readNumber(),
                      let x = scanner.readNumber(), let y = scanner.readNumber() else {
                    activeCmd = 0
                    continue
                }
                ensureSubpath()
                let c1: SVGVec2
                if prevCmd == 0x43 || prevCmd == 0x63 || prevCmd == 0x53 || prevCmd == 0x73 {
                    c1 = SVGVec2(x: 2.0 * cur.x - lastCubicCtrl.x, y: 2.0 * cur.y - lastCubicCtrl.y)
                } else {
                    c1 = cur
                }
                let c2 = isRel ? SVGVec2(x: cur.x + x2, y: cur.y + y2) : SVGVec2(x: x2, y: y2)
                let p3 = isRel ? SVGVec2(x: cur.x + x, y: cur.y + y) : SVGVec2(x: x, y: y)
                currentSubpath?.segments.append(.cubicTo(c1, c2, p3))
                lastCubicCtrl = c2
                cur = p3
                prevCmd = activeCmd

            case 0x51 /* 'Q' */, 0x71 /* 'q' */:
                let isRel = (activeCmd == 0x71)
                guard let x1 = scanner.readNumber(), let y1 = scanner.readNumber(),
                      let x = scanner.readNumber(), let y = scanner.readNumber() else {
                    activeCmd = 0
                    continue
                }
                ensureSubpath()
                let c1 = isRel ? SVGVec2(x: cur.x + x1, y: cur.y + y1) : SVGVec2(x: x1, y: y1)
                let p2 = isRel ? SVGVec2(x: cur.x + x, y: cur.y + y) : SVGVec2(x: x, y: y)
                currentSubpath?.segments.append(.quadTo(c1, p2))
                lastQuadCtrl = c1
                cur = p2
                prevCmd = activeCmd

            case 0x54 /* 'T' */, 0x74 /* 't' */:
                let isRel = (activeCmd == 0x74)
                guard let x = scanner.readNumber(), let y = scanner.readNumber() else {
                    activeCmd = 0
                    continue
                }
                ensureSubpath()
                let c1: SVGVec2
                if prevCmd == 0x51 || prevCmd == 0x71 || prevCmd == 0x54 || prevCmd == 0x74 {
                    c1 = SVGVec2(x: 2.0 * cur.x - lastQuadCtrl.x, y: 2.0 * cur.y - lastQuadCtrl.y)
                } else {
                    c1 = cur
                }
                let p2 = isRel ? SVGVec2(x: cur.x + x, y: cur.y + y) : SVGVec2(x: x, y: y)
                currentSubpath?.segments.append(.quadTo(c1, p2))
                lastQuadCtrl = c1
                cur = p2
                prevCmd = activeCmd

            case 0x41 /* 'A' */, 0x61 /* 'a' */:
                let isRel = (activeCmd == 0x61)
                guard let rx = scanner.readNumber(),
                      let ry = scanner.readNumber(),
                      let xAxisRot = scanner.readNumber(),
                      let largeArc = scanner.readFlag(),
                      let sweep = scanner.readFlag(),
                      let x = scanner.readNumber(),
                      let y = scanner.readNumber() else {
                    activeCmd = 0
                    continue
                }
                ensureSubpath()
                let dest = isRel ? SVGVec2(x: cur.x + x, y: cur.y + y) : SVGVec2(x: x, y: y)
                appendArcSegments(
                    from: cur,
                    to: dest,
                    rx: rx,
                    ry: ry,
                    xAxisRotationDeg: xAxisRot,
                    largeArc: largeArc,
                    sweep: sweep,
                    into: &currentSubpath!.segments
                )
                cur = dest
                prevCmd = activeCmd

            case 0x5A /* 'Z' */, 0x7A /* 'z' */:
                if var sp = currentSubpath {
                    sp.isClosed = true
                    subpaths.append(sp)
                    currentSubpath = nil
                }
                cur = subStart
                prevCmd = activeCmd
                activeCmd = 0

            default:
                activeCmd = 0
            }
        }

        flushSubpath()
        return subpaths
    }

    private static func appendArcSegments(
        from p1: SVGVec2,
        to p2: SVGVec2,
        rx rawRx: Double,
        ry rawRy: Double,
        xAxisRotationDeg: Double,
        largeArc: Bool,
        sweep: Bool,
        into segments: inout [SVGPathSegment]
    ) {
        if abs(p1.x - p2.x) < 1e-9 && abs(p1.y - p2.y) < 1e-9 { return }
        var rx = abs(rawRx)
        var ry = abs(rawRy)
        if rx < 1e-9 || ry < 1e-9 {
            segments.append(.lineTo(p2))
            return
        }

        let phi = xAxisRotationDeg * .pi / 180.0
        let cosPhi = cos(phi)
        let sinPhi = sin(phi)

        let dx2 = (p1.x - p2.x) * 0.5
        let dy2 = (p1.y - p2.y) * 0.5
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        let rxSq0 = rx * rx
        let rySq0 = ry * ry
        let x1pSq = x1p * x1p
        let y1pSq = y1p * y1p

        let lambda = x1pSq / rxSq0 + y1pSq / rySq0
        if lambda > 1.0 {
            let s = sqrt(lambda)
            rx *= s
            ry *= s
        }

        let rxSq = rx * rx
        let rySq = ry * ry
        let num = max(0.0, rxSq * rySq - rxSq * y1pSq - rySq * x1pSq)
        let den = rxSq * y1pSq + rySq * x1pSq
        let coef = (largeArc == sweep ? -1.0 : 1.0) * (den > 1e-12 ? sqrt(num / den) : 0.0)
        let cxp = coef * (rx * y1p / ry)
        let cyp = coef * (-ry * x1p / rx)

        let cx = cosPhi * cxp - sinPhi * cyp + (p1.x + p2.x) * 0.5
        let cy = sinPhi * cxp + cosPhi * cyp + (p1.y + p2.y) * 0.5

        @inline(__always)
        func vecAngle(ux: Double, uy: Double, vx: Double, vy: Double) -> Double {
            atan2(ux * vy - uy * vx, ux * vx + uy * vy)
        }

        let ux = (x1p - cxp) / rx
        let uy = (y1p - cyp) / ry
        let vx = (-x1p - cxp) / rx
        let vy = (-y1p - cyp) / ry

        let theta1 = vecAngle(ux: 1, uy: 0, vx: ux, vy: uy)
        var dTheta = vecAngle(ux: ux, uy: uy, vx: vx, vy: vy)
        if !sweep && dTheta > 0 {
            dTheta -= 2.0 * .pi
        } else if sweep && dTheta < 0 {
            dTheta += 2.0 * .pi
        }

        let segCount = max(1, Int(ceil(abs(dTheta) / (.pi * 0.5))))
        let delta = dTheta / Double(segCount)
        let alpha = (4.0 / 3.0) * tan(delta * 0.25)

        @inline(__always)
        func mapUnit(_ px: Double, _ py: Double) -> SVGVec2 {
            SVGVec2(
                x: cx + cosPhi * rx * px - sinPhi * ry * py,
                y: cy + sinPhi * rx * px + cosPhi * ry * py
            )
        }

        for i in 0..<segCount {
            let t0 = theta1 + Double(i) * delta
            let t1 = t0 + delta
            let c0 = cos(t0), s0 = sin(t0)
            let c1 = cos(t1), s1 = sin(t1)
            let cp1 = mapUnit(c0 - alpha * s0, s0 + alpha * c0)
            let cp2 = mapUnit(c1 + alpha * s1, s1 - alpha * c1)
            let endPt = (i == segCount - 1) ? p2 : mapUnit(c1, s1)
            segments.append(.cubicTo(cp1, cp2, endPt))
        }
    }

    // MARK: - Paint / Color / Transform / ViewBox Parsers

    private static func parsePaint(_ raw: String, paintServers: [String: SVGColor]) -> SVGPaint? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let lower = s.lowercased()

        if lower == "none" || lower == "transparent" {
            return SVGPaint.none
        }
        if lower == "currentcolor" {
            return .currentColor
        }
        if lower == "inherit" {
            return nil
        }

        if lower.hasPrefix("url(") {
            if let hash = s.firstIndex(of: "#") {
                let afterHash = s.index(after: hash)
                let end = s[afterHash...].firstIndex(where: { $0 == ")" || $0 == "\"" || $0 == "'" || $0.isWhitespace }) ?? s.endIndex
                let id = String(s[afterHash..<end])
                if let c = paintServers[id] {
                    return .color(c)
                }
            }
            return .color(.black)
        }

        if lower.hasPrefix("#") {
            let hex = Array(lower.dropFirst().utf8)
            switch hex.count {
            case 3:
                guard let r = hexDigit(hex[0]), let g = hexDigit(hex[1]), let b = hexDigit(hex[2]) else { return nil }
                return .color(SVGColor(r: Double(r * 17) / 255.0, g: Double(g * 17) / 255.0, b: Double(b * 17) / 255.0, a: 1.0))
            case 4:
                guard let r = hexDigit(hex[0]), let g = hexDigit(hex[1]), let b = hexDigit(hex[2]), let a = hexDigit(hex[3]) else { return nil }
                return .color(SVGColor(r: Double(r * 17) / 255.0, g: Double(g * 17) / 255.0, b: Double(b * 17) / 255.0, a: Double(a * 17) / 255.0))
            case 6:
                guard let r = hexByte(hex[0], hex[1]), let g = hexByte(hex[2], hex[3]), let b = hexByte(hex[4], hex[5]) else { return nil }
                return .color(SVGColor(r: Double(r) / 255.0, g: Double(g) / 255.0, b: Double(b) / 255.0, a: 1.0))
            case 8:
                guard let r = hexByte(hex[0], hex[1]), let g = hexByte(hex[2], hex[3]), let b = hexByte(hex[4], hex[5]), let a = hexByte(hex[6], hex[7]) else { return nil }
                return .color(SVGColor(r: Double(r) / 255.0, g: Double(g) / 255.0, b: Double(b) / 255.0, a: Double(a) / 255.0))
            default:
                return nil
            }
        }

        if lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(") {
            if let open = lower.firstIndex(of: "("), let close = lower.lastIndex(of: ")") {
                let inner = lower[lower.index(after: open)..<close]
                let parts = inner.split(whereSeparator: { $0 == "," || $0 == "/" || $0.isWhitespace })
                if parts.count >= 3 {
                    func parseChannel(_ tok: Substring) -> Double? {
                        if tok.hasSuffix("%") {
                            guard let v = Double(tok.dropLast()) else { return nil }
                            return max(0, min(1, v / 100.0))
                        }
                        guard let v = Double(tok) else { return nil }
                        return max(0, min(1, v / 255.0))
                    }
                    if let r = parseChannel(parts[0]), let g = parseChannel(parts[1]), let b = parseChannel(parts[2]) {
                        var a = 1.0
                        if parts.count >= 4 {
                            let aTok = parts[3]
                            if aTok.hasSuffix("%"), let v = Double(aTok.dropLast()) {
                                a = max(0, min(1, v / 100.0))
                            } else if let v = Double(aTok) {
                                a = max(0, min(1, v))
                            }
                        }
                        return .color(SVGColor(r: r, g: g, b: b, a: a))
                    }
                }
            }
            return nil
        }

        if let named = namedColors[lower] {
            return .color(named)
        }
        return nil
    }

    private static let namedColors: [String: SVGColor] = [
        "black": SVGColor(r: 0, g: 0, b: 0, a: 1),
        "white": SVGColor(r: 1, g: 1, b: 1, a: 1),
        "red": SVGColor(r: 1, g: 0, b: 0, a: 1),
        "green": SVGColor(r: 0, g: 0.502, b: 0, a: 1),
        "lime": SVGColor(r: 0, g: 1, b: 0, a: 1),
        "blue": SVGColor(r: 0, g: 0, b: 1, a: 1),
        "yellow": SVGColor(r: 1, g: 1, b: 0, a: 1),
        "cyan": SVGColor(r: 0, g: 1, b: 1, a: 1),
        "aqua": SVGColor(r: 0, g: 1, b: 1, a: 1),
        "magenta": SVGColor(r: 1, g: 0, b: 1, a: 1),
        "fuchsia": SVGColor(r: 1, g: 0, b: 1, a: 1),
        "orange": SVGColor(r: 1, g: 0.647, b: 0, a: 1),
        "purple": SVGColor(r: 0.502, g: 0, b: 0.502, a: 1),
        "pink": SVGColor(r: 1, g: 0.753, b: 0.796, a: 1),
        "gray": SVGColor(r: 0.502, g: 0.502, b: 0.502, a: 1),
        "grey": SVGColor(r: 0.502, g: 0.502, b: 0.502, a: 1),
        "silver": SVGColor(r: 0.753, g: 0.753, b: 0.753, a: 1),
        "darkgray": SVGColor(r: 0.663, g: 0.663, b: 0.663, a: 1),
        "darkgrey": SVGColor(r: 0.663, g: 0.663, b: 0.663, a: 1),
        "lightgray": SVGColor(r: 0.827, g: 0.827, b: 0.827, a: 1),
        "lightgrey": SVGColor(r: 0.827, g: 0.827, b: 0.827, a: 1),
        "navy": SVGColor(r: 0, g: 0, b: 0.502, a: 1),
        "teal": SVGColor(r: 0, g: 0.502, b: 0.502, a: 1),
        "maroon": SVGColor(r: 0.502, g: 0, b: 0, a: 1),
        "olive": SVGColor(r: 0.502, g: 0.502, b: 0, a: 1),
        "brown": SVGColor(r: 0.647, g: 0.165, b: 0.165, a: 1),
        "gold": SVGColor(r: 1, g: 0.843, b: 0, a: 1),
        "indigo": SVGColor(r: 0.294, g: 0, b: 0.510, a: 1),
        "violet": SVGColor(r: 0.933, g: 0.510, b: 0.933, a: 1),
        "coral": SVGColor(r: 1, g: 0.498, b: 0.314, a: 1),
        "crimson": SVGColor(r: 0.863, g: 0.078, b: 0.235, a: 1),
    ]

    private static func parseViewBox(_ raw: String) -> SVGViewBox? {
        let nums = parseNumberList(raw)
        guard nums.count >= 4, nums[2] > 0, nums[3] > 0 else { return nil }
        return SVGViewBox(x: nums[0], y: nums[1], width: nums[2], height: nums[3])
    }

    private static func parseLength(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty, !s.hasSuffix("%") else { return nil }
        var scanner = SVGNumberScanner(Array(s.utf8))
        guard let v = scanner.readNumber() else { return nil }
        if s.hasSuffix("pt") {
            return v * (96.0 / 72.0)
        }
        return v
    }

    private static func parseDoubleValue(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.hasSuffix("%") {
            guard let v = Double(s.dropLast()) else { return nil }
            return v / 100.0
        }
        return Double(s)
    }

    private static func parseNumberList(_ raw: String) -> [Double] {
        var scanner = SVGNumberScanner(Array(raw.utf8))
        var out: [Double] = []
        while let n = scanner.readNumber() {
            out.append(n)
        }
        return out
    }

    private static func parseTransform(_ raw: String) -> SVGTransform2D {
        var result = SVGTransform2D.identity
        var rest = raw[...]
        while let openParen = rest.firstIndex(of: "(") {
            let fnName = rest[..<openParen]
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
                .lowercased()
            let afterOpen = rest.index(after: openParen)
            guard let closeParen = rest[afterOpen...].firstIndex(of: ")") else { break }
            let args = parseNumberList(String(rest[afterOpen..<closeParen]))
            rest = rest[rest.index(after: closeParen)...]

            let m: SVGTransform2D
            switch fnName {
            case "matrix" where args.count >= 6:
                m = SVGTransform2D(a: args[0], b: args[1], c: args[2], d: args[3], e: args[4], f: args[5])
            case "translate" where args.count >= 1:
                let tx = args[0]
                let ty = args.count >= 2 ? args[1] : 0
                m = SVGTransform2D(a: 1, b: 0, c: 0, d: 1, e: tx, f: ty)
            case "scale" where args.count >= 1:
                let sx = args[0]
                let sy = args.count >= 2 ? args[1] : sx
                m = SVGTransform2D(a: sx, b: 0, c: 0, d: sy, e: 0, f: 0)
            case "rotate" where args.count >= 1:
                let rad = args[0] * .pi / 180.0
                let cs = cos(rad)
                let sn = sin(rad)
                let rot = SVGTransform2D(a: cs, b: sn, c: -sn, d: cs, e: 0, f: 0)
                if args.count >= 3 {
                    let cx = args[1]
                    let cy = args[2]
                    let t1 = SVGTransform2D(a: 1, b: 0, c: 0, d: 1, e: cx, f: cy)
                    let t2 = SVGTransform2D(a: 1, b: 0, c: 0, d: 1, e: -cx, f: -cy)
                    m = t1.concatenating(rot).concatenating(t2)
                } else {
                    m = rot
                }
            case "skewx" where args.count >= 1:
                m = SVGTransform2D(a: 1, b: 0, c: tan(args[0] * .pi / 180.0), d: 1, e: 0, f: 0)
            case "skewy" where args.count >= 1:
                m = SVGTransform2D(a: 1, b: tan(args[0] * .pi / 180.0), c: 0, d: 1, e: 0, f: 0)
            default:
                continue
            }
            result = result.concatenating(m)
        }
        return result
    }

    // MARK: - Low-Level XML Byte Scanning Helpers

    private static func normalizeTagName(_ raw: String) -> String {
        let lower = raw.lowercased()
        if let colon = lower.lastIndex(of: ":") {
            return String(lower[lower.index(after: colon)...])
        }
        return lower
    }

    private static func findByte(_ target: UInt8, in bytes: [UInt8], from start: Int) -> Int? {
        var i = start
        let n = bytes.count
        while i < n {
            if bytes[i] == target { return i }
            i += 1
        }
        return nil
    }

    private static func matchesASCII(_ bytes: [UInt8], at start: Int, literal: String) -> Bool {
        let lit = Array(literal.utf8)
        guard start + lit.count <= bytes.count else { return false }
        for i in 0..<lit.count {
            if bytes[start + i] != lit[i] { return false }
        }
        return true
    }

    private static func skipUntil(_ bytes: [UInt8], from start: Int, b0: UInt8, b1: UInt8) -> Int {
        var i = start
        let n = bytes.count
        while i + 1 < n {
            if bytes[i] == b0 && bytes[i + 1] == b1 {
                return i + 2
            }
            i += 1
        }
        return n
    }

    private static func skipComment(_ bytes: [UInt8], from start: Int) -> Int {
        var i = start
        let n = bytes.count
        while i + 2 < n {
            if bytes[i] == 0x2D && bytes[i + 1] == 0x2D && bytes[i + 2] == 0x3E {
                return i + 3
            }
            i += 1
        }
        return n
    }

    private static func skipCDATA(_ bytes: [UInt8], from start: Int) -> Int {
        var i = start
        let n = bytes.count
        while i + 2 < n {
            if bytes[i] == 0x5D && bytes[i + 1] == 0x5D && bytes[i + 2] == 0x3E {
                return i + 3
            }
            i += 1
        }
        return n
    }

    private static func skipDoctypeOrDecl(_ bytes: [UInt8], from start: Int) -> Int {
        var i = start
        var bracketDepth = 0
        let n = bytes.count
        while i < n {
            let b = bytes[i]
            if b == 0x5B /* '[' */ {
                bracketDepth += 1
            } else if b == 0x5D /* ']' */ && bracketDepth > 0 {
                bracketDepth -= 1
            } else if b == 0x3E /* '>' */ && bracketDepth == 0 {
                return i + 1
            }
            i += 1
        }
        return n
    }

    private static func findClosingTag(
        _ bytes: [UInt8],
        from start: Int,
        tagName: String
    ) -> (contentEnd: Int, afterTag: Int) {
        let needle = Array("</\(tagName)".utf8)
        let n = bytes.count
        var i = start
        while i + needle.count <= n {
            if bytes[i] == 0x3C && bytes[i + 1] == 0x2F {
                var matched = true
                for k in 2..<needle.count {
                    let b = bytes[i + k]
                    let lower = (b >= 0x41 && b <= 0x5A) ? (b + 32) : b
                    if lower != needle[k] {
                        matched = false
                        break
                    }
                }
                if matched {
                    if let gt = findByte(0x3E, in: bytes, from: i + needle.count) {
                        return (i, gt + 1)
                    }
                    return (i, n)
                }
            }
            i += 1
        }
        return (n, n)
    }

    private static func readTagName(_ bytes: [UInt8], idx: inout Int) -> String {
        let n = bytes.count
        while idx < n && isASCIIWhitespace(bytes[idx]) {
            idx += 1
        }
        let start = idx
        while idx < n {
            let b = bytes[idx]
            if isASCIIWhitespace(b) || b == 0x3E /* '>' */ || b == 0x2F /* '/' */ {
                break
            }
            idx += 1
        }
        return String(decoding: bytes[start..<idx], as: UTF8.self)
    }

    private static func readAttributes(_ bytes: [UInt8], idx: inout Int) -> [String: String] {
        var attrs: [String: String] = [:]
        let n = bytes.count

        while idx < n {
            while idx < n && isASCIIWhitespace(bytes[idx]) {
                idx += 1
            }
            if idx >= n { break }
            let b = bytes[idx]
            if b == 0x3E /* '>' */ || b == 0x2F /* '/' */ {
                break
            }

            let nameStart = idx
            while idx < n {
                let c = bytes[idx]
                if isASCIIWhitespace(c) || c == 0x3D /* '=' */ || c == 0x3E || c == 0x2F {
                    break
                }
                idx += 1
            }
            let rawAttrName = String(decoding: bytes[nameStart..<idx], as: UTF8.self)
            let attrName = rawAttrName.lowercased()

            while idx < n && isASCIIWhitespace(bytes[idx]) {
                idx += 1
            }
            guard idx < n, bytes[idx] == 0x3D /* '=' */ else {
                continue
            }
            idx += 1
            while idx < n && isASCIIWhitespace(bytes[idx]) {
                idx += 1
            }
            guard idx < n else { break }

            let quote = bytes[idx]
            let val: String
            if quote == 0x22 /* '"' */ || quote == 0x27 /* '\'' */ {
                idx += 1
                let valStart = idx
                while idx < n && bytes[idx] != quote {
                    idx += 1
                }
                val = decodeXMLEntities(String(decoding: bytes[valStart..<idx], as: UTF8.self))
                if idx < n { idx += 1 }
            } else {
                let valStart = idx
                while idx < n {
                    let c = bytes[idx]
                    if isASCIIWhitespace(c) || c == 0x3E || c == 0x2F {
                        break
                    }
                    idx += 1
                }
                val = decodeXMLEntities(String(decoding: bytes[valStart..<idx], as: UTF8.self))
            }

            if !attrName.isEmpty {
                attrs[attrName] = val
            }
        }
        return attrs
    }

    private static func consumeTagEnd(_ bytes: [UInt8], idx: inout Int) -> Bool {
        let n = bytes.count
        var selfClosing = false
        while idx < n {
            let b = bytes[idx]
            idx += 1
            if b == 0x2F /* '/' */ {
                selfClosing = true
            } else if b == 0x3E /* '>' */ {
                return selfClosing
            }
        }
        return selfClosing
    }

    private static func decodeXMLEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        return s
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}

// MARK: - Fast SVG Number & Flag Scanner

private struct SVGNumberScanner {
    let bytes: [UInt8]
    var idx: Int = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    @inline(__always)
    func peek() -> UInt8? {
        idx < bytes.count ? bytes[idx] : nil
    }

    @inline(__always)
    mutating func advance() {
        if idx < bytes.count { idx += 1 }
    }

    @inline(__always)
    mutating func skipSeparators() {
        let n = bytes.count
        while idx < n {
            let b = bytes[idx]
            if isASCIIWhitespace(b) || b == 0x2C /* ',' */ {
                idx += 1
            } else {
                break
            }
        }
    }

    mutating func readFlag() -> Bool? {
        skipSeparators()
        guard idx < bytes.count else { return nil }
        let b = bytes[idx]
        if b == 0x30 /* '0' */ {
            idx += 1
            return false
        }
        if b == 0x31 /* '1' */ {
            idx += 1
            return true
        }
        return nil
    }

    mutating func readNumber() -> Double? {
        skipSeparators()
        let n = bytes.count
        guard idx < n else { return nil }

        let start = idx
        var sign = 1.0
        if bytes[idx] == 0x2D /* '-' */ {
            sign = -1.0
            idx += 1
        } else if bytes[idx] == 0x2B /* '+' */ {
            idx += 1
        }

        var value = 0.0
        var hasDigits = false
        while idx < n {
            let b = bytes[idx]
            if b >= 0x30 && b <= 0x39 {
                value = value * 10.0 + Double(b - 0x30)
                hasDigits = true
                idx += 1
            } else {
                break
            }
        }

        if idx < n && bytes[idx] == 0x2E /* '.' */ {
            idx += 1
            var fracScale = 0.1
            while idx < n {
                let b = bytes[idx]
                if b >= 0x30 && b <= 0x39 {
                    value += Double(b - 0x30) * fracScale
                    fracScale *= 0.1
                    hasDigits = true
                    idx += 1
                } else {
                    break
                }
            }
        }

        if !hasDigits {
            idx = start
            return nil
        }

        // Optional scientific notation exponent (e.g. 1.5e-3)
        if idx < n && (bytes[idx] == 0x65 /* 'e' */ || bytes[idx] == 0x45 /* 'E' */) {
            let expStart = idx
            idx += 1
            var expSign = 1
            if idx < n && bytes[idx] == 0x2D {
                expSign = -1
                idx += 1
            } else if idx < n && bytes[idx] == 0x2B {
                idx += 1
            }
            var expVal = 0
            var hasExpDigits = false
            while idx < n {
                let b = bytes[idx]
                if b >= 0x30 && b <= 0x39 {
                    if expVal < 1000 {
                        expVal = expVal * 10 + Int(b - 0x30)
                    }
                    hasExpDigits = true
                    idx += 1
                } else {
                    break
                }
            }
            if hasExpDigits {
                value *= pow(10.0, Double(expSign * expVal))
            } else {
                idx = expStart
            }
        }

        return sign * value
    }
}

// MARK: - Small Byte & Math Utilities

@inline(__always)
private func isASCIIWhitespace(_ b: UInt8) -> Bool {
    b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D
}

@inline(__always)
private func isASCIILetter(_ b: UInt8) -> Bool {
    (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
}

@inline(__always)
private func hexDigit(_ b: UInt8) -> Int? {
    if b >= 0x30 && b <= 0x39 { return Int(b - 0x30) }
    if b >= 0x61 && b <= 0x66 { return Int(b - 0x61) + 10 }
    if b >= 0x41 && b <= 0x46 { return Int(b - 0x41) + 10 }
    return nil
}

@inline(__always)
private func hexByte(_ hi: UInt8, _ lo: UInt8) -> Int? {
    guard let h = hexDigit(hi), let l = hexDigit(lo) else { return nil }
    return (h << 4) | l
}

@inline(__always)
private func clamp01(_ v: Float) -> Float {
    if v <= 0 { return 0 }
    if v >= 1 { return 1 }
    return v
}

@inline(__always)
private func toByteF(_ v: Float) -> UInt8 {
    if v <= 0 { return 0 }
    if v >= 1 { return 255 }
    return UInt8(v * 255.0 + 0.5)
}
