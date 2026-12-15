import Foundation

// MARK: - Scanned Asset Catalog Models

public struct AssetImageVariant: Codable, Equatable, Sendable {
    public let filename: String
    public let filePath: String
    public let scale: String?
    public let idiom: String?
    public let appearance: String?

    public init(filename: String, filePath: String, scale: String? = nil, idiom: String? = nil, appearance: String? = nil) {
        self.filename = filename
        self.filePath = filePath
        self.scale = scale
        self.idiom = idiom
        self.appearance = appearance
    }
}

public struct AssetImageEntry: Codable, Equatable, Sendable {
    public let assetName: String
    public let swiftIdentifier: String
    public let directoryPath: String
    public let variants: [AssetImageVariant]
    public let isTemplate: Bool
    public let preservesVectorRepresentation: Bool

    public init(
        assetName: String,
        swiftIdentifier: String,
        directoryPath: String,
        variants: [AssetImageVariant],
        isTemplate: Bool = false,
        preservesVectorRepresentation: Bool = false
    ) {
        self.assetName = assetName
        self.swiftIdentifier = swiftIdentifier
        self.directoryPath = directoryPath
        self.variants = variants
        self.isTemplate = isTemplate
        self.preservesVectorRepresentation = preservesVectorRepresentation
    }

    /// Resolves the best matching image file path for `PikiRaster` given scale & color scheme.
    public func preferredFilePath(scale: Int = 2, dark: Bool = false) -> String? {
        guard !variants.isEmpty else { return nil }
        let wantedAppearance = dark ? "dark" : nil
        let wantedScale = "\(scale)x"

        let appearanceMatches = variants.filter {
            if let wantedAppearance {
                return $0.appearance == wantedAppearance
            }
            return $0.appearance == nil || $0.appearance == "light"
        }
        let pool = appearanceMatches.isEmpty ? variants : appearanceMatches

        if let exact = pool.first(where: { $0.scale == wantedScale }) {
            return exact.filePath
        }
        if let vector = pool.first(where: { $0.scale == nil }) {
            return vector.filePath
        }
        if let triple = pool.first(where: { $0.scale == "3x" }) {
            return triple.filePath
        }
        if let double = pool.first(where: { $0.scale == "2x" }) {
            return double.filePath
        }
        return pool.first?.filePath
    }
}

public struct AssetColorValue: Codable, Equatable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double
    public let colorSpace: String

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0, colorSpace: String = "srgb") {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
        self.colorSpace = colorSpace
    }
}

public struct AssetColorEntry: Codable, Equatable, Sendable {
    public let assetName: String
    public let swiftIdentifier: String
    public let directoryPath: String
    public let light: AssetColorValue?
    public let dark: AssetColorValue?

    public init(
        assetName: String,
        swiftIdentifier: String,
        directoryPath: String,
        light: AssetColorValue?,
        dark: AssetColorValue?
    ) {
        self.assetName = assetName
        self.swiftIdentifier = swiftIdentifier
        self.directoryPath = directoryPath
        self.light = light
        self.dark = dark
    }

    public func resolvedColor(dark isDark: Bool = false) -> AssetColorValue? {
        isDark ? (dark ?? light) : (light ?? dark)
    }
}

public struct ScannedAssetCatalog: Codable, Equatable, Sendable {
    public let catalogPaths: [String]
    public let images: [AssetImageEntry]
    public let colors: [AssetColorEntry]

    public init(catalogPaths: [String], images: [AssetImageEntry], colors: [AssetColorEntry]) {
        self.catalogPaths = catalogPaths
        self.images = images
        self.colors = colors
    }

    public var isEmpty: Bool {
        images.isEmpty && colors.isEmpty
    }

    public func imagePath(named name: String, scale: Int = 2, dark: Bool = false) -> String? {
        images.first(where: { $0.assetName == name || $0.swiftIdentifier == name })?
            .preferredFilePath(scale: scale, dark: dark)
    }

    public func colorValue(named name: String, dark: Bool = false) -> AssetColorValue? {
        colors.first(where: { $0.assetName == name || $0.swiftIdentifier == name })?
            .resolvedColor(dark: dark)
    }

    /// Flat dictionary mapping asset names to their preferred image file paths for `PikiRaster`.
    public func assetFileMap(scale: Int = 2, dark: Bool = false) -> [String: String] {
        var result: [String: String] = [:]
        for img in images {
            if let path = img.preferredFilePath(scale: scale, dark: dark) {
                result[img.assetName] = path
            }
        }
        return result
    }
}

// MARK: - AssetCatalogGenerator

/// Scans Xcode `.xcassets` catalogs for `.imageset` and `.colorset` entries, resolves
/// image file paths and color values for `PikiRaster`, and generates Xcode-compatible
/// `GeneratedAssetSymbols.swift` (`ImageResource` / `ColorResource` static extensions).
public struct AssetCatalogGenerator: Sendable {
    public init() {}

    /// Discovers all `.xcassets` directories under `path` (or scans `path` directly if it is an `.xcassets` directory).
    public func scan(path: String) throws -> ScannedAssetCatalog {
        let std = BuildPathUtils.standardize(path)
        let catalogs = discoverAssetCatalogs(at: std)
        return try scan(catalogPaths: catalogs)
    }

