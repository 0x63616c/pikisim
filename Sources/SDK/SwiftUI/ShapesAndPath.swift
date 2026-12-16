import Foundation
import PikiProtocol
import PikiRuntime
#if canImport(CoreGraphics)
import CoreGraphics
#elseif PIKI_SDK_BUILD
import CoreGraphics
#else
import PikiCoreGraphics
#endif

#if PIKI_SDK_BUILD
import UIKit
#else
import PikiUIKit
#endif

// MARK: - FillStyle & StrokeStyle

public struct FillStyle: Equatable, Hashable, Sendable {
    public var isEOFilled: Bool
    public var isAntialiased: Bool

    public init(eoFill: Bool = false, antialiased: Bool = true) {
        self.isEOFilled = eoFill
        self.isAntialiased = antialiased
    }
}

public struct StrokeStyle: Equatable, Hashable, Sendable {
    public var lineWidth: CGFloat
    public var lineCap: CGLineCap
    public var lineJoin: CGLineJoin
    public var miterLimit: CGFloat
    public var dash: [CGFloat]
    public var dashPhase: CGFloat

    public init(
        lineWidth: CGFloat = 1,
        lineCap: CGLineCap = .butt,
        lineJoin: CGLineJoin = .miter,
        miterLimit: CGFloat = 10,
        dash: [CGFloat] = [],
        dashPhase: CGFloat = 0
    ) {
        self.lineWidth = lineWidth
        self.lineCap = lineCap
        self.lineJoin = lineJoin
        self.miterLimit = miterLimit
        self.dash = dash
        self.dashPhase = dashPhase
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(lineWidth)
        hasher.combine(lineCap.rawValue)
        hasher.combine(lineJoin.rawValue)
        hasher.combine(miterLimit)
        hasher.combine(dash)
        hasher.combine(dashPhase)
    }
}

// MARK: - RectangleCornerRadii

public struct RectangleCornerRadii: Equatable, Hashable, Sendable {
    public var topLeading: CGFloat
    public var bottomLeading: CGFloat
    public var bottomTrailing: CGFloat
    public var topTrailing: CGFloat

    public init(
        topLeading: CGFloat = 0,
        bottomLeading: CGFloat = 0,
        bottomTrailing: CGFloat = 0,
        topTrailing: CGFloat = 0
    ) {
        self.topLeading = topLeading
        self.bottomLeading = bottomLeading
        self.bottomTrailing = bottomTrailing
        self.topTrailing = topTrailing
    }
}

// MARK: - Path

public struct Path: Equatable, Sendable, Shape, _PikiRenderable {
    public typealias Body = Never

    public enum Element: Equatable, Sendable {
        case move(to: CGPoint)
        case line(to: CGPoint)
        case quadCurve(to: CGPoint, control: CGPoint)
        case curve(to: CGPoint, control1: CGPoint, control2: CGPoint)
        case closeSubpath
    }

    var elements: [Element] = []

    public init() {}

    public init(_ callback: (inout Path) -> ()) {
        var p = Path()
        callback(&p)
        self = p
    }

    public init(_ rect: CGRect) {
        self.init()
        addRect(rect)
    }

    public init(roundedRect rect: CGRect, cornerSize: CGSize, style: RoundedCornerStyle = .circular) {
        self.init()
        addRoundedRect(in: rect, cornerSize: cornerSize, style: style)
    }

    public init(roundedRect rect: CGRect, cornerRadius: CGFloat, style: RoundedCornerStyle = .circular) {
        self.init()
        addRoundedRect(in: rect, cornerSize: CGSize(width: cornerRadius, height: cornerRadius), style: style)
    }

    public init(roundedRect rect: CGRect, cornerRadii: RectangleCornerRadii, style: RoundedCornerStyle = .circular) {
        self.init()
        addRoundedRect(in: rect, cornerRadii: cornerRadii, style: style)
    }

    public init(ellipseIn rect: CGRect) {
        self.init()
        addEllipse(in: rect)
    }

    public init(_ path: CGPath) {
        self.init()
        let box = path.boundingBoxOfPath
        if !box.isNull && !box.isEmpty {
            addRect(box)
        }
    }

    public var isEmpty: Bool {
        elements.isEmpty
    }

    public var currentPoint: CGPoint? {
        for element in elements.reversed() {
            switch element {
            case .move(let p), .line(let p), .quadCurve(let p, _), .curve(let p, _, _):
                return p
            case .closeSubpath:
                continue
            }
        }
        return nil
    }

