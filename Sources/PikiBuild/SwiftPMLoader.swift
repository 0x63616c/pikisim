import Foundation

public enum SwiftPMTargetKind: String, Codable, Sendable, Equatable {
    case executable
    case regular
    case test
    case plugin
    case macro
    case binary
}

public struct SwiftPMTarget: Codable, Sendable, Equatable {
    public let name: String
    public let kind: SwiftPMTargetKind
    public let path: String
    public let swiftFiles: [String]
    public let dependencies: [String]

    public var isExecutable: Bool { kind == .executable }
    public var isTest: Bool { kind == .test }

    public init(
        name: String,
        kind: SwiftPMTargetKind,
        path: String,
        swiftFiles: [String],
        dependencies: [String] = []
    ) {
        self.name = name
        self.kind = kind
        self.path = path
        self.swiftFiles = swiftFiles
        self.dependencies = dependencies
    }
}

public struct SwiftPMDependency: Codable, Sendable, Equatable {
    public let name: String?
    public let path: String?
    public let url: String?

    public init(name: String? = nil, path: String? = nil, url: String? = nil) {
        self.name = name
        self.path = path
        self.url = url
    }
}

public struct SwiftPMPackageModel: Codable, Sendable, Equatable {
    public let name: String
    public let rootDir: String
    public let manifestPath: String
    public let targets: [SwiftPMTarget]
    public let dependencies: [SwiftPMDependency]

    public var executableTargets: [SwiftPMTarget] {
        targets.filter(\.isExecutable)
    }

    public var libraryTargets: [SwiftPMTarget] {
        targets.filter { $0.kind == .regular }
    }

    public var nonTestTargets: [SwiftPMTarget] {
        targets.filter { !$0.isTest }
    }

    public init(
        name: String,
        rootDir: String,
        manifestPath: String,
        targets: [SwiftPMTarget],
        dependencies: [SwiftPMDependency] = []
    ) {
        self.name = name
        self.rootDir = rootDir
        self.manifestPath = manifestPath
        self.targets = targets
        self.dependencies = dependencies
    }
}

public enum SwiftPMLoaderError: Error, LocalizedError, Sendable {
    case manifestNotFound(String)
    case parseFailed(String)

    public var errorDescription: String? {
        switch self {
        case .manifestNotFound(let path):
            return "Package.swift not found in '\(path)'"
        case .parseFailed(let detail):
            return "Failed to parse Package.swift: \(detail)"
        }
    }
}

public struct SwiftPMLoader: Sendable {
    public init() {}

    public func load(directory: String, allowDumpPackage: Bool = true) throws -> SwiftPMPackageModel {
        let stdPath = BuildPathUtils.standardize(directory)
        let rootDir: String
        let manifestPath: String

        if stdPath.hasSuffix("Package.swift") {
            manifestPath = stdPath
            rootDir = (stdPath as NSString).deletingLastPathComponent
        } else {
            rootDir = stdPath
            manifestPath = (stdPath as NSString).appendingPathComponent("Package.swift")
        }

        guard FileManager.default.fileExists(atPath: manifestPath),
              let content = try? String(contentsOfFile: manifestPath, encoding: .utf8)
        else {
            throw SwiftPMLoaderError.manifestNotFound(rootDir)
        }

        if let model = parseManifestStatically(content: content, rootDir: rootDir, manifestPath: manifestPath),
           !model.targets.isEmpty
        {
            return model
        }

        if allowDumpPackage, let dumped = try? loadViaDumpPackage(rootDir: rootDir, manifestPath: manifestPath) {
            return dumped
        }

        // Fallback: return whatever static parser extracted (even if empty targets)
        if let model = parseManifestStatically(content: content, rootDir: rootDir, manifestPath: manifestPath) {
            return model
        }

        throw SwiftPMLoaderError.parseFailed("Unable to extract package metadata from \(manifestPath)")
    }

    // MARK: - Fast Static Manifest Parser