    /// Scans an explicit list of `.xcassets` directory paths.
    public func scan(catalogPaths: [String]) throws -> ScannedAssetCatalog {
        var images: [AssetImageEntry] = []
        var colors: [AssetColorEntry] = []
        let sortedCatalogs = catalogPaths.map(BuildPathUtils.standardize).sorted()

        for catalogPath in sortedCatalogs {
            scanDirectory(
                at: catalogPath,
                namespacePrefix: [],
                images: &images,
                colors: &colors
            )
        }

        images.sort { $0.assetName < $1.assetName }
        colors.sort { $0.assetName < $1.assetName }

        return ScannedAssetCatalog(
            catalogPaths: sortedCatalogs,
            images: images,
            colors: colors
        )
    }

    /// Emits `GeneratedAssetSymbols.swift` declaring `ImageResource` and `ColorResource` static members.
    public func generateSwiftSource(
        for catalog: ScannedAssetCatalog,
        bundleExpression: String = "Bundle.module",
        accessLevel: String = "internal"
    ) -> String {
        var lines: [String] = []
        lines.append("// Generated by PikiBuild AssetCatalogGenerator — DO NOT EDIT")
        lines.append("import Foundation")
        lines.append("import SwiftUI")
        lines.append("")

        let prefix = accessLevel.isEmpty ? "" : "\(accessLevel) "
        lines.append("private nonisolated let _pikiAssetBundle: Bundle = \(bundleExpression)")
        lines.append("")

        if !catalog.images.isEmpty {
            lines.append("extension ImageResource {")
            var seen = Set<String>()
            for image in catalog.images {
                guard seen.insert(image.swiftIdentifier).inserted else { continue }
                let escapedName = escapeSwiftString(image.assetName)
                lines.append("    \(prefix)nonisolated static let \(image.swiftIdentifier) = ImageResource(name: \"\(escapedName)\", bundle: _pikiAssetBundle)")
            }
            lines.append("}")
            lines.append("")
        }

        if !catalog.colors.isEmpty {
            lines.append("extension ColorResource {")
            var seen = Set<String>()
            for color in catalog.colors {
                guard seen.insert(color.swiftIdentifier).inserted else { continue }
                let escapedName = escapeSwiftString(color.assetName)
                lines.append("    \(prefix)nonisolated static let \(color.swiftIdentifier) = ColorResource(name: \"\(escapedName)\", bundle: _pikiAssetBundle)")
            }
            lines.append("}")
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    /// Scans `.xcassets` at `sourcePath` and writes `GeneratedAssetSymbols.swift` to `outputFilePath`.
    @discardableResult
    public func writeGeneratedSymbols(
        from sourcePath: String,
        to outputFilePath: String,
        bundleExpression: String = "Bundle.module",
        accessLevel: String = "internal"
    ) throws -> ScannedAssetCatalog {
        let catalog = try scan(path: sourcePath)
        let swiftSource = generateSwiftSource(
            for: catalog,
            bundleExpression: bundleExpression,
            accessLevel: accessLevel
        )
        let parentDir = (outputFilePath as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: parentDir, withIntermediateDirectories: true)
        try swiftSource.write(toFile: outputFilePath, atomically: true, encoding: .utf8)
        return catalog
    }

    // MARK: - Xcode-Compatible Identifier Conversion

    /// Converts an asset catalog name (e.g. `ArrowLeft`, `ProfileCard`, `tab-focus`, `URLIcon`, `statusOK`)
    /// into Xcode's camelCase Swift identifier (`arrowLeft`, `profileCard`, `tabFocus`, `urlIcon`, `statusOK`).
    public static func swiftIdentifier(from assetName: String) -> String {
        // If already a pure alphanumeric camelCase identifier starting with lowercase (e.g. `statusOK`), preserve it.
        if let first = assetName.first, first.isLowercase,
           assetName.allSatisfy({ $0.isLetter || $0.isNumber })
        {
            return swiftKeywords.contains(assetName) ? "`\(assetName)`" : assetName
        }

        let components = splitIdentifierWords(assetName)
        guard !components.isEmpty else { return "_asset" }

        var result = ""
        for (idx, word) in components.enumerated() {
            guard !word.isEmpty else { continue }
            if idx == 0 {
                result += word.lowercased()
            } else if word.count > 1 && word.allSatisfy({ $0.isUppercase || $0.isNumber }) {
                result += word
            } else {
                let first = word.prefix(1).uppercased()
                let rest = word.dropFirst().lowercased()
                result += first + rest
            }
        }

        if result.isEmpty {
            result = "_asset"
        }
        if let first = result.first, first.isNumber {
            result = "_" + result
        }
        if swiftKeywords.contains(result) {
            return "`\(result)`"
        }
        return result
    }

    private static func splitIdentifierWords(_ raw: String) -> [String] {
        // Split by non-alphanumeric separators first (slashes, hyphens, underscores, spaces, dots)
        var tokens: [String] = []
        var current = ""
        for ch in raw {
            if ch.isLetter || ch.isNumber {
                current.append(ch)
            } else if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }

        // Split camelCase / PascalCase / ACRONYMWord boundaries within each token
        var words: [String] = []
        for token in tokens {
            let chars = Array(token)
            var word = ""
            for i in 0..<chars.count {
                let ch = chars[i]
                if i > 0 {
                    let prev = chars[i - 1]
                    let next: Character? = (i + 1 < chars.count) ? chars[i + 1] : nil
                    let isNewWord =
                        (prev.isLowercase && ch.isUppercase) ||
                        (prev.isNumber && ch.isLetter) ||
                        (prev.isUppercase && ch.isUppercase && (next?.isLowercase ?? false))
                    if isNewWord && !word.isEmpty {
                        words.append(word)
                        word = ""
                    }
                }
                word.append(ch)
            }
            if !word.isEmpty {
                words.append(word)
            }
        }
        return words
    }

    private static let swiftKeywords: Set<String> = [
        "associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func",
        "import", "init", "inout", "internal", "let", "open", "operator", "private",
        "precedencegroup", "protocol", "public", "rethrows", "static", "struct",
        "subscript", "typealias", "var", "break", "case", "catch", "continue", "default",
        "defer", "do", "else", "fallthrough", "for", "guard", "if", "in", "repeat",
        "return", "throw", "switch", "where", "while", "as", "false", "is", "nil",
        "self", "Self", "super", "throws", "true", "try", "Any"
    ]

    // MARK: - Private Directory & JSON Scanning

    private func discoverAssetCatalogs(at root: String) -> [String] {
        let fm = FileManager.default
        if root.hasSuffix(".xcassets") {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: root, isDirectory: &isDir), isDir.boolValue {
                return [root]
            }
            return []
        }

        var found: [String] = []
        guard let enumerator = fm.enumerator(atPath: root) else { return [] }
        while let rel = enumerator.nextObject() as? String {
            let base = (rel as NSString).lastPathComponent
            if base == ".build" || base == ".git" || base == ".swiftpm" {
                enumerator.skipDescendants()
                continue
            }
            if base.hasSuffix(".xcassets") {
                let full = (root as NSString).appendingPathComponent(rel)
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue {
                    found.append(full)
                    enumerator.skipDescendants()
                }
            }
        }
        return found.sorted()
    }

    private func scanDirectory(
        at dirPath: String,
        namespacePrefix: [String],
        images: inout [AssetImageEntry],
        colors: inout [AssetColorEntry]
    ) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: dirPath).sorted() else { return }