    public var boundingRect: CGRect {
        guard !elements.isEmpty else { return .zero }
        var minX = CGFloat.infinity
        var minY = CGFloat.infinity
        var maxX = -CGFloat.infinity
        var maxY = -CGFloat.infinity
        var hasPoint = false

        func include(_ p: CGPoint) {
            hasPoint = true
            if p.x < minX { minX = p.x }
            if p.y < minY { minY = p.y }
            if p.x > maxX { maxX = p.x }
            if p.y > maxY { maxY = p.y }
        }

        var current = CGPoint.zero
        for element in elements {
            switch element {
            case .move(let to):
                include(to)
                current = to
            case .line(let to):
                include(to)
                current = to
            case .quadCurve(let to, let control):
                let steps = 16
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    let u = 1 - t
                    include(CGPoint(
                        x: u * u * current.x + 2 * u * t * control.x + t * t * to.x,
                        y: u * u * current.y + 2 * u * t * control.y + t * t * to.y
                    ))
                }
                current = to
            case .curve(let to, let c1, let c2):
                let steps = 16
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    let u = 1 - t
                    include(CGPoint(
                        x: u * u * u * current.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * to.x,
                        y: u * u * u * current.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * to.y
                    ))
                }
                current = to
            case .closeSubpath:
                break
            }
        }

        guard hasPoint else { return .zero }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    public func forEach(_ body: (Element) -> Void) {
        for element in elements {
            body(element)
        }
    }

    // MARK: - Path Building

    public mutating func move(to p: CGPoint) {
        elements.append(.move(to: p))
    }

    public mutating func addLine(to p: CGPoint) {
        if elements.isEmpty {
            elements.append(.move(to: p))
        } else {
            elements.append(.line(to: p))
        }
    }

    public mutating func addLines(_ lines: [CGPoint]) {
        guard let first = lines.first else { return }
        move(to: first)
        for point in lines.dropFirst() {
            addLine(to: point)
        }
    }

    public mutating func addQuadCurve(to p: CGPoint, control cp: CGPoint) {
        elements.append(.quadCurve(to: p, control: cp))
    }

    public mutating func addCurve(to p: CGPoint, control1 cp1: CGPoint, control2 cp2: CGPoint) {
        elements.append(.curve(to: p, control1: cp1, control2: cp2))
    }

    public mutating func closeSubpath() {
        elements.append(.closeSubpath)
    }

    public mutating func addRect(_ rect: CGRect, transform: CGAffineTransform = .identity) {
        guard !rect.isNull, !rect.isEmpty else { return }
        let p0 = CGPoint(x: rect.minX, y: rect.minY).applying(transform)
        let p1 = CGPoint(x: rect.maxX, y: rect.minY).applying(transform)
        let p2 = CGPoint(x: rect.maxX, y: rect.maxY).applying(transform)
        let p3 = CGPoint(x: rect.minX, y: rect.maxY).applying(transform)
        move(to: p0)
        addLine(to: p1)
        addLine(to: p2)
        addLine(to: p3)
        closeSubpath()
    }

    public mutating func addRects(_ rects: [CGRect], transform: CGAffineTransform = .identity) {
        for r in rects {
            addRect(r, transform: transform)
        }
    }

    public mutating func addRoundedRect(
        in rect: CGRect,
        cornerSize: CGSize,
        style: RoundedCornerStyle = .circular,
        transform: CGAffineTransform = .identity
    ) {
        let rx = min(max(0, cornerSize.width), rect.width / 2)
        let ry = min(max(0, cornerSize.height), rect.height / 2)
        if rx == 0 || ry == 0 {
            addRect(rect, transform: transform)
            return
        }
        let k: CGFloat = 0.5522847498307936
        let cx = rx * k
        let cy = ry * k
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x, y: y).applying(transform)
        }
        move(to: pt(rect.minX + rx, rect.minY))
        addLine(to: pt(rect.maxX - rx, rect.minY))
        addCurve(
            to: pt(rect.maxX, rect.minY + ry),
            control1: pt(rect.maxX - rx + cx, rect.minY),
            control2: pt(rect.maxX, rect.minY + ry - cy)
        )
        addLine(to: pt(rect.maxX, rect.maxY - ry))
        addCurve(
            to: pt(rect.maxX - rx, rect.maxY),
            control1: pt(rect.maxX, rect.maxY - ry + cy),
            control2: pt(rect.maxX - rx + cx, rect.maxY)
        )
        addLine(to: pt(rect.minX + rx, rect.maxY))
        addCurve(
            to: pt(rect.minX, rect.maxY - ry),
            control1: pt(rect.minX + rx - cx, rect.maxY),
            control2: pt(rect.minX, rect.maxY - ry + cy)
        )
        addLine(to: pt(rect.minX, rect.minY + ry))
        addCurve(
            to: pt(rect.minX + rx, rect.minY),
            control1: pt(rect.minX, rect.minY + ry - cy),
            control2: pt(rect.minX + rx - cx, rect.minY)
        )
        closeSubpath()
    }

    public mutating func addRoundedRect(
        in rect: CGRect,
        cornerRadii: RectangleCornerRadii,
        style: RoundedCornerStyle = .circular,
        transform: CGAffineTransform = .identity
    ) {
        let maxR = min(rect.width, rect.height) / 2
        let tl = min(max(0, cornerRadii.topLeading), maxR)
        let tr = min(max(0, cornerRadii.topTrailing), maxR)
        let br = min(max(0, cornerRadii.bottomTrailing), maxR)
        let bl = min(max(0, cornerRadii.bottomLeading), maxR)
        let k: CGFloat = 0.5522847498307936
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x, y: y).applying(transform)
        }
        move(to: pt(rect.minX + tl, rect.minY))
        addLine(to: pt(rect.maxX - tr, rect.minY))
        if tr > 0 {
            addCurve(
                to: pt(rect.maxX, rect.minY + tr),
                control1: pt(rect.maxX - tr * (1 - k), rect.minY),
                control2: pt(rect.maxX, rect.minY + tr * (1 - k))
            )
        }
        addLine(to: pt(rect.maxX, rect.maxY - br))
        if br > 0 {
            addCurve(
                to: pt(rect.maxX - br, rect.maxY),
                control1: pt(rect.maxX, rect.maxY - br * (1 - k)),
                control2: pt(rect.maxX - br * (1 - k), rect.maxY)
            )
        }
        addLine(to: pt(rect.minX + bl, rect.maxY))
        if bl > 0 {
            addCurve(
                to: pt(rect.minX, rect.maxY - bl),
                control1: pt(rect.minX + bl * (1 - k), rect.maxY),
                control2: pt(rect.minX, rect.maxY - bl * (1 - k))
            )
        }
        addLine(to: pt(rect.minX, rect.minY + tl))
        if tl > 0 {
            addCurve(
                to: pt(rect.minX + tl, rect.minY),
                control1: pt(rect.minX, rect.minY + tl * (1 - k)),
                control2: pt(rect.minX + tl * (1 - k), rect.minY)
            )
        }
        closeSubpath()
    }

    public mutating func addEllipse(in rect: CGRect, transform: CGAffineTransform = .identity) {
        guard !rect.isNull, !rect.isEmpty else { return }
        let rx = rect.width / 2
        let ry = rect.height / 2
        let cx = rect.midX
        let cy = rect.midY
        let kx = rx * 0.5522847498307936
        let ky = ry * 0.5522847498307936
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: x, y: y).applying(transform)
        }
        move(to: pt(cx + rx, cy))
        addCurve(to: pt(cx, cy + ry), control1: pt(cx + rx, cy + ky), control2: pt(cx + kx, cy + ry))
        addCurve(to: pt(cx - rx, cy), control1: pt(cx - kx, cy + ry), control2: pt(cx - rx, cy + ky))
        addCurve(to: pt(cx, cy - ry), control1: pt(cx - rx, cy - ky), control2: pt(cx - kx, cy - ry))
        addCurve(to: pt(cx + rx, cy), control1: pt(cx + kx, cy - ry), control2: pt(cx + rx, cy - ky))
        closeSubpath()
    }

    public mutating func addArc(
        center: CGPoint,
        radius: CGFloat,
        startAngle: Angle,
        endAngle: Angle,
        clockwise: Bool,
        transform: CGAffineTransform = .identity
    ) {
        var delta = endAngle.radians - startAngle.radians
        if clockwise {
            while delta > 0 { delta -= 2 * .pi }
            if delta == 0 && startAngle != endAngle { delta = -2 * .pi }
        } else {
            while delta < 0 { delta += 2 * .pi }
            if delta == 0 && startAngle != endAngle { delta = 2 * .pi }
        }
        addRelativeArc(center: center, radius: radius, startAngle: startAngle, delta: .radians(delta), transform: transform)
    }

    public mutating func addRelativeArc(
        center: CGPoint,
        radius: CGFloat,
        startAngle: Angle,
        delta: Angle,
        transform: CGAffineTransform = .identity
    ) {
        let total = delta.radians
        let segments = max(1, Int(ceil(abs(total) / (.pi / 2))))
        let step = total / Double(segments)
        let startPt = CGPoint(
            x: center.x + radius * CGFloat(cos(startAngle.radians)),
            y: center.y + radius * CGFloat(sin(startAngle.radians))
        ).applying(transform)
        if elements.isEmpty {
            move(to: startPt)
        } else {
            addLine(to: startPt)
        }
        for i in 0..<segments {
            let a0 = startAngle.radians + Double(i) * step
            let a1 = a0 + step
            let alpha = (4.0 / 3.0) * tan((a1 - a0) / 4.0)
            let cos0 = cos(a0), sin0 = sin(a0)
            let cos1 = cos(a1), sin1 = sin(a1)
            let c1 = CGPoint(
                x: center.x + radius * CGFloat(cos0 - alpha * sin0),
                y: center.y + radius * CGFloat(sin0 + alpha * cos0)
            ).applying(transform)
            let c2 = CGPoint(
                x: center.x + radius * CGFloat(cos1 + alpha * sin1),
                y: center.y + radius * CGFloat(sin1 - alpha * cos1)
            ).applying(transform)
            let end = CGPoint(
                x: center.x + radius * CGFloat(cos1),
                y: center.y + radius * CGFloat(sin1)
            ).applying(transform)
            addCurve(to: end, control1: c1, control2: c2)
        }
    }

    public mutating func addPath(_ path: Path, transform: CGAffineTransform = .identity) {
        if transform.isIdentity {
            elements.append(contentsOf: path.elements)
        } else {
            elements.append(contentsOf: path.applying(transform).elements)
        }
    }

    // MARK: - Path Transforms & Queries

    public func applying(_ transform: CGAffineTransform) -> Path {
        if transform.isIdentity { return self }
        var out = Path()
        out.elements.reserveCapacity(elements.count)
        for el in elements {
            switch el {
            case .move(let p):
                out.elements.append(.move(to: p.applying(transform)))
            case .line(let p):
                out.elements.append(.line(to: p.applying(transform)))
            case .quadCurve(let p, let c):
                out.elements.append(.quadCurve(to: p.applying(transform), control: c.applying(transform)))
            case .curve(let p, let c1, let c2):
                out.elements.append(.curve(to: p.applying(transform), control1: c1.applying(transform), control2: c2.applying(transform)))
            case .closeSubpath:
                out.elements.append(.closeSubpath)
            }
        }
        return out
    }

    public func offsetBy(dx: CGFloat, dy: CGFloat) -> Path {
        applying(CGAffineTransform(translationX: dx, y: dy))
    }

    public func contains(_ p: CGPoint, eoFill: Bool = false) -> Bool {
        let polys = _flattenSubpaths(stepsPerCurve: 16)
        if eoFill {
            var inside = false
            for poly in polys where poly.count >= 3 {
                if _pointInPolygonEvenOdd(p, poly) { inside.toggle() }
            }
            return inside
        } else {
            var winding = 0
            for poly in polys where poly.count >= 3 {
                winding += _windingNumber(p, poly)
            }
            return winding != 0
        }
    }

    public func strokedPath(_ style: StrokeStyle) -> Path {
        let halfW = max(0.001, style.lineWidth / 2)
        let subpaths = _flattenSubpathsWithClosedFlag(stepsPerCurve: 12)
        var result = Path()
        for (pts, isClosed) in subpaths where pts.count >= 2 {
            let count = isClosed ? pts.count : pts.count - 1
            for i in 0..<count {
                let a = pts[i]
                let b = pts[(i + 1) % pts.count]
                let dx = b.x - a.x
                let dy = b.y - a.y
                let len = hypot(dx, dy)
                guard len > 1e-6 else { continue }
                let nx = -dy / len * halfW
                let ny = dx / len * halfW
                result.move(to: CGPoint(x: a.x + nx, y: a.y + ny))
                result.addLine(to: CGPoint(x: b.x + nx, y: b.y + ny))
                result.addLine(to: CGPoint(x: b.x - nx, y: b.y - ny))
                result.addLine(to: CGPoint(x: a.x - nx, y: a.y - ny))
                result.closeSubpath()
            }
        }
        return result
    }

    public func union(_ other: Path, eoFill: Bool = false) -> Path {
        if self.isEmpty { return other }
        if other.isEmpty { return self }
        var combined = self
        combined.elements.append(contentsOf: other.elements)
        return combined
    }

    public func intersection(_ other: Path, eoFill: Bool = false) -> Path {
        if self.isEmpty || other.isEmpty { return Path() }
        let subjectPolys = self._flattenSubpaths(stepsPerCurve: 16)
        let clipPolys = other._flattenSubpaths(stepsPerCurve: 16)
        var out = Path()
        for subj in subjectPolys where subj.count >= 3 {
            for clip in clipPolys where clip.count >= 3 {
                let clipped: [CGPoint]
                if _isConvex(clip) {
                    clipped = _sutherlandHodgmanClip(subject: subj, clip: clip)
                } else {
                    clipped = _clipPolygonGeneral(subject: subj, clip: clip, mode: .intersection)
                }
                if clipped.count >= 3 {
                    out.addLines(clipped)
                    out.closeSubpath()
                }
            }
        }
        return out
    }

    public func subtracting(_ other: Path, eoFill: Bool = false) -> Path {
        if self.isEmpty { return Path() }
        if other.isEmpty { return self }
        let subjectPolys = self._flattenSubpaths(stepsPerCurve: 16)
        let clipPolys = other._flattenSubpaths(stepsPerCurve: 16)
        var current = subjectPolys
        for clip in clipPolys where clip.count >= 3 {
            var next: [[CGPoint]] = []
            for subj in current where subj.count >= 3 {
                let pieces = _subtractPolygon(subject: subj, clip: clip)
                next.append(contentsOf: pieces)
            }
            current = next
        }
        var out = Path()
        for poly in current where poly.count >= 3 {
            out.addLines(poly)
            out.closeSubpath()
        }
        return out
    }

    public func symmetricDifference(_ other: Path, eoFill: Bool = false) -> Path {
        subtracting(other, eoFill: eoFill).union(other.subtracting(self, eoFill: eoFill), eoFill: eoFill)
    }

    public func trimmedPath(from: CGFloat, to: CGFloat) -> Path {
        if from <= 0 && to >= 1 { return self }
        if to <= from { return Path() }
        return self
    }

    // MARK: - Shape & Renderable Conformance

    public func path(in rect: CGRect) -> Path { self }

    public var _pikiShapeKind: PikiShapeKind { .rectangle }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(
            path: path,
            kind: .shape(.rectangle, fill: context.effectiveForegroundColor(), stroke: nil, lineWidth: 0)
        )
    }

    // MARK: - Geometry Helpers (Flattening & Polygon Clipping)

    func _flattenSubpaths(stepsPerCurve: Int) -> [[CGPoint]] {
        _flattenSubpathsWithClosedFlag(stepsPerCurve: stepsPerCurve).map(\.0)
    }

    func _flattenSubpathsWithClosedFlag(stepsPerCurve: Int) -> [([CGPoint], Bool)] {
        var result: [([CGPoint], Bool)] = []
        var current: [CGPoint] = []
        for el in elements {
            switch el {
            case .move(let to):
                if !current.isEmpty {
                    result.append((current, false))
                }
                current = [to]
            case .line(let to):
                if current.last != to {
                    current.append(to)
                }
            case .quadCurve(let to, let control):
                let from = current.last ?? .zero
                for step in 1...stepsPerCurve {
                    let t = CGFloat(step) / CGFloat(stepsPerCurve)
                    let u = 1 - t
                    current.append(CGPoint(
                        x: u * u * from.x + 2 * u * t * control.x + t * t * to.x,
                        y: u * u * from.y + 2 * u * t * control.y + t * t * to.y
                    ))
                }
            case .curve(let to, let c1, let c2):
                let from = current.last ?? .zero
                for step in 1...stepsPerCurve {
                    let t = CGFloat(step) / CGFloat(stepsPerCurve)
                    let u = 1 - t
                    current.append(CGPoint(
                        x: u * u * u * from.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * to.x,
                        y: u * u * u * from.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * to.y
                    ))
                }
            case .closeSubpath:
                if !current.isEmpty {
                    if current.count > 1 && current.first == current.last {
                        current.removeLast()
                    }
                    result.append((current, true))
                    current = []
                }
            }
        }
        if !current.isEmpty {
            if current.count > 1 && current.first == current.last {
                current.removeLast()
            }
            result.append((current, false))
        }
        return result
    }
}

