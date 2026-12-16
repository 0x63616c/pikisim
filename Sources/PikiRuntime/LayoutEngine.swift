import Foundation
import PikiProtocol
import PikiRaster

// MARK: - ProposedViewSize

public struct ProposedViewSize: Sendable, Equatable {
    public var width: Double?
    public var height: Double?

    public init(width: Double?, height: Double?) {
        self.width = width
        self.height = height
    }

    public static let unspecified = ProposedViewSize(width: nil, height: nil)
    public static let zero = ProposedViewSize(width: 0, height: 0)
    public static let infinity = ProposedViewSize(width: .infinity, height: .infinity)
}

// MARK: - LayoutEngine (2-Pass SwiftUI Layout)

public final class LayoutEngine: @unchecked Sendable {
    public let rasterizer: PikiRasterizer
    public let scrollOffsetProvider: (String) -> PikiPoint
    public let scrollOffsetClamper: (String, PikiPoint, PikiSize, PikiSize) -> PikiPoint
    public var fullScreenBounds: PikiRect?
    public var safeAreaBounds: PikiRect?
    public var usesVerticalBar: Bool = false
    public var isRegularHorizontalSizeClass: Bool = false
    private var containerSizeStack: [PikiSize] = []

    public static let defaultStackSpacing: Double = 8.0
    public static let navBarHeight: Double = 54.0
    public static let navBarControlsHeight: Double = 44.0
    public static let toolbarItemSpacing: Double = 12.0
    public static let verticalBarWidth: Double = 84.0
    public static let tabBarHeight: Double = 54.0

    public init(
        rasterizer: PikiRasterizer = PikiRasterizer(),
        scrollOffsetProvider: @escaping (String) -> PikiPoint = { _ in .zero },
        scrollOffsetClamper: @escaping (String, PikiPoint, PikiSize, PikiSize) -> PikiPoint = { _, offset, viewport, content in
            let maxX = max(0, content.width - viewport.width)
            let maxY = max(0, content.height - viewport.height)
            return PikiPoint(
                x: min(max(0, offset.x), maxX),
                y: min(max(0, offset.y), maxY)
            )
        }
    ) {
        self.rasterizer = rasterizer
        self.scrollOffsetProvider = scrollOffsetProvider
        self.scrollOffsetClamper = scrollOffsetClamper
    }

    // MARK: - Pass 1: Measure