    private func parseManifestStatically(
        content: String,
        rootDir: String,
        manifestPath: String
    ) -> SwiftPMPackageModel? {
        let stripped = stripSwiftComments(content)
        let packageName = extractPackageName(from: stripped)
            ?? (rootDir as NSString).lastPathComponent

        let dependencies = extractPackageDependencies(from: stripped)
        let rawTargets = extractRawTargets(from: stripped)

        let nonTestCount = rawTargets.filter { $0.kind != .test }.count
        var targets: [SwiftPMTarget] = []

        for raw in rawTargets {
            let resolvedDir = resolveTargetDirectory(
                raw: raw,
                rootDir: rootDir,
                singleNonTestTarget: nonTestCount == 1
            )
            let swiftFiles = collectTargetSwiftFiles(
                targetDir: resolvedDir,
                excludes: raw.excludes,
                explicitSources: raw.sources
            )
            targets.append(
                SwiftPMTarget(
                    name: raw.name,
                    kind: raw.kind,
                    path: resolvedDir,
                    swiftFiles: swiftFiles,
                    dependencies: raw.dependencies
                )
            )
        }

        return SwiftPMPackageModel(
            name: packageName,
            rootDir: rootDir,
            manifestPath: manifestPath,
            targets: targets,
            dependencies: dependencies
        )
    }

    private struct RawTarget {
        let name: String
        let kind: SwiftPMTargetKind
        let customPath: String?
        let dependencies: [String]
        let excludes: [String]
        let sources: [String]?
    }

    private func extractPackageName(from code: String) -> String? {
        guard let pkgRange = code.range(of: "Package(") else { return nil }
        let after = String(code[pkgRange.upperBound...])
        return firstStringArgument(labeled: "name", in: after)
    }

    private func extractPackageDependencies(from code: String) -> [SwiftPMDependency] {
        var deps: [SwiftPMDependency] = []
        let calls = findFunctionCalls(named: ".package", in: code)
        for body in calls {
            let name = firstStringArgument(labeled: "name", in: body)
            let path = firstStringArgument(labeled: "path", in: body)
            let url = firstStringArgument(labeled: "url", in: body)
            if path != nil || url != nil {
                deps.append(SwiftPMDependency(name: name, path: path, url: url))
            }
        }
        return deps
    }

    private func extractRawTargets(from code: String) -> [RawTarget] {
        let specs: [(String, SwiftPMTargetKind)] = [
            (".executableTarget", .executable),
            (".testTarget", .test),
            (".target", .regular),
            (".macro", .macro),
            (".plugin", .plugin),
            (".binaryTarget", .binary),
        ]

        struct PositionedTarget {
            let offset: Int
            let target: RawTarget
        }

        var found: [PositionedTarget] = []
        for (callName, kind) in specs {
            for (offset, body) in findFunctionCallsWithOffsets(named: callName, in: code) {
                guard let name = firstStringArgument(labeled: "name", in: body) else { continue }
                let customPath = firstStringArgument(labeled: "path", in: body)
                let deps = extractTargetDependencies(from: body)
                let excludes = extractStringArray(labeled: "exclude", in: body) ?? []
                let sources = extractStringArray(labeled: "sources", in: body)
                found.append(
                    PositionedTarget(
                        offset: offset,
                        target: RawTarget(
                            name: name,
                            kind: kind,
                            customPath: customPath,
                            dependencies: deps,
                            excludes: excludes,
                            sources: sources
                        )
                    )
                )
            }
        }

        return found.sorted { $0.offset < $1.offset }.map(\.target)
    }

    private func extractTargetDependencies(from targetBody: String) -> [String] {
        guard let arrayBody = extractBracketBlock(labeled: "dependencies", in: targetBody) else {
            return []
        }
        var result: [String] = []
        var i = arrayBody.startIndex
        while i < arrayBody.endIndex {
            let ch = arrayBody[i]
            if ch == "\"" {
                let (str, nextIdx) = readQuotedString(in: arrayBody, from: i)
                if !str.isEmpty { result.append(str) }
                i = nextIdx
                continue
            }
            if ch == "." {
                // Handle .product(name: "Foo", ...), .target(name: "Foo"), .byName(name: "Foo")
                if let openParen = arrayBody[i...].firstIndex(of: "("),
                   let closeParen = findMatchingParen(in: arrayBody, openIndex: openParen)
                {
                    let inner = String(arrayBody[arrayBody.index(after: openParen)..<closeParen])
                    if let name = firstStringArgument(labeled: "name", in: inner) {
                        result.append(name)
                    }
                    i = arrayBody.index(after: closeParen)
                    continue
                }
            }
            i = arrayBody.index(after: i)
        }
        return result
    }