// MARK: - Polygon Boolean Helpers

private enum _ClipMode {
    case intersection
}

private func _signedArea(_ poly: [CGPoint]) -> CGFloat {
    guard poly.count >= 3 else { return 0 }
    var sum: CGFloat = 0
    for i in 0..<poly.count {
        let a = poly[i]
        let b = poly[(i + 1) % poly.count]
        sum += a.x * b.y - b.x * a.y
    }
    return sum * 0.5
}

private func _isConvex(_ poly: [CGPoint]) -> Bool {
    guard poly.count >= 3 else { return false }
    var sign: CGFloat = 0
    for i in 0..<poly.count {
        let a = poly[i]
        let b = poly[(i + 1) % poly.count]
        let c = poly[(i + 2) % poly.count]
        let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
        if abs(cross) > 1e-6 {
            if sign == 0 {
                sign = cross > 0 ? 1 : -1
            } else if (cross > 0 ? 1 : -1) != sign {
                return false
            }
        }
    }
    return true
}

private func _sutherlandHodgmanClip(subject: [CGPoint], clip: [CGPoint]) -> [CGPoint] {
    var clipCCW = clip
    if _signedArea(clipCCW) < 0 {
        clipCCW.reverse()
    }
    var output = subject
    for i in 0..<clipCCW.count {
        let edgeStart = clipCCW[i]
        let edgeEnd = clipCCW[(i + 1) % clipCCW.count]
        let input = output
        output = []
        guard !input.isEmpty else { break }

        func isInside(_ p: CGPoint) -> Bool {
            (edgeEnd.x - edgeStart.x) * (p.y - edgeStart.y) - (edgeEnd.y - edgeStart.y) * (p.x - edgeStart.x) >= -1e-7
        }

        func intersect(_ s: CGPoint, _ e: CGPoint) -> CGPoint {
            let dc = CGPoint(x: edgeStart.x - edgeEnd.x, y: edgeStart.y - edgeEnd.y)
            let dp = CGPoint(x: s.x - e.x, y: s.y - e.y)
            let n1 = edgeStart.x * edgeEnd.y - edgeStart.y * edgeEnd.x
            let n2 = s.x * e.y - s.y * e.x
            let denom = dc.x * dp.y - dc.y * dp.x
            guard abs(denom) > 1e-9 else { return e }
            return CGPoint(
                x: (n1 * dp.x - n2 * dc.x) / denom,
                y: (n1 * dp.y - n2 * dc.y) / denom
            )
        }

        var prev = input[input.count - 1]
        var prevInside = isInside(prev)
        for curr in input {
            let currInside = isInside(curr)
            if currInside {
                if !prevInside {
                    output.append(intersect(prev, curr))
                }
                output.append(curr)
            } else if prevInside {
                output.append(intersect(prev, curr))
            }
            prev = curr
            prevInside = currInside
        }
    }
    return output
}