    public func measure(_ node: RenderNode, proposed: ProposedViewSize, axisHint: PikiAxisSet = []) -> PikiSize {
        switch node.kind {
        case .empty:
            return .zero

        case .group:
            let flat = node.flattenedChildren()
            if flat.isEmpty { return .zero }
            if flat.count == 1 {
                return measure(flat[0], proposed: proposed, axisHint: axisHint)
            }
            // Multiple children inside a bare Group act like an implicit VStack(spacing: 8)
            return measureVStack(children: flat, spacing: Self.defaultStackSpacing, proposed: proposed)

        case .vstack(_, let spacing):
            let flat = node.flattenedChildren()
            return measureVStack(children: flat, spacing: spacing ?? Self.defaultStackSpacing, proposed: proposed)

        case .hstack(_, let spacing):
            let flat = node.flattenedChildren()
            return measureHStack(children: flat, spacing: spacing ?? Self.defaultStackSpacing, proposed: proposed)

        case .zstack:
            let flat = node.flattenedChildren()
            var maxW = 0.0
            var maxH = 0.0
            for child in flat {
                let s = measure(child, proposed: proposed)
                maxW = max(maxW, s.width)
                maxH = max(maxH, s.height)
            }
            return PikiSize(width: maxW, height: maxH)

        case .lazyVGrid(let columns, _, let rowSpacing):
            let flat = node.flattenedChildren()
            let availW = proposed.width.flatMap { $0.isFinite ? $0 : nil } ?? 390
            let tracks = resolveGridColumnTracks(columns: columns, availableWidth: availW)
            let colCount = max(1, tracks.count)
            let totalW = tracks.last.map { $0.x + $0.width } ?? availW
            var totalH = 0.0
            var idx = 0
            var rowIndex = 0
            while idx < flat.count {
                var rowH = 0.0
                for c in 0..<colCount where idx + c < flat.count {
                    let s = measure(flat[idx + c], proposed: ProposedViewSize(width: tracks[c].width, height: nil))
                    rowH = max(rowH, s.height)
                }
                if rowIndex > 0 { totalH += rowSpacing }
                totalH += rowH
                idx += colCount
                rowIndex += 1
            }
            return PikiSize(width: max(availW, totalW), height: totalH)

        case .scrollView(let axes, _, _):
            let margins = node.scrollContentMargins
            let viewW = proposed.width.flatMap { $0.isFinite ? $0 : nil }
            let viewH = proposed.height.flatMap { $0.isFinite ? $0 : nil }
            let innerW = viewW.map { max(0, $0 - margins.leading - margins.trailing) }
            let innerH = viewH.map { max(0, $0 - margins.top - margins.bottom) }
            let pushedContainer = (innerW != nil || innerH != nil)
            if pushedContainer {
                let fallback = containerSizeStack.last ?? PikiSize(width: 390, height: 800)
                containerSizeStack.append(PikiSize(width: innerW ?? fallback.width, height: innerH ?? fallback.height))
            }
            defer {
                if pushedContainer { _ = containerSizeStack.popLast() }
            }
            let childProposed = ProposedViewSize(
                width: axes.contains(.horizontal) ? nil : innerW,
                height: axes.contains(.vertical) ? nil : innerH
            )
            let contentSize = measureSingleOrVStack(node.flattenedChildren(), proposed: childProposed)
            let totalContentW = contentSize.width + margins.leading + margins.trailing
            let totalContentH = contentSize.height + margins.top + margins.bottom
            let finalW: Double
            if axes.contains(.horizontal) {
                finalW = viewW ?? totalContentW
            } else {
                finalW = viewW.map { min(totalContentW, $0) } ?? totalContentW
            }
            let finalH: Double
            if axes.contains(.vertical) {
                finalH = viewH ?? totalContentH
            } else {
                finalH = totalContentH
            }
            return PikiSize(width: finalW, height: finalH)

        case .list:
            let contentSize = measureVStack(
                children: node.flattenedChildren(),
                spacing: 0,
                proposed: ProposedViewSize(width: proposed.width, height: nil)
            )
            let w = proposed.width.flatMap { $0.isFinite ? $0 : nil } ?? contentSize.width
            let h = proposed.height.flatMap { $0.isFinite ? $0 : nil } ?? contentSize.height
            return PikiSize(width: w, height: h)

        case .navigationStack:
            let w = proposed.width.flatMap { $0.isFinite ? $0 : nil } ?? 390
            let h = proposed.height.flatMap { $0.isFinite ? $0 : nil } ?? 800
            return PikiSize(width: w, height: h)

        case .tabView:
            let w = proposed.width.flatMap { $0.isFinite ? $0 : nil } ?? 390
            let h = proposed.height.flatMap { $0.isFinite ? $0 : nil } ?? 800
            return PikiSize(width: w, height: h)

        case .sheet, .alert:
            let w = proposed.width.flatMap { $0.isFinite ? $0 : nil } ?? 390
            let h = proposed.height.flatMap { $0.isFinite ? $0 : nil } ?? 800
            return PikiSize(width: w, height: h)

        case .padding(let insets):
            let hPad = insets.leading + insets.trailing
            let vPad = insets.top + insets.bottom
            let childProposed = ProposedViewSize(
                width: proposed.width.map { $0.isFinite ? max(0, $0 - hPad) : $0 },
                height: proposed.height.map { $0.isFinite ? max(0, $0 - vPad) : $0 }
            )
            let childSize = measureSingleOrVStack(node.children, proposed: childProposed)
            return PikiSize(width: childSize.width + hPad, height: childSize.height + vPad)

        case .frame(let width, let height, let minW, let idealW, let maxW, let minH, let idealH, let maxH, _):
            let propW = computeFrameProposal(proposed: proposed.width, fixed: width, min: minW, ideal: idealW, max: maxW)
            let propH = computeFrameProposal(proposed: proposed.height, fixed: height, min: minH, ideal: idealH, max: maxH)
            let childSize = measureSingleOrVStack(node.children, proposed: ProposedViewSize(width: propW, height: propH))
            let finalW = computeFrameResult(proposed: proposed.width, child: childSize.width, fixed: width, min: minW, ideal: idealW, max: maxW)
            let finalH = computeFrameResult(proposed: proposed.height, child: childSize.height, fixed: height, min: minH, ideal: idealH, max: maxH)
            return PikiSize(width: finalW, height: finalH)

        case .containerRelativeFrame(let axes, _, let count, let span, let spacing, let lengthTransform):
            let container = containerSizeStack.last ?? PikiSize(
                width: proposed.width.flatMap { $0.isFinite ? $0 : nil } ?? 390,
                height: proposed.height.flatMap { $0.isFinite ? $0 : nil } ?? 800
            )
            let targetW: Double?
            if axes.contains(.horizontal) {
                if let transform = lengthTransform {
                    targetW = max(0, transform(container.width, .horizontal))
                } else {
                    targetW = max(0, (container.width - spacing * Double(max(0, count - 1))) * Double(span) / Double(max(1, count)))
                }
            } else {
                targetW = proposed.width
            }
            let targetH: Double?
            if axes.contains(.vertical) {
                if let transform = lengthTransform {
                    targetH = max(0, transform(container.height, .vertical))
                } else {
                    targetH = max(0, (container.height - spacing * Double(max(0, count - 1))) * Double(span) / Double(max(1, count)))
                }
            } else {
                targetH = proposed.height
            }
            let childSize = measureSingleOrVStack(node.children, proposed: ProposedViewSize(width: targetW, height: targetH))
            return PikiSize(
                width: axes.contains(.horizontal) ? (targetW ?? childSize.width) : childSize.width,
                height: axes.contains(.vertical) ? (targetH ?? childSize.height) : childSize.height
            )

        case .aspectRatio(let ratio, let contentMode):
            guard let ratio, ratio > 0 else {
                return measureSingleOrVStack(node.children, proposed: proposed)
            }
            let pw = proposed.width.flatMap { $0.isFinite ? $0 : nil }
            let ph = proposed.height.flatMap { $0.isFinite ? $0 : nil }
            let targetW: Double
            let targetH: Double
            if let pw, let ph {
                if contentMode.lowercased() == "aspectfill" {
                    let w = max(pw, ph * ratio)
                    targetW = w
                    targetH = w / ratio
                } else {
                    let w = min(pw, ph * ratio)
                    targetW = w
                    targetH = w / ratio
                }
            } else if let pw {
                targetW = pw
                targetH = pw / ratio
            } else if let ph {
                targetH = ph
                targetW = ph * ratio
            } else {
                let child = measureSingleOrVStack(node.children, proposed: proposed)
                let baseW = child.width > 0 ? child.width : (child.height > 0 ? child.height * ratio : 100)
                targetW = baseW
                targetH = baseW / ratio
            }
            return PikiSize(width: max(0, targetW), height: max(0, targetH))

        case .fixedSize(let horizontal, let vertical):
            let childProp = ProposedViewSize(
                width: horizontal ? nil : proposed.width,
                height: vertical ? nil : proposed.height
            )
            return measureSingleOrVStack(node.children, proposed: childProp)

        case .customLayout(let measureFn, _):
            let children = node.children
            let prop = PikiCustomLayoutProposal(
                width: proposed.width.flatMap { $0.isFinite ? $0 : nil },
                height: proposed.height.flatMap { $0.isFinite ? $0 : nil }
            )
            return measureFn(prop) { idx, subProp in
                guard idx >= 0 && idx < children.count else { return .zero }
                return self.measure(
                    children[idx],
                    proposed: ProposedViewSize(width: subProp.width, height: subProp.height)
                )
            }

        case .viewThatFits(let axes):
            let candidates = node.children
            guard !candidates.isEmpty else { return .zero }
            var chosenIndex = candidates.count - 1
            for (idx, candidate) in candidates.enumerated() {
                let idealProposal = ProposedViewSize(
                    width: axes.contains(.horizontal) ? nil : proposed.width,
                    height: axes.contains(.vertical) ? nil : proposed.height
                )
                let idealSize = measure(candidate, proposed: idealProposal)
                let fitsW = !axes.contains(.horizontal)
                    || proposed.width == nil
                    || !(proposed.width!.isFinite)
                    || idealSize.width <= proposed.width! + 0.5
                let fitsH = !axes.contains(.vertical)
                    || proposed.height == nil
                    || !(proposed.height!.isFinite)
                    || idealSize.height <= proposed.height! + 0.5
                if fitsW && fitsH {
                    chosenIndex = idx
                    break
                }
            }
            node.selectedCandidateIndex = chosenIndex
            return measure(candidates[chosenIndex], proposed: proposed)

        case .background:
            return measureSingleOrVStack(node.children, proposed: proposed)

        case .overlay:
            return measureSingleOrVStack(node.children, proposed: proposed)

        case .safeAreaInset(let edge, _, let spacing, let insetNode):
            if Self.wrapsTabView(node.children) {
                return measureSingleOrVStack(node.children, proposed: proposed)
            }
            switch edge {
            case .top, .bottom:
                let insetSize = measure(
                    insetNode,
                    proposed: ProposedViewSize(width: proposed.width, height: nil),
                    axisHint: .vertical
                )
                let hasInset = insetSize.height > 0.01
                let gap = hasInset ? (spacing ?? 0) : 0
                let usedH = hasInset ? (insetSize.height + gap) : 0
                let primaryProposed = ProposedViewSize(
                    width: proposed.width,
                    height: proposed.height.map { $0.isFinite ? max(0, $0 - usedH) : $0 }
                )
                let primarySize = measureSingleOrVStack(node.children, proposed: primaryProposed)
                return PikiSize(
                    width: max(primarySize.width, insetSize.width),
                    height: primarySize.height + usedH
                )
            case .leading, .trailing:
                let insetSize = measure(
                    insetNode,
                    proposed: ProposedViewSize(width: nil, height: proposed.height),
                    axisHint: .horizontal
                )
                let hasInset = insetSize.width > 0.01
                let gap = hasInset ? (spacing ?? 0) : 0
                let usedW = hasInset ? (insetSize.width + gap) : 0
                let primaryProposed = ProposedViewSize(
                    width: proposed.width.map { $0.isFinite ? max(0, $0 - usedW) : $0 },
                    height: proposed.height
                )
                let primarySize = measureSingleOrVStack(node.children, proposed: primaryProposed)
                return PikiSize(
                    width: primarySize.width + usedW,
                    height: max(primarySize.height, insetSize.height)
                )
            }

        case .geometryReader:
            let w = proposed.width.flatMap { $0.isFinite ? $0 : nil } ?? 10
            let h = proposed.height.flatMap { $0.isFinite ? $0 : nil } ?? 10
            return PikiSize(width: w, height: h)

        case .text(let content, let font, _, _, let lineLimit):
            let lineHeight = font.size * 1.25
            if let pw = proposed.width, pw.isFinite, pw <= 0 {
                // SwiftUI Text reports minimum width 0 so HStack flexibility sorting lets sibling
                // fixed-width controls claim space first and wraps text into the remaining width.
                return PikiSize(width: 0, height: lineHeight)
            }
            let maxW = proposed.width.flatMap { $0.isFinite ? $0 : nil }
            var sz = rasterizer.measureText(
                content,
                fontFamily: font.family,
                fontSize: font.size,
                weight: font.weight,
                maxWidth: maxW
            )
            if let lineLimit, lineLimit > 0 {
                sz.height = min(sz.height, Double(lineLimit) * lineHeight)
            }
            if content.isEmpty {
                sz.height = lineHeight
            }
            return sz

        case .button(_, let style, _, _, _, _):
            let pad = buttonPadding(for: style)
            let childProposed = ProposedViewSize(
                width: proposed.width.map { $0.isFinite ? max(0, $0 - pad.leading - pad.trailing) : $0 },
                height: proposed.height.map { $0.isFinite ? max(0, $0 - pad.top - pad.bottom) : $0 }
            )
            let labelSize = measureSingleOrVStack(node.children, proposed: childProposed)
            let w = labelSize.width + pad.leading + pad.trailing
            let h = max(labelSize.height + pad.top + pad.bottom, style == .plain ? labelSize.height : 36)
            return PikiSize(width: w, height: h)

        case .textField(let placeholder, let text, _, let font, _, _, _):
            let display = text.isEmpty ? placeholder : text
            let hPad: Double = node.isPlainTextField ? 0 : 24
            let wrapMaxW: Double? = node.isMultilineTextField
                ? proposed.width.flatMap { $0.isFinite ? max(1, $0 - hPad) : nil }
                : nil
            let textSize = rasterizer.measureText(
                display.isEmpty ? " " : display,
                fontFamily: font.family,
                fontSize: font.size,
                weight: font.weight,
                maxWidth: wrapMaxW
            )
            let minH: Double = node.isPlainTextField ? max(22, textSize.height + 4) : max(38, textSize.height + 16)
            let minW = max(node.isPlainTextField ? 60 : 120, textSize.width + hPad)
            let w: Double
            if let pw = proposed.width, pw.isFinite {
                w = pw
            } else {
                w = minW
            }
            return PikiSize(width: w, height: minH)

        case .toggle(let labelText, _, let font, _, _, _):
            let switchW: Double = 51
            let switchH: Double = 31
            let gap: Double = 12
            let maxLabelW = proposed.width.flatMap { $0.isFinite ? max(0, $0 - switchW - gap) : nil }
            let labelSize: PikiSize
            if let labelText, !labelText.isEmpty {
                labelSize = rasterizer.measureText(
                    labelText,
                    fontFamily: font.family,
                    fontSize: font.size,
                    weight: font.weight,
                    maxWidth: maxLabelW
                )
            } else if !node.children.isEmpty {
                labelSize = measureSingleOrVStack(node.children, proposed: ProposedViewSize(width: maxLabelW, height: proposed.height))
            } else {
                labelSize = .zero
            }
            let naturalW = (labelSize.width > 0 ? labelSize.width + gap : 0) + switchW
            let w: Double
            if labelSize.width <= 0.001 {
                w = switchW
            } else if let pw = proposed.width, pw.isFinite {
                w = max(naturalW, pw) == naturalW ? min(naturalW, pw) : pw
            } else {
                w = naturalW
            }
            let h = max(switchH, labelSize.height)
            return PikiSize(width: w, height: h)

        case .divider:
            if axisHint.contains(.horizontal) {
                return PikiSize(width: 1, height: proposed.height.flatMap { $0.isFinite ? $0 : nil } ?? 10)
            } else {
                return PikiSize(width: proposed.width.flatMap { $0.isFinite ? $0 : nil } ?? 10, height: 1)
            }

        case .spacer(let minLength):
            let minVal = minLength ?? 0
            if axisHint.contains(.vertical) {
                let h: Double
                if let ph = proposed.height, ph.isFinite {
                    h = max(minVal, ph)
                } else {
                    h = minVal
                }
                return PikiSize(width: 0, height: h)
            } else if axisHint.contains(.horizontal) {
                let w: Double
                if let pw = proposed.width, pw.isFinite {
                    w = max(minVal, pw)
                } else {
                    w = minVal
                }
                return PikiSize(width: w, height: 0)
            } else {
                let w = proposed.width.flatMap { $0.isFinite ? max(minVal, $0) : nil } ?? minVal
                let h = proposed.height.flatMap { $0.isFinite ? max(minVal, $0) : nil } ?? minVal
                return PikiSize(width: w, height: h)
            }

        case .color, .linearGradient, .shape:
            let w = proposed.width.flatMap { $0.isFinite ? $0 : nil } ?? 10
            let h = proposed.height.flatMap { $0.isFinite ? $0 : nil } ?? 10
            return PikiSize(width: w, height: h)

        case .image(let name, let systemName, let base64PNG, let resizable, let contentMode, _):
            let intrinsic = rasterizer.measureImageSize(assetName: name, base64PNG: base64PNG)
            let aspect: Double? = (intrinsic != nil && intrinsic!.width > 0 && intrinsic!.height > 0)
                ? (intrinsic!.width / intrinsic!.height)
                : nil
            let finiteW = proposed.width.flatMap { $0.isFinite ? $0 : nil }
            let finiteH = proposed.height.flatMap { $0.isFinite ? $0 : nil }

            if resizable {
                if let pw = finiteW, let ph = finiteH {
                    if let aspect, contentMode.lowercased() == "aspectfit" {
                        let fitW = min(pw, ph * aspect)
                        let fitH = fitW / aspect
                        return PikiSize(width: fitW, height: fitH)
                    }
                    return PikiSize(width: pw, height: ph)
                } else if let pw = finiteW {
                    let h = aspect.map { pw / $0 } ?? (intrinsic?.height ?? pw)
                    return PikiSize(width: pw, height: h)
                } else if let ph = finiteH {
                    let w = aspect.map { ph * $0 } ?? (intrinsic?.width ?? ph)
                    return PikiSize(width: w, height: ph)
                } else {
                    return intrinsic ?? PikiSize(width: 24, height: 24)
                }
            } else if let intrinsic {
                return intrinsic
            } else if let symName = systemName {
                let pt = node.symbolFontSize ?? 17.0
                if let nativeSize = PikiRasterizer.measureSystemSymbol(named: symName, pointSize: pt) {
                    return nativeSize
                }
                let sym = max(12.0, pt * 1.24)
                return PikiSize(width: sym, height: sym)
            } else {
                let w = finiteW.map { min(120, $0) } ?? 120
                let h = finiteH.map { min(120, $0) } ?? 120
                return PikiSize(width: w, height: h)
            }
        }
    }