    private func resolveTargetDirectory(
        raw: RawTarget,
        rootDir: String,
        singleNonTestTarget: Bool
    ) -> String {
        if let customPath = raw.customPath {
            return BuildPathUtils.resolve(customPath, relativeTo: rootDir)
        }
        let fm = FileManager.default
        if raw.kind == .test {
            let std = BuildPathUtils.resolve("Tests/\(raw.name)", relativeTo: rootDir)
            if fm.fileExists(atPath: std) { return std }
            let alt = BuildPathUtils.resolve("Tests", relativeTo: rootDir)
            if fm.fileExists(atPath: alt) { return alt }
            return std
        }
        let std = BuildPathUtils.resolve("Sources/\(raw.name)", relativeTo: rootDir)
        if fm.fileExists(atPath: std) { return std }
        if singleNonTestTarget {
            let alt = BuildPathUtils.resolve("Sources", relativeTo: rootDir)
            if fm.fileExists(atPath: alt) { return alt }
        }
        return std
    }

    private func collectTargetSwiftFiles(
        targetDir: String,
        excludes: [String],
        explicitSources: [String]?
    ) -> [String] {
        let fm = FileManager.default
        if let explicitSources {
            var collected: [String] = []
            for item in explicitSources {
                let resolved = BuildPathUtils.resolve(item, relativeTo: targetDir)
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: resolved, isDirectory: &isDir) {
                    if isDir.boolValue {
                        collected.append(contentsOf: BuildPathUtils.collectSwiftFiles(in: resolved, excluding: Set(excludes)))
                    } else if resolved.hasSuffix(".swift") {
                        collected.append(resolved)
                    }
                }
            }
            return Array(Set(collected)).sorted()
        }
        return BuildPathUtils.collectSwiftFiles(in: targetDir, excluding: Set(excludes))
    }

    // MARK: - Fallback: `swift package dump-package`

    private func loadViaDumpPackage(rootDir: String, manifestPath: String) throws -> SwiftPMPackageModel {
        let result = try BuildProcessRunner.run(
            executable: "swift",
            arguments: ["package", "dump-package"],
            currentDirectory: rootDir
        )
        guard result.exitCode == 0,
              let data = result.stdout.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            throw SwiftPMLoaderError.parseFailed(result.stderr)
        }

        let name = json["name"] as? String ?? (rootDir as NSString).lastPathComponent

        var dependencies: [SwiftPMDependency] = []
        if let rawDeps = json["dependencies"] as? [[String: Any]] {
            for dep in rawDeps {
                if let fs = dep["fileSystem"] as? [[String: Any]], let first = fs.first {
                    dependencies.append(
                        SwiftPMDependency(
                            name: first["identity"] as? String,
                            path: first["path"] as? String,
                            url: nil
                        )
                    )
                } else if let sc = dep["sourceControl"] as? [[String: Any]], let first = sc.first {
                    let loc = first["location"] as? [String: Any]
                    let remote = (loc?["remote"] as? [[String: Any]])?.first
                    dependencies.append(
                        SwiftPMDependency(
                            name: first["identity"] as? String,
                            path: nil,
                            url: remote?["urlString"] as? String
                        )
                    )
                }
            }
        }

        let rawTargets = json["targets"] as? [[String: Any]] ?? []
        let nonTestCount = rawTargets.filter { ($0["type"] as? String) != "test" }.count
        var targets: [SwiftPMTarget] = []

        for t in rawTargets {
            guard let tName = t["name"] as? String else { continue }
            let typeStr = t["type"] as? String ?? "regular"
            let kind = SwiftPMTargetKind(rawValue: typeStr) ?? .regular
            let customPath = t["path"] as? String
            let excludes = t["exclude"] as? [String] ?? []
            let sources = t["sources"] as? [String]

            var targetDeps: [String] = []
            if let depArr = t["dependencies"] as? [[String: Any]] {
                for d in depArr {
                    if let byName = d["byName"] as? [Any], let n = byName.first as? String {
                        targetDeps.append(n)
                    } else if let target = d["target"] as? [Any], let n = target.first as? String {
                        targetDeps.append(n)
                    } else if let prod = d["product"] as? [Any], let n = prod.first as? String {
                        targetDeps.append(n)
                    }
                }
            }

            let raw = RawTarget(
                name: tName,
                kind: kind,
                customPath: customPath,
                dependencies: targetDeps,
                excludes: excludes,
                sources: sources
            )
            let resolvedDir = resolveTargetDirectory(
                raw: raw,
                rootDir: rootDir,
                singleNonTestTarget: nonTestCount == 1
            )
            let swiftFiles = collectTargetSwiftFiles(
                targetDir: resolvedDir,
                excludes: excludes,
                explicitSources: sources
            )
            targets.append(
                SwiftPMTarget(
                    name: tName,
                    kind: kind,
                    path: resolvedDir,
                    swiftFiles: swiftFiles,
                    dependencies: targetDeps
                )
            )
        }

        return SwiftPMPackageModel(
            name: name,
            rootDir: rootDir,
            manifestPath: manifestPath,
            targets: targets,
            dependencies: dependencies
        )
    }

    // MARK: - String Scanning Helpers

    private func stripSwiftComments(_ code: String) -> String {
        let chars = Array(code)
        var out: [Character] = []
        var i = 0
        var inString = false
        while i < chars.count {
            if inString {
                out.append(chars[i])
                if chars[i] == "\\" && i + 1 < chars.count {
                    i += 1
                    out.append(chars[i])
                } else if chars[i] == "\"" {
                    inString = false
                }
                i += 1
                continue
            }
            if chars[i] == "\"" {
                inString = true
                out.append(chars[i])
                i += 1
                continue
            }
            if chars[i] == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                while i < chars.count && chars[i] != "\n" {
                    i += 1
                }
                continue
            }
            if chars[i] == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                i += 2
                var depth = 1
                while i < chars.count && depth > 0 {
                    if chars[i] == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                        depth += 1
                        i += 2
                    } else if chars[i] == "*" && i + 1 < chars.count && chars[i + 1] == "/" {
                        depth -= 1
                        i += 2
                    } else {
                        i += 1
                    }
                }
                continue
            }
            out.append(chars[i])
            i += 1
        }
        return String(out)
    }

    private func findFunctionCalls(named name: String, in code: String) -> [String] {
        findFunctionCallsWithOffsets(named: name, in: code).map(\.1)
    }

    private func findFunctionCallsWithOffsets(named name: String, in code: String) -> [(Int, String)] {
        var results: [(Int, String)] = []
        var searchStart = code.startIndex
        while let range = code.range(of: name, range: searchStart..<code.endIndex) {
            // Ensure next non-whitespace character is '(' (avoid matching ".target" inside ".targetFoo")
            var idx = range.upperBound
            while idx < code.endIndex && code[idx].isWhitespace {
                idx = code.index(after: idx)
            }
            if idx < code.endIndex && code[idx] == "(" {
                if let closeIdx = findMatchingParen(in: code, openIndex: idx) {
                    let body = String(code[code.index(after: idx)..<closeIdx])
                    let offset = code.distance(from: code.startIndex, to: range.lowerBound)
                    results.append((offset, body))
                    searchStart = code.index(after: closeIdx)
                    continue
                }
            }
            searchStart = range.upperBound
        }
        return results
    }

    private func findMatchingParen(in code: String, openIndex: String.Index) -> String.Index? {
        var depth = 0
        var inString = false
        var idx = openIndex
        while idx < code.endIndex {
            let ch = code[idx]
            if inString {
                if ch == "\\" {
                    let next = code.index(after: idx)
                    if next < code.endIndex { idx = code.index(after: next); continue }
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    inString = true
                } else if ch == "(" {
                    depth += 1
                } else if ch == ")" {
                    depth -= 1
                    if depth == 0 { return idx }
                }
            }
            idx = code.index(after: idx)
        }
        return nil
    }

    private func findMatchingBracket(in code: String, openIndex: String.Index) -> String.Index? {
        var depth = 0
        var inString = false
        var idx = openIndex
        while idx < code.endIndex {
            let ch = code[idx]
            if inString {
                if ch == "\\" {
                    let next = code.index(after: idx)
                    if next < code.endIndex { idx = code.index(after: next); continue }
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    inString = true
                } else if ch == "[" {
                    depth += 1
                } else if ch == "]" {
                    depth -= 1
                    if depth == 0 { return idx }
                }
            }
            idx = code.index(after: idx)
        }
        return nil
    }

    private func firstStringArgument(labeled label: String, in body: String) -> String? {
        var parenDepth = 0
        var bracketDepth = 0
        var inString = false
        var idx = body.startIndex

        while idx < body.endIndex {
            let ch = body[idx]
            if inString {
                if ch == "\\" {
                    let next = body.index(after: idx)
                    if next < body.endIndex { idx = body.index(after: next); continue }
                } else if ch == "\"" {
                    inString = false
                }
                idx = body.index(after: idx)
                continue
            }

            if ch == "\"" {
                inString = true
                idx = body.index(after: idx)
                continue
            }
            if ch == "(" { parenDepth += 1; idx = body.index(after: idx); continue }
            if ch == ")" { parenDepth = max(0, parenDepth - 1); idx = body.index(after: idx); continue }
            if ch == "[" { bracketDepth += 1; idx = body.index(after: idx); continue }
            if ch == "]" { bracketDepth = max(0, bracketDepth - 1); idx = body.index(after: idx); continue }

            if parenDepth == 0 && bracketDepth == 0 {
                if body[idx...].hasPrefix(label) {
                    // Check word boundary before label
                    let validBefore: Bool
                    if idx == body.startIndex {
                        validBefore = true
                    } else {
                        let prev = body[body.index(before: idx)]
                        validBefore = !(prev.isLetter || prev.isNumber || prev == "_")
                    }
                    if validBefore {
                        var after = body.index(idx, offsetBy: label.count)
                        while after < body.endIndex && body[after].isWhitespace {
                            after = body.index(after: after)
                        }
                        if after < body.endIndex && body[after] == ":" {
                            after = body.index(after: after)
                            while after < body.endIndex && body[after].isWhitespace {
                                after = body.index(after: after)
                            }
                            if after < body.endIndex && body[after] == "\"" {
                                let (str, _) = readQuotedString(in: body, from: after)
                                return str
                            }
                        }
                    }
                }
            }
            idx = body.index(after: idx)
        }
        return nil
    }

    private func extractBracketBlock(labeled label: String, in body: String) -> String? {
        var parenDepth = 0
        var bracketDepth = 0
        var inString = false
        var idx = body.startIndex

        while idx < body.endIndex {
            let ch = body[idx]
            if inString {
                if ch == "\\" {
                    let next = body.index(after: idx)
                    if next < body.endIndex { idx = body.index(after: next); continue }
                } else if ch == "\"" {
                    inString = false
                }
                idx = body.index(after: idx)
                continue
            }
            if ch == "\"" { inString = true; idx = body.index(after: idx); continue }
            if ch == "(" { parenDepth += 1; idx = body.index(after: idx); continue }
            if ch == ")" { parenDepth = max(0, parenDepth - 1); idx = body.index(after: idx); continue }
            if ch == "[" { bracketDepth += 1; idx = body.index(after: idx); continue }
            if ch == "]" { bracketDepth = max(0, bracketDepth - 1); idx = body.index(after: idx); continue }

            if parenDepth == 0 && bracketDepth == 0 && body[idx...].hasPrefix(label) {
                var after = body.index(idx, offsetBy: label.count)
                while after < body.endIndex && body[after].isWhitespace {
                    after = body.index(after: after)
                }
                if after < body.endIndex && body[after] == ":" {
                    after = body.index(after: after)
                    while after < body.endIndex && body[after].isWhitespace {
                        after = body.index(after: after)
                    }
                    if after < body.endIndex && body[after] == "[" {
                        if let close = findMatchingBracket(in: body, openIndex: after) {
                            return String(body[body.index(after: after)..<close])
                        }
                    }
                }
            }
            idx = body.index(after: idx)
        }
        return nil
    }

    private func extractStringArray(labeled label: String, in body: String) -> [String]? {
        guard let block = extractBracketBlock(labeled: label, in: body) else { return nil }
        var items: [String] = []
        var idx = block.startIndex
        while idx < block.endIndex {
            if block[idx] == "\"" {
                let (s, next) = readQuotedString(in: block, from: idx)
                items.append(s)
                idx = next
            } else {
                idx = block.index(after: idx)
            }
        }
        return items
    }

    private func readQuotedString(in text: String, from quoteStart: String.Index) -> (String, String.Index) {
        var idx = text.index(after: quoteStart)
        var out = ""
        while idx < text.endIndex {
            let ch = text[idx]
            if ch == "\\" {
                let next = text.index(after: idx)
                if next < text.endIndex {
                    out.append(text[next])
                    idx = text.index(after: next)
                    continue
                }
            }
            if ch == "\"" {
                return (out, text.index(after: idx))
            }
            out.append(ch)
            idx = text.index(after: idx)
        }
        return (out, idx)
    }
}