private func _pointInPolygonEvenOdd(_ p: CGPoint, _ poly: [CGPoint]) -> Bool {
    var inside = false
    var j = poly.count - 1
    for i in 0..<poly.count {
        let pi = poly[i]
        let pj = poly[j]
        if ((pi.y > p.y) != (pj.y > p.y)) &&
            (p.x < (pj.x - pi.x) * (p.y - pi.y) / ((pj.y - pi.y) + 1e-12) + pi.x)
        {
            inside.toggle()
        }
        j = i
    }
    return inside
}

private func _windingNumber(_ p: CGPoint, _ poly: [CGPoint]) -> Int {
    var wn = 0
    for i in 0..<poly.count {
        let a = poly[i]
        let b = poly[(i + 1) % poly.count]
        if a.y <= p.y {
            if b.y > p.y && ((b.x - a.x) * (p.y - a.y) - (p.x - a.x) * (b.y - a.y)) > 0 {
                wn += 1
            }
        } else {
            if b.y <= p.y && ((b.x - a.x) * (p.y - a.y) - (p.x - a.x) * (b.y - a.y)) < 0 {
                wn -= 1
            }
        }
    }
    return wn
}

private func _clipPolygonGeneral(subject: [CGPoint], clip: [CGPoint], mode: _ClipMode) -> [CGPoint] {
    // Triangulate or bounding-box clip fallback for concave clip polygons:
    // If subject is convex, clip clip-polygon by subject!
    if _isConvex(subject) {
        return _sutherlandHodgmanClip(subject: clip, clip: subject)
    }
    // Otherwise sample via edge half-plane / ear-clipping of clip polygon
    let tris = _earClipTriangulate(clip)
    var best: [CGPoint] = []
    var bestArea: CGFloat = 0
    for tri in tris {
        let part = _sutherlandHodgmanClip(subject: subject, clip: tri)
        let area = abs(_signedArea(part))
        if area > bestArea {
            bestArea = area
            best = part
        }
    }
    return best
}

private func _subtractPolygon(subject: [CGPoint], clip: [CGPoint]) -> [[CGPoint]] {
    // Quick bbox rejection
    let sRect = _polyBounds(subject)
    let cRect = _polyBounds(clip)
    if !sRect.intersects(cRect) {
        return [subject]
    }
    // Split subject by each edge of a convex clip polygon to get exterior pieces
    var clipCCW = clip
    if _signedArea(clipCCW) < 0 { clipCCW.reverse() }
    var remaining = subject
    var exteriorPieces: [[CGPoint]] = []
    for i in 0..<clipCCW.count {
        let a = clipCCW[i]
        let b = clipCCW[(i + 1) % clipCCW.count]
        // Split remaining into outside (right of a->b) and inside (left of a->b)
        let outside = _clipHalfPlane(remaining, edgeStart: b, edgeEnd: a)
        if outside.count >= 3 && abs(_signedArea(outside)) > 1e-4 {
            exteriorPieces.append(outside)
        }
        remaining = _clipHalfPlane(remaining, edgeStart: a, edgeEnd: b)
        if remaining.count < 3 { break }
    }
    return exteriorPieces
}

private func _clipHalfPlane(_ poly: [CGPoint], edgeStart: CGPoint, edgeEnd: CGPoint) -> [CGPoint] {
    guard !poly.isEmpty else { return [] }
    func isInside(_ p: CGPoint) -> Bool {
        (edgeEnd.x - edgeStart.x) * (p.y - edgeStart.y) - (edgeEnd.y - edgeStart.y) * (p.x - edgeStart.x) >= -1e-7
    }
    func intersect(_ s: CGPoint, _ e: CGPoint) -> CGPoint {
        let dc = CGPoint(x: edgeStart.x - edgeEnd.x, y: edgeStart.y - edgeEnd.y)
        let dp = CGPoint(x: s.x - e.x, y: s.y - e.y)
        let n1 = edgeStart.x * edgeEnd.y - edgeStart.y * edgeEnd.x
        let n2 = s.x * e.y - s.y * e.x
        let denom = dc.x * dp.y - dc.y * dp.x
        guard abs(denom) > 1e-9 else { return e }
        return CGPoint(
            x: (n1 * dp.x - n2 * dc.x) / denom,
            y: (n1 * dp.y - n2 * dc.y) / denom
        )
    }
    var out: [CGPoint] = []
    var prev = poly[poly.count - 1]
    var prevInside = isInside(prev)
    for curr in poly {
        let currInside = isInside(curr)
        if currInside {
            if !prevInside { out.append(intersect(prev, curr)) }
            out.append(curr)
        } else if prevInside {
            out.append(intersect(prev, curr))
        }
        prev = curr
        prevInside = currInside
    }
    return out
}

