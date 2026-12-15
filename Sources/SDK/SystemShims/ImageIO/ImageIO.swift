@_exported import Foundation
import PikiProtocol
#if canImport(CoreGraphics)
@_exported import CoreGraphics
#elseif PIKI_SDK_BUILD
@_exported import CoreGraphics
#else
@_exported import PikiCoreGraphics
#endif

// MARK: - C Raster FFI (provided by CPikiRaster / libPikiRaster)

@_silgen_name("piki_decode_image_rgba")
private func piki_imageio_decode_image_rgba(
    _ data: UnsafePointer<UInt8>,
    _ dataLen: Int32,
    _ outWidth: UnsafeMutablePointer<Int32>,
    _ outHeight: UnsafeMutablePointer<Int32>
) -> UnsafeMutablePointer<UInt8>?

@_silgen_name("piki_encode_png_rgba")
private func piki_imageio_encode_png_rgba(
    _ rgba: UnsafePointer<UInt8>,
    _ width: Int32,
    _ height: Int32,
    _ strideBytes: Int32,
    _ outLen: UnsafeMutablePointer<Int32>
) -> UnsafeMutablePointer<UInt8>?

@_silgen_name("piki_encode_jpeg_rgba")
private func piki_imageio_encode_jpeg_rgba(
    _ rgba: UnsafePointer<UInt8>,
    _ width: Int32,
    _ height: Int32,
    _ strideBytes: Int32,
    _ quality: Int32,
    _ outLen: UnsafeMutablePointer<Int32>
) -> UnsafeMutablePointer<UInt8>?

@_silgen_name("piki_free")
private func piki_imageio_free(_ ptr: UnsafeMutableRawPointer?)

// MARK: - CFString / CFDictionary Helpers

private func makeCFString(_ s: String) -> CFString {
    #if canImport(Darwin)
    return s as CFString
    #else
    return NSString(string: s)
    #endif
}

private func dictLookup(_ dict: CFDictionary?, key: CFString) -> Any? {
    guard let dict else { return nil }
    #if canImport(Darwin)
    let ns = dict as NSDictionary
    return ns[key] ?? ns[key as String]
    #else
    if let val = dict[key] { return val }
    if let val = dict[String(describing: key)] { return val }
    return nil
    #endif
}

private func anyDictLookup(_ any: Any?, key: CFString) -> Any? {
    guard let any else { return nil }
    if let ns = any as? NSDictionary {
        if let val = ns[key] { return val }
        if let val = ns[String(describing: key)] { return val }
    }
    if let swiftDict = any as? [CFString: Any] {
        return swiftDict[key]
    }
    if let swiftStrDict = any as? [String: Any] {
        return swiftStrDict[String(describing: key)]
    }
    return nil
}

private func intValue(_ any: Any?) -> Int? {
    if let i = any as? Int { return i }
    if let n = any as? NSNumber { return n.intValue }
    if let d = any as? Double { return Int(d) }
    if let f = any as? CGFloat { return Int(f) }
    return nil
}

private func doubleValue(_ any: Any?) -> Double? {
    if let d = any as? Double { return d }
    if let f = any as? CGFloat { return Double(f) }
    if let i = any as? Int { return Double(i) }
    if let n = any as? NSNumber { return n.doubleValue }
    return nil
}

private func boolValue(_ any: Any?) -> Bool? {
    if let b = any as? Bool { return b }
    if let n = any as? NSNumber { return n.boolValue }
    return nil
}

// MARK: - ImageIO Property & Option Constants

nonisolated(unsafe) public let kCGImagePropertyPixelWidth: CFString = makeCFString("PixelWidth")
nonisolated(unsafe) public let kCGImagePropertyPixelHeight: CFString = makeCFString("PixelHeight")
nonisolated(unsafe) public let kCGImagePropertyOrientation: CFString = makeCFString("Orientation")
nonisolated(unsafe) public let kCGImagePropertyDPIWidth: CFString = makeCFString("DPIWidth")
nonisolated(unsafe) public let kCGImagePropertyDPIHeight: CFString = makeCFString("DPIHeight")
nonisolated(unsafe) public let kCGImagePropertyHasAlpha: CFString = makeCFString("HasAlpha")
nonisolated(unsafe) public let kCGImagePropertyProfileName: CFString = makeCFString("ProfileName")
nonisolated(unsafe) public let kCGImagePropertyColorModel: CFString = makeCFString("ColorModel")
nonisolated(unsafe) public let kCGImagePropertyDepth: CFString = makeCFString("Depth")