        for entry in entries {
            guard !entry.hasPrefix(".") else { continue }
            let fullPath = (dirPath as NSString).appendingPathComponent(entry)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: fullPath, isDirectory: &isDir), isDir.boolValue else { continue }

            if entry.hasSuffix(".imageset") {
                let rawName = String(entry.dropLast(".imageset".count))
                let assetName = (namespacePrefix + [rawName]).joined(separator: "/")
                images.append(parseImageSet(at: fullPath, assetName: assetName))
            } else if entry.hasSuffix(".colorset") {
                let rawName = String(entry.dropLast(".colorset".count))
                let assetName = (namespacePrefix + [rawName]).joined(separator: "/")
                colors.append(parseColorSet(at: fullPath, assetName: assetName))
            } else if entry.hasSuffix(".appiconset") || entry.hasSuffix(".symbolset") || entry.hasSuffix(".dataset") {
                continue
            } else {
                // Regular asset group folder: check `provides-namespace` in Contents.json
                let nextPrefix: [String]
                if folderProvidesNamespace(at: fullPath) {
                    nextPrefix = namespacePrefix + [entry]
                } else {
                    nextPrefix = namespacePrefix
                }
                scanDirectory(
                    at: fullPath,
                    namespacePrefix: nextPrefix,
                    images: &images,
                    colors: &colors
                )
            }
        }
    }

    private func folderProvidesNamespace(at dirPath: String) -> Bool {
        let contentsPath = (dirPath as NSString).appendingPathComponent("Contents.json")
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: contentsPath)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let props = json["properties"] as? [String: Any],
              let provides = props["provides-namespace"] as? Bool
        else {
            return false
        }
        return provides
    }

    private func parseImageSet(at dirPath: String, assetName: String) -> AssetImageEntry {
        let contentsPath = (dirPath as NSString).appendingPathComponent("Contents.json")
        var variants: [AssetImageVariant] = []
        var isTemplate = false
        var preservesVector = false

        if let data = try? Data(contentsOf: URL(fileURLWithPath: contentsPath)),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            if let props = json["properties"] as? [String: Any] {
                if let intent = props["template-rendering-intent"] as? String {
                    isTemplate = (intent == "template")
                }
                if let vector = props["preserves-vector-representation"] as? Bool {
                    preservesVector = vector
                }
            }
            if let rawImages = json["images"] as? [[String: Any]] {
                for item in rawImages {
                    guard let filename = item["filename"] as? String, !filename.isEmpty else { continue }
                    let filePath = (dirPath as NSString).appendingPathComponent(filename)
                    let scale = item["scale"] as? String
                    let idiom = item["idiom"] as? String
                    let appearance = extractAppearance(from: item)
                    variants.append(AssetImageVariant(
                        filename: filename,
                        filePath: filePath,
                        scale: scale,
                        idiom: idiom,
                        appearance: appearance
                    ))
                }
            }
        }

        return AssetImageEntry(
            assetName: assetName,
            swiftIdentifier: Self.swiftIdentifier(from: assetName),
            directoryPath: dirPath,
            variants: variants,
            isTemplate: isTemplate,
            preservesVectorRepresentation: preservesVector
        )
    }

    private func parseColorSet(at dirPath: String, assetName: String) -> AssetColorEntry {
        let contentsPath = (dirPath as NSString).appendingPathComponent("Contents.json")
        var lightColor: AssetColorValue?
        var darkColor: AssetColorValue?

        if let data = try? Data(contentsOf: URL(fileURLWithPath: contentsPath)),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let rawColors = json["colors"] as? [[String: Any]]
        {
            for item in rawColors {
                guard let colorDict = item["color"] as? [String: Any],
                      let components = colorDict["components"] as? [String: String]
                else { continue }
                let colorSpace = (colorDict["color-space"] as? String) ?? "srgb"
                let r = parseColorComponent(components["red"]) ?? 0
                let g = parseColorComponent(components["green"]) ?? 0
                let b = parseColorComponent(components["blue"]) ?? 0
                let a = parseColorComponent(components["alpha"]) ?? 1
                let value = AssetColorValue(red: r, green: g, blue: b, alpha: a, colorSpace: colorSpace)

                let appearance = extractAppearance(from: item)
                if appearance == "dark" {
                    darkColor = value
                } else if lightColor == nil {
                    lightColor = value
                }
            }
        }

        return AssetColorEntry(
            assetName: assetName,
            swiftIdentifier: Self.swiftIdentifier(from: assetName),
            directoryPath: dirPath,
            light: lightColor,
            dark: darkColor
        )
    }

    private func extractAppearance(from item: [String: Any]) -> String? {
        guard let appearances = item["appearances"] as? [[String: Any]] else { return nil }
        for app in appearances {
            if (app["appearance"] as? String) == "luminosity",
               let val = app["value"] as? String
            {
                return val
            }
        }
        return nil
    }

    private func parseColorComponent(_ raw: String?) -> Double? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if raw.hasPrefix("0x") || raw.hasPrefix("0X") {
            let hex = String(raw.dropFirst(2))
            guard let byteVal = UInt64(hex, radix: 16) else { return nil }
            return Double(byteVal) / 255.0
        }
        guard let num = Double(raw) else { return nil }
        if num > 1.0 {
            return min(1.0, num / 255.0)
        }
        return max(0.0, num)
    }

    private func escapeSwiftString(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
    }
}

