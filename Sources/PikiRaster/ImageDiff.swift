import CPikiRaster
import Foundation
import PikiProtocol

public enum ImageDiffError: Error, LocalizedError, Sendable {
    case invalidReferenceImage
    case invalidActualImage
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .invalidReferenceImage: return "Failed to decode reference PNG/JPEG image."
        case .invalidActualImage: return "Failed to decode actual PNG/JPEG image."
        case .encodingFailed: return "Failed to encode diff PNG image."
        }
    }
}

public struct ImageDiffRegion: Codable, Sendable, Equatable {
    public let name: String
    public let similarityPercent: Double
    public let changedPixelPercent: Double
    public let meanAbsoluteError: Double

    public init(name: String, similarityPercent: Double, changedPixelPercent: Double, meanAbsoluteError: Double) {
        self.name = name
        self.similarityPercent = similarityPercent
        self.changedPixelPercent = changedPixelPercent
        self.meanAbsoluteError = meanAbsoluteError
    }
}

public struct ImageDiffMetrics: Codable, Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let referenceOriginalWidth: Int
    public let referenceOriginalHeight: Int
    public let actualOriginalWidth: Int
    public let actualOriginalHeight: Int
    public let similarityPercent: Double
    public let meanAbsoluteError: Double
    public let changedPixelPercent: Double
    public let regions: [ImageDiffRegion]

    public init(
        width: Int,
        height: Int,
        referenceOriginalWidth: Int,
        referenceOriginalHeight: Int,
        actualOriginalWidth: Int,
        actualOriginalHeight: Int,
        similarityPercent: Double,
        meanAbsoluteError: Double,
        changedPixelPercent: Double,
        regions: [ImageDiffRegion]
    ) {
        self.width = width
        self.height = height
        self.referenceOriginalWidth = referenceOriginalWidth
        self.referenceOriginalHeight = referenceOriginalHeight
        self.actualOriginalWidth = actualOriginalWidth
        self.actualOriginalHeight = actualOriginalHeight
        self.similarityPercent = similarityPercent
        self.meanAbsoluteError = meanAbsoluteError
        self.changedPixelPercent = changedPixelPercent
        self.regions = regions
    }
}

public struct ImageDiffResult: Sendable {
    public let metrics: ImageDiffMetrics
    public let diffPNG: Data
    public let sideBySidePNG: Data

    public init(metrics: ImageDiffMetrics, diffPNG: Data, sideBySidePNG: Data) {
        self.metrics = metrics
        self.diffPNG = diffPNG
        self.sideBySidePNG = sideBySidePNG
    }
}