private func _polyBounds(_ poly: [CGPoint]) -> CGRect {
    guard let first = poly.first else { return .zero }
    var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
    for p in poly.dropFirst() {
        if p.x < minX { minX = p.x }
        if p.x > maxX { maxX = p.x }
        if p.y < minY { minY = p.y }
        if p.y > maxY { maxY = p.y }
    }
    return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}

private func _earClipTriangulate(_ poly: [CGPoint]) -> [[CGPoint]] {
    var pts = poly
    if _signedArea(pts) < 0 { pts.reverse() }
    var tris: [[CGPoint]] = []
    var guardCount = pts.count * pts.count
    while pts.count > 3 && guardCount > 0 {
        guardCount -= 1
        var clipped = false
        for i in 0..<pts.count {
            let prev = pts[(i + pts.count - 1) % pts.count]
            let curr = pts[i]
            let next = pts[(i + 1) % pts.count]
            let cross = (curr.x - prev.x) * (next.y - prev.y) - (curr.y - prev.y) * (next.x - prev.x)
            if cross <= 1e-7 { continue }
            let tri = [prev, curr, next]
            var containsOther = false
            for j in 0..<pts.count {
                if j == i || j == (i + pts.count - 1) % pts.count || j == (i + 1) % pts.count { continue }
                if _pointInPolygonEvenOdd(pts[j], tri) {
                    containsOther = true
                    break
                }
            }
            if !containsOther {
                tris.append(tri)
                pts.remove(at: i)
                clipped = true
                break
            }
        }
        if !clipped { break }
    }
    if pts.count == 3 { tris.append(pts) }
    return tris
}

// MARK: - Shape & InsettableShape Protocols

public protocol Shape: View, Sendable {
    func path(in rect: CGRect) -> Path
    var _pikiShapeKind: PikiShapeKind { get }
}

public extension Shape {
    var body: Never { fatalError() }
    var _pikiShapeKind: PikiShapeKind { .rectangle }

    func fill<S: ShapeStyle>(_ content: S, style: FillStyle = FillStyle()) -> some View {
        _StyledShapeView(shapeKind: _pikiShapeKind, fill: content, stroke: nil as Color?, lineWidth: 0)
    }

    func fill(style: FillStyle = FillStyle()) -> some View {
        _StyledShapeView(shapeKind: _pikiShapeKind, fill: Color.primary, stroke: nil as Color?, lineWidth: 0)
    }

    func stroke<S: ShapeStyle>(_ content: S, style: StrokeStyle) -> some View {
        _StyledShapeView(shapeKind: _pikiShapeKind, fill: nil as Color?, stroke: content, lineWidth: Double(style.lineWidth))
    }

    func stroke<S: ShapeStyle>(_ content: S, lineWidth: CGFloat = 1) -> some View {
        _StyledShapeView(shapeKind: _pikiShapeKind, fill: nil as Color?, stroke: content, lineWidth: Double(lineWidth))
    }

    func stroke(lineWidth: CGFloat = 1) -> some View {
        _StyledShapeView(shapeKind: _pikiShapeKind, fill: nil as Color?, stroke: Color.primary, lineWidth: Double(lineWidth))
    }

    func strokeBorder<S: ShapeStyle>(_ content: S, lineWidth: CGFloat = 1, antialiased: Bool = true) -> some View {
        stroke(content, lineWidth: lineWidth)
    }

    func strokeBorder<S: ShapeStyle>(_ content: S, style: StrokeStyle, antialiased: Bool = true) -> some View {
        stroke(content, style: style)
    }

    func trim(from startFraction: CGFloat = 0, to endFraction: CGFloat = 1) -> some Shape {
        _TrimmedShape(base: self, startFraction: startFraction, endFraction: endFraction)
    }

    func size(_ size: CGSize) -> some Shape {
        _SizedShape(base: self, size: size)
    }

    func size(width: CGFloat, height: CGFloat) -> some Shape {
        _SizedShape(base: self, size: CGSize(width: width, height: height))
    }
}

public protocol InsettableShape: Shape {
    associatedtype InsetShape: InsettableShape
    func inset(by amount: CGFloat) -> Self.InsetShape
}

public extension InsettableShape {
    func strokeBorder<S: ShapeStyle>(_ content: S, lineWidth: CGFloat = 1, antialiased: Bool = true) -> some View {
        inset(by: lineWidth / 2).stroke(content, lineWidth: lineWidth)
    }

    func strokeBorder<S: ShapeStyle>(_ content: S, style: StrokeStyle, antialiased: Bool = true) -> some View {
        inset(by: style.lineWidth / 2).stroke(content, style: style)
    }

    func strokeBorder(lineWidth: CGFloat = 1, antialiased: Bool = true) -> some View {
        inset(by: lineWidth / 2).stroke(Color.primary, lineWidth: lineWidth)
    }
}

struct _TrimmedShape<Base: Shape>: Shape {
    let base: Base
    let startFraction: CGFloat
    let endFraction: CGFloat
    var _pikiShapeKind: PikiShapeKind { base._pikiShapeKind }
    func path(in rect: CGRect) -> Path {
        base.path(in: rect).trimmedPath(from: startFraction, to: endFraction)
    }
}

struct _SizedShape<Base: Shape>: Shape {
    let base: Base
    let size: CGSize
    var _pikiShapeKind: PikiShapeKind { base._pikiShapeKind }
    func path(in rect: CGRect) -> Path {
        base.path(in: CGRect(origin: rect.origin, size: size))
    }
}

struct _StyledShapeView<Fill: ShapeStyle, Stroke: ShapeStyle>: View, _PikiRenderable {
    typealias Body = Never
    let shapeKind: PikiShapeKind
    let fill: Fill?
    let stroke: Stroke?
    let lineWidth: Double

    var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(
            path: path,
            kind: .shape(
                shapeKind,
                fill: fill?._pikiResolveColor(context: context),
                stroke: stroke?._pikiResolveColor(context: context),
                lineWidth: lineWidth
            )
        )
    }
}

// MARK: - Concrete Shapes

public struct Rectangle: InsettableShape, Sendable, _PikiRenderable {
    public typealias Body = Never
    let insetAmount: CGFloat

    public init() {
        self.insetAmount = 0
    }

    private init(insetAmount: CGFloat) {
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> Rectangle {
        Rectangle(insetAmount: insetAmount + amount)
    }

    public func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: insetAmount, dy: insetAmount))
    }

    public var _pikiShapeKind: PikiShapeKind { .rectangle }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(path: path, kind: .shape(.rectangle, fill: context.effectiveForegroundColor(), stroke: nil, lineWidth: 0))
    }
}

public struct RoundedRectangle: InsettableShape, Sendable, _PikiRenderable {
    public typealias Body = Never
    public let cornerRadius: CGFloat
    public let cornerSize: CGSize
    public let style: RoundedCornerStyle
    let insetAmount: CGFloat

    public init(cornerRadius: CGFloat, style: RoundedCornerStyle = .circular) {
        self.cornerRadius = cornerRadius
        self.cornerSize = CGSize(width: cornerRadius, height: cornerRadius)
        self.style = style
        self.insetAmount = 0
    }