nonisolated(unsafe) public let kCGImagePropertyExifDictionary: CFString = makeCFString("{Exif}")
nonisolated(unsafe) public let kCGImagePropertyExifUserComment: CFString = makeCFString("UserComment")
nonisolated(unsafe) public let kCGImagePropertyExifDateTimeOriginal: CFString = makeCFString("DateTimeOriginal")

nonisolated(unsafe) public let kCGImagePropertyTIFFDictionary: CFString = makeCFString("{TIFF}")
nonisolated(unsafe) public let kCGImagePropertyTIFFMake: CFString = makeCFString("Make")
nonisolated(unsafe) public let kCGImagePropertyTIFFModel: CFString = makeCFString("Model")
nonisolated(unsafe) public let kCGImagePropertyTIFFOrientation: CFString = makeCFString("Orientation")
nonisolated(unsafe) public let kCGImagePropertyTIFFSoftware: CFString = makeCFString("Software")

nonisolated(unsafe) public let kCGImagePropertyGPSDictionary: CFString = makeCFString("{GPS}")
nonisolated(unsafe) public let kCGImagePropertyGPSLatitude: CFString = makeCFString("Latitude")
nonisolated(unsafe) public let kCGImagePropertyGPSLatitudeRef: CFString = makeCFString("LatitudeRef")
nonisolated(unsafe) public let kCGImagePropertyGPSLongitude: CFString = makeCFString("Longitude")
nonisolated(unsafe) public let kCGImagePropertyGPSLongitudeRef: CFString = makeCFString("LongitudeRef")

nonisolated(unsafe) public let kCGImagePropertyIPTCDictionary: CFString = makeCFString("{IPTC}")
nonisolated(unsafe) public let kCGImagePropertyJFIFDictionary: CFString = makeCFString("{JFIF}")
nonisolated(unsafe) public let kCGImagePropertyPNGDictionary: CFString = makeCFString("{PNG}")

nonisolated(unsafe) public let kCGImageSourceCreateThumbnailFromImageAlways: CFString = makeCFString("kCGImageSourceCreateThumbnailFromImageAlways")
nonisolated(unsafe) public let kCGImageSourceCreateThumbnailFromImageIfAbsent: CFString = makeCFString("kCGImageSourceCreateThumbnailFromImageIfAbsent")
nonisolated(unsafe) public let kCGImageSourceCreateThumbnailWithTransform: CFString = makeCFString("kCGImageSourceCreateThumbnailWithTransform")
nonisolated(unsafe) public let kCGImageSourceThumbnailMaxPixelSize: CFString = makeCFString("kCGImageSourceThumbnailMaxPixelSize")
nonisolated(unsafe) public let kCGImageSourceShouldCache: CFString = makeCFString("kCGImageSourceShouldCache")
nonisolated(unsafe) public let kCGImageSourceShouldCacheImmediately: CFString = makeCFString("kCGImageSourceShouldCacheImmediately")

nonisolated(unsafe) public let kCGImageDestinationLossyCompressionQuality: CFString = makeCFString("kCGImageDestinationLossyCompressionQuality")
nonisolated(unsafe) public let kCGImageDestinationOptimizeColorForSharing: CFString = makeCFString("kCGImageDestinationOptimizeColorForSharing")

// MARK: - CGImageSource

public final class CGImageSource: @unchecked Sendable {
    internal let data: Data
    internal let width: Int
    internal let height: Int
    internal let orientation: Int?
    internal let hasAlpha: Bool
    internal let profileName: String?
    internal let hasExif: Bool
    internal let hasTIFF: Bool
    internal let hasGPS: Bool

    private struct ParsedInfo {
        var width: Int
        var height: Int
        var orientation: Int?
        var hasAlpha: Bool
        var profileName: String?
        var hasExif: Bool
        var hasTIFF: Bool
        var hasGPS: Bool
    }

    internal init?(data: Data) {
        guard !data.isEmpty else { return nil }
        guard let parsed = Self.parseHeader(data) else { return nil }
        self.data = data
        self.width = parsed.width
        self.height = parsed.height
        self.orientation = parsed.orientation
        self.hasAlpha = parsed.hasAlpha
        self.profileName = parsed.profileName
        self.hasExif = parsed.hasExif
        self.hasTIFF = parsed.hasTIFF
        self.hasGPS = parsed.hasGPS
    }

