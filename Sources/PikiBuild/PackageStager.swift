import Foundation
import PikiProtocol

public struct StagedPackage: Codable, Equatable, Sendable {
    public let originalPath: String
    public let stagedPath: String
    public let stagingRoot: String
    public let stagedPackagePaths: [String: String]
    public let generatedFiles: [String]
    public let transformedFileCount: Int

    public init(
        originalPath: String,
        stagedPath: String,
        stagingRoot: String,
        stagedPackagePaths: [String: String],
        generatedFiles: [String],
        transformedFileCount: Int
    ) {
        self.originalPath = originalPath
        self.stagedPath = stagedPath
        self.stagingRoot = stagingRoot
        self.stagedPackagePaths = stagedPackagePaths
        self.generatedFiles = generatedFiles
        self.transformedFileCount = transformedFileCount
    }
}

/// Mirrors a local SwiftPM package (and its transitive local `.package(path:)` dependencies)
/// into `~/.piki/cache/staged/<hash>/` without ever modifying the original repository.
///
/// While staging, it:
/// 1. Preserves relative inter-package paths (e.g. `../DesignKit`, `../CoreAPI`).
/// 2. Resolves symlinks to their real absolute targets so external links (e.g. `openapi.json`) remain valid.
/// 3. Generates `PikiGeneratedAssetSymbols.swift` for `.xcassets` catalogs.
/// 4. Generates `PikiGeneratedStringSymbols.swift` (and `.lproj/*.strings` on Linux) for `.xcstrings` catalogs.
/// 5. Expands SwiftUI `@Entry` declarations and (on Linux) lowers `@objc`/`#selector` syntax in staged copies only.
public struct PackageStager: Sendable {
    public let registry: SimRegistry
    public let lowerObjCInterop: Bool

    public init(registry: SimRegistry = SimRegistry(), lowerObjCInterop: Bool? = nil) {
        self.registry = registry
        #if os(Linux)
        self.lowerObjCInterop = lowerObjCInterop ?? true
        #else
        self.lowerObjCInterop = lowerObjCInterop ?? false
        #endif
    }

    /// Stages `packagePath` and all of its transitive local `.package(path:)` dependencies.
    public func stage(packagePath: String) throws -> StagedPackage {
        let stdTarget = BuildPathUtils.standardize(packagePath)
        let closure = discoverLocalPackageClosure(startingAt: [stdTarget])
        return try stageClosure(closure, primaryPackagePath: stdTarget)
    }

    /// Stages a set of packages (plus their transitive local dependencies) into a single shared staging root.
    public func stageAll(packagePaths: [String]) throws -> [String: StagedPackage] {
        let stdTargets = packagePaths.map(BuildPathUtils.standardize)
        guard let first = stdTargets.first else { return [:] }
        let closure = discoverLocalPackageClosure(startingAt: stdTargets)
        let staged = try stageClosure(closure, primaryPackagePath: first)

        var byOriginal: [String: StagedPackage] = [:]
        for orig in stdTargets {
            if let mapped = staged.stagedPackagePaths[orig] {
                byOriginal[orig] = StagedPackage(
                    originalPath: orig,
                    stagedPath: mapped,
                    stagingRoot: staged.stagingRoot,
                    stagedPackagePaths: staged.stagedPackagePaths,
                    generatedFiles: staged.generatedFiles,
                    transformedFileCount: staged.transformedFileCount
                )
            }
        }
        return byOriginal
    }

    // MARK: - Transitive Local Dependency Discovery

    private func discoverLocalPackageClosure(startingAt roots: [String]) -> [String] {
        let fm = FileManager.default
        var visited = Set<String>()
        var queue = roots
        var ordered: [String] = []

        while !queue.isEmpty {
            let current = BuildPathUtils.standardize(queue.removeFirst())
            guard visited.insert(current).inserted else { continue }
            let manifestPath = (current as NSString).appendingPathComponent("Package.swift")
            guard fm.fileExists(atPath: manifestPath) else { continue }
            ordered.append(current)

            guard let content = try? String(contentsOfFile: manifestPath, encoding: .utf8) else { continue }
            for relDep in extractLocalPackagePaths(from: content) {
                let depPath = BuildPathUtils.standardize((current as NSString).appendingPathComponent(relDep))
                if !visited.contains(depPath) {
                    queue.append(depPath)
                }
            }
        }

        return ordered.sorted()
    }