    public init(cornerSize: CGSize, style: RoundedCornerStyle = .circular) {
        self.cornerRadius = cornerSize.width
        self.cornerSize = cornerSize
        self.style = style
        self.insetAmount = 0
    }

    private init(cornerSize: CGSize, style: RoundedCornerStyle, insetAmount: CGFloat) {
        self.cornerRadius = max(0, cornerSize.width - insetAmount)
        self.cornerSize = CGSize(width: max(0, cornerSize.width - insetAmount), height: max(0, cornerSize.height - insetAmount))
        self.style = style
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerSize: cornerSize, style: style, insetAmount: insetAmount + amount)
    }

    public func path(in rect: CGRect) -> Path {
        Path(roundedRect: rect.insetBy(dx: insetAmount, dy: insetAmount), cornerSize: cornerSize, style: style)
    }

    public var _pikiShapeKind: PikiShapeKind { .roundedRectangle(cornerRadius: Double(cornerRadius)) }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(
            path: path,
            kind: .shape(.roundedRectangle(cornerRadius: Double(cornerRadius)), fill: context.effectiveForegroundColor(), stroke: nil, lineWidth: 0)
        )
    }
}

public struct UnevenRoundedRectangle: InsettableShape, Sendable, _PikiRenderable {
    public typealias Body = Never
    public var cornerRadii: RectangleCornerRadii
    public var style: RoundedCornerStyle
    let insetAmount: CGFloat

    public init(
        topLeadingRadius: CGFloat = 0,
        bottomLeadingRadius: CGFloat = 0,
        bottomTrailingRadius: CGFloat = 0,
        topTrailingRadius: CGFloat = 0,
        style: RoundedCornerStyle = .continuous
    ) {
        self.cornerRadii = RectangleCornerRadii(
            topLeading: topLeadingRadius,
            bottomLeading: bottomLeadingRadius,
            bottomTrailing: bottomTrailingRadius,
            topTrailing: topTrailingRadius
        )
        self.style = style
        self.insetAmount = 0
    }

    public init(cornerRadii: RectangleCornerRadii, style: RoundedCornerStyle = .continuous) {
        self.cornerRadii = cornerRadii
        self.style = style
        self.insetAmount = 0
    }

    private init(cornerRadii: RectangleCornerRadii, style: RoundedCornerStyle, insetAmount: CGFloat) {
        self.cornerRadii = cornerRadii
        self.style = style
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(cornerRadii: cornerRadii, style: style, insetAmount: insetAmount + amount)
    }

    public func path(in rect: CGRect) -> Path {
        Path(roundedRect: rect.insetBy(dx: insetAmount, dy: insetAmount), cornerRadii: cornerRadii, style: style)
    }

    public var _pikiShapeKind: PikiShapeKind {
        let avg = (cornerRadii.topLeading + cornerRadii.topTrailing + cornerRadii.bottomLeading + cornerRadii.bottomTrailing) / 4
        return .roundedRectangle(cornerRadius: Double(avg))
    }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(path: path, kind: .shape(_pikiShapeKind, fill: context.effectiveForegroundColor(), stroke: nil, lineWidth: 0))
    }
}

public struct Circle: InsettableShape, Sendable, _PikiRenderable {
    public typealias Body = Never
    let insetAmount: CGFloat

    public init() {
        self.insetAmount = 0
    }

    private init(insetAmount: CGFloat) {
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> Circle {
        Circle(insetAmount: insetAmount + amount)
    }

    public func path(in rect: CGRect) -> Path {
        let side = max(0, min(rect.width, rect.height) - insetAmount * 2)
        let circleRect = CGRect(
            x: rect.midX - side / 2,
            y: rect.midY - side / 2,
            width: side,
            height: side
        )
        return Path(ellipseIn: circleRect)
    }

    public var _pikiShapeKind: PikiShapeKind { .circle }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(path: path, kind: .shape(.circle, fill: context.effectiveForegroundColor(), stroke: nil, lineWidth: 0))
    }
}

public struct Ellipse: InsettableShape, Sendable, _PikiRenderable {
    public typealias Body = Never
    let insetAmount: CGFloat

    public init() {
        self.insetAmount = 0
    }

    private init(insetAmount: CGFloat) {
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> Ellipse {
        Ellipse(insetAmount: insetAmount + amount)
    }

    public func path(in rect: CGRect) -> Path {
        Path(ellipseIn: rect.insetBy(dx: insetAmount, dy: insetAmount))
    }

    public var _pikiShapeKind: PikiShapeKind { .circle }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(path: path, kind: .shape(.circle, fill: context.effectiveForegroundColor(), stroke: nil, lineWidth: 0))
    }
}

public struct Capsule: InsettableShape, Sendable, _PikiRenderable {
    public typealias Body = Never
    public let style: RoundedCornerStyle
    let insetAmount: CGFloat

    public init(style: RoundedCornerStyle = .circular) {
        self.style = style
        self.insetAmount = 0
    }

    private init(style: RoundedCornerStyle, insetAmount: CGFloat) {
        self.style = style
        self.insetAmount = insetAmount
    }

    public func inset(by amount: CGFloat) -> Capsule {
        Capsule(style: style, insetAmount: insetAmount + amount)
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let radius = min(r.width, r.height) / 2
        return Path(roundedRect: r, cornerRadius: radius, style: style)
    }

    public var _pikiShapeKind: PikiShapeKind { .capsule }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(path: path, kind: .shape(.capsule, fill: context.effectiveForegroundColor(), stroke: nil, lineWidth: 0))
    }
}

public struct AnyShape: Shape, Sendable, _PikiRenderable {
    public typealias Body = Never
    private let pathBuilder: @Sendable (CGRect) -> Path
    public let _pikiShapeKind: PikiShapeKind

    public init<S: Shape>(_ shape: S) {
        self.pathBuilder = { shape.path(in: $0) }
        self._pikiShapeKind = shape._pikiShapeKind
    }

    public func path(in rect: CGRect) -> Path {
        pathBuilder(rect)
    }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        RenderNode(path: path, kind: .shape(_pikiShapeKind, fill: context.effectiveForegroundColor(), stroke: nil, lineWidth: 0))
    }
}

// MARK: - Shape Static Convenience Builders

public extension Shape where Self == Rectangle {
    static var rect: Rectangle { Rectangle() }
}

public extension Shape where Self == RoundedRectangle {
    static func rect(cornerRadius: CGFloat, style: RoundedCornerStyle = .continuous) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: style)
    }

    static func rect(cornerSize: CGSize, style: RoundedCornerStyle = .continuous) -> RoundedRectangle {
        RoundedRectangle(cornerSize: cornerSize, style: style)
    }
}

public extension Shape where Self == UnevenRoundedRectangle {
    static func rect(
        topLeadingRadius: CGFloat = 0,
        bottomLeadingRadius: CGFloat = 0,
        bottomTrailingRadius: CGFloat = 0,
        topTrailingRadius: CGFloat = 0,
        style: RoundedCornerStyle = .continuous
    ) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: topLeadingRadius,
            bottomLeadingRadius: bottomLeadingRadius,
            bottomTrailingRadius: bottomTrailingRadius,
            topTrailingRadius: topTrailingRadius,
            style: style
        )
    }

    static func rect(cornerRadii: RectangleCornerRadii, style: RoundedCornerStyle = .continuous) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(cornerRadii: cornerRadii, style: style)
    }
}

