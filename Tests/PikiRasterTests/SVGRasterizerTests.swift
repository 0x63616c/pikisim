import Foundation
import PikiProtocol
import PikiRaster
import XCTest

final class SVGRasterizerTests: XCTestCase {
    private func pixel(
        in pixels: [UInt8],
        width: Int,
        x: Int,
        y: Int
    ) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let idx = (y * width + x) * 4
        return (pixels[idx], pixels[idx + 1], pixels[idx + 2], pixels[idx + 3])
    }

    func testNonZeroOriginViewBoxCubicBeziersEvenOddAndTint() throws {
        // Multi-path SVG with non-zero viewBox origin (matching real Figma/Affinity exports),
        // cubic Beziers, and evenodd fill-rule cutout in the center.
        let svg = """
        <?xml version="1.0" encoding="UTF-8"?>
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="5876.17 1558.54 143.65 94.80" width="143.65" height="94.80">
          <!-- Outer rounded shield with cubic Beziers + inner square hole using evenodd -->
          <path fill="#0E0E0E" fill-rule="evenodd" d="
            M 5886.17 1568.54
            H 6009.82
            C 6014.82 1568.54 6014.82 1573.54 6014.82 1578.54
            V 1633.34
            C 6014.82 1638.34 6014.82 1643.34 6009.82 1643.34
            H 5886.17
            C 5881.17 1643.34 5881.17 1638.34 5881.17 1633.34
            V 1578.54
            C 5881.17 1573.54 5881.17 1568.54 5886.17 1568.54
            Z
            M 5928.00 1590.94
            H 5968.00
            V 1620.94
            H 5928.00
            Z
          "/>
        </svg>
        """

        let svgData = Data(svg.utf8)
        XCTAssertTrue(SVGRasterizer.isSVGData(svgData))

        let doc = try XCTUnwrap(SVGRasterizer.parse(svgData))
        XCTAssertEqual(doc.viewBox.x, 5876.17, accuracy: 0.001)
        XCTAssertEqual(doc.viewBox.y, 1558.54, accuracy: 0.001)
        XCTAssertEqual(doc.viewBox.width, 143.65, accuracy: 0.001)
        XCTAssertEqual(doc.viewBox.height, 94.80, accuracy: 0.001)
        XCTAssertTrue(doc.isMonochrome)

        let w = 288
        let h = 190
        let raw = try XCTUnwrap(SVGRasterizer.renderRGBA(svgData: svgData, width: w, height: h))
        XCTAssertEqual(raw.count, w * h * 4)

        // Outer margin corner (2, 2) should remain transparent
        let corner = pixel(in: raw, width: w, x: 2, y: 2)
        XCTAssertEqual(corner.a, 0)

        // Left body of shield (~x=40, y=95) should be opaque #0E0E0E (14, 14, 14)
        let body = pixel(in: raw, width: w, x: 40, y: 95)
        XCTAssertEqual(body.a, 255)
        XCTAssertEqual(body.r, 14)
        XCTAssertEqual(body.g, 14)
        XCTAssertEqual(body.b, 14)

        // Center of evenodd cutout (~x=144, y=95) should be transparent!
        let hole = pixel(in: raw, width: w, x: 144, y: 95)
        XCTAssertEqual(hole.a, 0, "evenodd inner subpath should punch a transparent hole")

        // Now render with a bright orange tint color
        let tint = PikiColor(r: 1.0, g: 0.5, b: 0.0, a: 1.0)
        let tinted = try XCTUnwrap(
            SVGRasterizer.renderRGBA(svgData: svgData, width: w, height: h, tintColor: tint)
        )
        let tintedBody = pixel(in: tinted, width: w, x: 40, y: 95)
        XCTAssertEqual(tintedBody.a, 255)
        XCTAssertEqual(tintedBody.r, 255)
        XCTAssertTrue((126...129).contains(tintedBody.g))
        XCTAssertEqual(tintedBody.b, 0)

        // Hole stays transparent even when tinted
        let tintedHole = pixel(in: tinted, width: w, x: 144, y: 95)
        XCTAssertEqual(tintedHole.a, 0)
    }

    func testBasicShapesStrokeCurvesAndTransforms() throws {
        let svg = """
        <svg viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg">
          <defs>
            <rect x="0" y="0" width="100" height="100" fill="#FF0000"/>
          </defs>
          <!-- Filled green circle at top-left (25, 25) r=15 -->
          <circle cx="25" cy="25" r="15" fill="#00FF00"/>
          <!-- Filled blue rounded rect at top-right -->
          <rect x="60" y="10" width="30" height="30" rx="5" fill="#0000FF"/>
          <!-- Stroked horizontal line at bottom (fill=none) -->
          <line x1="10" y1="80" x2="90" y2="80" fill="none" stroke="#FF00FF" stroke-width="6" stroke-linecap="round"/>
          <!-- Transformed group with polygon -->
          <g transform="translate(20, 50)" fill="#FFFF00">
            <polygon points="0,0 20,0 10,18"/>
          </g>
        </svg>
        """

        let data = Data(svg.utf8)
        let doc = try XCTUnwrap(SVGRasterizer.parse(data))
        XCTAssertFalse(doc.isMonochrome)
        XCTAssertEqual(doc.shapeCount, 4, "<defs> rect must be skipped")

        let rgba = try XCTUnwrap(SVGRasterizer.renderRGBA(svgData: data, width: 100, height: 100))

        // Background at (5, 5) must NOT be red (verifying <defs> was skipped)
        let bg = pixel(in: rgba, width: 100, x: 5, y: 5)
        XCTAssertEqual(bg.a, 0)

        // Green circle center (25, 25)
        let circle = pixel(in: rgba, width: 100, x: 25, y: 25)
        XCTAssertEqual(circle.r, 0)
        XCTAssertEqual(circle.g, 255)
        XCTAssertEqual(circle.b, 0)
        XCTAssertEqual(circle.a, 255)

        // Blue rect center (75, 25)
        let rectPx = pixel(in: rgba, width: 100, x: 75, y: 25)
        XCTAssertEqual(rectPx.r, 0)
        XCTAssertEqual(rectPx.g, 0)
        XCTAssertEqual(rectPx.b, 255)
        XCTAssertEqual(rectPx.a, 255)

        // Yellow translated triangle at (30, 55)
        let tri = pixel(in: rgba, width: 100, x: 30, y: 55)
        XCTAssertEqual(tri.r, 255)
        XCTAssertEqual(tri.g, 255)
        XCTAssertEqual(tri.b, 0)
        XCTAssertEqual(tri.a, 255)

        // Magenta stroked line at (50, 80)
        let stroke = pixel(in: rgba, width: 100, x: 50, y: 80)
        XCTAssertEqual(stroke.r, 255)
        XCTAssertEqual(stroke.g, 0)
        XCTAssertEqual(stroke.b, 255)
        XCTAssertEqual(stroke.a, 255)
    }

    func testImagesetSVGAssetsInPikiRasterizerMonochromeTintAndMultiColorPreserve() throws {
        let fm = FileManager.default
        let tmpRoot = fm.temporaryDirectory.appendingPathComponent("piki-svg-test-\(UUID().uuidString)")
        let xcassets = tmpRoot.appendingPathComponent("Assets.xcassets")
        let iconSet = xcassets.appendingPathComponent("TabVault.imageset")
        let logoSet = xcassets.appendingPathComponent("Logo.imageset")

        try fm.createDirectory(at: iconSet, withIntermediateDirectories: true)
        try fm.createDirectory(at: logoSet, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmpRoot) }

        // 1. Monochrome template icon (TabVault.svg) with fill="#000000"
        let tabVaultSVG = """
        <svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">
          <path fill="#000000" d="M3 4 H21 V20 H3 Z"/>
        </svg>
        """
        let tabVaultContents = """
        {
          "images": [{ "filename": "TabVault.svg", "idiom": "universal" }],
          "info": { "author": "xcode", "version": 1 },
          "properties": {
            "preserves-vector-representation": true,
            "template-rendering-intent": "template"
          }
        }
        """
        try tabVaultSVG.write(to: iconSet.appendingPathComponent("TabVault.svg"), atomically: true, encoding: .utf8)
        try tabVaultContents.write(to: iconSet.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

        // 2. Multi-color logo (Logo.svg) with both #0E0E0E and #EDE7DE paths (no template intent)
        let logoSVG = """
        <svg viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg">
          <rect x="0" y="0" width="50" height="100" fill="#0E0E0E"/>
          <rect x="50" y="0" width="50" height="100" fill="#EDE7DE"/>
        </svg>
        """
        let logoContents = """
        {
          "images": [{ "filename": "Logo.svg", "idiom": "universal" }],
          "info": { "author": "xcode", "version": 1 },
          "properties": { "preserves-vector-representation": true }
        }
        """
        try logoSVG.write(to: logoSet.appendingPathComponent("Logo.svg"), atomically: true, encoding: .utf8)
        try logoContents.write(to: logoSet.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

        let dl = DisplayList(
            width: 200,
            height: 100,
            scale: 2.0,
            colorScheme: .light,
            revision: 1,
            commands: [
                // Render monochrome TabVault icon with blue tint at (10, 20, 40, 40)
                .image(
                    rect: PikiRect(x: 10, y: 20, width: 40, height: 40),
                    assetName: "TabVault",
                    base64PNG: nil,
                    contentMode: "aspectFit",
                    tintColor: PikiColor(r: 0.0, g: 0.4, b: 1.0, a: 1.0)
                ),
                // Render multi-color Logo at (80, 20, 60, 60) even with a tintColor set -> keeps original colors
                .image(
                    rect: PikiRect(x: 80, y: 20, width: 60, height: 60),
                    assetName: "Logo",
                    base64PNG: nil,
                    contentMode: "aspectFit",
                    tintColor: PikiColor(r: 1.0, g: 0.0, b: 0.0, a: 1.0)
                ),
            ]
        )

        let rasterizer = PikiRasterizer(resourceDirs: [tmpRoot.path])
        let rendered = rasterizer.renderRGBA(displayList: dl)
        XCTAssertEqual(rendered.width, 400)
        XCTAssertEqual(rendered.height, 200)

        // Background at (2, 2) stays white
        let bg = pixel(in: rendered.pixels, width: rendered.width, x: 2, y: 2)
        XCTAssertEqual(bg.r, 255)
        XCTAssertEqual(bg.g, 255)
        XCTAssertEqual(bg.b, 255)

        // Center of TabVault icon: pt (30, 40) -> px (60, 80) must be tinted blue (0, 102, 255)
        let iconCenter = pixel(in: rendered.pixels, width: rendered.width, x: 60, y: 80)
        XCTAssertEqual(iconCenter.r, 0)
        XCTAssertTrue((98...106).contains(iconCenter.g))
        XCTAssertEqual(iconCenter.b, 255)

        // Left half of multi-color Logo: pt (95, 50) -> px (190, 100) keeps #0E0E0E (14, 14, 14)
        let logoLeft = pixel(in: rendered.pixels, width: rendered.width, x: 190, y: 100)
        XCTAssertEqual(logoLeft.r, 14)
        XCTAssertEqual(logoLeft.g, 14)
        XCTAssertEqual(logoLeft.b, 14)

        // Right half of multi-color Logo: pt (125, 50) -> px (250, 100) keeps #EDE7DE (237, 231, 222)
        let logoRight = pixel(in: rendered.pixels, width: rendered.width, x: 250, y: 100)
        XCTAssertEqual(logoRight.r, 237)
        XCTAssertEqual(logoRight.g, 231)
        XCTAssertEqual(logoRight.b, 222)
    }

    func testSVGClipAndOpacityInPikiRasterizer() throws {
        let svg = """
        <svg viewBox="0 0 20 20" xmlns="http://www.w3.org/2000/svg">
          <rect x="0" y="0" width="20" height="20" fill="#FF0000"/>
        </svg>
        """
        let b64 = Data(svg.utf8).base64EncodedString()

        let dl = DisplayList(
            width: 60,
            height: 60,
            scale: 1.0,
            colorScheme: .light,
            revision: 1,
            commands: [
                .pushClip(rect: PikiRect(x: 10, y: 10, width: 20, height: 20), cornerRadius: 0),
                .pushOpacity(0.5),
                .image(
                    rect: PikiRect(x: 0, y: 0, width: 60, height: 60),
                    assetName: nil,
                    base64PNG: b64,
                    contentMode: "stretch",
                    tintColor: nil
                ),
                .popOpacity,
                .popClip,
            ]
        )

        let rasterizer = PikiRasterizer()
        let rendered = rasterizer.renderRGBA(displayList: dl)

        // Outside clip at (5, 5) remains white
        let outside = pixel(in: rendered.pixels, width: 60, x: 5, y: 5)
        XCTAssertEqual(outside.r, 255)
        XCTAssertEqual(outside.g, 255)
        XCTAssertEqual(outside.b, 255)

        // Inside clip at (20, 20) is 50% red blended over white -> (255, ~128, ~128)
        let inside = pixel(in: rendered.pixels, width: 60, x: 20, y: 20)
        XCTAssertEqual(inside.r, 255)
        XCTAssertTrue((120...136).contains(inside.g))
        XCTAssertTrue((120...136).contains(inside.b))
    }

    func testSmoothCurvesArcsAndCompactPathGrammar() throws {
        // Tests implicit separators (10-20, .5.5), relative commands, S/s, Q/q, T/t, A/a with compact flags
        let svg = """
        <svg viewBox="0 0 40 40" xmlns="http://www.w3.org/2000/svg">
          <path fill="#112233" d="M20 4a16 16 0 100 32 16 16 0 100-32z"/>
          <path fill="none" stroke="#FFFFFF" stroke-width="2" d="M10 20q5-10 10 0t10 0"/>
        </svg>
        """

        let rgba = try XCTUnwrap(SVGRasterizer.renderRGBA(svgData: Data(svg.utf8), width: 80, height: 80))

        // Inside the circle away from the white wave: (40, 20) -> #112233 (17, 34, 51)
        let inside = pixel(in: rgba, width: 80, x: 40, y: 20)
        XCTAssertEqual(inside.r, 17)
        XCTAssertEqual(inside.g, 34)
        XCTAssertEqual(inside.b, 51)
        XCTAssertEqual(inside.a, 255)

        // Outside circle at corner (2, 2) -> transparent
        let outside = pixel(in: rgba, width: 80, x: 2, y: 2)
        XCTAssertEqual(outside.a, 0)

        // White quadratic wave passes right through (40, 40)
        let wave = pixel(in: rgba, width: 80, x: 40, y: 40)
        XCTAssertGreaterThan(wave.r, 220)
        XCTAssertGreaterThan(wave.g, 220)
        XCTAssertGreaterThan(wave.b, 220)
    }

    func testStrokeOnlyClosedShapeFillNoneKeepsInteriorTransparent() throws {
        // Verifies fill="none" is properly parsed as SVGPaint.none (not inherited black)
        let svg = """
        <svg viewBox="0 0 40 40" xmlns="http://www.w3.org/2000/svg">
          <circle cx="20" cy="20" r="14" fill="none" stroke="#00CC66" stroke-width="4"/>
        </svg>
        """

        let rgba = try XCTUnwrap(SVGRasterizer.renderRGBA(svgData: Data(svg.utf8), width: 80, height: 80))

        // Center (40, 40) inside the ring must remain transparent!
        let center = pixel(in: rgba, width: 80, x: 40, y: 40)
        XCTAssertEqual(center.a, 0, "fill='none' circle must have a transparent interior")

        // Ring top edge at y = (20 - 14) * 2 = 12, x = 40 must be opaque green #00CC66 (0, 204, 102)
        let ringTop = pixel(in: rgba, width: 80, x: 40, y: 12)
        XCTAssertEqual(ringTop.a, 255)
        XCTAssertEqual(ringTop.r, 0)
        XCTAssertEqual(ringTop.g, 204)
        XCTAssertEqual(ringTop.b, 102)
    }
}