/// Pure-Swift + CPikiRaster image comparison engine for iOS Simulator vs Piki visual diffing.
public enum ImageDiffEngine {
    public static func compare(
        referencePNG: Data,
        actualPNG: Data,
        pixelThreshold: Int = 10,
        referenceLabel: String = "iOS Simulator",
        actualLabel: String = "Piki"
    ) throws -> ImageDiffResult {
        guard let refRaw = decodeRGBA(referencePNG) else {
            throw ImageDiffError.invalidReferenceImage
        }
        guard let actRaw = decodeRGBA(actualPNG) else {
            throw ImageDiffError.invalidActualImage
        }

        // Normalize both images to the smaller width (preserving exact pixel alignment across @2x vs @3x)
        let targetW: Int
        let targetH: Int
        if refRaw.width == actRaw.width && refRaw.height == actRaw.height {
            targetW = actRaw.width
            targetH = actRaw.height
        } else if actRaw.width <= refRaw.width {
            targetW = actRaw.width
            targetH = actRaw.height
        } else {
            targetW = refRaw.width
            targetH = refRaw.height
        }

        let refPixels = (refRaw.width == targetW && refRaw.height == targetH)
            ? refRaw.pixels
            : resizeBilinear(refRaw.pixels, srcW: refRaw.width, srcH: refRaw.height, dstW: targetW, dstH: targetH)
        let actPixels = (actRaw.width == targetW && actRaw.height == targetH)
            ? actRaw.pixels
            : resizeBilinear(actRaw.pixels, srcW: actRaw.width, srcH: actRaw.height, dstW: targetW, dstH: targetH)

        let totalPixels = max(1, targetW * targetH)
        var diffPixels = [UInt8](repeating: 255, count: targetW * targetH * 4)

        var totalAbsError: Double = 0
        var changedCount = 0

        let topEnd = Int(Double(targetH) * 0.22)
        let botStart = Int(Double(targetH) * 0.78)

        var bandErr = [0.0, 0.0, 0.0]
        var bandChanged = [0, 0, 0]
        var bandTotal = [0, 0, 0]

        for y in 0..<targetH {
            let bandIdx: Int
            if y < topEnd {
                bandIdx = 0
            } else if y < botStart {
                bandIdx = 1
            } else {
                bandIdx = 2
            }

            let rowOffset = y * targetW * 4
            for x in 0..<targetW {
                let idx = rowOffset + x * 4
                let r1 = Int(refPixels[idx])
                let g1 = Int(refPixels[idx + 1])
                let b1 = Int(refPixels[idx + 2])

                let r2 = Int(actPixels[idx])
                let g2 = Int(actPixels[idx + 1])
                let b2 = Int(actPixels[idx + 2])

                let dr = abs(r1 - r2)
                let dg = abs(g1 - g2)
                let db = abs(b1 - b2)
                let meanDelta = Double(dr + dg + db) / 3.0
                let maxDelta = max(dr, max(dg, db))

                totalAbsError += meanDelta
                bandErr[bandIdx] += meanDelta
                bandTotal[bandIdx] += 1

                // Dimmed grayscale backdrop from reference
                let lum = UInt8(min(255, Int((0.299 * Double(r1) + 0.587 * Double(g1) + 0.114 * Double(b1)) * 0.32)))

                if maxDelta > pixelThreshold {
                    changedCount += 1
                    bandChanged[bandIdx] += 1
                    // Intensity scales smoothly from soft amber/coral to hot magenta-red
                    let intensity = min(1.0, Double(maxDelta) / 140.0)
                    let hr = 255.0
                    let hg = 96.0 * (1.0 - intensity) + 45.0 * intensity
                    let hb = 54.0 * (1.0 - intensity) + 85.0 * intensity
                    let blend = 0.45 + 0.55 * intensity
                    diffPixels[idx] = UInt8(min(255, Int(Double(lum) * (1.0 - blend) + hr * blend)))
                    diffPixels[idx + 1] = UInt8(min(255, Int(Double(lum) * (1.0 - blend) + hg * blend)))
                    diffPixels[idx + 2] = UInt8(min(255, Int(Double(lum) * (1.0 - blend) + hb * blend)))
                    diffPixels[idx + 3] = 255
                } else {
                    diffPixels[idx] = lum
                    diffPixels[idx + 1] = lum
                    diffPixels[idx + 2] = lum
                    diffPixels[idx + 3] = 255
                }
            }
        }

        let mae = totalAbsError / Double(totalPixels)
        let similarity = max(0.0, min(100.0, (1.0 - mae / 255.0) * 100.0))
        let changedPct = (Double(changedCount) / Double(totalPixels)) * 100.0

        let bandNames = ["top", "middle", "bottom"]
        var regions: [ImageDiffRegion] = []
        for i in 0..<3 {
            let denom = Double(max(1, bandTotal[i]))
            let bMae = bandErr[i] / denom
            let bSim = max(0.0, min(100.0, (1.0 - bMae / 255.0) * 100.0))
            let bChg = (Double(bandChanged[i]) / denom) * 100.0
            regions.append(ImageDiffRegion(
                name: bandNames[i],
                similarityPercent: round2(bSim),
                changedPixelPercent: round2(bChg),
                meanAbsoluteError: round2(bMae)
            ))
        }

        let metrics = ImageDiffMetrics(
            width: targetW,
            height: targetH,
            referenceOriginalWidth: refRaw.width,
            referenceOriginalHeight: refRaw.height,
            actualOriginalWidth: actRaw.width,
            actualOriginalHeight: actRaw.height,
            similarityPercent: round2(similarity),
            meanAbsoluteError: round2(mae),
            changedPixelPercent: round2(changedPct),
            regions: regions
        )

        guard let diffPNG = encodePNG(diffPixels, width: targetW, height: targetH) else {
            throw ImageDiffError.encodingFailed
        }

        let compositePNG = try buildSideBySideComposite(
            refPixels: refPixels,
            actPixels: actPixels,
            diffPixels: diffPixels,
            panelW: targetW,
            panelH: targetH,
            referenceLabel: referenceLabel,
            actualLabel: actualLabel,
            metrics: metrics
        )

        return ImageDiffResult(metrics: metrics, diffPNG: diffPNG, sideBySidePNG: compositePNG)
    }