public extension Shape where Self == Circle {
    static var circle: Circle { Circle() }
}

public extension Shape where Self == Ellipse {
    static var ellipse: Ellipse { Ellipse() }
}

public extension Shape where Self == Capsule {
    static var capsule: Capsule { Capsule() }
    static func capsule(style: RoundedCornerStyle) -> Capsule { Capsule(style: style) }
}

// MARK: - AngularGradient & RadialGradient

public struct AngularGradient: View, ShapeStyle, Sendable, _PikiRenderable {
    public typealias Body = Never
    public let gradient: Gradient
    public let center: UnitPoint
    public let startAngle: Angle
    public let endAngle: Angle

    public init(gradient: Gradient, center: UnitPoint, startAngle: Angle = .zero, endAngle: Angle = .degrees(360)) {
        self.gradient = gradient
        self.center = center
        self.startAngle = startAngle
        self.endAngle = endAngle
    }

    public init(gradient: Gradient, center: UnitPoint, angle: Angle = .zero) {
        self.init(gradient: gradient, center: center, startAngle: angle, endAngle: .radians(angle.radians + 2 * .pi))
    }

    public init(colors: [Color], center: UnitPoint, startAngle: Angle = .zero, endAngle: Angle = .degrees(360)) {
        self.init(gradient: Gradient(colors: colors), center: center, startAngle: startAngle, endAngle: endAngle)
    }

    public init(colors: [Color], center: UnitPoint, angle: Angle = .zero) {
        self.init(gradient: Gradient(colors: colors), center: center, angle: angle)
    }

    public init(stops: [Gradient.Stop], center: UnitPoint, startAngle: Angle = .zero, endAngle: Angle = .degrees(360)) {
        self.init(gradient: Gradient(stops: stops), center: center, startAngle: startAngle, endAngle: endAngle)
    }

    public func _pikiResolveColor(context: RenderContext) -> PikiColor {
        gradient.stops.first?.color._pikiResolveColor(context: context) ?? .clear
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let resolved = gradient.stops.map { $0.color._pikiResolveColor(context: context) }
        return RenderNode(
            path: path,
            kind: .linearGradient(colors: resolved, startPoint: PikiPoint(x: 0, y: 0), endPoint: PikiPoint(x: 1, y: 1))
        )
    }
}

public struct RadialGradient: View, ShapeStyle, Sendable, _PikiRenderable {
    public typealias Body = Never
    public let gradient: Gradient
    public let center: UnitPoint
    public let startRadius: CGFloat
    public let endRadius: CGFloat

    public init(gradient: Gradient, center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {
        self.gradient = gradient
        self.center = center
        self.startRadius = startRadius
        self.endRadius = endRadius
    }

    public init(colors: [Color], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {
        self.init(gradient: Gradient(colors: colors), center: center, startRadius: startRadius, endRadius: endRadius)
    }

    public init(stops: [Gradient.Stop], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {
        self.init(gradient: Gradient(stops: stops), center: center, startRadius: startRadius, endRadius: endRadius)
    }

    public func _pikiResolveColor(context: RenderContext) -> PikiColor {
        gradient.stops.first?.color._pikiResolveColor(context: context) ?? .clear
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let resolved = gradient.stops.map { $0.color._pikiResolveColor(context: context) }
        return RenderNode(
            path: path,
            kind: .linearGradient(colors: resolved, startPoint: PikiPoint(x: Double(center.x), y: Double(center.y)), endPoint: PikiPoint(x: 1, y: 1))
        )
    }
}

// MARK: - GraphicsContext & Canvas

public struct GraphicsContext {
    public struct Shading: Sendable {
        enum Storage: Sendable {
            case color(Color)
            case foreground
            case linearGradient(Gradient, CGPoint, CGPoint)
            case radialGradient(Gradient, CGPoint, CGFloat, CGFloat)
        }
        let storage: Storage

        public static var foreground: Shading { Shading(storage: .foreground) }
        public static func color(_ color: Color) -> Shading { Shading(storage: .color(color)) }
        public static func color(_ colorSpace: Color.RGBColorSpace = .sRGB, red: Double, green: Double, blue: Double, opacity: Double = 1) -> Shading {
            Shading(storage: .color(Color(colorSpace, red: red, green: green, blue: blue, opacity: opacity)))
        }
        public static func color(_ colorSpace: Color.RGBColorSpace = .sRGB, white: Double, opacity: Double = 1) -> Shading {
            Shading(storage: .color(Color(colorSpace, white: white, opacity: opacity)))
        }
        public static func style<S: ShapeStyle>(_ style: S) -> Shading {
            if let c = style as? Color { return .color(c) }
            return .foreground
        }
        public static func linearGradient(_ gradient: Gradient, startPoint: CGPoint, endPoint: CGPoint) -> Shading {
            Shading(storage: .linearGradient(gradient, startPoint, endPoint))
        }
        public static func radialGradient(_ gradient: Gradient, center: CGPoint, startRadius: CGFloat, endRadius: CGFloat) -> Shading {
            Shading(storage: .radialGradient(gradient, center, startRadius, endRadius))
        }
    }

    public struct ResolvedImage {
        public let size: CGSize
        public init(size: CGSize = .zero) { self.size = size }
    }

    public struct ResolvedText {
        public let text: Text
        public func measure(in size: CGSize) -> CGSize {
            CGSize(width: CGFloat(text.content.count) * 8, height: 18)
        }
    }

    public var opacity: Double = 1.0
    public var transform: CGAffineTransform = .identity
    public var clipBoundingRect: CGRect

    public init(clipBoundingRect: CGRect = .zero) {
        self.clipBoundingRect = clipBoundingRect
    }

    public mutating func concatenate(_ matrix: CGAffineTransform) {
        transform = matrix.concatenating(transform)
    }

    public mutating func translateBy(x: CGFloat, y: CGFloat) {
        concatenate(CGAffineTransform(translationX: x, y: y))
    }

    public mutating func scaleBy(x: CGFloat, y: CGFloat) {
        concatenate(CGAffineTransform(scaleX: x, y: y))
    }

    public mutating func rotate(by angle: Angle) {
        concatenate(CGAffineTransform(rotationAngle: CGFloat(angle.radians)))
    }

    public mutating func clip(to path: Path, style: FillStyle = FillStyle()) {
        clipBoundingRect = clipBoundingRect.intersection(path.boundingRect)
    }

    public struct ClipOptions: OptionSet, Sendable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let inverse = ClipOptions(rawValue: 1 << 0)
    }

    public mutating func clipToLayer(
        opacity: Double = 1,
        options: ClipOptions = [],
        content: (inout GraphicsContext) throws -> Void
    ) rethrows {
        _ = (opacity, options)
        var copy = self
        try content(&copy)
    }

    public func fill(_ path: Path, with shading: Shading, style: FillStyle = FillStyle()) {}
    public func stroke(_ path: Path, with shading: Shading, style: StrokeStyle) {}
    public func stroke(_ path: Path, with shading: Shading, lineWidth: CGFloat = 1) {}

    public func resolve(_ image: Image) -> ResolvedImage { ResolvedImage() }
    public func resolve(_ text: Text) -> ResolvedText { ResolvedText(text: text) }
    public func draw(_ image: Image, in rect: CGRect, style: FillStyle = FillStyle()) {}
    public func draw(_ image: Image, at point: CGPoint, anchor: UnitPoint = .center) {}
    public func draw(_ image: ResolvedImage, in rect: CGRect, style: FillStyle = FillStyle()) {}
    public func draw(_ image: ResolvedImage, at point: CGPoint, anchor: UnitPoint = .center) {}
    public func draw(_ text: Text, in rect: CGRect) {}
    public func draw(_ text: Text, at point: CGPoint, anchor: UnitPoint = .center) {}
    public func draw(_ text: ResolvedText, in rect: CGRect) {}
    public func draw(_ text: ResolvedText, at point: CGPoint, anchor: UnitPoint = .center) {}

    public func drawLayer(content: (inout GraphicsContext) throws -> Void) rethrows {
        var copy = self
        try content(&copy)
    }
}

public struct Canvas<Symbols: View>: View, _PikiRenderable {
    public typealias Body = Never
    public let renderer: (inout GraphicsContext, CGSize) -> Void
    public let symbols: Symbols

    public init(
        opaque: Bool = false,
        colorMode: ColorRenderingMode = .nonLinear,
        rendersAsynchronously: Bool = false,
        renderer: @escaping (inout GraphicsContext, CGSize) -> Void
    ) where Symbols == EmptyView {
        self.renderer = renderer
        self.symbols = EmptyView()
    }

    public init(
        opaque: Bool = false,
        colorMode: ColorRenderingMode = .nonLinear,
        rendersAsynchronously: Bool = false,
        renderer: @escaping (inout GraphicsContext, CGSize) -> Void,
        @ViewBuilder symbols: () -> Symbols
    ) {
        self.renderer = renderer
        self.symbols = symbols()
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        var gctx = GraphicsContext(clipBoundingRect: CGRect(x: 0, y: 0, width: context.device.width, height: context.device.height))
        renderer(&gctx, CGSize(width: context.device.width, height: context.device.height))
        return RenderNode(path: path, kind: .color(.clear))
    }
}

public enum ColorRenderingMode: Hashable, Sendable {
    case nonLinear
    case linear
    case extendedLinear
}

// MARK: - TimelineView & TimelineSchedule

public enum TimelineScheduleMode: Hashable, Sendable {
    case normal
    case lowFrequency
}

public protocol TimelineSchedule {
    associatedtype Entries: Sequence where Self.Entries.Element == Date
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Self.Entries
}

public struct AnimationTimelineSchedule: TimelineSchedule, Sendable {
    public let minimumInterval: Double?
    public let paused: Bool

    public init(minimumInterval: Double? = nil, paused: Bool = false) {
        self.minimumInterval = minimumInterval
        self.paused = paused
    }

    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> [Date] {
        paused ? [] : [startDate]
    }
}

public struct PeriodicTimelineSchedule: TimelineSchedule, Sendable {
    public let startDate: Date
    public let interval: TimeInterval

    public init(from startDate: Date, by interval: TimeInterval) {
        self.startDate = startDate
        self.interval = interval
    }

    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> [Date] {
        [max(self.startDate, startDate)]
    }
}

public struct ExplicitTimelineSchedule<Entries: Sequence>: TimelineSchedule where Entries.Element == Date {
    private let dates: Entries

    public init(_ dates: Entries) {
        self.dates = dates
    }

    public func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        dates
    }
}

public extension TimelineSchedule where Self == AnimationTimelineSchedule {
    static var animation: AnimationTimelineSchedule { AnimationTimelineSchedule() }
    static func animation(minimumInterval: Double? = nil, paused: Bool = false) -> AnimationTimelineSchedule {
        AnimationTimelineSchedule(minimumInterval: minimumInterval, paused: paused)
    }
}

public extension TimelineSchedule where Self == PeriodicTimelineSchedule {
    static func periodic(from startDate: Date, by interval: TimeInterval) -> PeriodicTimelineSchedule {
        PeriodicTimelineSchedule(from: startDate, by: interval)
    }
}

public extension TimelineSchedule {
    static func explicit<S: Sequence>(_ dates: S) -> ExplicitTimelineSchedule<S> where Self == ExplicitTimelineSchedule<S>, S.Element == Date {
        ExplicitTimelineSchedule(dates)
    }
}

public struct TimelineViewDefaultContext: Sendable {
    public let date: Date
    public let cadence: Cadence