    // MARK: - Pass 2: Layout

    public func layout(_ node: RenderNode, in rawRect: PikiRect) {
        let rect: PikiRect
        if let pos = node.position {
            let sz = measure(node, proposed: ProposedViewSize(width: rawRect.width, height: rawRect.height))
            rect = PikiRect(
                x: rawRect.minX + pos.x - sz.width * 0.5 + node.offset.x,
                y: rawRect.minY + pos.y - sz.height * 0.5 + node.offset.y,
                width: sz.width,
                height: sz.height
            )
        } else if node.offset.x != 0 || node.offset.y != 0 {
            rect = PikiRect(
                x: rawRect.minX + node.offset.x,
                y: rawRect.minY + node.offset.y,
                width: rawRect.width,
                height: rawRect.height
            )
        } else {
            rect = rawRect
        }
        node.frame = rect

        switch node.kind {
        case .empty:
            break

        case .group:
            let flat = node.flattenedChildren()
            if flat.count == 1 {
                layout(flat[0], in: rect)
            } else if flat.count > 1 {
                layoutVStack(children: flat, alignment: .center, spacing: Self.defaultStackSpacing, in: rect)
            }

        case .vstack(let alignment, let spacing):
            let flat = node.flattenedChildren()
            layoutVStack(children: flat, alignment: alignment, spacing: spacing ?? Self.defaultStackSpacing, in: rect)

        case .hstack(let alignment, let spacing):
            let flat = node.flattenedChildren()
            layoutHStack(children: flat, alignment: alignment, spacing: spacing ?? Self.defaultStackSpacing, in: rect)

        case .zstack(let alignment):
            let flat = node.flattenedChildren()
            for child in flat {
                let targetRect = expandedForSafeAreaIfNeeded(rect, for: child)
                let proposed = ProposedViewSize(width: targetRect.width, height: targetRect.height)
                let sz = measure(child, proposed: proposed)
                let childRect = alignedRect(size: sz, in: targetRect, alignment: alignment)
                layout(child, in: childRect)
            }

        case .lazyVGrid(let columns, let alignment, let rowSpacing):
            let flat = node.flattenedChildren()
            let tracks = resolveGridColumnTracks(columns: columns, availableWidth: rect.width)
            let colCount = max(1, tracks.count)
            let gridW = tracks.last.map { $0.x + $0.width } ?? rect.width
            let originX: Double
            switch alignment {
            case .leading: originX = rect.minX
            case .center: originX = rect.minX + max(0, (rect.width - gridW) / 2)
            case .trailing: originX = rect.maxX - gridW
            }
            var y = rect.minY
            var idx = 0
            while idx < flat.count {
                var rowSizes: [PikiSize] = []
                var rowH = 0.0
                for c in 0..<colCount where idx + c < flat.count {
                    let s = measure(flat[idx + c], proposed: ProposedViewSize(width: tracks[c].width, height: nil))
                    rowSizes.append(s)
                    rowH = max(rowH, s.height)
                }
                for c in 0..<rowSizes.count {
                    let child = flat[idx + c]
                    let sz = rowSizes[c]
                    let cellRect = PikiRect(x: originX + tracks[c].x, y: y, width: tracks[c].width, height: rowH)
                    let placed = alignedRect(size: sz, in: cellRect, alignment: .center)
                    layout(child, in: placed)
                }
                y += rowH + rowSpacing
                idx += colCount
            }

        case .scrollView(let axes, _, let defaultAnchorBottom):
            let margins = node.scrollContentMargins
            let innerW = max(0, rect.width - margins.leading - margins.trailing)
            let innerH = max(0, rect.height - margins.top - margins.bottom)
            containerSizeStack.append(PikiSize(width: innerW, height: innerH))
            defer { _ = containerSizeStack.popLast() }

            let flat = node.flattenedChildren()
            let childProposed = ProposedViewSize(
                width: axes.contains(.horizontal) ? nil : innerW,
                height: axes.contains(.vertical) ? nil : innerH
            )
            let measuredContent = measureSingleOrVStack(flat, proposed: childProposed)
            let contentW = axes.contains(.horizontal)
                ? max(rect.width, measuredContent.width + margins.leading + margins.trailing)
                : rect.width
            let contentH = axes.contains(.vertical)
                ? (measuredContent.height + margins.top + margins.bottom)
                : rect.height
            node.contentSize = PikiSize(width: contentW, height: contentH)

            var rawOffset = scrollOffsetProvider(node.path)
            if defaultAnchorBottom && rawOffset.y == 0 && contentH > rect.height {
                rawOffset.y = contentH - rect.height
            }
            let clamped = scrollOffsetClamper(node.path, rawOffset, PikiSize(width: rect.width, height: rect.height), node.contentSize)
            node.scrollOffset = clamped

            let contentRect = PikiRect(
                x: rect.minX + margins.leading - clamped.x,
                y: rect.minY + margins.top - clamped.y,
                width: max(0, contentW - margins.leading - margins.trailing),
                height: max(0, contentH - margins.top - margins.bottom)
            )
            if flat.count == 1 {
                let childSize = measure(flat[0], proposed: ProposedViewSize(width: contentRect.width, height: axes.contains(.vertical) ? nil : contentRect.height))
                let childRect = PikiRect(
                    x: contentRect.minX,
                    y: contentRect.minY,
                    width: axes.contains(.horizontal) ? childSize.width : contentRect.width,
                    height: childSize.height
                )
                layout(flat[0], in: childRect)
            } else if flat.count > 1 {
                layoutVStack(children: flat, alignment: .leading, spacing: Self.defaultStackSpacing, in: contentRect)
            }

        case .list:
            let flat = node.flattenedChildren()
            let contentSize = measureVStack(children: flat, spacing: 0, proposed: ProposedViewSize(width: rect.width, height: nil))
            node.contentSize = PikiSize(width: rect.width, height: contentSize.height)
            let rawOffset = scrollOffsetProvider(node.path)
            let clamped = scrollOffsetClamper(node.path, rawOffset, PikiSize(width: rect.width, height: rect.height), node.contentSize)
            node.scrollOffset = clamped

            var y = rect.minY - clamped.y
            for child in flat {
                let sz = measure(child, proposed: ProposedViewSize(width: rect.width - 32, height: nil))
                let rowH = max(44, sz.height + 16)
                let childRect = PikiRect(
                    x: rect.minX + 16,
                    y: y + (rowH - sz.height) / 2,
                    width: max(0, rect.width - 32),
                    height: sz.height
                )
                layout(child, in: childRect)
                y += rowH
            }
            node.contentSize.height = max(node.contentSize.height, y - (rect.minY - clamped.y))

        case .navigationStack(let title, _, let canPop, _, let leadingItems, let trailingItems):
            let hidesBar = node.children.first?.wantsHideNavigationBar() == true
            let hideBack = node.children.first?.wantsHideNavBackButton() == true
            let effectiveCanPop = canPop && !hideBack
            let showBar = !hidesBar && ((title != nil && !(title?.isEmpty ?? true)) || effectiveCanPop || !leadingItems.isEmpty || !trailingItems.isEmpty)
            let principalItems = trailingItems.filter(\.isPrincipalToolbarItem)
            let nonPrincipalTrailing = trailingItems.filter { !$0.isPrincipalToolbarItem }

            let barH: Double
            if usesVerticalBar, let full = fullScreenBounds {
                // Apple iOS 27 iPhone Duo vertical bar: controls stack vertically along the trailing 84pt edge,
                // while the title stays in a centered top strip (~14pt below window top).
                let barX = full.maxX - Self.verticalBarWidth
                let barMidX = barX + Self.verticalBarWidth * 0.5
                var vy = full.minY + 76.0
                if showBar && effectiveCanPop {
                    node.navBackButtonFrame = PikiRect(x: barMidX - 22, y: vy, width: 44, height: 44)
                    vy += 52
                } else {
                    node.navBackButtonFrame = nil
                }
                for item in leadingItems + nonPrincipalTrailing {
                    let sz = measure(item, proposed: ProposedViewSize(width: Self.verticalBarWidth - 16, height: 44))
                    layout(item, in: PikiRect(x: barMidX - sz.width * 0.5, y: vy, width: sz.width, height: sz.height))
                    vy += sz.height + 12
                }
                for item in principalItems {
                    let sz = measure(item, proposed: ProposedViewSize(width: max(80, rect.width - 32), height: 44))
                    layout(item, in: PikiRect(x: rect.midX - sz.width / 2, y: rect.minY + 14 + (44 - sz.height) / 2, width: sz.width, height: sz.height))
                }
                let hasTopTitle = showBar && ((title != nil && !(title?.isEmpty ?? true)) || !principalItems.isEmpty)
                barH = hasTopTitle ? 58.0 : 0
            } else {
                barH = showBar ? Self.navBarHeight : 0
                let controlsH = Self.navBarControlsHeight
                if showBar && effectiveCanPop {
                    node.navBackButtonFrame = PikiRect(x: rect.minX + 8, y: rect.minY + (controlsH - 36) / 2, width: 72, height: 36)
                } else {
                    node.navBackButtonFrame = nil
                }
                // Lay out toolbar leading, principal (centered), and trailing items
                var lx = rect.minX + (effectiveCanPop ? 84 : 16)
                for item in leadingItems {
                    let sz = measure(item, proposed: ProposedViewSize(width: 120, height: controlsH))
                    layout(item, in: PikiRect(x: lx, y: rect.minY + (controlsH - sz.height) / 2, width: sz.width, height: sz.height))
                    lx += sz.width + Self.toolbarItemSpacing
                }
                for item in principalItems {
                    let sz = measure(item, proposed: ProposedViewSize(width: max(80, rect.width - 140), height: controlsH))
                    layout(item, in: PikiRect(x: rect.midX - sz.width / 2, y: rect.minY + (controlsH - sz.height) / 2, width: sz.width, height: sz.height))
                }
                var rx = rect.maxX - 16
                for item in nonPrincipalTrailing.reversed() {
                    let sz = measure(item, proposed: ProposedViewSize(width: 120, height: controlsH))
                    rx -= sz.width
                    layout(item, in: PikiRect(x: rx, y: rect.minY + (controlsH - sz.height) / 2, width: sz.width, height: sz.height))
                    rx -= Self.toolbarItemSpacing
                }
            }

            let contentRect = PikiRect(
                x: rect.minX,
                y: rect.minY + barH,
                width: rect.width,
                height: max(0, rect.height - barH)
            )
            if let activeChild = node.children.first {
                let sz = measure(activeChild, proposed: ProposedViewSize(width: contentRect.width, height: contentRect.height))
                let childRect = alignedRect(size: sz, in: contentRect, alignment: .center)
                layout(activeChild, in: childRect)
            }

        case .tabView(let tabs, let selectedIndex, _):
            let activeTab = tabs.isEmpty ? nil : tabs[min(max(0, selectedIndex), tabs.count - 1)].content
            let hidesBar = node.wantsHideTabBar() || (activeTab?.wantsHideTabBar() ?? false)
            let isVerticalTabBar = usesVerticalBar && !tabs.isEmpty && !hidesBar
            let barH = (tabs.isEmpty || hidesBar || isVerticalTabBar) ? 0 : Self.tabBarHeight
            let contentRect = PikiRect(
                x: rect.minX,
                y: rect.minY,
                width: rect.width,
                height: max(0, rect.height - barH)
            )
            if !tabs.isEmpty {
                let idx = min(max(0, selectedIndex), tabs.count - 1)
                let active = tabs[idx].content
                let sz = measure(active, proposed: ProposedViewSize(width: contentRect.width, height: contentRect.height))
                let childRect = alignedRect(size: sz, in: contentRect, alignment: .center)
                layout(active, in: childRect)

                if hidesBar {
                    node.tabItemFrames = []
                } else if isVerticalTabBar, let full = fullScreenBounds {
                    let barX = full.maxX - Self.verticalBarWidth
                    let itemH = 52.0
                    let itemGap = 6.0
                    let totalH = Double(tabs.count) * itemH + Double(max(0, tabs.count - 1)) * itemGap
                    let startY = max(full.minY + 180.0, full.maxY - 28.0 - totalH)
                    node.tabItemFrames = tabs.indices.map { i in
                        PikiRect(
                            x: barX + 10,
                            y: startY + Double(i) * (itemH + itemGap),
                            width: Self.verticalBarWidth - 20,
                            height: itemH
                        )
                    }
                } else {
                    let tabW = rect.width / Double(tabs.count)
                    node.tabItemFrames = tabs.indices.map { i in
                        PikiRect(
                            x: rect.minX + Double(i) * tabW,
                            y: rect.maxY - barH,
                            width: tabW,
                            height: barH
                        )
                    }
                }
            } else {
                node.tabItemFrames = []
            }

        case .sheet(let isFullScreen, _):
            let prevFull = fullScreenBounds
            let prevSafe = safeAreaBounds
            let bottomSafe = max(0, (prevFull?.maxY ?? rect.maxY) - (prevSafe?.maxY ?? rect.maxY))
            let topInset = max(24.0, (prevSafe?.minY ?? 62.0) + 6.0)
            let maxSheetH = max(0, rect.height - topInset)
            let detents = node.resolvedPresentationDetents()
            let dragInd = node.resolvedPresentationDragIndicator()
            let hasNavStack = node.containsNavigationStack()

            var isPartialDetent = false
            var targetH = maxSheetH
            let isRegularSheet = isRegularHorizontalSizeClass && rect.width >= 660
            let floatingSideInset = 8.0
            let floatingBottomInset = 8.0
            let floatingScale = isRegularSheet ? 1.0 : max(0.85, (rect.width - floatingSideInset * 2) / max(1.0, rect.width))
            if !isFullScreen, let detents, !detents.isEmpty {
                let chosen: PikiPresentationDetent =
                    detents.first(where: { if case .height = $0 { return true }; return false })
                    ?? detents.first(where: { if case .fraction = $0 { return true }; return false })
                    ?? detents.first(where: { if case .medium = $0 { return true }; return false })
                    ?? detents[0]
                switch chosen {
                case .height(let h):
                    isPartialDetent = true
                    // iOS adds the device's bottom safe area to `.height(h)` partial sheet detents
                    targetH = min(maxSheetH, max(80.0, h + max(24.0, bottomSafe - 1.5)))
                case .fraction(let f):
                    isPartialDetent = f < 0.92
                    targetH = min(maxSheetH, max(80.0, rect.height * f))
                case .medium:
                    isPartialDetent = true
                    targetH = min(maxSheetH, rect.height * 0.5)
                case .large:
                    targetH = maxSheetH
                }
            }

            let cardRect: PikiRect
            var useFloatingScale = false
            if isFullScreen {
                cardRect = rect
            } else if isRegularSheet {
                // Regular-width (iPhone Duo Inside / iPad) centered modal form sheet
                let modalW = min(rect.width - 80.0, 560.0)
                let modalH = min(rect.height - 64.0, isPartialDetent ? targetH : 620.0)
                cardRect = PikiRect(
                    x: rect.minX + (rect.width - modalW) * 0.5,
                    y: rect.minY + (rect.height - modalH) * 0.5,
                    width: modalW,
                    height: modalH
                )
            } else if isPartialDetent {
                // iOS 26/27 floats partial-height sheets inset 8pt from edges and scales the card container proportionally
                useFloatingScale = true
                let w = max(0, rect.width - floatingSideInset * 2)
                cardRect = PikiRect(
                    x: rect.minX + floatingSideInset,
                    y: rect.maxY - floatingBottomInset - targetH,
                    width: w,
                    height: targetH
                )
            } else {
                cardRect = PikiRect(
                    x: rect.minX,
                    y: rect.maxY - targetH,
                    width: rect.width,
                    height: targetH
                )
            }
            node.sheetCardFrame = cardRect

            // Modal NavigationStack sheets get iOS's 14pt top breathing room inside the rounded card;
            // fitted/partial sheets already include top padding in their own content below the grabber.
            let showGrabber = !isFullScreen && (dragInd == .visible || (dragInd == nil && (detents?.count ?? 0) > 1))
            let contentTopInset: Double
            if isFullScreen {
                contentTopInset = 0
            } else if hasNavStack {
                contentTopInset = 14.0
            } else if showGrabber && !isPartialDetent {
                contentTopInset = 12.0
            } else {
                contentTopInset = 0
            }
            let contentBottomInset = (isFullScreen || isPartialDetent) ? 0.0 : bottomSafe
            let contentSafeRect = PikiRect(
                x: cardRect.minX,
                y: cardRect.minY + contentTopInset,
                width: cardRect.width,
                height: max(0, cardRect.height - contentTopInset - contentBottomInset)
            )
            fullScreenBounds = cardRect
            safeAreaBounds = contentSafeRect
            if let child = node.children.first {
                if useFloatingScale && floatingScale < 0.999 {
                    let layoutRect = PikiRect(
                        x: contentSafeRect.minX,
                        y: contentSafeRect.minY,
                        width: rect.width,
                        height: contentSafeRect.height / floatingScale
                    )
                    let sz = measure(child, proposed: ProposedViewSize(width: layoutRect.width, height: layoutRect.height))
                    let placed = alignedRect(size: sz, in: layoutRect, alignment: .top)
                    layout(child, in: placed)
                    scaleSubtreeFrames(child, originX: contentSafeRect.minX, originY: contentSafeRect.minY, scale: floatingScale)
                } else {
                    let sz = measure(child, proposed: ProposedViewSize(width: contentSafeRect.width, height: contentSafeRect.height))
                    let placed = alignedRect(size: sz, in: contentSafeRect, alignment: .top)
                    layout(child, in: placed)
                }
            }
            fullScreenBounds = prevFull
            safeAreaBounds = prevSafe

        case .alert(let title, let message, let buttons, _):
            let cardW = min(270.0, max(200.0, rect.width - 48.0))
            let titleSz = rasterizer.measureText(title, fontFamily: nil, fontSize: 17, weight: .semibold, maxWidth: cardW - 32)
            let msgSz = message.map {
                rasterizer.measureText($0, fontFamily: nil, fontSize: 13, weight: .regular, maxWidth: cardW - 32)
            } ?? .zero
            let bodyH = 20 + titleSz.height + (msgSz.height > 0 ? 6 + msgSz.height : 0) + 18
            let buttonRowH = 44.0
            let buttonsH = buttons.count <= 2 ? buttonRowH : Double(buttons.count) * buttonRowH
            let totalH = bodyH + buttonsH
            let cardRect = PikiRect(
                x: rect.minX + (rect.width - cardW) / 2,
                y: rect.minY + (rect.height - totalH) / 2,
                width: cardW,
                height: totalH
            )
            node.sheetCardFrame = cardRect
            if buttons.count == 2 {
                let halfW = cardW / 2
                node.alertButtonFrames = [
                    PikiRect(x: cardRect.minX, y: cardRect.minY + bodyH, width: halfW, height: buttonRowH),
                    PikiRect(x: cardRect.minX + halfW, y: cardRect.minY + bodyH, width: halfW, height: buttonRowH),
                ]
            } else {
                node.alertButtonFrames = buttons.indices.map { i in
                    PikiRect(
                        x: cardRect.minX,
                        y: cardRect.minY + bodyH + Double(i) * buttonRowH,
                        width: cardW,
                        height: buttonRowH
                    )
                }
            }

        case .padding(let insets):
            let inner = PikiRect(
                x: rect.minX + insets.leading,
                y: rect.minY + insets.top,
                width: max(0, rect.width - insets.leading - insets.trailing),
                height: max(0, rect.height - insets.top - insets.bottom)
            )
            layoutSingleOrVStack(node.children, in: inner)

        case .frame(_, _, _, _, _, _, _, _, let alignment):
            let proposed = ProposedViewSize(width: rect.width, height: rect.height)
            let childSize = measureSingleOrVStack(node.children, proposed: proposed)
            let childRect = alignedRect(size: childSize, in: rect, alignment: alignment)
            layoutSingleOrVStack(node.children, in: childRect)

        case .containerRelativeFrame(_, let alignment, _, _, _, _):
            let proposed = ProposedViewSize(width: rect.width, height: rect.height)
            let childSize = measureSingleOrVStack(node.children, proposed: proposed)
            let childRect = alignedRect(size: childSize, in: rect, alignment: alignment)
            layoutSingleOrVStack(node.children, in: childRect)

        case .aspectRatio:
            layoutSingleOrVStack(node.children, in: rect)

        case .fixedSize:
            layoutSingleOrVStack(node.children, in: rect)

        case .customLayout(_, let placeFn):
            let children = node.children
            let prop = PikiCustomLayoutProposal(width: rect.width, height: rect.height)
            placeFn(
                rect,
                prop,
                { idx, subProp in
                    guard idx >= 0 && idx < children.count else { return .zero }
                    return self.measure(
                        children[idx],
                        proposed: ProposedViewSize(width: subProp.width, height: subProp.height)
                    )
                },
                { idx, pos, anchor, subProp in
                    guard idx >= 0 && idx < children.count else { return }
                    let sz = self.measure(
                        children[idx],
                        proposed: ProposedViewSize(width: subProp.width, height: subProp.height)
                    )
                    let x = pos.x - sz.width * anchor.x
                    let y = pos.y - sz.height * anchor.y
                    self.layout(children[idx], in: PikiRect(x: x, y: y, width: sz.width, height: sz.height))
                }
            )

        case .viewThatFits(let axes):
            let candidates = node.children
            guard !candidates.isEmpty else { break }
            var chosenIndex = candidates.count - 1
            for (idx, candidate) in candidates.enumerated() {
                let idealProposal = ProposedViewSize(
                    width: axes.contains(.horizontal) ? nil : rect.width,
                    height: axes.contains(.vertical) ? nil : rect.height
                )
                let idealSize = measure(candidate, proposed: idealProposal)
                let fitsW = !axes.contains(.horizontal) || idealSize.width <= rect.width + 0.5
                let fitsH = !axes.contains(.vertical) || idealSize.height <= rect.height + 0.5
                if fitsW && fitsH {
                    chosenIndex = idx
                    break
                }
            }
            node.selectedCandidateIndex = chosenIndex
            layout(candidates[chosenIndex], in: rect)

        case .background(let alignment, let bgNode):
            layoutSingleOrVStack(node.children, in: rect)
            let bgTarget = expandedForSafeAreaIfNeeded(rect, for: bgNode)
            let bgSize = measure(bgNode, proposed: ProposedViewSize(width: bgTarget.width, height: bgTarget.height))
            let bgRect = alignedRect(size: bgSize, in: bgTarget, alignment: alignment)
            layout(bgNode, in: bgRect)

        case .overlay(let alignment, let overlayNode):
            layoutSingleOrVStack(node.children, in: rect)
            let ovSize = measure(overlayNode, proposed: ProposedViewSize(width: rect.width, height: rect.height))
            let ovRect = alignedRect(size: ovSize, in: rect, alignment: alignment)
            layout(overlayNode, in: ovRect)

        case .safeAreaInset(let edge, let alignment, let spacing, let insetNode):
            if Self.wrapsTabView(node.children) {
                layoutSingleOrVStack(node.children, in: rect)
                let insetSize: PikiSize
                let insetSlot: PikiRect
                switch edge {
                case .top:
                    insetSize = measure(insetNode, proposed: ProposedViewSize(width: rect.width, height: nil), axisHint: .vertical)
                    insetSlot = PikiRect(x: rect.minX, y: rect.minY, width: rect.width, height: insetSize.height)
                case .bottom:
                    insetSize = measure(insetNode, proposed: ProposedViewSize(width: rect.width, height: nil), axisHint: .vertical)
                    insetSlot = PikiRect(x: rect.minX, y: rect.maxY - insetSize.height, width: rect.width, height: insetSize.height)
                case .leading:
                    insetSize = measure(insetNode, proposed: ProposedViewSize(width: nil, height: rect.height), axisHint: .horizontal)
                    insetSlot = PikiRect(x: rect.minX, y: rect.minY, width: insetSize.width, height: rect.height)
                case .trailing:
                    insetSize = measure(insetNode, proposed: ProposedViewSize(width: nil, height: rect.height), axisHint: .horizontal)
                    insetSlot = PikiRect(x: rect.maxX - insetSize.width, y: rect.minY, width: insetSize.width, height: rect.height)
                }
                let insetRect = alignedRect(size: insetSize, in: insetSlot, alignment: alignment)
                layout(insetNode, in: insetRect)
                return
            }
            let prevSafe = safeAreaBounds
            let eps = 1.5
            switch edge {
            case .top, .bottom:
                let insetSize = measure(
                    insetNode,
                    proposed: ProposedViewSize(width: rect.width, height: nil),
                    axisHint: .vertical
                )
                let hasInset = insetSize.height > 0.01
                if !hasInset {
                    layout(insetNode, in: PikiRect(x: rect.minX, y: rect.minY, width: 0, height: 0))
                    layoutSingleOrVStack(node.children, in: rect)
                } else {
                    let gap = spacing ?? 0
                    let usedH = min(rect.height, insetSize.height + gap)
                    let insetSlot: PikiRect
                    let primaryRect: PikiRect
                    var nextSafe = prevSafe
                    if edge == .top {
                        insetSlot = PikiRect(x: rect.minX, y: rect.minY, width: rect.width, height: insetSize.height)
                        primaryRect = PikiRect(
                            x: rect.minX,
                            y: rect.minY + usedH,
                            width: rect.width,
                            height: max(0, rect.height - usedH)
                        )
                        if let s = prevSafe,
                           abs(rect.minY - s.minY) <= eps || abs(rect.minY - (s.minY + Self.navBarHeight)) <= eps {
                            nextSafe = PikiRect(
                                x: s.minX,
                                y: primaryRect.minY,
                                width: s.width,
                                height: max(0, s.maxY - primaryRect.minY)
                            )
                        }
                    } else {
                        insetSlot = PikiRect(
                            x: rect.minX,
                            y: rect.maxY - insetSize.height,
                            width: rect.width,
                            height: insetSize.height
                        )
                        primaryRect = PikiRect(
                            x: rect.minX,
                            y: rect.minY,
                            width: rect.width,
                            height: max(0, rect.height - usedH)
                        )
                        if let s = prevSafe, abs(rect.maxY - s.maxY) <= eps {
                            nextSafe = PikiRect(
                                x: s.minX,
                                y: s.minY,
                                width: s.width,
                                height: max(0, primaryRect.maxY - s.minY)
                            )
                        }
                    }
                    safeAreaBounds = nextSafe
                    layoutSingleOrVStack(node.children, in: primaryRect)
                    safeAreaBounds = prevSafe
                    let insetRect = alignedRect(size: insetSize, in: insetSlot, alignment: alignment)
                    layout(insetNode, in: insetRect)
                }
            case .leading, .trailing:
                let insetSize = measure(
                    insetNode,
                    proposed: ProposedViewSize(width: nil, height: rect.height),
                    axisHint: .horizontal
                )
                let hasInset = insetSize.width > 0.01
                if !hasInset {
                    layout(insetNode, in: PikiRect(x: rect.minX, y: rect.minY, width: 0, height: 0))
                    layoutSingleOrVStack(node.children, in: rect)
                } else {
                    let gap = spacing ?? 0
                    let usedW = min(rect.width, insetSize.width + gap)
                    let insetSlot: PikiRect
                    let primaryRect: PikiRect
                    var nextSafe = prevSafe
                    if edge == .leading {
                        insetSlot = PikiRect(x: rect.minX, y: rect.minY, width: insetSize.width, height: rect.height)
                        primaryRect = PikiRect(
                            x: rect.minX + usedW,
                            y: rect.minY,
                            width: max(0, rect.width - usedW),
                            height: rect.height
                        )
                        if let s = prevSafe, abs(rect.minX - s.minX) <= eps {
                            nextSafe = PikiRect(
                                x: primaryRect.minX,
                                y: s.minY,
                                width: max(0, s.maxX - primaryRect.minX),
                                height: s.height
                            )
                        }
                    } else {
                        insetSlot = PikiRect(
                            x: rect.maxX - insetSize.width,
                            y: rect.minY,
                            width: insetSize.width,
                            height: rect.height
                        )
                        primaryRect = PikiRect(
                            x: rect.minX,
                            y: rect.minY,
                            width: max(0, rect.width - usedW),
                            height: rect.height
                        )
                        if let s = prevSafe, abs(rect.maxX - s.maxX) <= eps {
                            nextSafe = PikiRect(
                                x: s.minX,
                                y: s.minY,
                                width: max(0, primaryRect.maxX - s.minX),
                                height: s.height
                            )
                        }
                    }
                    safeAreaBounds = nextSafe
                    layoutSingleOrVStack(node.children, in: primaryRect)
                    safeAreaBounds = prevSafe
                    let insetRect = alignedRect(size: insetSize, in: insetSlot, alignment: alignment)
                    layout(insetNode, in: insetRect)
                }
            }

        case .geometryReader(let builder):
            let built = builder(PikiSize(width: rect.width, height: rect.height))
            node.children = [built]
            let childSize = measure(built, proposed: ProposedViewSize(width: rect.width, height: rect.height))
            let childRect = PikiRect(
                x: rect.minX,
                y: rect.minY,
                width: childSize.width,
                height: childSize.height
            )
            layout(built, in: childRect)

        case .button(_, let style, _, _, _, _):
            let pad = buttonPadding(for: style)
            let inner = PikiRect(
                x: rect.minX + pad.leading,
                y: rect.minY + pad.top,
                width: max(0, rect.width - pad.leading - pad.trailing),
                height: max(0, rect.height - pad.top - pad.bottom)
            )
            let childSize = measureSingleOrVStack(node.children, proposed: ProposedViewSize(width: inner.width, height: inner.height))
            let placed = alignedRect(size: childSize, in: inner, alignment: .center)
            layoutSingleOrVStack(node.children, in: placed)

        case .toggle:
            let switchW: Double = 51
            let gap: Double = 12
            if !node.children.isEmpty {
                let inner = PikiRect(
                    x: rect.minX,
                    y: rect.minY,
                    width: max(0, rect.width - switchW - gap),
                    height: rect.height
                )
                let childSize = measureSingleOrVStack(node.children, proposed: ProposedViewSize(width: inner.width, height: inner.height))
                let placed = alignedRect(size: childSize, in: inner, alignment: .leading)
                layoutSingleOrVStack(node.children, in: placed)
            }

        case .text, .textField, .divider, .spacer, .color, .linearGradient, .shape, .image:
            break
        }
    }