    private static func parseHeader(_ data: Data) -> ParsedInfo? {
        let bytes = [UInt8](data)

        // PNG: 8-byte signature + IHDR chunk
        if bytes.count >= 26
            && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47
            && bytes[4] == 0x0D && bytes[5] == 0x0A && bytes[6] == 0x1A && bytes[7] == 0x0A
        {
            let w = Int(bytes[16]) << 24 | Int(bytes[17]) << 16 | Int(bytes[18]) << 8 | Int(bytes[19])
            let h = Int(bytes[20]) << 24 | Int(bytes[21]) << 16 | Int(bytes[22]) << 8 | Int(bytes[23])
            guard w > 0, h > 0 else { return nil }
            let colorType = bytes[25]
            let hasAlpha = (colorType == 4 || colorType == 6)
            var hasExif = false
            var idx = 8
            while idx + 12 <= bytes.count {
                let len = Int(bytes[idx]) << 24 | Int(bytes[idx + 1]) << 16 | Int(bytes[idx + 2]) << 8 | Int(bytes[idx + 3])
                let end = idx + 12 + len
                guard len >= 0, end <= bytes.count else { break }
                if bytes[idx + 4] == 0x65 && bytes[idx + 5] == 0x58 && bytes[idx + 6] == 0x49 && bytes[idx + 7] == 0x66 {
                    hasExif = true
                }
                if bytes[idx + 4] == 0x49 && bytes[idx + 5] == 0x45 && bytes[idx + 6] == 0x4E && bytes[idx + 7] == 0x44 {
                    break
                }
                idx = end
            }
            return ParsedInfo(
                width: w,
                height: h,
                orientation: nil,
                hasAlpha: hasAlpha,
                profileName: "sRGB IEC61966-2.1",
                hasExif: hasExif,
                hasTIFF: false,
                hasGPS: false
            )
        }

        // JPEG: SOI (0xFF 0xD8)
        if bytes.count >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8 {
            var width = 0
            var height = 0
            var orientation: Int? = nil
            var hasExif = false
            var hasTIFF = false
            var hasGPS = false

            var i = 2
            while i + 4 <= bytes.count {
                if bytes[i] != 0xFF {
                    i += 1
                    continue
                }
                while i + 1 < bytes.count && bytes[i + 1] == 0xFF {
                    i += 1
                }
                guard i + 1 < bytes.count else { break }
                let marker = bytes[i + 1]
                if marker == 0xD9 || marker == 0xDA { break }
                if marker == 0x01 || (marker >= 0xD0 && marker <= 0xD8) {
                    i += 2
                    continue
                }
                guard i + 3 < bytes.count else { break }
                let segLen = Int(bytes[i + 2]) << 8 | Int(bytes[i + 3])
                let segEnd = i + 2 + segLen
                guard segLen >= 2, segEnd <= bytes.count else { break }

                if (marker == 0xC0 || marker == 0xC1 || marker == 0xC2) && i + 8 < segEnd {
                    height = Int(bytes[i + 5]) << 8 | Int(bytes[i + 6])
                    width = Int(bytes[i + 7]) << 8 | Int(bytes[i + 8])
                } else if marker == 0xE1 && i + 18 <= segEnd {
                    // APP1 EXIF
                    if bytes[i + 4] == 0x45 && bytes[i + 5] == 0x78 && bytes[i + 6] == 0x69
                        && bytes[i + 7] == 0x66 && bytes[i + 8] == 0x00 && bytes[i + 9] == 0x00
                    {
                        let tiff = i + 10
                        let bigEndian: Bool?
                        if bytes[tiff] == 0x4D && bytes[tiff + 1] == 0x4D {
                            bigEndian = true
                        } else if bytes[tiff] == 0x49 && bytes[tiff + 1] == 0x49 {
                            bigEndian = false
                        } else {
                            bigEndian = nil
                        }
                        if let be = bigEndian {
                            func readU16(_ off: Int) -> Int {
                                be
                                    ? (Int(bytes[off]) << 8 | Int(bytes[off + 1]))
                                    : (Int(bytes[off + 1]) << 8 | Int(bytes[off]))
                            }
                            func readU32(_ off: Int) -> Int {
                                be
                                    ? (Int(bytes[off]) << 24 | Int(bytes[off + 1]) << 16 | Int(bytes[off + 2]) << 8 | Int(bytes[off + 3]))
                                    : (Int(bytes[off + 3]) << 24 | Int(bytes[off + 2]) << 16 | Int(bytes[off + 1]) << 8 | Int(bytes[off]))
                            }
                            let ifd0Offset = readU32(tiff + 4)
                            let ifd0 = tiff + ifd0Offset
                            if ifd0 >= tiff && ifd0 + 2 <= segEnd {
                                let count = readU16(ifd0)
                                for e in 0..<count {
                                    let entry = ifd0 + 2 + e * 12
                                    guard entry + 12 <= segEnd else { break }
                                    let tag = readU16(entry)
                                    switch tag {
                                    case 0x0112: // Orientation
                                        let val = readU16(entry + 8)
                                        if (1...8).contains(val) {
                                            orientation = val
                                        }
                                    case 0x010F, 0x0110, 0x0131: // Make, Model, Software
                                        hasTIFF = true
                                    case 0x8769: // ExifIFDPointer
                                        hasExif = true
                                    case 0x8825: // GPSInfoIFDPointer
                                        hasGPS = true
                                    default:
                                        break
                                    }
                                }
                            }
                        }
                    }
                }
                i = segEnd
            }

            if width > 0 && height > 0 {
                return ParsedInfo(
                    width: width,
                    height: height,
                    orientation: orientation,
                    hasAlpha: false,
                    profileName: "sRGB IEC61966-2.1",
                    hasExif: hasExif,
                    hasTIFF: hasTIFF,
                    hasGPS: hasGPS
                )
            }
        }

        // Fallback: check if stb_image can decode it (e.g. BMP, GIF, TGA)
        var w: Int32 = 0
        var h: Int32 = 0
        let decodedOk: Bool = data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            guard let pixels = piki_imageio_decode_image_rgba(base, Int32(data.count), &w, &h) else { return false }
            piki_imageio_free(pixels)
            return w > 0 && h > 0
        }
        if decodedOk {
            return ParsedInfo(
                width: Int(w),
                height: Int(h),
                orientation: nil,
                hasAlpha: false,
                profileName: "sRGB IEC61966-2.1",
                hasExif: false,
                hasTIFF: false,
                hasGPS: false
            )
        }
        return nil
    }
}

