import CPikiRaster
import Foundation
import PikiProtocol

/// Thread-safe wrapper around an opaque `PikiFontHandle` from `CPikiRaster`.
internal final class LoadedFont: @unchecked Sendable {
    let handle: OpaquePointer
    let path: String

    init?(path: String) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)), !data.isEmpty else {
            return nil
        }
        let created: OpaquePointer? = data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return nil }
            return piki_font_create(base, Int32(rawBuf.count))
        }
        guard let handle = created else { return nil }
        self.handle = handle
        self.path = path
    }

    deinit {
        piki_font_destroy(handle)
    }

    func vmetrics(pixelHeight: Float) -> (ascent: Float, descent: Float, lineGap: Float) {
        var ascent: Float = 0
        var descent: Float = 0
        var lineGap: Float = 0
        piki_font_vmetrics(handle, pixelHeight, &ascent, &descent, &lineGap)
        return (ascent, descent, lineGap)
    }

    func measureCodepoint(_ codepoint: Int32, next: Int32, pixelHeight: Float) -> Float {
        piki_font_measure_codepoint(handle, pixelHeight, codepoint, next)
    }

    func measureString(_ text: String, pixelHeight: Float) -> Double {
        let scalars = Array(text.unicodeScalars)
        guard !scalars.isEmpty else { return 0 }
        var total: Double = 0
        for i in 0..<scalars.count {
            let cp = Int32(scalars[i].value)
            let next: Int32 = (i + 1 < scalars.count) ? Int32(scalars[i + 1].value) : 0
            total += Double(measureCodepoint(cp, next: next, pixelHeight: pixelHeight))
        }
        return total
    }
}

internal struct MeasuredLine: Sendable {
    let text: String
    let width: Double
}

internal struct TextLayoutResult: Sendable {
    let lines: [MeasuredLine]
    let lineHeight: Double
    let ascent: Double
    let descent: Double
    let maxWidth: Double
    let totalHeight: Double
}

/// Thread-safe font resolver, TrueType cache, text measurer, and built-in 5x7 fallback bitmap font.
internal final class FontManager: @unchecked Sendable {
    static let shared = FontManager()

    private struct CacheKey: Hashable {
        let family: String
        let isBold: Bool
        let isItalic: Bool
        let resourceDirs: [String]
    }

    private let lock = NSLock()
    private var fontByPath: [String: LoadedFont] = [:]
    private var failedPaths: Set<String> = []
    private var resolvedCache: [CacheKey: LoadedFont?] = [:]
    private var scannedDirs: [String: [String]] = [:]

    private init() {}