    // MARK: - Side-by-Side 3-Up Composite

    private static func buildSideBySideComposite(
        refPixels: [UInt8],
        actPixels: [UInt8],
        diffPixels: [UInt8],
        panelW: Int,
        panelH: Int,
        referenceLabel: String,
        actualLabel: String,
        metrics: ImageDiffMetrics
    ) throws -> Data {
        // Keep composite crisp and reasonably sized (cap panel width at 600px)
        let drawW = min(panelW, 600)
        let drawH = max(1, Int((Double(panelH) * Double(drawW) / Double(max(1, panelW))).rounded()))

        let pRef = (drawW == panelW && drawH == panelH) ? refPixels : resizeBilinear(refPixels, srcW: panelW, srcH: panelH, dstW: drawW, dstH: drawH)
        let pAct = (drawW == panelW && drawH == panelH) ? actPixels : resizeBilinear(actPixels, srcW: panelW, srcH: panelH, dstW: drawW, dstH: drawH)
        let pDiff = (drawW == panelW && drawH == panelH) ? diffPixels : resizeBilinear(diffPixels, srcW: panelW, srcH: panelH, dstW: drawW, dstH: drawH)

        let pad = 28
        let gap = 20
        let headerH = 64
        let border = 2
        let totalW = pad * 2 + drawW * 3 + gap * 2 + border * 6
        let totalH = pad + headerH + drawH + border * 2 + pad

        // Render clean dark header + panel frames via PikiRasterizer so text uses real TrueType fonts!
        let diffTitle = String(format: "Diff  (%.1f%% match · %.1f%% Δ)", metrics.similarityPercent, metrics.changedPixelPercent)
        var cmds: [DrawCommand] = [
            .fillRect(rect: PikiRect(x: 0, y: 0, width: Double(totalW), height: Double(totalH)), color: PikiColor(r: 0.055, g: 0.058, b: 0.070, a: 1), cornerRadius: 0),
        ]

        let titles = [referenceLabel, actualLabel, diffTitle]
        let panelXs = [
            pad,
            pad + (drawW + border * 2) + gap,
            pad + (drawW + border * 2) * 2 + gap * 2,
        ]
        for (i, title) in titles.enumerated() {
            let px = Double(panelXs[i])
            cmds.append(.text(
                rect: PikiRect(x: px, y: Double(pad + 8), width: Double(drawW + border * 2), height: 32),
                text: title,
                fontFamily: nil,
                fontSize: 20,
                weight: .semibold,
                italic: false,
                color: i == 2 ? PikiColor(r: 1.0, g: 0.42, b: 0.32, a: 1) : PikiColor(r: 0.94, g: 0.95, b: 0.97, a: 1),
                alignment: .center,
                lineLimit: 1
            ))
            cmds.append(.strokeRect(
                rect: PikiRect(x: px, y: Double(pad + headerH), width: Double(drawW + border * 2), height: Double(drawH + border * 2)),
                color: PikiColor(r: 0.24, g: 0.26, b: 0.30, a: 1),
                lineWidth: Double(border),
                cornerRadius: 4
            ))
        }

        let dl = DisplayList(
            width: Double(totalW),
            height: Double(totalH),
            scale: 1.0,
            colorScheme: .dark,
            revision: 1,
            commands: cmds
        )
        var (canvas, cw, ch) = PikiRasterizer().renderRGBA(displayList: dl, scaleOverride: 1.0)
        guard cw == totalW && ch == totalH else {
            throw ImageDiffError.encodingFailed
        }

        let panels = [pRef, pAct, pDiff]
        let topY = pad + headerH + border
        for (i, panel) in panels.enumerated() {
            let dstX = panelXs[i] + border
            blit(src: panel, srcW: drawW, srcH: drawH, dst: &canvas, dstW: totalW, dstH: totalH, x: dstX, y: topY)
        }

        guard let encoded = encodePNG(canvas, width: totalW, height: totalH) else {
            throw ImageDiffError.encodingFailed
        }
        return encoded
    }