// MARK: - Scanned String Catalog Models

public struct StringCatalogParameter: Codable, Equatable, Sendable {
    public let position: Int
    public let label: String?
    public let swiftType: String
    public let isSubstitution: Bool

    public init(position: Int, label: String? = nil, swiftType: String, isSubstitution: Bool = false) {
        self.position = position
        self.label = label
        self.swiftType = swiftType
        self.isSubstitution = isSubstitution
    }
}

public struct StringCatalogSubstitution: Codable, Equatable, Sendable {
    public let name: String
    public let argNum: Int
    public let formatSpecifier: String
    public let pluralVariants: [String: String]

    public init(name: String, argNum: Int, formatSpecifier: String, pluralVariants: [String: String]) {
        self.name = name
        self.argNum = argNum
        self.formatSpecifier = formatSpecifier
        self.pluralVariants = pluralVariants
    }
}

public struct StringCatalogLocalization: Codable, Equatable, Sendable {
    public let language: String
    public let template: String?
    public let pluralVariants: [String: String]?
    public let substitutions: [String: StringCatalogSubstitution]

    public init(
        language: String,
        template: String?,
        pluralVariants: [String: String]?,
        substitutions: [String: StringCatalogSubstitution]
    ) {
        self.language = language
        self.template = template
        self.pluralVariants = pluralVariants
        self.substitutions = substitutions
    }
}

public struct StringCatalogEntry: Codable, Equatable, Sendable {
    public let key: String
    public let swiftIdentifier: String
    public let table: String?
    public let sourceLanguage: String
    public let parameters: [StringCatalogParameter]
    public let localizations: [String: StringCatalogLocalization]

    public init(
        key: String,
        swiftIdentifier: String,
        table: String?,
        sourceLanguage: String,
        parameters: [StringCatalogParameter],
        localizations: [String: StringCatalogLocalization]
    ) {
        self.key = key
        self.swiftIdentifier = swiftIdentifier
        self.table = table
        self.sourceLanguage = sourceLanguage
        self.parameters = parameters
        self.localizations = localizations
    }
}

public struct ScannedStringCatalog: Codable, Equatable, Sendable {
    public let catalogPaths: [String]
    public let entries: [StringCatalogEntry]

    public init(catalogPaths: [String], entries: [StringCatalogEntry]) {
        self.catalogPaths = catalogPaths
        self.entries = entries
    }

    public var isEmpty: Bool { entries.isEmpty }
}

// MARK: - StringCatalogGenerator

/// Scans Xcode `.xcstrings` String Catalogs and emits Xcode-compatible
/// `extension LocalizedStringResource` symbol files plus `.lproj/*.strings` bundles for Linux.
public struct StringCatalogGenerator: Sendable {
    public init() {}

    /// Discovers all `.xcstrings` files under `path` (or scans `path` directly if it is an `.xcstrings` file).
    public func scan(path: String) throws -> ScannedStringCatalog {
        let std = BuildPathUtils.standardize(path)
        let catalogs = discoverStringCatalogs(at: std)
        return try scan(catalogPaths: catalogs)
    }