public func CGImageSourceCreateWithData(_ data: CFData, _ options: CFDictionary?) -> CGImageSource? {
    CGImageSource(data: data as Data)
}

public func CGImageSourceCreateWithURL(_ url: CFURL, _ options: CFDictionary?) -> CGImageSource? {
    guard let data = try? Data(contentsOf: url as URL) else { return nil }
    return CGImageSource(data: data)
}

public func CGImageSourceGetCount(_ isrc: CGImageSource) -> Int {
    1
}

public func CGImageSourceGetType(_ isrc: CGImageSource) -> CFString? {
    let bytes = isrc.data
    if bytes.count >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47 {
        return "public.png" as CFString
    }
    if bytes.count >= 2 && bytes[0] == 0xFF && bytes[1] == 0xD8 {
        return "public.jpeg" as CFString
    }
    if bytes.count >= 12 && bytes[4] == 0x66 && bytes[5] == 0x74 && bytes[6] == 0x79 && bytes[7] == 0x70 {
        return "public.heic" as CFString
    }
    if bytes.count >= 6 && bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46 {
        return "com.compuserve.gif" as CFString
    }
    return nil
}

public func CGImageSourceCopyPropertiesAtIndex(
    _ isrc: CGImageSource,
    _ index: Int,
    _ options: CFDictionary?
) -> CFDictionary? {
    guard index == 0 else { return nil }
    var props: [CFString: Any] = [
        kCGImagePropertyPixelWidth: isrc.width,
        kCGImagePropertyPixelHeight: isrc.height,
    ]
    if let orientation = isrc.orientation {
        props[kCGImagePropertyOrientation] = orientation
    }
    if isrc.hasAlpha {
        props[kCGImagePropertyHasAlpha] = true
    }
    if let profileName = isrc.profileName {
        props[kCGImagePropertyProfileName] = profileName
    }
    if isrc.hasExif {
        props[kCGImagePropertyExifDictionary] = [CFString: Any]()
    }
    if isrc.hasTIFF {
        props[kCGImagePropertyTIFFDictionary] = [CFString: Any]()
    }
    if isrc.hasGPS {
        props[kCGImagePropertyGPSDictionary] = [CFString: Any]()
    }
    #if canImport(Darwin)
    return props as CFDictionary
    #else
    return NSDictionary(dictionary: props)
    #endif
}