    private func resolveGridColumnTracks(
        columns: [PikiGridColumn],
        availableWidth: Double
    ) -> [(x: Double, width: Double)] {
        guard !columns.isEmpty else {
            return [(x: 0, width: max(0, availableWidth))]
        }
        var expanded: [(kind: PikiGridItemSize, spacing: Double)] = []
        for col in columns {
            let sp = col.spacing ?? 8.0
            if case .adaptive(let minW, let maxW) = col.size {
                let effectiveMin = max(1, minW)
                let count = max(1, Int(floor((availableWidth + sp) / (effectiveMin + sp))))
                for _ in 0..<count {
                    expanded.append((.flexible(minimum: effectiveMin, maximum: maxW), sp))
                }
            } else {
                expanded.append((col.size, sp))
            }
        }
        let colCount = expanded.count
        var totalSpacing = 0.0
        if colCount > 1 {
            for i in 0..<(colCount - 1) {
                totalSpacing += expanded[i].spacing
            }
        }
        var fixedTotal = 0.0
        var flexIndices: [Int] = []
        var widths = [Double](repeating: 0, count: colCount)
        for (i, item) in expanded.enumerated() {
            switch item.kind {
            case .fixed(let w):
                widths[i] = max(0, w)
                fixedTotal += widths[i]
            case .flexible, .adaptive:
                flexIndices.append(i)
            }
        }
        if !flexIndices.isEmpty {
            let remaining = max(0, availableWidth - totalSpacing - fixedTotal)
            let each = remaining / Double(flexIndices.count)
            for i in flexIndices {
                if case .flexible(let minW, let maxW) = expanded[i].kind {
                    widths[i] = min(max(each, minW), maxW.isFinite ? maxW : each)
                } else {
                    widths[i] = each
                }
            }
        }
        var tracks: [(x: Double, width: Double)] = []
        var cursorX = 0.0
        for i in 0..<colCount {
            tracks.append((x: cursorX, width: widths[i]))
            cursorX += widths[i] + (i < colCount - 1 ? expanded[i].spacing : 0)
        }
        return tracks
    }