    /// Scans an explicit list of `.xcstrings` file paths.
    public func scan(catalogPaths: [String]) throws -> ScannedStringCatalog {
        var entries: [StringCatalogEntry] = []
        let sortedPaths = catalogPaths.map(BuildPathUtils.standardize).sorted()

        for catalogPath in sortedPaths {
            entries.append(contentsOf: try parseCatalog(at: catalogPath))
        }

        entries.sort {
            if $0.table != $1.table { return ($0.table ?? "") < ($1.table ?? "") }
            return $0.key < $1.key
        }
        return ScannedStringCatalog(catalogPaths: sortedPaths, entries: entries)
    }

    /// Emits `GeneratedStringSymbols.swift` declaring `LocalizedStringResource` static members.
    public func generateSwiftSource(
        for catalog: ScannedStringCatalog,
        bundleExpression: String = "Bundle.module",
        accessLevel: String = "internal"
    ) -> String {
        var lines: [String] = []
        lines.append("// Generated by PikiBuild StringCatalogGenerator — DO NOT EDIT")
        lines.append("import Foundation")
        lines.append("")

        let prefix = accessLevel.isEmpty ? "" : "\(accessLevel) "
        lines.append("private nonisolated let _pikiStringBundle: Bundle = \(bundleExpression)")
        lines.append("")
        lines.append("#if !canImport(Darwin)")
        lines.append("private nonisolated func _pikiFormatPlural(_ value: Int, variants: [String: String]) -> String {")
        lines.append("    let template: String")
        lines.append("    if value == 0, let z = variants[\"zero\"] {")
        lines.append("        template = z")
        lines.append("    } else if value == 1, let o = variants[\"one\"] {")
        lines.append("        template = o")
        lines.append("    } else if let other = variants[\"other\"] {")
        lines.append("        template = other")
        lines.append("    } else {")
        lines.append("        template = variants.values.first ?? \"\"")
        lines.append("    }")
        lines.append("    return template.replacingOccurrences(of: \"%arg\", with: String(value))")
        lines.append("}")
        lines.append("")
        lines.append("private nonisolated func _pikiFormatTemplate(_ template: String, args: [Int: String], subs: [String: String] = [:]) -> String {")
        lines.append("    var output = \"\"")
        lines.append("    var idx = template.startIndex")
        lines.append("    var nextSeq = 1")
        lines.append("    while idx < template.endIndex {")
        lines.append("        let ch = template[idx]")
        lines.append("        guard ch == \"%\" else {")
        lines.append("            output.append(ch)")
        lines.append("            idx = template.index(after: idx)")
        lines.append("            continue")
        lines.append("        }")
        lines.append("        let afterPercent = template.index(after: idx)")
        lines.append("        guard afterPercent < template.endIndex else {")
        lines.append("            output.append(ch)")
        lines.append("            break")
        lines.append("        }")
        lines.append("        if template[afterPercent] == \"%\" {")
        lines.append("            output.append(\"%\")")
        lines.append("            idx = template.index(after: afterPercent)")
        lines.append("            continue")
        lines.append("        }")
        lines.append("        var scan = afterPercent")
        lines.append("        var positional: Int? = nil")
        lines.append("        var digits = \"\"")
        lines.append("        while scan < template.endIndex, template[scan].isNumber {")
        lines.append("            digits.append(template[scan])")
        lines.append("            scan = template.index(after: scan)")
        lines.append("        }")
        lines.append("        if !digits.isEmpty, scan < template.endIndex, template[scan] == \"$\" {")
        lines.append("            positional = Int(digits)")
        lines.append("            scan = template.index(after: scan)")
        lines.append("        } else {")
        lines.append("            scan = afterPercent")
        lines.append("        }")
        lines.append("        // Check substitution: #@name@")
        lines.append("        if scan < template.endIndex, template[scan] == \"#\" {")
        lines.append("            let afterHash = template.index(after: scan)")
        lines.append("            if afterHash < template.endIndex, template[afterHash] == \"@\" {")
        lines.append("                let nameStart = template.index(after: afterHash)")
        lines.append("                if let nameEnd = template[nameStart...].firstIndex(of: \"@\") {")
        lines.append("                    let subName = String(template[nameStart..<nameEnd])")
        lines.append("                    output.append(subs[subName] ?? \"\")")
        lines.append("                    if positional == nil { nextSeq += 1 }")
        lines.append("                    idx = template.index(after: nameEnd)")
        lines.append("                    continue")
        lines.append("                }")
        lines.append("            }")
        lines.append("        }")
        lines.append("        // Skip flags, width, precision, length modifiers")
        lines.append("        while scan < template.endIndex, \"-+ #0.*123456789hlztj\".contains(template[scan]) {")
        lines.append("            scan = template.index(after: scan)")
        lines.append("        }")
        lines.append("        if scan < template.endIndex {")
        lines.append("            let argIndex = positional ?? nextSeq")
        lines.append("            if positional == nil { nextSeq += 1 }")
        lines.append("            output.append(args[argIndex] ?? \"\")")
        lines.append("            idx = template.index(after: scan)")
        lines.append("        } else {")
        lines.append("            output.append(ch)")
        lines.append("            idx = afterPercent")
        lines.append("        }")
        lines.append("    }")
        lines.append("    return output")
        lines.append("}")
        lines.append("#endif")
        lines.append("")

        guard !catalog.entries.isEmpty else {
            return lines.joined(separator: "\n")
        }

        lines.append("extension LocalizedStringResource {")
        var seenSignatures = Set<String>()

        for entry in catalog.entries {
            let tableExpr = entry.table.map { "\"\(escapeSwiftString($0))\"" } ?? "nil"
            let escapedKey = escapeSwiftString(entry.key)

            if entry.parameters.isEmpty {
                let sig = "var:\(entry.swiftIdentifier)"
                guard seenSignatures.insert(sig).inserted else { continue }

                let sourceLoc = entry.localizations[entry.sourceLanguage] ?? entry.localizations["en"]
                let defaultVal = sourceLoc?.template ?? entry.key
                let escapedDefault = escapeSwiftString(defaultVal)

                var langPairs: [String] = []
                for lang in entry.localizations.keys.sorted() {
                    if let val = entry.localizations[lang]?.template {
                        langPairs.append("\"\(escapeSwiftString(lang))\": \"\(escapeSwiftString(val))\"")
                    }
                }
                let dictLiteral = langPairs.isEmpty ? "[:]" : "[\(langPairs.joined(separator: ", "))]"

                lines.append("    \(prefix)nonisolated static var \(entry.swiftIdentifier): LocalizedStringResource {")
                lines.append("        #if !canImport(Darwin)")
                lines.append("        LocalizedStringResource(\"\(escapedKey)\", defaultValue: \"\(escapedDefault)\", table: \(tableExpr), bundle: .atURL(_pikiStringBundle.bundleURL), _pikiLocalizations: \(dictLiteral))")
                lines.append("        #else")
                lines.append("        LocalizedStringResource(\"\(escapedKey)\", defaultValue: \"\(escapedDefault)\", table: \(tableExpr), bundle: .atURL(_pikiStringBundle.bundleURL))")
                lines.append("        #endif")
                lines.append("    }")
            } else {
                let paramList = entry.parameters.map { param -> String in
                    let extLabel = param.label.map(escapeSwiftLabel) ?? "_"
                    return "\(extLabel) arg\(param.position): \(param.swiftType)"
                }.joined(separator: ", ")
                let sig = "func:\(entry.swiftIdentifier)(\(entry.parameters.map { ($0.label ?? "_") + ":" + $0.swiftType }.joined(separator: ",")))"
                guard seenSignatures.insert(sig).inserted else { continue }

                lines.append("    \(prefix)nonisolated static func \(entry.swiftIdentifier)(\(paramList)) -> LocalizedStringResource {")
                lines.append("        #if !canImport(Darwin)")
                let argsDict = entry.parameters.map { "\($0.position): String(arg\($0.position))" }.joined(separator: ", ")
                lines.append("        let _args: [Int: String] = [\(argsDict)]")
                lines.append("        var _locs: [String: String] = [:]")

                let firstIntParam = entry.parameters.first(where: { $0.swiftType == "Int" })?.position ?? entry.parameters[0].position
                for lang in entry.localizations.keys.sorted() {
                    guard let loc = entry.localizations[lang] else { continue }
                    let escLang = escapeSwiftString(lang)
                    if let pluralVariants = loc.pluralVariants, !pluralVariants.isEmpty {
                        let varPairs = pluralVariants.keys.sorted().map { form in
                            "\"\(escapeSwiftString(form))\": \"\(escapeSwiftString(pluralVariants[form] ?? ""))\""
                        }.joined(separator: ", ")
                        lines.append("        do {")
                        lines.append("            let _t = _pikiFormatPlural(Int(arg\(firstIntParam)), variants: [\(varPairs)])")
                        lines.append("            _locs[\"\(escLang)\"] = _pikiFormatTemplate(_t, args: _args)")
                        lines.append("        }")
                    } else if let template = loc.template {
                        let escTpl = escapeSwiftString(template)
                        if loc.substitutions.isEmpty {
                            lines.append("        _locs[\"\(escLang)\"] = _pikiFormatTemplate(\"\(escTpl)\", args: _args)")
                        } else {
                            lines.append("        do {")
                            lines.append("            var _subs: [String: String] = [:]")
                            for subName in loc.substitutions.keys.sorted() {
                                guard let sub = loc.substitutions[subName] else { continue }
                                let subPairs = sub.pluralVariants.keys.sorted().map { form in
                                    "\"\(escapeSwiftString(form))\": \"\(escapeSwiftString(sub.pluralVariants[form] ?? ""))\""
                                }.joined(separator: ", ")
                                let argRef = entry.parameters.contains(where: { $0.position == sub.argNum })
                                    ? "arg\(sub.argNum)"
                                    : "arg\(firstIntParam)"
                                lines.append("            _subs[\"\(escapeSwiftString(subName))\"] = _pikiFormatPlural(Int(\(argRef)), variants: [\(subPairs)])")
                            }
                            lines.append("            _locs[\"\(escLang)\"] = _pikiFormatTemplate(\"\(escTpl)\", args: _args, subs: _subs)")
                            lines.append("        }")
                        }
                    }
                }

                let srcLang = escapeSwiftString(entry.sourceLanguage)
                lines.append("        let _def = _locs[\"\(srcLang)\"] ?? _locs[\"en\"] ?? \"\(escapedKey)\"")
                lines.append("        return LocalizedStringResource(\"\(escapedKey)\", defaultValue: _def, table: \(tableExpr), bundle: .atURL(_pikiStringBundle.bundleURL), _pikiLocalizations: _locs)")
                lines.append("        #else")
                lines.append("        return LocalizedStringResource(\"\(escapedKey)\", table: \(tableExpr), bundle: .atURL(_pikiStringBundle.bundleURL))")
                lines.append("        #endif")
                lines.append("    }")
            }
        }

        lines.append("}")
        lines.append("")
        return lines.joined(separator: "\n")
    }