public func CGImageSourceCreateImageAtIndex(
    _ isrc: CGImageSource,
    _ index: Int,
    _ options: CFDictionary?
) -> CGImage? {
    guard index == 0 else { return nil }
    return decodeImage(from: isrc.data, orientation: 1, maxPixelSize: nil)
}

public func CGImageSourceCreateThumbnailAtIndex(
    _ isrc: CGImageSource,
    _ index: Int,
    _ options: CFDictionary?
) -> CGImage? {
    guard index == 0 else { return nil }
    let withTransform = boolValue(dictLookup(options, key: kCGImageSourceCreateThumbnailWithTransform)) ?? false
    let maxSide = intValue(dictLookup(options, key: kCGImageSourceThumbnailMaxPixelSize))
    let ori = withTransform ? (isrc.orientation ?? 1) : 1
    return decodeImage(from: isrc.data, orientation: ori, maxPixelSize: maxSide)
}

private func decodeImage(from data: Data, orientation: Int, maxPixelSize: Int?) -> CGImage? {
    var rawW32: Int32 = 0
    var rawH32: Int32 = 0
    let decoded: (bytes: [UInt8], width: Int, height: Int)? = data.withUnsafeBytes { rawBuf in
        guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
        guard let pixels = piki_imageio_decode_image_rgba(base, Int32(data.count), &rawW32, &rawH32) else {
            return nil
        }
        defer { piki_imageio_free(pixels) }

        let rawW = Int(rawW32)
        let rawH = Int(rawH32)
        guard rawW > 0, rawH > 0 else { return nil }

        let ori = (1...8).contains(orientation) ? orientation : 1
        let swapped = (5...8).contains(ori)
        let oriW = swapped ? rawH : rawW
        let oriH = swapped ? rawW : rawH

        var targetW = oriW
        var targetH = oriH
        if let maxSide = maxPixelSize, maxSide > 0 {
            let longest = max(oriW, oriH)
            if longest > maxSide {
                let scale = Double(maxSide) / Double(longest)
                targetW = max(1, Int((Double(oriW) * scale).rounded()))
                targetH = max(1, Int((Double(oriH) * scale).rounded()))
            }
        }

        let total = targetW * targetH * 4
        var out = [UInt8](repeating: 0, count: total)
        out.withUnsafeMutableBytes { dstBuf in
            guard let dstBase = dstBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }

            // Fast path: identity orientation and 1:1 dimensions
            if ori == 1 && targetW == rawW && targetH == rawH {
                memcpy(dstBase, pixels, total)
                var idx = 0
                while idx < total {
                    let a = dstBase[idx + 3]
                    if a == 0 {
                        dstBase[idx] = 0
                        dstBase[idx + 1] = 0
                        dstBase[idx + 2] = 0
                    } else if a < 255 {
                        let ai = Int(a)
                        dstBase[idx] = UInt8((Int(dstBase[idx]) * ai + 127) / 255)
                        dstBase[idx + 1] = UInt8((Int(dstBase[idx + 1]) * ai + 127) / 255)
                        dstBase[idx + 2] = UInt8((Int(dstBase[idx + 2]) * ai + 127) / 255)
                    }
                    idx += 4
                }
                return
            }

            let scaleX = Double(oriW) / Double(targetW)
            let scaleY = Double(oriH) / Double(targetH)
            let maxOx = oriW - 1
            let maxOy = oriH - 1
            let rawWm1 = rawW - 1
            let rawHm1 = rawH - 1

            for dy in 0..<targetH {
                let oy = min(maxOy, Int((Double(dy) + 0.5) * scaleY))
                let dstRow = dstBase + dy * targetW * 4
                for dx in 0..<targetW {
                    let ox = min(maxOx, Int((Double(dx) + 0.5) * scaleX))
                    let sx: Int
                    let sy: Int
                    switch ori {
                    case 1:
                        sx = ox; sy = oy
                    case 2:
                        sx = rawWm1 - ox; sy = oy
                    case 3:
                        sx = rawWm1 - ox; sy = rawHm1 - oy
                    case 4:
                        sx = ox; sy = rawHm1 - oy
                    case 5:
                        sx = oy; sy = ox
                    case 6:
                        sx = oy; sy = rawHm1 - ox
                    case 7:
                        sx = rawWm1 - oy; sy = rawHm1 - ox
                    case 8:
                        sx = rawWm1 - oy; sy = ox
                    default:
                        sx = ox; sy = oy
                    }
                    let sp = pixels + (sy * rawW + sx) * 4
                    let dp = dstRow + dx * 4
                    let a = sp[3]
                    if a == 255 {
                        dp[0] = sp[0]
                        dp[1] = sp[1]
                        dp[2] = sp[2]
                        dp[3] = 255
                    } else if a == 0 {
                        dp[0] = 0
                        dp[1] = 0
                        dp[2] = 0
                        dp[3] = 0
                    } else {
                        let ai = Int(a)
                        dp[0] = UInt8((Int(sp[0]) * ai + 127) / 255)
                        dp[1] = UInt8((Int(sp[1]) * ai + 127) / 255)
                        dp[2] = UInt8((Int(sp[2]) * ai + 127) / 255)
                        dp[3] = a
                    }
                }
            }
        }
        return (out, targetW, targetH)
    }

    guard var result = decoded else { return nil }
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    return result.bytes.withUnsafeMutableBytes { buf in
        guard let ptr = buf.baseAddress,
              let ctx = CGContext(
                data: ptr,
                width: result.width,
                height: result.height,
                bitsPerComponent: 8,
                bytesPerRow: result.width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        return ctx.makeImage()
    }
}