    func resolveFont(
        family: String?,
        weight: FontWeightName,
        italic: Bool,
        resourceDirs: [String]
    ) -> LoadedFont? {
        let normalizedFamily = (family ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let isBold = Self.isBoldWeight(weight)
        let key = CacheKey(
            family: normalizedFamily.lowercased(),
            isBold: isBold,
            isItalic: italic,
            resourceDirs: resourceDirs
        )

        lock.lock()
        if let cached = resolvedCache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let loaded = findAndLoadFont(
            family: normalizedFamily,
            weight: weight,
            isBold: isBold,
            isItalic: italic,
            resourceDirs: resourceDirs
        )

        lock.lock()
        resolvedCache[key] = loaded
        lock.unlock()
        return loaded
    }

    func layoutText(
        _ text: String,
        fontFamily: String?,
        fontSize: Double,
        weight: FontWeightName,
        italic: Bool,
        maxWidth: Double?,
        lineLimit: Int?,
        resourceDirs: [String]
    ) -> TextLayoutResult {
        let effectiveSize = max(fontSize, 1.0)
        let pixelHeight = Float(effectiveSize)
        let font = resolveFont(
            family: fontFamily,
            weight: weight,
            italic: italic,
            resourceDirs: resourceDirs
        )

        let ascent: Double
        let descent: Double
        let lineHeight: Double
        if let font {
            let vm = font.vmetrics(pixelHeight: pixelHeight)
            ascent = Double(vm.ascent)
            descent = Double(vm.descent)
            let natural = Double(vm.ascent - vm.descent + vm.lineGap)
            lineHeight = max(natural, effectiveSize * 1.2)
        } else {
            ascent = effectiveSize * 0.82
            descent = -effectiveSize * 0.18
            lineHeight = effectiveSize * 1.25
        }

        let measureFn: (String) -> Double = { str in
            if let font {
                return font.measureString(str, pixelHeight: pixelHeight)
            } else {
                return Self.measureFallbackString(str, pixelHeight: effectiveSize)
            }
        }

        let paragraphs = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var lines: [MeasuredLine] = []

        let wrapLimit: Double? = {
            guard let maxWidth, maxWidth.isFinite, maxWidth > 0 else { return nil }
            return maxWidth
        }()

        for paragraph in paragraphs {
            if paragraph.isEmpty {
                lines.append(MeasuredLine(text: "", width: 0))
                continue
            }

            guard let wrapWidth = wrapLimit else {
                lines.append(MeasuredLine(text: paragraph, width: measureFn(paragraph)))
                continue
            }

            let fullWidth = measureFn(paragraph)
            if fullWidth <= wrapWidth + 0.5 {
                lines.append(MeasuredLine(text: paragraph, width: fullWidth))
                continue
            }

            // Word wrap by whitespace tokens
            let words = splitPreservingWords(paragraph)
            var currentLine = ""
            var currentWidth: Double = 0

            for word in words {
                if currentLine.isEmpty {
                    let trimmedWord = word.trimmingCharacters(in: .whitespaces)
                    let candidate = trimmedWord.isEmpty ? word : trimmedWord
                    let w = measureFn(candidate)
                    if w <= wrapWidth + 0.5 {
                        currentLine = candidate
                        currentWidth = w
                    } else {
                        // Single word wider than wrapWidth: break by character
                        let broken = breakLongWord(candidate, maxWidth: wrapWidth, measure: measureFn)
                        if broken.count > 1 {
                            for b in broken.dropLast() {
                                lines.append(b)
                            }
                        }
                        if let last = broken.last {
                            currentLine = last.text
                            currentWidth = last.width
                        }
                    }
                } else {
                    let candidate = currentLine + word
                    let candidateWidth = measureFn(candidate)
                    if candidateWidth <= wrapWidth + 0.5 {
                        currentLine = candidate
                        currentWidth = candidateWidth
                    } else {
                        lines.append(MeasuredLine(text: currentLine, width: currentWidth))
                        let trimmedWord = word.trimmingCharacters(in: .whitespaces)
                        if trimmedWord.isEmpty {
                            currentLine = ""
                            currentWidth = 0
                        } else {
                            let w = measureFn(trimmedWord)
                            if w <= wrapWidth + 0.5 {
                                currentLine = trimmedWord
                                currentWidth = w
                            } else {
                                let broken = breakLongWord(trimmedWord, maxWidth: wrapWidth, measure: measureFn)
                                if broken.count > 1 {
                                    for b in broken.dropLast() {
                                        lines.append(b)
                                    }
                                }
                                if let last = broken.last {
                                    currentLine = last.text
                                    currentWidth = last.width
                                } else {
                                    currentLine = ""
                                    currentWidth = 0
                                }
                            }
                        }
                    }
                }
            }

            if !currentLine.isEmpty {
                lines.append(MeasuredLine(text: currentLine, width: currentWidth))
            }
        }

        if lines.isEmpty {
            lines.append(MeasuredLine(text: "", width: 0))
        }

        if let limit = lineLimit, limit > 0, lines.count > limit {
            lines = Array(lines.prefix(limit))
            if let wrapWidth = wrapLimit, var last = lines.last, !last.text.isEmpty {
                let ellipsis = "..."
                let ellipsisW = measureFn(ellipsis)
                var truncated = last.text
                while !truncated.isEmpty && measureFn(truncated) + ellipsisW > wrapWidth + 0.5 {
                    truncated.removeLast()
                }
                let finalStr = truncated.trimmingCharacters(in: .whitespaces) + ellipsis
                last = MeasuredLine(text: finalStr, width: measureFn(finalStr))
                lines[lines.count - 1] = last
            }
        }

        let maxLineW = lines.reduce(0.0) { max($0, $1.width) }
        let totalH = Double(lines.count) * lineHeight
        return TextLayoutResult(
            lines: lines,
            lineHeight: lineHeight,
            ascent: ascent,
            descent: descent,
            maxWidth: maxLineW,
            totalHeight: totalH
        )
    }

    // MARK: - Private Resolution Helpers

    private static func isBoldWeight(_ weight: FontWeightName) -> Bool {
        switch weight {
        case .semibold, .bold, .heavy, .black:
            return true
        case .ultraLight, .thin, .light, .regular, .medium:
            return false
        }
    }

    private func findAndLoadFont(
        family: String,
        weight: FontWeightName,
        isBold: Bool,
        isItalic: Bool,
        resourceDirs: [String]
    ) -> LoadedFont? {
        // 1. Custom .ttf / .otf / .ttc in resourceDirs matching fontFamily
        if !family.isEmpty && !resourceDirs.isEmpty {
            if let customPath = findCustomFontPath(
                family: family,
                weight: weight,
                isBold: isBold,
                isItalic: isItalic,
                resourceDirs: resourceDirs
            ), let font = loadFont(atPath: customPath) {
                return font
            }
        }

        // 2. Crisp system TrueType fonts (macOS & Linux)
        let candidates = systemFontCandidates(family: family, isBold: isBold, isItalic: isItalic)
        for path in candidates {
            if let font = loadFont(atPath: path) {
                return font
            }
        }

        // 3. Fallback nil -> caller renders via crisp built-in 5x7 bitmap font
        return nil
    }

    private func loadFont(atPath path: String) -> LoadedFont? {
        lock.lock()
        if let existing = fontByPath[path] {
            lock.unlock()
            return existing
        }
        if failedPaths.contains(path) {
            lock.unlock()
            return nil
        }
        lock.unlock()

        guard FileManager.default.fileExists(atPath: path) else {
            lock.lock()
            failedPaths.insert(path)
            lock.unlock()
            return nil
        }

        if let loaded = LoadedFont(path: path) {
            lock.lock()
            fontByPath[path] = loaded
            lock.unlock()
            return loaded
        } else {
            lock.lock()
            failedPaths.insert(path)
            lock.unlock()
            return nil
        }
    }

    private func fontFiles(in dir: String) -> [String] {
        lock.lock()
        if let cached = scannedDirs[dir] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        var found: [String] = []
        let fm = FileManager.default
        if let enumerator = fm.enumerator(atPath: dir) {
            while let rel = enumerator.nextObject() as? String {
                let lower = rel.lowercased()
                if lower.hasSuffix(".ttf") || lower.hasSuffix(".otf") || lower.hasSuffix(".ttc") {
                    found.append((dir as NSString).appendingPathComponent(rel))
                }
            }
        }
        found.sort()

        lock.lock()
        scannedDirs[dir] = found
        lock.unlock()
        return found
    }

    private func findCustomFontPath(
        family: String,
        weight: FontWeightName,
        isBold: Bool,
        isItalic: Bool,
        resourceDirs: [String]
    ) -> String? {
        let target = normalizeToken(family)
        guard !target.isEmpty else { return nil }

        var bestPath: String?
        var bestScore = Int.min

        for dir in resourceDirs {
            for path in fontFiles(in: dir) {
                let fileName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                let norm = normalizeToken(fileName)
                guard norm.contains(target) || target.contains(norm) else { continue }

                var score = 0
                if norm == target { score += 50 }
                if norm.hasPrefix(target) { score += 25 }

                let hasBold = norm.contains("bold") || norm.contains("semibold") || norm.contains("heavy") || norm.contains("black")
                let hasItalic = norm.contains("italic") || norm.contains("oblique")
                let hasRegular = norm.contains("regular") || norm.contains("roman") || (!hasBold && !hasItalic)
                let hasMedium = norm.contains("medium")
                let hasLight = norm.contains("light") || norm.contains("thin")

                if isBold && hasBold { score += 30 }
                if !isBold && !hasBold { score += 20 }
                if isItalic && hasItalic { score += 20 }
                if !isItalic && !hasItalic { score += 15 }
                if weight == .medium && hasMedium { score += 15 }
                if (weight == .light || weight == .thin || weight == .ultraLight) && hasLight { score += 15 }
                if !isBold && !isItalic && hasRegular { score += 10 }
                if path.lowercased().hasSuffix(".ttf") { score += 5 }

                if score > bestScore {
                    bestScore = score
                    bestPath = path
                }
            }
        }
        return bestPath
    }

    private func normalizeToken(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private func systemFontCandidates(family: String, isBold: Bool, isItalic: Bool) -> [String] {
        let lower = family.lowercased()
        let isMono = lower.contains("mono") || lower.contains("courier") || lower.contains("menlo") || lower.contains("code")
        let isSerif = lower.contains("serif") || lower.contains("georgia") || lower.contains("times") || lower.contains("garamond")

        var list: [String] = []

        #if os(macOS)
        let isRounded = lower.contains("rounded")
        if isMono {
            if isItalic {
                list.append("/System/Library/Fonts/SFNSMonoItalic.ttf")
            }
            list.append("/System/Library/Fonts/SFNSMono.ttf")
            if isBold {
                list.append("/System/Library/Fonts/Supplemental/Courier New Bold.ttf")
            }
            list.append("/System/Library/Fonts/Supplemental/Courier New.ttf")
            list.append("/System/Library/Fonts/Menlo.ttc")
        } else if isSerif {
            if isBold && isItalic {
                list.append("/System/Library/Fonts/Supplemental/Georgia Bold Italic.ttf")
            }
            if isBold {
                list.append("/System/Library/Fonts/Supplemental/Georgia Bold.ttf")
            }
            if isItalic {
                list.append("/System/Library/Fonts/Supplemental/Georgia Italic.ttf")
            }
            list.append("/System/Library/Fonts/Supplemental/Georgia.ttf")
            list.append("/System/Library/Fonts/Supplemental/Times New Roman.ttf")
        } else if isRounded {
            list.append("/System/Library/Fonts/SFNSRounded.ttf")
        }

        // Apple San Francisco is the native iOS/macOS system UI font.
        if isItalic {
            list.append("/System/Library/Fonts/SFNSItalic.ttf")
        }
        list.append("/System/Library/Fonts/SFNS.ttf")

        if isBold && isItalic {
            list.append("/System/Library/Fonts/Supplemental/Arial Bold Italic.ttf")
        }
        if isBold {
            list.append("/System/Library/Fonts/Supplemental/Arial Bold.ttf")
        }
        if isItalic {
            list.append("/System/Library/Fonts/Supplemental/Arial Italic.ttf")
        }
        list.append("/System/Library/Fonts/Supplemental/Arial.ttf")
        list.append("/System/Library/Fonts/HelveticaNeue.ttc")
        #else
        if isMono {
            if isBold {
                list.append("/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf")
                list.append("/usr/share/fonts/truetype/liberation/LiberationMono-Bold.ttf")
            }
            list.append("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf")
            list.append("/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf")
        } else if isSerif {
            if isBold {
                list.append("/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf")
                list.append("/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf")
            }
            list.append("/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf")
            list.append("/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf")
        }
        if isBold {
            list.append("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf")
            list.append("/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf")
            list.append("/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf")
        }
        list.append("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")
        list.append("/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf")
        list.append("/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf")
        #endif

        return list
    }

    private func splitPreservingWords(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inSpace = false
        for ch in text {
            let isSpace = ch == " " || ch == "\t"
            if current.isEmpty {
                current.append(ch)
                inSpace = isSpace
            } else if isSpace && !inSpace {
                result.append(current)
                current = String(ch)
                inSpace = true
            } else if !isSpace && inSpace {
                current.append(ch)
                inSpace = false
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty {
            result.append(current)
        }
        return result
    }

    private func breakLongWord(
        _ word: String,
        maxWidth: Double,
        measure: (String) -> Double
    ) -> [MeasuredLine] {
        var lines: [MeasuredLine] = []
        var current = ""
        var currentW: Double = 0
        for ch in word {
            let candidate = current + String(ch)
            let w = measure(candidate)
            if !current.isEmpty && w > maxWidth + 0.5 {
                lines.append(MeasuredLine(text: current, width: currentW))
                current = String(ch)
                currentW = measure(current)
            } else {
                current = candidate
                currentW = w
            }
        }
        if !current.isEmpty {
            lines.append(MeasuredLine(text: current, width: currentW))
        }
        return lines
    }

    // MARK: - Built-in Crisp 5x7 Bitmap Fallback Font

    static func measureFallbackString(_ text: String, pixelHeight: Double) -> Double {
        let cellScale = max(pixelHeight / 8.0, 1.0)
        let advance = 6.0 * cellScale
        return Double(text.unicodeScalars.count) * advance
    }

    /// Returns a 7-row bitmap (each row uses its lowest 5 bits, MSB = left column) for ASCII 0x20...0x7E.
    static func fallbackGlyph5x7(for codepoint: UInt32) -> [UInt8] {
        guard codepoint >= 0x20 && codepoint <= 0x7E else {
            return fallbackUnknownGlyph
        }
        return fallbackFont5x7[Int(codepoint - 0x20)]
    }

    private static let fallbackUnknownGlyph: [UInt8] = [
        0b11111,
        0b10001,
        0b10101,
        0b10101,
        0b10101,
        0b10001,
        0b11111,
    ]

    // Printable ASCII 0x20 (' ') through 0x7E ('~')
    private static let fallbackFont5x7: [[UInt8]] = [
        [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00], // ' '
        [0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04], // '!'
        [0x0A, 0x0A, 0x0A, 0x00, 0x00, 0x00, 0x00], // '"'
        [0x0A, 0x0A, 0x1F, 0x0A, 0x1F, 0x0A, 0x0A], // '#'
        [0x04, 0x0F, 0x14, 0x0E, 0x05, 0x1E, 0x04], // '$'
        [0x18, 0x19, 0x02, 0x04, 0x08, 0x13, 0x03], // '%'
        [0x0C, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0D], // '&'
        [0x04, 0x04, 0x08, 0x00, 0x00, 0x00, 0x00], // '''
        [0x02, 0x04, 0x08, 0x08, 0x08, 0x04, 0x02], // '('
        [0x08, 0x04, 0x02, 0x02, 0x02, 0x04, 0x08], // ')'
        [0x00, 0x04, 0x15, 0x0E, 0x15, 0x04, 0x00], // '*'
        [0x00, 0x04, 0x04, 0x1F, 0x04, 0x04, 0x00], // '+'
        [0x00, 0x00, 0x00, 0x00, 0x04, 0x04, 0x08], // ','
        [0x00, 0x00, 0x00, 0x1F, 0x00, 0x00, 0x00], // '-'
        [0x00, 0x00, 0x00, 0x00, 0x00, 0x06, 0x06], // '.'
        [0x01, 0x01, 0x02, 0x04, 0x08, 0x10, 0x10], // '/'
        [0x0E, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0E], // '0'
        [0x04, 0x0C, 0x04, 0x04, 0x04, 0x04, 0x0E], // '1'
        [0x0E, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1F], // '2'
        [0x1F, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0E], // '3'
        [0x02, 0x06, 0x0A, 0x12, 0x1F, 0x02, 0x02], // '4'
        [0x1F, 0x10, 0x1E, 0x01, 0x01, 0x11, 0x0E], // '5'
        [0x06, 0x08, 0x10, 0x1E, 0x11, 0x11, 0x0E], // '6'
        [0x1F, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08], // '7'
        [0x0E, 0x11, 0x11, 0x0E, 0x11, 0x11, 0x0E], // '8'
        [0x0E, 0x11, 0x11, 0x0F, 0x01, 0x02, 0x0C], // '9'
        [0x00, 0x06, 0x06, 0x00, 0x06, 0x06, 0x00], // ':'
        [0x00, 0x06, 0x06, 0x00, 0x06, 0x04, 0x08], // ';'
        [0x02, 0x04, 0x08, 0x10, 0x08, 0x04, 0x02], // '<'
        [0x00, 0x00, 0x1F, 0x00, 0x1F, 0x00, 0x00], // '='
        [0x08, 0x04, 0x02, 0x01, 0x02, 0x04, 0x08], // '>'
        [0x0E, 0x11, 0x01, 0x02, 0x04, 0x00, 0x04], // '?'
        [0x0E, 0x11, 0x17, 0x15, 0x17, 0x10, 0x0E], // '@'
        [0x0E, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11], // 'A'
        [0x1E, 0x11, 0x11, 0x1E, 0x11, 0x11, 0x1E], // 'B'
        [0x0E, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0E], // 'C'
        [0x1C, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1C], // 'D'
        [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x1F], // 'E'
        [0x1F, 0x10, 0x10, 0x1E, 0x10, 0x10, 0x10], // 'F'
        [0x0E, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0F], // 'G'
        [0x11, 0x11, 0x11, 0x1F, 0x11, 0x11, 0x11], // 'H'
        [0x0E, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E], // 'I'
        [0x07, 0x02, 0x02, 0x02, 0x02, 0x12, 0x0C], // 'J'
        [0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11], // 'K'
        [0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1F], // 'L'
        [0x11, 0x1B, 0x15, 0x15, 0x11, 0x11, 0x11], // 'M'
        [0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11], // 'N'
        [0x0E, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E], // 'O'
        [0x1E, 0x11, 0x11, 0x1E, 0x10, 0x10, 0x10], // 'P'
        [0x0E, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0D], // 'Q'
        [0x1E, 0x11, 0x11, 0x1E, 0x14, 0x12, 0x11], // 'R'
        [0x0F, 0x10, 0x10, 0x0E, 0x01, 0x01, 0x1E], // 'S'
        [0x1F, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04], // 'T'
        [0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0E], // 'U'
        [0x11, 0x11, 0x11, 0x11, 0x11, 0x0A, 0x04], // 'V'
        [0x11, 0x11, 0x11, 0x15, 0x15, 0x1B, 0x11], // 'W'
        [0x11, 0x11, 0x0A, 0x04, 0x0A, 0x11, 0x11], // 'X'
        [0x11, 0x11, 0x0A, 0x04, 0x04, 0x04, 0x04], // 'Y'
        [0x1F, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1F], // 'Z'
        [0x0E, 0x08, 0x08, 0x08, 0x08, 0x08, 0x0E], // '['
        [0x10, 0x10, 0x08, 0x04, 0x02, 0x01, 0x01], // '\'
        [0x0E, 0x02, 0x02, 0x02, 0x02, 0x02, 0x0E], // ']'
        [0x04, 0x0A, 0x11, 0x00, 0x00, 0x00, 0x00], // '^'
        [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1F], // '_'
        [0x08, 0x04, 0x02, 0x00, 0x00, 0x00, 0x00], // '`'
        [0x00, 0x00, 0x0E, 0x01, 0x0F, 0x11, 0x0F], // 'a'
        [0x10, 0x10, 0x1E, 0x11, 0x11, 0x11, 0x1E], // 'b'
        [0x00, 0x00, 0x0E, 0x10, 0x10, 0x11, 0x0E], // 'c'
        [0x01, 0x01, 0x0F, 0x11, 0x11, 0x11, 0x0F], // 'd'
        [0x00, 0x00, 0x0E, 0x11, 0x1F, 0x10, 0x0E], // 'e'
        [0x06, 0x08, 0x1E, 0x08, 0x08, 0x08, 0x08], // 'f'
        [0x00, 0x00, 0x0F, 0x11, 0x0F, 0x01, 0x0E], // 'g'
        [0x10, 0x10, 0x1E, 0x11, 0x11, 0x11, 0x11], // 'h'
        [0x04, 0x00, 0x0C, 0x04, 0x04, 0x04, 0x0E], // 'i'
        [0x02, 0x00, 0x06, 0x02, 0x02, 0x12, 0x0C], // 'j'
        [0x10, 0x10, 0x12, 0x14, 0x18, 0x14, 0x12], // 'k'
        [0x0C, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0E], // 'l'
        [0x00, 0x00, 0x1A, 0x15, 0x15, 0x15, 0x15], // 'm'
        [0x00, 0x00, 0x1E, 0x11, 0x11, 0x11, 0x11], // 'n'
        [0x00, 0x00, 0x0E, 0x11, 0x11, 0x11, 0x0E], // 'o'
        [0x00, 0x00, 0x1E, 0x11, 0x1E, 0x10, 0x10], // 'p'
        [0x00, 0x00, 0x0F, 0x11, 0x0F, 0x01, 0x01], // 'q'
        [0x00, 0x00, 0x16, 0x19, 0x10, 0x10, 0x10], // 'r'
        [0x00, 0x00, 0x0F, 0x10, 0x0E, 0x01, 0x1E], // 's'
        [0x08, 0x08, 0x1E, 0x08, 0x08, 0x09, 0x06], // 't'
        [0x00, 0x00, 0x11, 0x11, 0x11, 0x11, 0x0F], // 'u'
        [0x00, 0x00, 0x11, 0x11, 0x11, 0x0A, 0x04], // 'v'
        [0x00, 0x00, 0x11, 0x11, 0x15, 0x15, 0x0A], // 'w'
        [0x00, 0x00, 0x11, 0x0A, 0x04, 0x0A, 0x11], // 'x'
        [0x00, 0x00, 0x11, 0x11, 0x0F, 0x01, 0x0E], // 'y'
        [0x00, 0x00, 0x1F, 0x02, 0x04, 0x08, 0x1F], // 'z'
        [0x02, 0x04, 0x04, 0x08, 0x04, 0x04, 0x02], // '{'
        [0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04], // '|'
        [0x08, 0x04, 0x04, 0x02, 0x04, 0x04, 0x08], // '}'
        [0x00, 0x00, 0x08, 0x15, 0x02, 0x00, 0x00], // '~'
    ]
}