    private func expandedForSafeAreaIfNeeded(_ rect: PikiRect, for node: RenderNode) -> PikiRect {
        guard node.wantsIgnoreSafeArea(),
              let full = fullScreenBounds,
              let safe = safeAreaBounds
        else {
            return rect
        }
        var minX = rect.minX
        var minY = rect.minY
        var maxX = rect.maxX
        var maxY = rect.maxY
        let eps = 1.5
        if abs(minX - safe.minX) <= eps { minX = full.minX }
        if abs(minY - safe.minY) <= eps || abs(minY - (safe.minY + Self.navBarHeight)) <= eps { minY = full.minY }
        if abs(maxX - safe.maxX) <= eps { maxX = full.maxX }
        if abs(maxY - safe.maxY) <= eps { maxY = full.maxY }
        return PikiRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    // MARK: - Stack Algorithms (SwiftUI Flexibility Distribution)

    private func computeVStackChildSizes(
        children: [RenderNode],
        spacing: Double,
        proposed: ProposedViewSize
    ) -> [PikiSize] {
        let count = children.count
        if count == 0 { return [] }
        let totalSpacing = Double(max(0, count - 1)) * spacing

        guard let proposedHeight = proposed.height, proposedHeight.isFinite else {
            return children.map {
                measure($0, proposed: ProposedViewSize(width: proposed.width, height: nil), axisHint: .vertical)
            }
        }

        // Measure flexibility of each child along vertical axis
        struct ChildFlex {
            let index: Int
            let flex: Double
            let isSpacer: Bool
        }

        let flexList: [ChildFlex] = children.enumerated().map { (i, child) in
            if case .spacer = child.kind {
                return ChildFlex(index: i, flex: Double.greatestFiniteMagnitude, isSpacer: true)
            }
            let minH = measure(child, proposed: ProposedViewSize(width: proposed.width, height: 0), axisHint: .vertical).height
            let maxH = measure(child, proposed: ProposedViewSize(width: proposed.width, height: proposedHeight), axisHint: .vertical).height
            return ChildFlex(index: i, flex: max(0, maxH - minH), isSpacer: false)
        }

        // Sort least flexible first (inflexible items measured first, spacers last)
        let order = flexList.sorted { a, b in
            if a.flex != b.flex { return a.flex < b.flex }
            return a.index < b.index
        }

        var sizes = Array(repeating: PikiSize.zero, count: count)
        var remainingHeight = max(0, proposedHeight - totalSpacing)
        var remainingFlexibleCount = order.filter { $0.flex > 0.001 }.count

        for entry in order {
            let child = children[entry.index]
            let offerH: Double
            if entry.flex <= 0.001 {
                offerH = remainingHeight
            } else {
                let denom = max(1, remainingFlexibleCount)
                offerH = remainingHeight / Double(denom)
                remainingFlexibleCount -= 1
            }
            let sz = measure(child, proposed: ProposedViewSize(width: proposed.width, height: max(0, offerH)), axisHint: .vertical)
            sizes[entry.index] = sz
            remainingHeight = max(0, remainingHeight - sz.height)
        }

        return sizes
    }

    private func measureVStack(children: [RenderNode], spacing: Double, proposed: ProposedViewSize) -> PikiSize {
        if children.isEmpty { return .zero }
        let sizes = computeVStackChildSizes(children: children, spacing: spacing, proposed: proposed)
        let maxW = sizes.map(\.width).max() ?? 0
        let sumH = sizes.reduce(0.0) { $0 + $1.height } + Double(max(0, children.count - 1)) * spacing
        return PikiSize(width: maxW, height: sumH)
    }

    private func layoutVStack(
        children: [RenderNode],
        alignment: PikiHorizontalAlignment,
        spacing: Double,
        in rect: PikiRect
    ) {
        if children.isEmpty { return }
        let sizes = computeVStackChildSizes(
            children: children,
            spacing: spacing,
            proposed: ProposedViewSize(width: rect.width, height: rect.height)
        )
        let totalH = sizes.reduce(0.0) { $0 + $1.height } + Double(max(0, children.count - 1)) * spacing
        var y = rect.minY + (rect.height - totalH) / 2

        for (i, child) in children.enumerated() {
            let sz = sizes[i]
            let x: Double
            switch alignment {
            case .leading:
                x = rect.minX
            case .center:
                x = rect.minX + (rect.width - sz.width) / 2
            case .trailing:
                x = rect.maxX - sz.width
            }
            layout(child, in: PikiRect(x: x, y: y, width: sz.width, height: sz.height))
            y += sz.height + spacing
        }
    }

    private func computeHStackChildSizes(
        children: [RenderNode],
        spacing: Double,
        proposed: ProposedViewSize
    ) -> [PikiSize] {
        let count = children.count
        if count == 0 { return [] }
        let totalSpacing = Double(max(0, count - 1)) * spacing

        guard let proposedWidth = proposed.width, proposedWidth.isFinite else {
            return children.map {
                measure($0, proposed: ProposedViewSize(width: nil, height: proposed.height), axisHint: .horizontal)
            }
        }

        struct ChildFlex {
            let index: Int
            let flex: Double
        }

        let flexList: [ChildFlex] = children.enumerated().map { (i, child) in
            if case .spacer = child.kind {
                return ChildFlex(index: i, flex: Double.greatestFiniteMagnitude)
            }
            let minW = measure(child, proposed: ProposedViewSize(width: 0, height: proposed.height), axisHint: .horizontal).width
            let maxW = measure(child, proposed: ProposedViewSize(width: proposedWidth, height: proposed.height), axisHint: .horizontal).width
            return ChildFlex(index: i, flex: max(0, maxW - minW))
        }

        let order = flexList.sorted { a, b in
            if a.flex != b.flex { return a.flex < b.flex }
            return a.index < b.index
        }

        var sizes = Array(repeating: PikiSize.zero, count: count)
        var remainingWidth = max(0, proposedWidth - totalSpacing)
        var remainingFlexibleCount = order.filter { $0.flex > 0.001 }.count

        for entry in order {
            let child = children[entry.index]
            let offerW: Double
            if entry.flex <= 0.001 {
                offerW = remainingWidth
            } else {
                let denom = max(1, remainingFlexibleCount)
                offerW = remainingWidth / Double(denom)
                remainingFlexibleCount -= 1
            }
            let sz = measure(child, proposed: ProposedViewSize(width: max(0, offerW), height: proposed.height), axisHint: .horizontal)
            sizes[entry.index] = sz
            remainingWidth = max(0, remainingWidth - sz.width)
        }

        return sizes
    }

    private func measureHStack(children: [RenderNode], spacing: Double, proposed: ProposedViewSize) -> PikiSize {
        if children.isEmpty { return .zero }
        let sizes = computeHStackChildSizes(children: children, spacing: spacing, proposed: proposed)
        let sumW = sizes.reduce(0.0) { $0 + $1.width } + Double(max(0, children.count - 1)) * spacing
        let maxH = sizes.map(\.height).max() ?? 0
        return PikiSize(width: sumW, height: maxH)
    }

    private func layoutHStack(
        children: [RenderNode],
        alignment: PikiVerticalAlignment,
        spacing: Double,
        in rect: PikiRect
    ) {
        if children.isEmpty { return }
        let sizes = computeHStackChildSizes(
            children: children,
            spacing: spacing,
            proposed: ProposedViewSize(width: rect.width, height: rect.height)
        )
        let totalW = sizes.reduce(0.0) { $0 + $1.width } + Double(max(0, children.count - 1)) * spacing
        var x = rect.minX + (rect.width - totalW) / 2

        for (i, child) in children.enumerated() {
            let sz = sizes[i]
            let y: Double
            switch alignment {
            case .top:
                y = rect.minY
            case .center:
                y = rect.minY + (rect.height - sz.height) / 2
            case .bottom:
                y = rect.maxY - sz.height
            }
            layout(child, in: PikiRect(x: x, y: y, width: sz.width, height: sz.height))
            x += sz.width + spacing
        }
    }

    // MARK: - Helpers

    private func measureSingleOrVStack(_ children: [RenderNode], proposed: ProposedViewSize) -> PikiSize {
        if children.isEmpty { return .zero }
        if children.count == 1 {
            return measure(children[0], proposed: proposed)
        }
        return measureVStack(children: children, spacing: Self.defaultStackSpacing, proposed: proposed)
    }

    private func layoutSingleOrVStack(_ children: [RenderNode], in rect: PikiRect) {
        if children.isEmpty { return }
        if children.count == 1 {
            layout(children[0], in: rect)
        } else {
            layoutVStack(children: children, alignment: .center, spacing: Self.defaultStackSpacing, in: rect)
        }
    }

    private func computeFrameProposal(
        proposed: Double?,
        fixed: Double?,
        min minVal: Double?,
        ideal: Double?,
        max maxVal: Double?
    ) -> Double? {
        if let fixed { return fixed }
        var val = proposed ?? ideal
        if let v = val {
            if let minVal { val = max(minVal, v) }
            if let maxVal, maxVal.isFinite { val = min(maxVal, val ?? v) }
        }
        return val
    }

    private func computeFrameResult(
        proposed: Double?,
        child: Double,
        fixed: Double?,
        min minVal: Double?,
        ideal: Double?,
        max maxVal: Double?
    ) -> Double {
        if let fixed { return fixed }
        var result = child
        if let maxVal, maxVal == .infinity, let p = proposed, p.isFinite {
            result = max(result, p)
        } else if let ideal, proposed == nil {
            result = ideal
        }
        if let minVal {
            result = max(result, minVal)
        }
        if let maxVal, maxVal.isFinite {
            result = min(result, maxVal)
        }
        return result
    }

    public func alignedRect(size: PikiSize, in container: PikiRect, alignment: PikiAlignment) -> PikiRect {
        let x: Double
        switch alignment.horizontal {
        case .leading:
            x = container.minX
        case .center:
            x = container.minX + (container.width - size.width) / 2
        case .trailing:
            x = container.maxX - size.width
        }

        let y: Double
        switch alignment.vertical {
        case .top:
            y = container.minY
        case .center:
            y = container.minY + (container.height - size.height) / 2
        case .bottom:
            y = container.maxY - size.height
        }

        return PikiRect(x: x, y: y, width: size.width, height: size.height)
    }

    private static func wrapsTabView(_ nodes: [RenderNode]) -> Bool {
        for node in nodes {
            switch node.kind {
            case .tabView:
                return true
            case .group, .background, .overlay, .safeAreaInset, .frame, .padding:
                if wrapsTabView(node.children) { return true }
            default:
                continue
            }
        }
        return false
    }

    private func scaleSubtreeFrames(_ node: RenderNode, originX: Double, originY: Double, scale: Double) {
        let f = node.frame
        node.frame = PikiRect(
            x: originX + (f.x - originX) * scale,
            y: originY + (f.y - originY) * scale,
            width: f.width * scale,
            height: f.height * scale
        )
        if let cr = node.cornerRadius {
            node.cornerRadius = cr * scale
        }
        if case .text(let value, let font, let color, let alignment, let lineLimit) = node.kind {
            var scaledFont = font
            scaledFont.size = font.size * scale
            node.kind = .text(content: value, font: scaledFont, color: color, alignment: alignment, lineLimit: lineLimit)
        }
        switch node.kind {
        case .background(_, let bg):
            scaleSubtreeFrames(bg, originX: originX, originY: originY, scale: scale)
        case .overlay(_, let ov):
            scaleSubtreeFrames(ov, originX: originX, originY: originY, scale: scale)
        case .safeAreaInset(_, _, _, let inset):
            scaleSubtreeFrames(inset, originX: originX, originY: originY, scale: scale)
        default:
            break
        }
        for child in node.children {
            scaleSubtreeFrames(child, originX: originX, originY: originY, scale: scale)
        }
        for t in node.toolbarLeading {
            scaleSubtreeFrames(t, originX: originX, originY: originY, scale: scale)
        }
        for t in node.toolbarTrailing {
            scaleSubtreeFrames(t, originX: originX, originY: originY, scale: scale)
        }
    }

    public func buttonPadding(for style: PikiButtonStyleKind) -> PikiEdgeInsets {
        switch style {
        case .plain:
            return PikiEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0)
        case .borderless:
            return PikiEdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6)
        case .automatic:
            return PikiEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
        case .bordered:
            return PikiEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        case .borderedProminent:
            return PikiEdgeInsets(top: 9, leading: 16, bottom: 9, trailing: 16)
        }
    }
}