// MARK: - CGImageDestination

public final class CGImageDestination: @unchecked Sendable {
    internal let targetData: NSMutableData
    internal let typeIdentifier: String
    internal var image: CGImage?
    internal var compressionQuality: Double = 0.9
    internal var orientation: Int?
    internal var tiffMake: String?
    internal var exifUserComment: String?
    internal var hasExif: Bool = false
    internal var hasTIFF: Bool = false
    internal var hasGPS: Bool = false

    internal init(data: NSMutableData, type: String) {
        self.targetData = data
        self.typeIdentifier = type
    }
}

public func CGImageDestinationCreateWithData(
    _ data: CFMutableData,
    _ type: CFString,
    _ count: Int,
    _ options: CFDictionary?
) -> CGImageDestination? {
    let mutable = data as NSMutableData
    return CGImageDestination(data: mutable, type: type as String)
}

public func CGImageDestinationAddImage(
    _ idst: CGImageDestination,
    _ image: CGImage,
    _ properties: CFDictionary?
) {
    idst.image = image
    if let q = doubleValue(dictLookup(properties, key: kCGImageDestinationLossyCompressionQuality)) {
        idst.compressionQuality = max(0.0, min(1.0, q))
    }
    if let ori = intValue(dictLookup(properties, key: kCGImagePropertyOrientation)), (1...8).contains(ori) {
        idst.orientation = ori
    }
    if let exifObj = dictLookup(properties, key: kCGImagePropertyExifDictionary) {
        idst.hasExif = true
        if let comment = anyDictLookup(exifObj, key: kCGImagePropertyExifUserComment) as? String {
            idst.exifUserComment = comment
        }
    }
    if let tiffObj = dictLookup(properties, key: kCGImagePropertyTIFFDictionary) {
        idst.hasTIFF = true
        if let make = anyDictLookup(tiffObj, key: kCGImagePropertyTIFFMake) as? String {
            idst.tiffMake = make
        }
    }
    if dictLookup(properties, key: kCGImagePropertyGPSDictionary) != nil {
        idst.hasGPS = true
    }
}

public func CGImageDestinationFinalize(_ idst: CGImageDestination) -> Bool {
    guard let image = idst.image else { return false }
    let isJPEG = idst.typeIdentifier.lowercased().contains("jpeg") || idst.typeIdentifier.lowercased().contains("jpg")
    guard let rgba = extractImageRGBA(from: image, unpremultiply: !isJPEG) else { return false }

    if isJPEG {
        let quality = Int32(max(1, min(100, (idst.compressionQuality * 100.0).rounded())))
        var outLen: Int32 = 0
        guard let encoded: Data = rgba.bytes.withUnsafeBufferPointer({ buf in
            guard let base = buf.baseAddress else { return nil }
            guard let ptr = piki_imageio_encode_jpeg_rgba(
                base,
                Int32(rgba.width),
                Int32(rgba.height),
                Int32(rgba.width * 4),
                quality,
                &outLen
            ) else { return nil }
            defer { piki_imageio_free(ptr) }
            guard outLen > 0 else { return nil }
            return Data(bytes: ptr, count: Int(outLen))
        }) else {
            return false
        }

        let needsEXIF = idst.orientation != nil || idst.hasExif || idst.hasTIFF || idst.hasGPS
        if needsEXIF {
            let withExif = injectEXIFSegment(
                intoJPEG: encoded,
                orientation: idst.orientation,
                tiffMake: idst.tiffMake,
                exifUserComment: idst.exifUserComment,
                hasExif: idst.hasExif,
                hasTIFF: idst.hasTIFF,
                hasGPS: idst.hasGPS
            )
            idst.targetData.setData(withExif)
        } else {
            idst.targetData.setData(encoded)
        }
        return true
    } else {
        var outLen: Int32 = 0
        guard let encoded: Data = rgba.bytes.withUnsafeBufferPointer({ buf in
            guard let base = buf.baseAddress else { return nil }
            guard let ptr = piki_imageio_encode_png_rgba(
                base,
                Int32(rgba.width),
                Int32(rgba.height),
                Int32(rgba.width * 4),
                &outLen
            ) else { return nil }
            defer { piki_imageio_free(ptr) }
            guard outLen > 0 else { return nil }
            return Data(bytes: ptr, count: Int(outLen))
        }) else {
            return false
        }
        idst.targetData.setData(encoded)
        return true
    }
}