    private func extractLocalPackagePaths(from manifestContent: String) -> [String] {
        // Matches `.package(path: "../OtherPkg")` and `.package(name: "Foo", path: "../OtherPkg")`
        let pattern = #"\.package\s*\([^)]*\bpath\s*:\s*"([^"]+)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = manifestContent as NSString
        return regex.matches(in: manifestContent, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1))
        }
    }

    private func lowestCommonAncestor(of paths: [String]) -> String {
        guard let first = paths.first else { return "/" }
        var common = (first as NSString).pathComponents
        for path in paths.dropFirst() {
            let comps = (path as NSString).pathComponents
            var matchLen = 0
            while matchLen < common.count && matchLen < comps.count && common[matchLen] == comps[matchLen] {
                matchLen += 1
            }
            common = Array(common.prefix(matchLen))
        }
        if common.isEmpty { return "/" }
        // If all paths are the same single package, use its parent so the package keeps its own directory name.
        let joined = NSString.path(withComponents: common)
        if paths.count == 1 && joined == first {
            return (first as NSString).deletingLastPathComponent
        }
        return joined
    }

    private func findRepoRoot(above path: String) -> String? {
        let fm = FileManager.default
        var current = BuildPathUtils.standardize(path)
        for _ in 0..<12 {
            let gitPath = (current as NSString).appendingPathComponent(".git")
            if fm.fileExists(atPath: gitPath) {
                return current
            }
            let parent = (current as NSString).deletingLastPathComponent
            if parent == current || parent.isEmpty { break }
            current = parent
        }
        return nil
    }

    private func symlinkRepoSiblings(from repoRoot: String, downTo commonRoot: String, stagingRoot: String) throws {
        let fm = FileManager.default
        guard commonRoot.hasPrefix(repoRoot) else { return }
        let rel = commonRoot == repoRoot ? "" : String(commonRoot.dropFirst(repoRoot.count + 1))
        let components = rel.isEmpty ? [] : rel.split(separator: "/").map(String.init)

        var realDir = repoRoot
        var stagedDir = stagingRoot
        for comp in components {
            try fm.createDirectory(atPath: stagedDir, withIntermediateDirectories: true)
            if let entries = try? fm.contentsOfDirectory(atPath: realDir) {
                for entry in entries {
                    if entry == comp || Self.skippedDirectoryNames.contains(entry) { continue }
                    let srcEntry = (realDir as NSString).appendingPathComponent(entry)
                    let dstEntry = (stagedDir as NSString).appendingPathComponent(entry)
                    let target = URL(fileURLWithPath: srcEntry).resolvingSymlinksInPath().path
                    if let attrs = try? fm.attributesOfItem(atPath: dstEntry) {
                        if (attrs[.type] as? FileAttributeType) == .typeSymbolicLink,
                           let existing = try? fm.destinationOfSymbolicLink(atPath: dstEntry),
                           existing == target
                        {
                            continue
                        }
                        try? fm.removeItem(atPath: dstEntry)
                    }
                    try? fm.createSymbolicLink(atPath: dstEntry, withDestinationPath: target)
                }
            }
            realDir = (realDir as NSString).appendingPathComponent(comp)
            stagedDir = (stagedDir as NSString).appendingPathComponent(comp)
        }
        try fm.createDirectory(atPath: stagedDir, withIntermediateDirectories: true)
    }

    // MARK: - Staging Engine

    private func stageClosure(_ packagePaths: [String], primaryPackagePath: String) throws -> StagedPackage {
        let commonRoot = lowestCommonAncestor(of: packagePaths)
        let repoRoot = findRepoRoot(above: commonRoot)
        let anchorRoot = repoRoot ?? commonRoot
        let rootHash = String(PikiHasher.sha256Hex(Data("piki-stage-v2|\(anchorRoot)|\(lowerObjCInterop)".utf8)).prefix(16))
        let canonicalCache = URL(fileURLWithPath: registry.cacheDir).resolvingSymlinksInPath().path
        let stagingRoot = ((canonicalCache as NSString).appendingPathComponent("staged") as NSString)
            .appendingPathComponent(rootHash)

        let fm = FileManager.default
        try fm.createDirectory(atPath: stagingRoot, withIntermediateDirectories: true)

        if let repoRoot {
            try symlinkRepoSiblings(from: repoRoot, downTo: commonRoot, stagingRoot: stagingRoot)
        }

        var stagedMap: [String: String] = [:]
        var generatedFiles: [String] = []
        var transformedCount = 0

        for origPkg in packagePaths {
            let rel: String
            if origPkg.hasPrefix(anchorRoot + "/") {
                rel = String(origPkg.dropFirst(anchorRoot.count + 1))
            } else {
                rel = (origPkg as NSString).lastPathComponent
            }
            let stagedPkg = (stagingRoot as NSString).appendingPathComponent(rel)
            stagedMap[origPkg] = stagedPkg

            var keepPaths = Set<String>()
            try mirrorDirectory(
                from: origPkg,
                to: stagedPkg,
                keepPaths: &keepPaths,
                transformedCount: &transformedCount
            )

            // Generate asset & string symbols for every target directory inside Sources/
            let (pkgGenerated, lprojAdditions) = try generateCatalogSymbols(in: stagedPkg, keepPaths: &keepPaths)
            generatedFiles.append(contentsOf: pkgGenerated)

            // Patch staged Package.swift (lproj resources on Linux + .macOS(.v15) host platform on macOS)
            let stagedManifest = (stagedPkg as NSString).appendingPathComponent("Package.swift")
            if let manifestText = try? String(contentsOfFile: stagedManifest, encoding: .utf8) {
                var patched = manifestText
                if !lprojAdditions.isEmpty {
                    patched = patchManifestForLprojResources(patched, additions: lprojAdditions)
                }
                #if os(macOS)
                patched = patchManifestForMacOSHost(patched)
                #endif
                if patched != manifestText {
                    try writeIfChanged(content: patched, to: stagedManifest)
                }
            }

            // Remove stale files from prior staging runs that no longer exist in source or generated outputs
            pruneStaleEntries(in: stagedPkg, keeping: keepPaths)
        }

        let primaryStaged = stagedMap[primaryPackagePath] ?? primaryPackagePath
        return StagedPackage(
            originalPath: primaryPackagePath,
            stagedPath: primaryStaged,
            stagingRoot: stagingRoot,
            stagedPackagePaths: stagedMap,
            generatedFiles: generatedFiles.sorted(),
            transformedFileCount: transformedCount
        )
    }

    private static let skippedDirectoryNames: Set<String> = [
        ".build", ".git", ".swiftpm", "DerivedData", ".DS_Store",
    ]

    private func mirrorDirectory(
        from srcDir: String,
        to dstDir: String,
        keepPaths: inout Set<String>,
        transformedCount: inout Int
    ) throws {
        let fm = FileManager.default
        try fm.createDirectory(atPath: dstDir, withIntermediateDirectories: true)
        keepPaths.insert(dstDir)

        let entries = try fm.contentsOfDirectory(atPath: srcDir).sorted()
        for entry in entries {
            if Self.skippedDirectoryNames.contains(entry) { continue }
            let srcPath = (srcDir as NSString).appendingPathComponent(entry)
            let dstPath = (dstDir as NSString).appendingPathComponent(entry)

            let attrs = try fm.attributesOfItem(atPath: srcPath)
            let fileType = attrs[.type] as? FileAttributeType

            if fileType == .typeSymbolicLink {
                // Preserve symlinks by pointing to their real resolved absolute path
                let resolvedTarget = URL(fileURLWithPath: srcPath).resolvingSymlinksInPath().path
                keepPaths.insert(dstPath)
                if let existingAttrs = try? fm.attributesOfItem(atPath: dstPath) {
                    let existingType = existingAttrs[.type] as? FileAttributeType
                    if existingType == .typeSymbolicLink,
                       let existingDest = try? fm.destinationOfSymbolicLink(atPath: dstPath),
                       existingDest == resolvedTarget
                    {
                        continue
                    }
                    try? fm.removeItem(atPath: dstPath)
                }
                try fm.createSymbolicLink(atPath: dstPath, withDestinationPath: resolvedTarget)
                continue
            }

            if fileType == .typeDirectory {
                try mirrorDirectory(
                    from: srcPath,
                    to: dstPath,
                    keepPaths: &keepPaths,
                    transformedCount: &transformedCount
                )
                continue
            }

            keepPaths.insert(dstPath)

            // Regular file: transform .swift files (except Package.swift)
            if entry.hasSuffix(".swift") && entry != "Package.swift" {
                let raw = try String(contentsOfFile: srcPath, encoding: .utf8)
                let transformed = Self.transformSwiftSource(raw, lowerObjCInterop: lowerObjCInterop)
                if transformed != raw {
                    transformedCount += 1
                }
                try writeIfChanged(content: transformed, to: dstPath)
            } else {
                try copyFileIfChanged(from: srcPath, to: dstPath)
            }
        }
    }

    private func generateCatalogSymbols(
        in stagedPkg: String,
        keepPaths: inout Set<String>
    ) throws -> (generated: [String], lprojAdditions: [String: [String]]) {
        let fm = FileManager.default
        let sourcesDir = (stagedPkg as NSString).appendingPathComponent("Sources")
        guard let targetNames = try? fm.contentsOfDirectory(atPath: sourcesDir).sorted() else {
            return ([], [:])
        }

        let manifestPath = (stagedPkg as NSString).appendingPathComponent("Package.swift")
        let manifestContent = (try? String(contentsOfFile: manifestPath, encoding: .utf8)) ?? ""
        let assetGen = AssetCatalogGenerator()
        let stringGen = StringCatalogGenerator()

        var generated: [String] = []
        var lprojAdditions: [String: [String]] = [:]

        for targetName in targetNames {
            guard !targetName.hasPrefix(".") else { continue }
            let targetDir = (sourcesDir as NSString).appendingPathComponent(targetName)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: targetDir, isDirectory: &isDir), isDir.boolValue else { continue }

            let hasResourcesInManifest = manifestContent.contains("resources:")
            let bundleExpr = hasResourcesInManifest ? "Bundle.module" : "Bundle.main"

            // 1. Asset catalogs (.xcassets) — always generated because SwiftPM does not emit SwiftUI ImageResource symbols
            let assetCatalog = try assetGen.scan(path: targetDir)
            if !assetCatalog.isEmpty {
                let outFile = (targetDir as NSString).appendingPathComponent("PikiGeneratedAssetSymbols.swift")
                let code = assetGen.generateSwiftSource(
                    for: assetCatalog,
                    bundleExpression: bundleExpr,
                    accessLevel: "internal"
                )
                try writeIfChanged(content: code, to: outFile)
                keepPaths.insert(outFile)
                generated.append(outFile)
            }

            // 2. String catalogs (.xcstrings) — on macOS, Xcode SwiftPM emits string symbols natively
            #if !os(macOS)
            let stringCatalog = try stringGen.scan(path: targetDir)
            if !stringCatalog.isEmpty {
                let outFile = (targetDir as NSString).appendingPathComponent("PikiGeneratedStringSymbols.swift")
                let code = stringGen.generateSwiftSource(
                    for: stringCatalog,
                    bundleExpression: bundleExpr,
                    accessLevel: "internal"
                )
                try writeIfChanged(content: code, to: outFile)
                keepPaths.insert(outFile)
                generated.append(outFile)

                #if os(Linux)
                // Emit <lang>.lproj/*.strings so Bundle.module.path(forResource:ofType:"lproj") works on Linux
                let languages = try stringGen.writeLprojStringsFiles(for: stringCatalog, into: targetDir)
                if !languages.isEmpty {
                    for lang in languages {
                        let lprojDir = (targetDir as NSString).appendingPathComponent("\(lang).lproj")
                        keepPaths.insert(lprojDir)
                        if let files = try? fm.contentsOfDirectory(atPath: lprojDir) {
                            for f in files {
                                keepPaths.insert((lprojDir as NSString).appendingPathComponent(f))
                            }
                        }
                    }
                    // Record per-xcstrings filename -> lproj folders to wire into Package.swift
                    for catalogPath in stringCatalog.catalogPaths {
                        let fileName = (catalogPath as NSString).lastPathComponent
                        lprojAdditions[fileName] = languages.map { "\($0).lproj" }
                    }
                }
                #endif
            }
            #endif
        }

        return (generated, lprojAdditions)
    }

    private func patchManifestForLprojResources(_ manifest: String, additions: [String: [String]]) -> String {
        var result = manifest
        for (xcstringsName, lprojs) in additions {
            let needle = ".process(\"\(xcstringsName)\")"
            guard result.contains(needle) else { continue }
            var entries: [String] = []
            for lproj in lprojs {
                let entry = ".process(\"\(lproj)\")"
                if !result.contains(entry) {
                    entries.append(entry)
                }
            }
            if !entries.isEmpty {
                let replacement = (entries + [needle]).joined(separator: ", ")
                result = result.replacingOccurrences(of: needle, with: replacement)
            }
        }
        return result
    }

    /// Ensures staged iOS-only SwiftPM packages declare a host-compatible `.macOS(...)` platform on macOS
    /// so Swift 6.2 APIs (`Synchronization.Mutex`, `Observation`, `isiOSAppOnVision`, etc.) compile cleanly.
    private func patchManifestForMacOSHost(_ manifest: String) -> String {
        guard !manifest.contains(".macOS(") else { return manifest }
        let macPlatform = ".macOS(\"\(SDKCompiler.hostMacOSDeploymentTarget)\")"
        // Case 1: `platforms: [ ... ]` exists — insert `.macOS(...), ` right after `[`
        if let range = manifest.range(of: #"platforms\s*:\s*\["#, options: .regularExpression) {
            var out = manifest
            out.insert(contentsOf: "\(macPlatform), ", at: range.upperBound)
            return out
        }
        // Case 2: No `platforms:` argument — insert after `name: "...",` inside `Package(`
        if let range = manifest.range(of: #"name\s*:\s*"[^"]+"\s*,"#, options: .regularExpression) {
            var out = manifest
            out.insert(contentsOf: "\n  platforms: [\(macPlatform)],", at: range.upperBound)
            return out
        }
        return manifest
    }

    private func writeIfChanged(content: String, to path: String) throws {
        let newData = Data(content.utf8)
        if let existing = try? Data(contentsOf: URL(fileURLWithPath: path)), existing == newData {
            return
        }
        try newData.write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    private func copyFileIfChanged(from src: String, to dst: String) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: dst),
           let srcAttrs = try? fm.attributesOfItem(atPath: src),
           let dstAttrs = try? fm.attributesOfItem(atPath: dst),
           let srcSize = srcAttrs[.size] as? NSNumber,
           let dstSize = dstAttrs[.size] as? NSNumber,
           srcSize == dstSize,
           let srcData = try? Data(contentsOf: URL(fileURLWithPath: src)),
           let dstData = try? Data(contentsOf: URL(fileURLWithPath: dst)),
           srcData == dstData
        {
            return
        }
        if fm.fileExists(atPath: dst) {
            try? fm.removeItem(atPath: dst)
        }
        try fm.copyItem(atPath: src, toPath: dst)
    }

    private func pruneStaleEntries(in dir: String, keeping keepPaths: Set<String>) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { return }
        for entry in entries {
            if Self.skippedDirectoryNames.contains(entry) { continue }
            let full = (dir as NSString).appendingPathComponent(entry)
            if !keepPaths.contains(full) {
                try? fm.removeItem(atPath: full)
            } else {
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue {
                    // Don't recurse into symlinks
                    if let attrs = try? fm.attributesOfItem(atPath: full),
                       (attrs[.type] as? FileAttributeType) != .typeSymbolicLink
                    {
                        pruneStaleEntries(in: full, keeping: keepPaths)
                    }
                }
            }
        }
    }

    // MARK: - Swift Source Transformations (Staged Copy Only)

    public static func transformSwiftSource(_ source: String, lowerObjCInterop: Bool) -> String {
        var result = source
        if result.contains("@Entry") {
            result = expandEntryMacros(in: result)
        }
        if lowerObjCInterop {
            if result.contains("@objc") || result.contains("#selector") {
                result = lowerObjCSyntax(in: result)
            }
            if result.contains("?(") {
                result = lowerObjCOptionalDelegateCalls(in: result)
            }
            if result.contains("override ") && result.contains("extension ") {
                result = guardExtensionOverrides(in: result)
            }
        }
        return result
    }

    /// Expands SwiftUI `@Entry` property declarations inside `extension EnvironmentValues`
    /// into explicit `EnvironmentKey` structs + computed `get`/`set` properties.
    public static func expandEntryMacros(in source: String) -> String {
        let lines = source.components(separatedBy: "\n")
        // Matches: <indent>@Entry [access] var <name>[: <Type>] [= <defaultExpr>]
        let pattern = #"^(\s*)@Entry\s+((?:(?:public|internal|fileprivate|private|package)\s+)?)(?:nonisolated\s+)?var\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::\s*([^=]+?))?\s*(?:=\s*(.+?))?\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }

        var out: [String] = []
        out.reserveCapacity(lines.count)

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("@Entry") else {
                out.append(line)
                continue
            }

            let ns = line as NSString
            guard let match = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else {
                out.append(line)
                continue
            }

            let indent = ns.substring(with: match.range(at: 1))
            let access = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
            let name = ns.substring(with: match.range(at: 3))
            let explicitType: String? = match.range(at: 4).location != NSNotFound
                ? ns.substring(with: match.range(at: 4)).trimmingCharacters(in: .whitespaces)
                : nil
            let explicitDefault: String? = match.range(at: 5).location != NSNotFound
                ? ns.substring(with: match.range(at: 5)).trimmingCharacters(in: .whitespaces)
                : nil

            let resolvedType = explicitType ?? inferSwiftType(from: explicitDefault ?? "")
            let resolvedDefault = explicitDefault ?? "nil"
            let keyName = "__PikiEntryKey_\(name)"
            let accessPrefix = access.isEmpty ? "" : "\(access) "

            if let resolvedType {
                out.append("\(indent)private struct \(keyName): EnvironmentKey {")
                out.append("\(indent)  nonisolated static var defaultValue: \(resolvedType) { \(resolvedDefault) }")
                out.append("\(indent)}")
                out.append("\(indent)\(accessPrefix)var \(name): \(resolvedType) {")
                out.append("\(indent)  get { self[\(keyName).self] }")
                out.append("\(indent)  set { self[\(keyName).self] = newValue }")
                out.append("\(indent)}")
            } else {
                // Fallback when type cannot be statically inferred: match key visibility to property
                out.append("\(indent)\(accessPrefix)struct \(keyName): EnvironmentKey {")
                out.append("\(indent)  nonisolated static let defaultValue = \(resolvedDefault)")
                out.append("\(indent)}")
                out.append("\(indent)\(accessPrefix)var \(name): \(keyName).Value {")
                out.append("\(indent)  get { self[\(keyName).self] }")
                out.append("\(indent)  set { self[\(keyName).self] = newValue }")
                out.append("\(indent)}")
            }
        }

        return out.joined(separator: "\n")
    }

    private static func inferSwiftType(from expr: String) -> String? {
        let e = expr.trimmingCharacters(in: .whitespaces)
        if e == "true" || e == "false" { return "Bool" }
        if e.hasPrefix("\"") && e.hasSuffix("\"") { return "String" }
        if Int(e) != nil { return "Int" }
        if Double(e) != nil { return "Double" }
        // `TypeName.member` (e.g. `BarAxis.horizontal`)
        if let dotIdx = e.firstIndex(of: "."), dotIdx > e.startIndex {
            let prefix = String(e[..<dotIdx])
            if let first = prefix.first, first.isUppercase,
               prefix.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" })
            {
                return prefix
            }
        }
        // `TypeName(...)` (e.g. `MyConfig()`)
        if let parenIdx = e.firstIndex(of: "("), parenIdx > e.startIndex {
            let prefix = String(e[..<parenIdx])
            if let first = prefix.first, first.isUppercase,
               prefix.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." })
            {
                return prefix
            }
        }
        return nil
    }

    /// Lowers Objective-C interop syntax (`@objc`, `@objc(...)`, `@objcMembers`, `#selector(...)`)
    /// for Linux Swift builds where `-disable-objc-interop` is active.
    public static func lowerObjCSyntax(in source: String) -> String {
        let chars = Array(source)
        let n = chars.count
        var out = ""
        out.reserveCapacity(n)

        var i = 0
        var inLineComment = false
        var blockCommentDepth = 0
        var inString = false
        var inMultilineString = false

        func startsWith(_ literal: String, at index: Int) -> Bool {
            let litChars = Array(literal)
            guard index + litChars.count <= n else { return false }
            for k in 0..<litChars.count {
                if chars[index + k] != litChars[k] { return false }
            }
            return true
        }

        while i < n {
            let ch = chars[i]

            if inLineComment {
                out.append(ch)
                if ch == "\n" { inLineComment = false }
                i += 1
                continue
            }

            if blockCommentDepth > 0 {
                if ch == "/" && i + 1 < n && chars[i + 1] == "*" {
                    blockCommentDepth += 1
                    out.append("/*")
                    i += 2
                    continue
                }
                if ch == "*" && i + 1 < n && chars[i + 1] == "/" {
                    blockCommentDepth -= 1
                    out.append("*/")
                    i += 2
                    continue
                }
                out.append(ch)
                i += 1
                continue
            }

            if inMultilineString {
                if ch == "\\" && i + 1 < n {
                    out.append(ch)
                    out.append(chars[i + 1])
                    i += 2
                    continue
                }
                if startsWith("\"\"\"", at: i) {
                    inMultilineString = false
                    out.append("\"\"\"")
                    i += 3
                    continue
                }
                out.append(ch)
                i += 1
                continue
            }

            if inString {
                if ch == "\\" && i + 1 < n {
                    out.append(ch)
                    out.append(chars[i + 1])
                    i += 2
                    continue
                }
                if ch == "\"" {
                    inString = false
                }
                out.append(ch)
                i += 1
                continue
            }

            // Detect comments & strings
            if ch == "/" && i + 1 < n && chars[i + 1] == "/" {
                inLineComment = true
                out.append("//")
                i += 2
                continue
            }
            if ch == "/" && i + 1 < n && chars[i + 1] == "*" {
                blockCommentDepth = 1
                out.append("/*")
                i += 2
                continue
            }
            if startsWith("\"\"\"", at: i) {
                inMultilineString = true
                out.append("\"\"\"")
                i += 3
                continue
            }
            if ch == "\"" {
                inString = true
                out.append(ch)
                i += 1
                continue
            }

            // 1. Strip `@objcMembers` or `@objc` / `@objc(...)`
            if ch == "@" && (startsWith("@objcMembers", at: i) || startsWith("@objc", at: i)) {
                let isMembers = startsWith("@objcMembers", at: i)
                let len = isMembers ? 12 : 5
                let nextIdx = i + len
                let boundaryOK = nextIdx >= n || !(chars[nextIdx].isLetter || chars[nextIdx].isNumber || chars[nextIdx] == "_")
                if boundaryOK {
                    var j = nextIdx
                    if !isMembers && j < n && chars[j] == "(" {
                        var depth = 0
                        while j < n {
                            if chars[j] == "(" { depth += 1 }
                            else if chars[j] == ")" {
                                depth -= 1
                                j += 1
                                if depth == 0 { break }
                                continue
                            }
                            j += 1
                        }
                    }
                    // Consume a single trailing space if present so formatting stays clean
                    if j < n && chars[j] == " " {
                        j += 1
                    }
                    i = j
                    continue
                }
            }

            // 2. Rewrite `#selector(...)` -> `Selector("...")`
            if ch == "#" && startsWith("#selector", at: i) {
                var j = i + 9
                while j < n && chars[j] == " " { j += 1 }
                if j < n && chars[j] == "(" {
                    let argStart = j + 1
                    var depth = 0
                    while j < n {
                        if chars[j] == "(" { depth += 1 }
                        else if chars[j] == ")" {
                            depth -= 1
                            if depth == 0 { break }
                        }
                        j += 1
                    }
                    if j < n && chars[j] == ")" {
                        let inner = String(chars[argStart..<j])
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                            .replacingOccurrences(of: "\\", with: "\\\\")
                            .replacingOccurrences(of: "\"", with: "\\\"")
                        out.append("Selector(\"\(inner)\")")
                        i = j + 1
                        continue
                    }
                }
            }

            out.append(ch)
            i += 1
        }

        return out
    }

    /// Lowers `@objc optional` UIKit delegate method calls (e.g. `delegate?.gestureRecognizer?(...)`)
    /// to direct protocol method calls on Linux where `@objc optional` is unavailable.
    public static func lowerObjCOptionalDelegateCalls(in source: String) -> String {
        let optionalMethods = [
            "gestureRecognizer",
            "gestureRecognizerShouldBegin",
            "textField",
            "textFieldDidBeginEditing",
            "textFieldDidEndEditing",
            "textFieldShouldReturn",
            "scrollViewDidScroll",
            "contextMenuInteraction",
        ]
        var result = source
        for method in optionalMethods {
            result = result.replacingOccurrences(of: ".\(method)?(", with: ".\(method)(")
        }
        return result
    }

    /// Guards ObjC-only `override` methods declared inside `extension` blocks (e.g. `extension UIWindow { override open func motionEnded ... }`)
    /// with `#if canImport(ObjectiveC)` on Linux where overriding in extensions is disallowed.
    public static func guardExtensionOverrides(in source: String) -> String {
        let lines = source.components(separatedBy: "\n")
        var out: [String] = []
        var i = 0
        var inExtension = false
        var extBraceDepth = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if !inExtension && trimmed.hasPrefix("extension ") && trimmed.contains("{") {
                inExtension = true
                extBraceDepth = countBraceDelta(line)
                out.append(line)
                i += 1
                continue
            }

            if inExtension {
                if extBraceDepth == 1 && (trimmed.hasPrefix("override ") || trimmed.hasPrefix("open override ") || trimmed.hasPrefix("public override ")) {
                    // Guard this entire method body until its closing brace
                    out.append("#if canImport(ObjectiveC)")
                    var methodDepth = 0
                    var started = false
                    while i < lines.count {
                        let mLine = lines[i]
                        out.append(mLine)
                        let delta = countBraceDelta(mLine)
                        if mLine.contains("{") { started = true }
                        methodDepth += delta
                        i += 1
                        if started && methodDepth <= 0 {
                            break
                        }
                    }
                    out.append("#endif")
                    continue
                }
                extBraceDepth += countBraceDelta(line)
                if extBraceDepth <= 0 {
                    inExtension = false
                    extBraceDepth = 0
                }
            }

            out.append(line)
            i += 1
        }
        return out.joined(separator: "\n")
    }

    private static func countBraceDelta(_ line: String) -> Int {
        var delta = 0
        var inStr = false
        var prev: Character = "\0"
        for ch in line {
            if ch == "\"" && prev != "\\" { inStr.toggle() }
            if !inStr {
                if ch == "{" { delta += 1 }
                else if ch == "}" { delta -= 1 }
            }
            prev = ch
        }
        return delta
    }
}
