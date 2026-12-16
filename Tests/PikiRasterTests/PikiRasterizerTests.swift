import Foundation
import PikiProtocol
import PikiRaster
import XCTest

final class PikiRasterizerTests: XCTestCase {
    private func pixel(
        in pixels: [UInt8],
        width: Int,
        x: Int,
        y: Int
    ) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
        let idx = (y * width + x) * 4
        return (pixels[idx], pixels[idx + 1], pixels[idx + 2], pixels[idx + 3])
    }

    func testRichDisplayListPNGSignatureDimensionsAndPixelAccuracy() {
        let dl = DisplayList(
            width: 240,
            height: 240,
            scale: 2.0,
            colorScheme: .light,
            revision: 1,
            commands: [
                // 1. Soft drop shadow behind card
                .shadow(
                    rect: PikiRect(x: 20, y: 20, width: 80, height: 60),
                    color: PikiColor(r: 0, g: 0, b: 0, a: 0.35),
                    radius: 6,
                    x: 0,
                    y: 4,
                    cornerRadius: 16
                ),

                // 2. Rounded red rectangle at (20, 20, 80, 60) with cornerRadius 20
                .fillRect(
                    rect: PikiRect(x: 20, y: 20, width: 80, height: 60),
                    color: PikiColor(r: 1.0, g: 0.0, b: 0.0, a: 1.0),
                    cornerRadius: 20
                ),

                // 3. Stroked blue rectangle at (120, 20, 80, 60)
                .strokeRect(
                    rect: PikiRect(x: 120, y: 20, width: 80, height: 60),
                    color: PikiColor(r: 0.0, g: 0.0, b: 1.0, a: 1.0),
                    lineWidth: 4,
                    cornerRadius: 8
                ),

                // 4. Linear gradient from pure green (left) to pure blue (right)
                .linearGradient(
                    rect: PikiRect(x: 20, y: 100, width: 100, height: 30),
                    colors: [
                        PikiColor(r: 0.0, g: 1.0, b: 0.0, a: 1.0),
                        PikiColor(r: 0.0, g: 0.0, b: 1.0, a: 1.0),
                    ],
                    startPoint: PikiPoint(x: 0, y: 0.5),
                    endPoint: PikiPoint(x: 1, y: 0.5),
                    cornerRadius: 0
                ),

                // 5. Clipped child: clip to (140, 100, 40, 30), draw wide black rect spanning 130...220
                .pushClip(rect: PikiRect(x: 140, y: 100, width: 40, height: 30), cornerRadius: 0),
                .fillRect(
                    rect: PikiRect(x: 130, y: 100, width: 90, height: 30),
                    color: PikiColor(r: 0.0, g: 0.0, b: 0.0, a: 1.0),
                    cornerRadius: 0
                ),
                .popClip,

                // 6. Opacity stack: 50% pure red over white background -> ~(255, 128, 128)
                .pushOpacity(0.5),
                .fillRect(
                    rect: PikiRect(x: 20, y: 145, width: 50, height: 25),
                    color: PikiColor(r: 1.0, g: 0.0, b: 0.0, a: 1.0),
                    cornerRadius: 0
                ),
                .popOpacity,

                // 7. Multi-line text rendered in dark ink on white background
                .text(
                    rect: PikiRect(x: 20, y: 185, width: 200, height: 48),
                    text: "Hello Piki\nRetina Rasterizer",
                    fontFamily: nil,
                    fontSize: 16,
                    weight: .bold,
                    italic: false,
                    color: PikiColor(r: 0.0, g: 0.0, b: 0.0, a: 1.0),
                    alignment: .leading,
                    lineLimit: 2
                ),
            ]
        )

        let rasterizer = PikiRasterizer()
        let pngResult = rasterizer.renderPNG(displayList: dl)

        // Exact pixel dimensions at 2x Retina scale
        XCTAssertEqual(pngResult.width, 480)
        XCTAssertEqual(pngResult.height, 480)
        XCTAssertGreaterThan(pngResult.data.count, 100)

        // Valid PNG magic bytes: 89 50 4E 47 0D 0A 1A 0A
        let expectedSig: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        XCTAssertEqual(Array(pngResult.data.prefix(8)), expectedSig)

        // Inspect RGBA canvas directly
        let rgba = rasterizer.renderRGBA(displayList: dl)
        XCTAssertEqual(rgba.width, 480)
        XCTAssertEqual(rgba.height, 480)
        XCTAssertEqual(rgba.pixels.count, 480 * 480 * 4)

        // Background corner (2, 2) -> white
        let bgPx = pixel(in: rgba.pixels, width: rgba.width, x: 2, y: 2)
        XCTAssertEqual(bgPx.r, 255)
        XCTAssertEqual(bgPx.g, 255)
        XCTAssertEqual(bgPx.b, 255)
        XCTAssertEqual(bgPx.a, 255)

        // Center of red fillRect: pt (60, 50) -> px (120, 100)
        let redCenter = pixel(in: rgba.pixels, width: rgba.width, x: 120, y: 100)
        XCTAssertEqual(redCenter.r, 255)
        XCTAssertEqual(redCenter.g, 0)
        XCTAssertEqual(redCenter.b, 0)

        // Outside rounded top-left corner of red rect: pt (21, 21) -> px (42, 42) should NOT be red
        let outsideCorner = pixel(in: rgba.pixels, width: rgba.width, x: 42, y: 42)
        XCTAssertGreaterThan(outsideCorner.g, 180, "Rounded corner exterior should remain near background")
        XCTAssertGreaterThan(outsideCorner.b, 180, "Rounded corner exterior should remain near background")

        // Stroked blue rect top border: pt (160, 20) -> px (320, 40) should be blue
        let strokeTop = pixel(in: rgba.pixels, width: rgba.width, x: 320, y: 40)
        XCTAssertEqual(strokeTop.r, 0)
        XCTAssertEqual(strokeTop.g, 0)
        XCTAssertEqual(strokeTop.b, 255)

        // Interior of stroked rect: pt (160, 50) -> px (320, 100) stays white
        let strokeInterior = pixel(in: rgba.pixels, width: rgba.width, x: 320, y: 100)
        XCTAssertEqual(strokeInterior.r, 255)
        XCTAssertEqual(strokeInterior.g, 255)
        XCTAssertEqual(strokeInterior.b, 255)

        // Gradient left edge (pt 22, 115 -> px 44, 230): green-dominant
        let gradLeft = pixel(in: rgba.pixels, width: rgba.width, x: 44, y: 230)
        XCTAssertGreaterThan(gradLeft.g, 230)
        XCTAssertLessThan(gradLeft.b, 30)

        // Gradient right edge (pt 118, 115 -> px 236, 230): blue-dominant
        let gradRight = pixel(in: rgba.pixels, width: rgba.width, x: 236, y: 230)
        XCTAssertLessThan(gradRight.g, 30)
        XCTAssertGreaterThan(gradRight.b, 230)

        // Clipped region: inside clip at pt (160, 115) -> px (320, 230) is black
        let insideClip = pixel(in: rgba.pixels, width: rgba.width, x: 320, y: 230)
        XCTAssertEqual(insideClip.r, 0)
        XCTAssertEqual(insideClip.g, 0)
        XCTAssertEqual(insideClip.b, 0)

        // Outside clip at pt (200, 115) -> px (400, 230) remains uncolored white
        let outsideClip = pixel(in: rgba.pixels, width: rgba.width, x: 400, y: 230)
        XCTAssertEqual(outsideClip.r, 255)
        XCTAssertEqual(outsideClip.g, 255)
        XCTAssertEqual(outsideClip.b, 255)

        // 50% opacity red over white at pt (45, 157) -> px (90, 314)
        let semiRed = pixel(in: rgba.pixels, width: rgba.width, x: 90, y: 314)
        XCTAssertEqual(semiRed.r, 255)
        XCTAssertTrue((120...136).contains(semiRed.g), "Expected ~128 green, got \(semiRed.g)")
        XCTAssertTrue((120...136).contains(semiRed.b), "Expected ~128 blue, got \(semiRed.b)")

        // Text region (pt 20..220, 185..233 -> px 40..440, 370..466) must contain dark ink pixels
        var inkPixelCount = 0
        for y in 370..<466 {
            for x in 40..<440 {
                let p = pixel(in: rgba.pixels, width: rgba.width, x: x, y: y)
                if p.r < 120 && p.g < 120 && p.b < 120 {
                    inkPixelCount += 1
                }
            }
        }
        XCTAssertGreaterThan(inkPixelCount, 80, "Expected crisp dark text ink pixels in text region")
    }

    func testImageDecodingAndTinting() {
        // Generate a tiny 8x8 white PNG using the rasterizer itself, then draw it with green tint!
        let srcDL = DisplayList(
            width: 8,
            height: 8,
            scale: 1.0,
            colorScheme: .light,
            revision: 1,
            commands: [
                .fillRect(
                    rect: PikiRect(x: 0, y: 0, width: 8, height: 8),
                    color: .white,
                    cornerRadius: 0
                ),
            ]
        )
        let rasterizer = PikiRasterizer()
        let tinyPNG = rasterizer.renderPNG(displayList: srcDL).data
        XCTAssertFalse(tinyPNG.isEmpty)

        let dstDL = DisplayList(
            width: 40,
            height: 40,
            scale: 1.0,
            colorScheme: .dark,
            revision: 1,
            commands: [
                .image(
                    rect: PikiRect(x: 10, y: 10, width: 20, height: 20),
                    assetName: nil,
                    base64PNG: tinyPNG.base64EncodedString(),
                    contentMode: "aspectFit",
                    tintColor: PikiColor(r: 0.0, g: 1.0, b: 0.0, a: 1.0)
                ),
            ]
        )

        let rendered = rasterizer.renderRGBA(displayList: dstDL)
        let center = pixel(in: rendered.pixels, width: rendered.width, x: 20, y: 20)
        XCTAssertEqual(center.r, 0)
        XCTAssertEqual(center.g, 255)
        XCTAssertEqual(center.b, 0)
    }

    func testMeasureTextWrappingAndLineGrowth() {
        let rasterizer = PikiRasterizer()
        let singleLine = rasterizer.measureText(
            "Hello world from Piki",
            fontFamily: nil,
            fontSize: 16,
            weight: .regular,
            maxWidth: nil
        )
        XCTAssertGreaterThan(singleLine.width, 80)
        XCTAssertGreaterThan(singleLine.height, 14)

        let wrapped = rasterizer.measureText(
            "Hello world from Piki simulator text wrapping engine",
            fontFamily: nil,
            fontSize: 16,
            weight: .regular,
            maxWidth: 90
        )
        XCTAssertLessThanOrEqual(wrapped.width, 100)
        XCTAssertGreaterThan(wrapped.height, singleLine.height * 2.0)
    }

    func testControlRequestJSONWireCompatibilityWithWebUI() throws {
        // Verify the exact JSON payloads produced by WebUIHTML decode cleanly into ControlRequest
        let samples: [(String, ControlRequest)] = [
            (#"{"tap":{"x":120.5,"y":340.0}}"#, .tap(ref: nil, x: 120.5, y: 340.0)),
            (#"{"tap":{"ref":"@e3"}}"#, .tap(ref: "@e3", x: nil, y: nil)),
            (#"{"type":{"text":"hello","clearFirst":false}}"#, .type(ref: nil, text: "hello", clearFirst: false)),
            (#"{"key":{"name":"Backspace"}}"#, .key(name: "Backspace")),
            (#"{"scroll":{"dx":0,"dy":-60}}"#, .scroll(ref: nil, dx: 0, dy: -60)),
            (#"{"back":{}}"#, .back),
            (#"{"device":{"_0":{"setAppearance":{"_0":"dark"}}}}"#, .device(.setAppearance(.dark))),
            (#"{"device":{"_0":{"setOffline":{"_0":true}}}}"#, .device(.setOffline(true))),
            (#"{"device":{"_0":{"setDevice":{"_0":"iphone-se"}}}}"#, .device(.setDevice("iphone-se"))),
        ]

        let decoder = JSONDecoder()
        for (json, expected) in samples {
            let decoded = try decoder.decode(ControlRequest.self, from: Data(json.utf8))
            XCTAssertEqual(decoded, expected, "Failed for payload: \(json)")
        }
    }

    func testRoundedClipDarkModeScaleOverrideAndTapIndicator() {
        let now = Date().timeIntervalSince1970
        let dl = DisplayList(
            width: 120,
            height: 120,
            scale: 2.0,
            colorScheme: .dark,
            revision: 2,
            commands: [
                .pushClip(rect: PikiRect(x: 10, y: 10, width: 100, height: 100), cornerRadius: 30),
                .fillRect(
                    rect: PikiRect(x: 0, y: 0, width: 120, height: 120),
                    color: PikiColor(r: 0.0, g: 1.0, b: 0.0, a: 1.0),
                    cornerRadius: 0
                ),
                .popClip,
            ],
            lastTap: TapIndicator(x: 60, y: 60, timestamp: now)
        )

        let rasterizer = PikiRasterizer()
        let rgba = rasterizer.renderRGBA(displayList: dl, scaleOverride: 1.0)
        XCTAssertEqual(rgba.width, 120)
        XCTAssertEqual(rgba.height, 120)

        // Outer corner (2, 2) -> dark mode system background (r≈18, g≈18, b≈20)
        let bg = pixel(in: rgba.pixels, width: rgba.width, x: 2, y: 2)
        XCTAssertLessThan(bg.r, 30)
        XCTAssertLessThan(bg.g, 30)
        XCTAssertLessThan(bg.b, 35)

        // Rounded clip corner exterior at (12, 12) stays dark background, not green!
        let clipCornerOutside = pixel(in: rgba.pixels, width: rgba.width, x: 12, y: 12)
        XCTAssertLessThan(clipCornerOutside.g, 40)

        // Inside clip away from tap ring at (30, 60) -> pure green
        let insideGreen = pixel(in: rgba.pixels, width: rgba.width, x: 30, y: 60)
        XCTAssertEqual(insideGreen.r, 0)
        XCTAssertEqual(insideGreen.g, 255)
        XCTAssertEqual(insideGreen.b, 0)

        // Tap indicator center at (60, 60) blends translucent blue over green (b > 30)
        let tapCenter = pixel(in: rgba.pixels, width: rgba.width, x: 60, y: 60)
        XCTAssertGreaterThan(tapCenter.b, 30)
    }

    func testImageDiffIdenticalDifferentAndCrossResolution() throws {
        let rasterizer = PikiRasterizer()
        let dlBase = DisplayList(
            width: 100,
            height: 200,
            scale: 2.0,
            colorScheme: .dark,
            revision: 1,
            commands: [
                .fillRect(rect: PikiRect(x: 0, y: 0, width: 100, height: 200), color: .black, cornerRadius: 0),
                .fillRect(rect: PikiRect(x: 10, y: 150, width: 80, height: 40), color: .blue, cornerRadius: 8),
            ]
        )
        let dlShifted = DisplayList(
            width: 100,
            height: 200,
            scale: 2.0,
            colorScheme: .dark,
            revision: 2,
            commands: [
                .fillRect(rect: PikiRect(x: 0, y: 0, width: 100, height: 200), color: .black, cornerRadius: 0),
                .fillRect(rect: PikiRect(x: 10, y: 150, width: 80, height: 40), color: .red, cornerRadius: 8),
            ]
        )

        let pngBase2x = rasterizer.renderPNG(displayList: dlBase, scaleOverride: 2.0).data
        let pngBase3x = rasterizer.renderPNG(displayList: dlBase, scaleOverride: 3.0).data
        let pngDiff2x = rasterizer.renderPNG(displayList: dlShifted, scaleOverride: 2.0).data

        // 1. Identical images -> 100% similarity, 0% changed
        let same = try ImageDiffEngine.compare(referencePNG: pngBase2x, actualPNG: pngBase2x)
        XCTAssertEqual(same.metrics.similarityPercent, 100.0)
        XCTAssertEqual(same.metrics.changedPixelPercent, 0.0)
        XCTAssertEqual(same.metrics.regions.count, 3)
        XCTAssertEqual(Array(same.diffPNG.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        XCTAssertEqual(Array(same.sideBySidePNG.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

        // 2. Cross-resolution (@3x reference vs @2x actual) -> resizes cleanly to @2x with near-100% match
        let crossRes = try ImageDiffEngine.compare(referencePNG: pngBase3x, actualPNG: pngBase2x)
        XCTAssertEqual(crossRes.metrics.width, 200)
        XCTAssertEqual(crossRes.metrics.height, 400)
        XCTAssertGreaterThan(crossRes.metrics.similarityPercent, 98.0)

        // 3. Bottom-region difference -> top stays 100%, bottom drops
        let diff = try ImageDiffEngine.compare(referencePNG: pngBase2x, actualPNG: pngDiff2x)
        XCTAssertLessThan(diff.metrics.similarityPercent, 99.0)
        XCTAssertGreaterThan(diff.metrics.changedPixelPercent, 5.0)
        let topRegion = diff.metrics.regions.first { $0.name == "top" }
        let bottomRegion = diff.metrics.regions.first { $0.name == "bottom" }
        XCTAssertEqual(topRegion?.similarityPercent, 100.0)
        XCTAssertLessThan(bottomRegion?.similarityPercent ?? 100.0, 90.0)
    }

    func testSliderHorizontal3OrientationAndWifiAndSemiboldTime() {
        let rasterizer = PikiRasterizer()
        let dlSlider = DisplayList(
            width: 48,
            height: 48,
            scale: 2.0,
            colorScheme: .dark,
            revision: 1,
            commands: [
                .fillRect(rect: PikiRect(x: 0, y: 0, width: 48, height: 48), color: .black, cornerRadius: 0),
                .image(rect: PikiRect(x: 0, y: 0, width: 48, height: 48), assetName: "sf:slider.horizontal.3", base64PNG: nil, contentMode: "aspectFit", tintColor: .white),
            ]
        )
        let sliderImg = rasterizer.renderRGBA(displayList: dlSlider, scaleOverride: 2.0)
        // Top row (y ~ 26px in 96px canvas) should have its circular knob on the right half (more vertical ink height around x~60 vs x~36)
        func colInk(pixels: [UInt8], width: Int, xRange: Range<Int>, yRange: Range<Int>) -> Int {
            var count = 0
            for y in yRange {
                for x in xRange {
                    let i = (y * width + x) * 4
                    if pixels[i] > 120 { count += 1 }
                }
            }
            return count
        }
        let topRightInk = colInk(pixels: sliderImg.pixels, width: sliderImg.width, xRange: 52..<70, yRange: 16..<36)
        let topLeftInk = colInk(pixels: sliderImg.pixels, width: sliderImg.width, xRange: 26..<44, yRange: 16..<36)
        XCTAssertGreaterThan(topRightInk, topLeftInk, "slider.horizontal.3 top knob must sit on the right half")

        let midLeftInk = colInk(pixels: sliderImg.pixels, width: sliderImg.width, xRange: 26..<44, yRange: 38..<58)
        let midRightInk = colInk(pixels: sliderImg.pixels, width: sliderImg.width, xRange: 52..<70, yRange: 38..<58)
        XCTAssertGreaterThan(midLeftInk, midRightInk, "slider.horizontal.3 middle knob must sit on the left half")

        // Semibold "9:41" must render thicker (more lit pixels) than regular "9:41"
        func litPixels(weight: FontWeightName) -> Int {
            let dl = DisplayList(
                width: 80,
                height: 30,
                scale: 2.0,
                colorScheme: .dark,
                revision: 1,
                commands: [
                    .fillRect(rect: PikiRect(x: 0, y: 0, width: 80, height: 30), color: .black, cornerRadius: 0),
                    .text(rect: PikiRect(x: 0, y: 0, width: 80, height: 30), text: "9:41", fontFamily: nil, fontSize: 17, weight: weight, italic: false, color: .white, alignment: .center, lineLimit: 1),
                ]
            )
            let img = rasterizer.renderRGBA(displayList: dl, scaleOverride: 2.0)
            var sum = 0
            for i in stride(from: 0, to: img.pixels.count, by: 4) {
                sum += Int(img.pixels[i])
            }
            return sum
        }
        XCTAssertGreaterThan(litPixels(weight: .semibold), litPixels(weight: .regular))
    }
}