private func extractImageRGBA(from cgImage: CGImage, unpremultiply: Bool) -> (bytes: [UInt8], width: Int, height: Int)? {
    let w = cgImage.width
    let h = cgImage.height
    guard w > 0, h > 0 else { return nil }
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    #if !canImport(Darwin)
    if cgImage.bitsPerPixel == 32 && cgImage.bytesPerRow == w * 4 && cgImage.pixelData.count >= w * h * 4 {
        cgImage.pixelData.copyBytes(to: &bytes, count: w * h * 4)
    } else {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &bytes,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    #else
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: &bytes,
        width: w,
        height: h,
        bitsPerComponent: 8,
        bytesPerRow: w * 4,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
    #endif

    if unpremultiply {
        var idx = 0
        let total = bytes.count
        while idx < total {
            let a = bytes[idx + 3]
            if a > 0 && a < 255 {
                let ai = Int(a)
                bytes[idx] = UInt8(min(255, (Int(bytes[idx]) * 255 + ai / 2) / ai))
                bytes[idx + 1] = UInt8(min(255, (Int(bytes[idx + 1]) * 255 + ai / 2) / ai))
                bytes[idx + 2] = UInt8(min(255, (Int(bytes[idx + 2]) * 255 + ai / 2) / ai))
            }
            idx += 4
        }
    }
    return (bytes, w, h)
}

private func injectEXIFSegment(
    intoJPEG jpeg: Data,
    orientation: Int?,
    tiffMake: String?,
    exifUserComment: String?,
    hasExif: Bool,
    hasTIFF: Bool,
    hasGPS: Bool
) -> Data {
    guard jpeg.count >= 2, jpeg[jpeg.startIndex] == 0xFF, jpeg[jpeg.startIndex + 1] == 0xD8 else {
        return jpeg
    }

    func appendU16(_ buf: inout [UInt8], _ v: Int) {
        buf.append(UInt8((v >> 8) & 0xFF))
        buf.append(UInt8(v & 0xFF))
    }
    func appendU32(_ buf: inout [UInt8], _ v: Int) {
        buf.append(UInt8((v >> 24) & 0xFF))
        buf.append(UInt8((v >> 16) & 0xFF))
        buf.append(UInt8((v >> 8) & 0xFF))
        buf.append(UInt8(v & 0xFF))
    }

    // Build big-endian TIFF structure starting at offset 0
    struct IFDEntry {
        var tag: Int
        var type: Int
        var count: Int
        var inlineValue: [UInt8]?
        var extraBytes: [UInt8]?
    }

    var ifd0Entries: [IFDEntry] = []
    if hasTIFF || tiffMake != nil {
        var makeBytes = Array((tiffMake ?? "Apple").utf8)
        makeBytes.append(0)
        if makeBytes.count <= 4 {
            var padded = makeBytes
            while padded.count < 4 { padded.append(0) }
            ifd0Entries.append(IFDEntry(tag: 0x010F, type: 2, count: makeBytes.count, inlineValue: padded, extraBytes: nil))
        } else {
            ifd0Entries.append(IFDEntry(tag: 0x010F, type: 2, count: makeBytes.count, inlineValue: nil, extraBytes: makeBytes))
        }
    }
    if let ori = orientation, (1...8).contains(ori) {
        ifd0Entries.append(IFDEntry(tag: 0x0112, type: 3, count: 1, inlineValue: [UInt8((ori >> 8) & 0xFF), UInt8(ori & 0xFF), 0, 0], extraBytes: nil))
    }
    let includeExifSubIFD = hasExif || exifUserComment != nil
    if includeExifSubIFD {
        // Placeholder offset, filled below
        ifd0Entries.append(IFDEntry(tag: 0x8769, type: 4, count: 1, inlineValue: [0, 0, 0, 0], extraBytes: nil))
    }
    if hasGPS {
        // Placeholder offset, filled below
        ifd0Entries.append(IFDEntry(tag: 0x8825, type: 4, count: 1, inlineValue: [0, 0, 0, 0], extraBytes: nil))
    }

    // TIFF header (8 bytes) + IFD0 (2 + 12*N + 4 bytes)
    let ifd0Start = 8
    let ifd0Size = 2 + ifd0Entries.count * 12 + 4
    var extraDataOffset = ifd0Start + ifd0Size
    var extraChunks: [UInt8] = []

    // Assign offsets for non-inline IFD0 entries
    var entryValueOffsets: [Int: Int] = [:]
    for (idx, entry) in ifd0Entries.enumerated() {
        if let extra = entry.extraBytes {
            entryValueOffsets[idx] = extraDataOffset
            extraChunks.append(contentsOf: extra)
            extraDataOffset += extra.count
        }
    }

    var exifSubIFDOffset = 0
    if includeExifSubIFD {
        exifSubIFDOffset = extraDataOffset
        let commentPayload = Array("ASCII\0\0\0".utf8) + Array((exifUserComment ?? "").utf8)
        let subIFDSize = 2 + 12 + 4
        let commentDataOffset = exifSubIFDOffset + subIFDSize
        appendU16(&extraChunks, 1) // 1 entry
        appendU16(&extraChunks, 0x9286) // UserComment
        appendU16(&extraChunks, 7) // UNDEFINED
        appendU32(&extraChunks, commentPayload.count)
        if commentPayload.count <= 4 {
            var padded = commentPayload
            while padded.count < 4 { padded.append(0) }
            extraChunks.append(contentsOf: padded)
        } else {
            appendU32(&extraChunks, commentDataOffset)
        }
        appendU32(&extraChunks, 0) // next IFD
        if commentPayload.count > 4 {
            extraChunks.append(contentsOf: commentPayload)
        }
        extraDataOffset = ifd0Start + ifd0Size + extraChunks.count
    }

    var gpsSubIFDOffset = 0
    if hasGPS {
        gpsSubIFDOffset = extraDataOffset
        appendU16(&extraChunks, 1) // 1 entry
        appendU16(&extraChunks, 0x0001) // GPSLatitudeRef
        appendU16(&extraChunks, 2) // ASCII
        appendU32(&extraChunks, 2)
        extraChunks.append(contentsOf: [0x4E, 0x00, 0x00, 0x00]) // "N\0"
        appendU32(&extraChunks, 0) // next IFD
    }

    var payload: [UInt8] = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00] // "Exif\0\0"
    // TIFF header
    payload.append(contentsOf: [0x4D, 0x4D, 0x00, 0x2A])
    appendU32(&payload, ifd0Start)
    // IFD0
    appendU16(&payload, ifd0Entries.count)
    for (idx, entry) in ifd0Entries.enumerated() {
        appendU16(&payload, entry.tag)
        appendU16(&payload, entry.type)
        appendU32(&payload, entry.count)
        if entry.tag == 0x8769 {
            appendU32(&payload, exifSubIFDOffset)
        } else if entry.tag == 0x8825 {
            appendU32(&payload, gpsSubIFDOffset)
        } else if let inline = entry.inlineValue {
            payload.append(contentsOf: inline)
        } else if let off = entryValueOffsets[idx] {
            appendU32(&payload, off)
        } else {
            appendU32(&payload, 0)
        }
    }
    appendU32(&payload, 0) // next IFD offset = 0
    payload.append(contentsOf: extraChunks)

    let segLen = payload.count + 2
    guard segLen <= 0xFFFF else { return jpeg }
    var out = Data(capacity: jpeg.count + segLen + 2)
    out.append(contentsOf: [0xFF, 0xD8])
    out.append(contentsOf: [0xFF, 0xE1, UInt8((segLen >> 8) & 0xFF), UInt8(segLen & 0xFF)])
    out.append(contentsOf: payload)
    out.append(jpeg.subdata(in: (jpeg.startIndex + 2)..<jpeg.endIndex))
    return out
}