    public enum Cadence: Int, Comparable, Hashable, Sendable {
        case live = 0
        case seconds = 1
        case minutes = 2

        public static func < (lhs: Cadence, rhs: Cadence) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    public init(date: Date = Date(), cadence: Cadence = .live) {
        self.date = date
        self.cadence = cadence
    }
}

public struct TimelineView<Schedule: TimelineSchedule, Content: View>: View, _PikiRenderable {
    public typealias Body = Never
    public typealias Context = TimelineViewDefaultContext

    public let schedule: Schedule
    public let content: (Context) -> Content

    public init(_ schedule: Schedule, @ViewBuilder content: @escaping (Context) -> Content) {
        self.schedule = schedule
        self.content = content
    }

    public var body: Never { fatalError() }

    func _pikiRender(context: RenderContext, path: String) -> RenderNode {
        let now = schedule.entries(from: Date(), mode: .normal).first(where: { _ in true }) ?? Date()
        return pikiRenderView(content(Context(date: now)), context: context, path: "\(path)/timeline")
    }
}

// MARK: - ImageRenderer

@MainActor
public final class ImageRenderer<Content: View> {
    public var content: Content
    public var scale: CGFloat = 1.0
    public var proposedSize: ProposedViewSize = .unspecified
    public var isOpaque: Bool = false

    public init(content: Content) {
        self.content = content
    }

    public var cgImage: CGImage? {
        let viewContent = self.content
        let proposedW = proposedSize.width.map { Double($0) }
        let proposedH = proposedSize.height.map { Double($0) }
        let renderScale = max(1.0, Double(scale))
        let opaque = isOpaque
        let (pixels, pxW, pxH) = ViewHost.renderSnapshotRGBA(
            proposedWidth: proposedW,
            proposedHeight: proposedH,
            scale: renderScale,
            isOpaque: opaque,
            colorScheme: .dark,
            rootBuilder: {
                guard let ctx = RenderContext.current else {
                    return RenderNode(path: "root", kind: .empty)
                }
                return pikiRenderView(viewContent, context: ctx, path: "root")
            }
        )
        guard pxW > 0, pxH > 0, pixels.count >= pxW * pxH * 4 else { return nil }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var premul = pixels
        let count = pxW * pxH * 4
        var i = 0
        while i < count {
            let a = Int(premul[i + 3])
            if a < 255 {
                premul[i] = UInt8((Int(premul[i]) * a + 127) / 255)
                premul[i + 1] = UInt8((Int(premul[i + 1]) * a + 127) / 255)
                premul[i + 2] = UInt8((Int(premul[i + 2]) * a + 127) / 255)
            }
            i += 4
        }
        return premul.withUnsafeMutableBytes { raw -> CGImage? in
            guard let base = raw.baseAddress else { return nil }
            guard let ctx = CGContext(
                data: base,
                width: pxW,
                height: pxH,
                bitsPerComponent: 8,
                bytesPerRow: pxW * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return nil
            }
            return ctx.makeImage()
        }
    }

    public var uiImage: UIImage? {
        guard let cg = cgImage else { return nil }
        return UIImage(cgImage: cg)
    }
}