    /// Scans `.xcstrings` at `sourcePath` and writes `GeneratedStringSymbols.swift` to `outputFilePath`.
    @discardableResult
    public func writeGeneratedSymbols(
        from sourcePath: String,
        to outputFilePath: String,
        bundleExpression: String = "Bundle.module",
        accessLevel: String = "internal"
    ) throws -> ScannedStringCatalog {
        let catalog = try scan(path: sourcePath)
        let swiftSource = generateSwiftSource(
            for: catalog,
            bundleExpression: bundleExpression,
            accessLevel: accessLevel
        )
        let parentDir = (outputFilePath as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: parentDir, withIntermediateDirectories: true)
        try swiftSource.write(toFile: outputFilePath, atomically: true, encoding: .utf8)
        return catalog
    }

    /// Writes `<lang>.lproj/<Table>.strings` files into `targetDir` so `Bundle.module.path(forResource:ofType: "lproj")`
    /// and `Bundle.localizedString(forKey:value:table:)` work natively on Linux without `xcstringstool`.
    /// Returns the sorted list of language codes emitted (e.g. `["en", "es"]`).
    @discardableResult
    public func writeLprojStringsFiles(for catalog: ScannedStringCatalog, into targetDir: String) throws -> [String] {
        // Group by (language, tableName) -> [(key, value)]
        var byLangTable: [String: [String: [(String, String)]]] = [:]
        for entry in catalog.entries {
            let tableName = entry.table ?? "Localizable"
            for (lang, loc) in entry.localizations {
                let value: String?
                if let t = loc.template, loc.substitutions.isEmpty {
                    value = t
                } else if let other = loc.pluralVariants?["other"] ?? loc.pluralVariants?["one"] {
                    value = other
                } else {
                    value = loc.template
                }
                if let value {
                    byLangTable[lang, default: [:]][tableName, default: []].append((entry.key, value))
                }
            }
        }

        let fm = FileManager.default
        let languages = byLangTable.keys.sorted()
        for lang in languages {
            let lprojDir = (targetDir as NSString).appendingPathComponent("\(lang).lproj")
            try fm.createDirectory(atPath: lprojDir, withIntermediateDirectories: true)
            for (tableName, pairs) in byLangTable[lang] ?? [:] {
                let stringsPath = (lprojDir as NSString).appendingPathComponent("\(tableName).strings")
                let sortedPairs = pairs.sorted { $0.0 < $1.0 }
                let content = sortedPairs.map { (k, v) in
                    "\"\(escapeSwiftString(k))\" = \"\(escapeSwiftString(v))\";"
                }.joined(separator: "\n") + "\n"
                try content.write(toFile: stringsPath, atomically: true, encoding: .utf8)
            }
        }
        return languages
    }