    // MARK: - Pixel Helpers

    private static func decodeRGBA(_ data: Data) -> (pixels: [UInt8], width: Int, height: Int)? {
        guard !data.isEmpty else { return nil }
        var w: Int32 = 0
        var h: Int32 = 0
        let decoded: UnsafeMutablePointer<UInt8>? = data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            return piki_decode_image_rgba(base, Int32(data.count), &w, &h)
        }
        guard let ptr = decoded, w > 0, h > 0 else {
            if let ptr = decoded { piki_free(ptr) }
            return nil
        }
        defer { piki_free(ptr) }
        let count = Int(w) * Int(h) * 4
        let pixels = Array(UnsafeBufferPointer(start: ptr, count: count))
        return (pixels, Int(w), Int(h))
    }

    private static func encodePNG(_ pixels: [UInt8], width: Int, height: Int) -> Data? {
        var outLen: Int32 = 0
        let encoded: UnsafeMutablePointer<UInt8>? = pixels.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return nil }
            return piki_encode_png_rgba(base, Int32(width), Int32(height), Int32(width * 4), &outLen)
        }
        guard let ptr = encoded, outLen > 0 else {
            if let ptr = encoded { piki_free(ptr) }
            return nil
        }
        defer { piki_free(ptr) }
        return Data(bytes: ptr, count: Int(outLen))
    }

    private static func resizeBilinear(_ src: [UInt8], srcW: Int, srcH: Int, dstW: Int, dstH: Int) -> [UInt8] {
        var dst = [UInt8](repeating: 0, count: dstW * dstH * 4)
        let scaleX = Double(srcW) / Double(max(1, dstW))
        let scaleY = Double(srcH) / Double(max(1, dstH))

        for y in 0..<dstH {
            let fy = (Double(y) + 0.5) * scaleY - 0.5
            let y0 = max(0, min(srcH - 1, Int(floor(fy))))
            let y1 = max(0, min(srcH - 1, y0 + 1))
            let wy = max(0.0, min(1.0, fy - Double(y0)))

            for x in 0..<dstW {
                let fx = (Double(x) + 0.5) * scaleX - 0.5
                let x0 = max(0, min(srcW - 1, Int(floor(fx))))
                let x1 = max(0, min(srcW - 1, x0 + 1))
                let wx = max(0.0, min(1.0, fx - Double(x0)))

                let i00 = (y0 * srcW + x0) * 4
                let i10 = (y0 * srcW + x1) * 4
                let i01 = (y1 * srcW + x0) * 4
                let i11 = (y1 * srcW + x1) * 4
                let o = (y * dstW + x) * 4

                let w00 = (1.0 - wx) * (1.0 - wy)
                let w10 = wx * (1.0 - wy)
                let w01 = (1.0 - wx) * wy
                let w11 = wx * wy

                for c in 0..<4 {
                    let v = Double(src[i00 + c]) * w00
                        + Double(src[i10 + c]) * w10
                        + Double(src[i01 + c]) * w01
                        + Double(src[i11 + c]) * w11
                    dst[o + c] = UInt8(max(0, min(255, Int(v.rounded()))))
                }
            }
        }
        return dst
    }

    private static func blit(src: [UInt8], srcW: Int, srcH: Int, dst: inout [UInt8], dstW: Int, dstH: Int, x: Int, y: Int) {
        for row in 0..<srcH {
            let dy = y + row
            guard dy >= 0 && dy < dstH else { continue }
            let copyW = min(srcW, dstW - x)
            guard copyW > 0 else { continue }
            let srcStart = row * srcW * 4
            let dstStart = (dy * dstW + x) * 4
            dst.replaceSubrange(dstStart..<(dstStart + copyW * 4), with: src[srcStart..<(srcStart + copyW * 4)])
        }
    }

    private static func round2(_ v: Double) -> Double {
        (v * 100.0).rounded() / 100.0
    }
}