    // MARK: - Private `.xcstrings` Parsing

    private func discoverStringCatalogs(at root: String) -> [String] {
        let fm = FileManager.default
        if root.hasSuffix(".xcstrings") {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: root, isDirectory: &isDir), !isDir.boolValue {
                return [root]
            }
            return []
        }

        var found: [String] = []
        guard let enumerator = fm.enumerator(atPath: root) else { return [] }
        while let rel = enumerator.nextObject() as? String {
            let base = (rel as NSString).lastPathComponent
            if base == ".build" || base == ".git" || base == ".swiftpm" {
                enumerator.skipDescendants()
                continue
            }
            if base.hasSuffix(".xcstrings") {
                let full = (root as NSString).appendingPathComponent(rel)
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue {
                    found.append(full)
                }
            }
        }
        return found.sorted()
    }

    private func parseCatalog(at catalogPath: String) throws -> [StringCatalogEntry] {
        let data = try Data(contentsOf: URL(fileURLWithPath: catalogPath))
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let strings = json["strings"] as? [String: [String: Any]]
        else {
            return []
        }

        let sourceLanguage = (json["sourceLanguage"] as? String) ?? "en"
        let baseName = ((catalogPath as NSString).lastPathComponent as NSString).deletingPathExtension
        let table: String? = (baseName == "Localizable") ? nil : baseName

        var entries: [StringCatalogEntry] = []
        for key in strings.keys.sorted() {
            guard let rawEntry = strings[key] else { continue }
            var localizations: [String: StringCatalogLocalization] = [:]

            if let rawLocs = rawEntry["localizations"] as? [String: [String: Any]] {
                for (lang, rawLoc) in rawLocs {
                    let template = (rawLoc["stringUnit"] as? [String: Any])?["value"] as? String
                    let pluralVariants = parsePluralVariants(from: rawLoc["variations"] as? [String: Any])
                    var substitutions: [String: StringCatalogSubstitution] = [:]

                    if let rawSubs = rawLoc["substitutions"] as? [String: [String: Any]] {
                        for (subName, rawSub) in rawSubs {
                            let argNum = (rawSub["argNum"] as? Int) ?? 1
                            let fmt = (rawSub["formatSpecifier"] as? String) ?? "lld"
                            let subPlurals = parsePluralVariants(from: rawSub["variations"] as? [String: Any]) ?? [:]
                            substitutions[subName] = StringCatalogSubstitution(
                                name: subName,
                                argNum: argNum,
                                formatSpecifier: fmt,
                                pluralVariants: subPlurals
                            )
                        }
                    }

                    localizations[lang] = StringCatalogLocalization(
                        language: lang,
                        template: template,
                        pluralVariants: pluralVariants,
                        substitutions: substitutions
                    )
                }
            }

            // Ensure source language always has at least the key as fallback template if missing
            if localizations[sourceLanguage] == nil {
                localizations[sourceLanguage] = StringCatalogLocalization(
                    language: sourceLanguage,
                    template: key,
                    pluralVariants: nil,
                    substitutions: [:]
                )
            }

            let primaryLoc = localizations[sourceLanguage] ?? localizations["en"] ?? localizations.values.first
            let parameters = extractParameters(from: primaryLoc, fallbackKey: key)

            entries.append(StringCatalogEntry(
                key: key,
                swiftIdentifier: AssetCatalogGenerator.swiftIdentifier(from: key),
                table: table,
                sourceLanguage: sourceLanguage,
                parameters: parameters,
                localizations: localizations
            ))
        }

        return entries
    }

    private func parsePluralVariants(from variations: [String: Any]?) -> [String: String]? {
        guard let plural = variations?["plural"] as? [String: [String: Any]] else { return nil }
        var out: [String: String] = [:]
        for (form, dict) in plural {
            if let val = (dict["stringUnit"] as? [String: Any])?["value"] as? String {
                out[form] = val
            }
        }
        return out.isEmpty ? nil : out
    }

    private func extractParameters(from loc: StringCatalogLocalization?, fallbackKey: String) -> [StringCatalogParameter] {
        var byPos: [Int: StringCatalogParameter] = [:]

        // 1. Substitutions have explicit argNum + label
        if let loc {
            for (_, sub) in loc.substitutions {
                byPos[sub.argNum] = StringCatalogParameter(
                    position: sub.argNum,
                    label: sub.name,
                    swiftType: swiftType(forFormatSpecifier: sub.formatSpecifier),
                    isSubstitution: true
                )
            }
        }

        // 2. Scan primary template (or plural "other"/"one") for format specifiers
        let templateToScan: String
        if let t = loc?.template, !t.isEmpty {
            templateToScan = t
        } else if let other = loc?.pluralVariants?["other"] ?? loc?.pluralVariants?["one"] {
            templateToScan = other
        } else {
            templateToScan = fallbackKey
        }

        let pattern = #"%(?:(\d+)\$)?(?:#@([A-Za-z0-9_]+)@|([0-9.*+\-# ]*(?:ll|l|h|hh|z|t|j)?[@diouxXfFeEgGaAcCsSp%]))"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = templateToScan as NSString
            var nextSeq = 1
            for match in regex.matches(in: templateToScan, range: NSRange(location: 0, length: ns.length)) {
                let posRange = match.range(at: 1)
                let subRange = match.range(at: 2)
                let specRange = match.range(at: 3)

                if specRange.location != NSNotFound {
                    let spec = ns.substring(with: specRange)
                    if spec == "%" { continue }
                    let pos: Int
                    if posRange.location != NSNotFound, let p = Int(ns.substring(with: posRange)) {
                        pos = p
                    } else {
                        pos = nextSeq
                        nextSeq += 1
                    }
                    if byPos[pos] == nil {
                        byPos[pos] = StringCatalogParameter(
                            position: pos,
                            label: nil,
                            swiftType: swiftType(forFormatSpecifier: spec),
                            isSubstitution: false
                        )
                    }
                } else if subRange.location != NSNotFound {
                    let subName = ns.substring(with: subRange)
                    let pos: Int
                    if posRange.location != NSNotFound, let p = Int(ns.substring(with: posRange)) {
                        pos = p
                    } else {
                        pos = nextSeq
                        nextSeq += 1
                    }
                    if byPos[pos] == nil {
                        byPos[pos] = StringCatalogParameter(
                            position: pos,
                            label: subName,
                            swiftType: "Int",
                            isSubstitution: true
                        )
                    }
                }
            }
        }

        return byPos.keys.sorted().compactMap { byPos[$0] }
    }

    private func swiftType(forFormatSpecifier spec: String) -> String {
        guard let last = spec.last else { return "String" }
        switch last {
        case "@", "s", "S", "c", "C":
            return "String"
        case "d", "i", "u", "o", "x", "X":
            return "Int"
        case "f", "F", "e", "E", "g", "G", "a", "A":
            return "Double"
        default:
            return "String"
        }
    }

    private func escapeSwiftLabel(_ label: String) -> String {
        let keywords: Set<String> = [
            "associatedtype", "class", "deinit", "enum", "extension", "fileprivate", "func",
            "import", "init", "inout", "internal", "let", "open", "operator", "private",
            "precedencegroup", "protocol", "public", "rethrows", "static", "struct",
            "subscript", "typealias", "var", "break", "case", "catch", "continue", "default",
            "defer", "do", "else", "fallthrough", "for", "guard", "if", "in", "repeat",
            "return", "throw", "switch", "where", "while", "as", "false", "is", "nil",
            "self", "Self", "super", "throws", "true", "try", "Any"
        ]
        return keywords.contains(label) ? "`\(label)`" : label
    }

    private func escapeSwiftString(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
    }
}
