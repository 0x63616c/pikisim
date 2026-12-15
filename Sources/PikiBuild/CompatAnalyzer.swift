import Foundation
import PikiProtocol

public enum CompatAnalyzerError: Error, LocalizedError, Sendable {
    case pathNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .pathNotFound(let p):
            return "Path not found: \(p)"
        }
    }
}

public struct CompatAnalyzer: Sendable {
    public static let supportedModules: Set<String> = [
        "Swift",
        "Foundation",
        "Observation",
        "Synchronization",
        "Testing",
        "XCTest",
        "Dispatch",
        "Darwin",
        "Glibc",
        "Musl",
        "os",
    ]

    public static let pikiFrameworkModules: Set<String> = [
        "SwiftUI",
        "UIKit",
        "CoreGraphics",
        "OSLog",
        "Security",
        "Network",
        "PhotosUI",
        "AuthenticationServices",
        "UserNotifications",
        "AVFoundation",
        "DeviceCheck",
        "StoreKit",
        "SafariServices",
        "UniformTypeIdentifiers",
        "ImageIO",
        "CoreText",
        "CoreML",
        "MarketplaceKit",
        "CryptoKit",
    ]

    public init() {}

    public func analyze(path: String) throws -> CompatReport {
        let stdPath = BuildPathUtils.standardize(path)
        let fm = FileManager.default
        guard fm.fileExists(atPath: stdPath) else {
            throw CompatAnalyzerError.pathNotFound(stdPath)
        }

        var projectKind = "directory"
        var targetCount = 0
        var localPackageCount = 0
        var remotePackageCount = 0
        var swiftFiles = Set<String>()
        var projectLocalModuleNames = Set<String>()
        var spmRemoteModuleNames = Set<String>()

        if stdPath.hasSuffix(".xcworkspace") {
            projectKind = "xcworkspace"
            let refs = parseWorkspaceFileRefs(workspacePath: stdPath)
            for ref in refs {
                if ref.hasSuffix(".xcodeproj"), let model = try? PBXProjParser().parse(path: ref) {
                    collectXcodeProject(
                        model: model,
                        targetCount: &targetCount,
                        localPackageCount: &localPackageCount,
                        remotePackageCount: &remotePackageCount,
                        swiftFiles: &swiftFiles,
                        projectLocalModuleNames: &projectLocalModuleNames,
                        spmRemoteModuleNames: &spmRemoteModuleNames
                    )
                } else if FileManager.default.fileExists(atPath: (ref as NSString).appendingPathComponent("Package.swift")),
                          let pkg = try? SwiftPMLoader().load(directory: ref, allowDumpPackage: false)
                {
                    collectSwiftPMPackage(
                        pkg: pkg,
                        targetCount: &targetCount,
                        remotePackageCount: &remotePackageCount,
                        swiftFiles: &swiftFiles,
                        projectLocalModuleNames: &projectLocalModuleNames,
                        spmRemoteModuleNames: &spmRemoteModuleNames
                    )
                }
            }
        } else if stdPath.hasSuffix(".xcodeproj") || stdPath.hasSuffix(".pbxproj") {
            projectKind = "xcodeproj"
            let model = try PBXProjParser().parse(path: stdPath)
            collectXcodeProject(
                model: model,
                targetCount: &targetCount,
                localPackageCount: &localPackageCount,
                remotePackageCount: &remotePackageCount,
                swiftFiles: &swiftFiles,
                projectLocalModuleNames: &projectLocalModuleNames,
                spmRemoteModuleNames: &spmRemoteModuleNames
            )
        } else if fm.fileExists(atPath: (stdPath as NSString).appendingPathComponent("Package.swift")) {
            projectKind = "swiftpm"
            let pkg = try SwiftPMLoader().load(directory: stdPath, allowDumpPackage: false)
            collectSwiftPMPackage(
                pkg: pkg,
                targetCount: &targetCount,
                remotePackageCount: &remotePackageCount,
                swiftFiles: &swiftFiles,
                projectLocalModuleNames: &projectLocalModuleNames,
                spmRemoteModuleNames: &spmRemoteModuleNames
            )
        } else if let entries = try? fm.contentsOfDirectory(atPath: stdPath),
                  let xcodeproj = entries.sorted().first(where: { $0.hasSuffix(".xcodeproj") })
        {
            projectKind = "xcodeproj"
            let model = try PBXProjParser().parse(path: (stdPath as NSString).appendingPathComponent(xcodeproj))
            collectXcodeProject(
                model: model,
                targetCount: &targetCount,
                localPackageCount: &localPackageCount,
                remotePackageCount: &remotePackageCount,
                swiftFiles: &swiftFiles,
                projectLocalModuleNames: &projectLocalModuleNames,
                spmRemoteModuleNames: &spmRemoteModuleNames
            )
        } else {
            let files = BuildPathUtils.collectSwiftFiles(in: stdPath)
            swiftFiles.formUnion(files)
            targetCount = files.isEmpty ? 0 : 1
        }

        // Scan imports across all collected non-test .swift files
        var moduleFiles: [String: Set<String>] = [:]
        var moduleCounts: [String: Int] = [:]

        let sortedFiles = swiftFiles.sorted()
        for filePath in sortedFiles {
            guard let text = try? String(contentsOfFile: filePath, encoding: .utf8) else { continue }
            let imports = Self.extractImports(from: text)
            let relPath = filePath.hasPrefix(stdPath + "/")
                ? String(filePath.dropFirst(stdPath.count + 1))
                : (filePath as NSString).lastPathComponent
            for mod in imports {
                moduleCounts[mod, default: 0] += 1
                moduleFiles[mod, default: []].insert(relPath)
            }
        }

        let modules: [MissingModuleEntry] = moduleCounts.map { mod, count in
            let status = classifyModule(
                mod,
                projectModules: projectLocalModuleNames,
                spmModules: spmRemoteModuleNames
            )
            return MissingModuleEntry(
                moduleName: mod,
                importCount: count,
                files: (moduleFiles[mod] ?? []).sorted(),
                status: status
            )
        }.sorted { lhs, rhs in
            if lhs.status != rhs.status {
                return statusSortRank(lhs.status) < statusSortRank(rhs.status)
            }
            if lhs.importCount != rhs.importCount {
                return lhs.importCount > rhs.importCount
            }
            return lhs.moduleName < rhs.moduleName
        }

        return CompatReport(
            projectPath: stdPath,
            projectKind: projectKind,
            targetCount: targetCount,
            swiftFileCount: sortedFiles.count,
            localPackageCount: localPackageCount,
            remotePackageCount: remotePackageCount,
            modules: modules,
            missingSymbols: []
        )
    }

    // MARK: - Collection Helpers

    private func collectXcodeProject(
        model: XcodeProjectModel,
        targetCount: inout Int,
        localPackageCount: inout Int,
        remotePackageCount: inout Int,
        swiftFiles: inout Set<String>,
        projectLocalModuleNames: inout Set<String>,
        spmRemoteModuleNames: inout Set<String>
    ) {
        let nonTestTargets = model.targets.filter { !$0.isTestTarget }
        targetCount += nonTestTargets.count
        localPackageCount += model.localPackages.count
        remotePackageCount += max(model.remotePackages.count, model.resolvedPins.count)

        for target in nonTestTargets {
            projectLocalModuleNames.insert(target.name)
            if let prodName = target.productName {
                projectLocalModuleNames.insert(prodName)
            }
            swiftFiles.formUnion(target.allSwiftFiles)
            for prodDep in target.packageProductDependencies {
                // Will be classified as project if a local package defines it, otherwise spm
                spmRemoteModuleNames.insert(prodDep.productName)
            }
        }

        for pin in model.resolvedPins {
            spmRemoteModuleNames.insert(pin.identity)
            for guessed in guessModuleNames(forPackageIdentity: pin.identity) {
                spmRemoteModuleNames.insert(guessed)
            }
        }

        let spmLoader = SwiftPMLoader()
        for localPkg in model.localPackages {
            if let loaded = try? spmLoader.load(directory: localPkg.resolvedPath, allowDumpPackage: false) {
                projectLocalModuleNames.insert(loaded.name)
                for t in loaded.nonTestTargets {
                    projectLocalModuleNames.insert(t.name)
                    swiftFiles.formUnion(t.swiftFiles)
                    for dep in t.dependencies {
                        spmRemoteModuleNames.insert(dep)
                    }
                }
            }
        }

        // Remove any local package modules from spmRemoteModuleNames so they classify as "project"
        spmRemoteModuleNames.subtract(projectLocalModuleNames)
    }

    private func collectSwiftPMPackage(
        pkg: SwiftPMPackageModel,
        targetCount: inout Int,
        remotePackageCount: inout Int,
        swiftFiles: inout Set<String>,
        projectLocalModuleNames: inout Set<String>,
        spmRemoteModuleNames: inout Set<String>
    ) {
        let nonTest = pkg.nonTestTargets
        targetCount += nonTest.count
        remotePackageCount += pkg.dependencies.filter { $0.url != nil }.count

        projectLocalModuleNames.insert(pkg.name)
        for t in nonTest {
            projectLocalModuleNames.insert(t.name)
            swiftFiles.formUnion(t.swiftFiles)
            for dep in t.dependencies {
                spmRemoteModuleNames.insert(dep)
            }
        }
        spmRemoteModuleNames.subtract(projectLocalModuleNames)
    }

    private func parseWorkspaceFileRefs(workspacePath: String) -> [String] {
        let dataPath = (workspacePath as NSString).appendingPathComponent("contents.xcworkspacedata")
        guard let xml = try? String(contentsOfFile: dataPath, encoding: .utf8) else { return [] }
        let parentDir = (workspacePath as NSString).deletingLastPathComponent
        var refs: [String] = []
        var search = xml.startIndex
        while let r = xml.range(of: "location = \"", range: search..<xml.endIndex)
            ?? xml.range(of: "location=\"", range: search..<xml.endIndex)
        {
            let start = r.upperBound
            guard let end = xml[start...].firstIndex(of: "\"") else { break }
            let raw = String(xml[start..<end])
            if raw.hasPrefix("group:") {
                let rel = String(raw.dropFirst("group:".count))
                refs.append(BuildPathUtils.resolve(rel, relativeTo: parentDir))
            } else if raw.hasPrefix("absolute:") {
                refs.append(BuildPathUtils.standardize(String(raw.dropFirst("absolute:".count))))
            }
            search = xml.index(after: end)
        }
        return refs
    }

    private func classifyModule(
        _ module: String,
        projectModules: Set<String>,
        spmModules: Set<String>
    ) -> String {
        if Self.supportedModules.contains(module) {
            return "supported"
        }
        if Self.pikiFrameworkModules.contains(module) {
            return "shim"
        }
        if projectModules.contains(module) {
            return "project"
        }
        if spmModules.contains(module) || spmModules.contains(module.lowercased()) {
            return "spm"
        }
        return "missing"
    }

    private func statusSortRank(_ status: String) -> Int {
        switch status {
        case "missing": return 0
        case "shim": return 1
        case "supported": return 2
        case "spm": return 3
        case "project": return 4
        default: return 5
        }
    }

    private func guessModuleNames(forPackageIdentity identity: String) -> [String] {
        // Common SwiftPM identity -> module name mappings
        let known: [String: [String]] = [
            "grdb.swift": ["GRDB"],
            "swift-http-types": ["HTTPTypes", "HTTPTypesFoundation"],
            "swift-openapi-runtime": ["OpenAPIRuntime"],
            "swift-openapi-urlsession": ["OpenAPIURLSession"],
            "swift-algorithms": ["Algorithms"],
            "swift-collections": ["Collections", "OrderedCollections", "DequeModule", "HeapModule"],
            "swift-numerics": ["Numerics", "RealModule", "ComplexModule"],
            "swift-argument-parser": ["ArgumentParser"],
            "yams": ["Yams"],
            "openapikit": ["OpenAPIKit", "OpenAPIKit30"],
        ]
        if let mapped = known[identity.lowercased()] {
            return mapped
        }
        return [identity]
    }

    // MARK: - Swift `import` Extractor

    public static func extractImports(from source: String) -> [String] {
        var modules: [String] = []
        var inBlockComment = false

        let importKinds: Set<String> = [
            "typealias", "struct", "class", "enum", "protocol", "let", "var", "func", "actor",
        ]
        let modifiers: Set<String> = [
            "@testable", "@_exported", "@preconcurrency", "@_implementationOnly", "@_spi",
            "public", "internal", "package", "private", "fileprivate",
        ]

        for rawLine in source.components(separatedBy: .newlines) {
            var line = rawLine
            if inBlockComment {
                if let end = line.range(of: "*/") {
                    inBlockComment = false
                    line = String(line[end.upperBound...])
                } else {
                    continue
                }
            }
            if let start = line.range(of: "/*") {
                if let end = line.range(of: "*/", range: start.upperBound..<line.endIndex) {
                    line.removeSubrange(start.lowerBound..<end.upperBound)
                } else {
                    inBlockComment = true
                    line = String(line[..<start.lowerBound])
                }
            }
            if let slashSlash = line.range(of: "//") {
                line = String(line[..<slashSlash.lowerBound])
            }

            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, trimmed.contains("import") else { continue }

            // Tokenize skipping attribute arguments like @_spi(Internal)
            let tokens = tokenizeImportLine(trimmed)
            var idx = 0
            while idx < tokens.count {
                let tok = tokens[idx]
                if modifiers.contains(tok) || tok.hasPrefix("@") {
                    idx += 1
                    continue
                }
                break
            }
            guard idx < tokens.count, tokens[idx] == "import" else { continue }
            idx += 1
            if idx < tokens.count && importKinds.contains(tokens[idx]) {
                idx += 1
            }
            guard idx < tokens.count else { continue }
            let modToken = tokens[idx]
            let rootModule = modToken.split(separator: ".").first.map(String.init) ?? modToken
            let clean = rootModule.trimmingCharacters(in: CharacterSet(charactersIn: ";,"))
            if isValidIdentifier(clean) {
                modules.append(clean)
            }
        }
        return modules
    }

    private static func tokenizeImportLine(_ line: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var parenDepth = 0
        for ch in line {
            if ch == "(" {
                parenDepth += 1
                current.append(ch)
            } else if ch == ")" {
                parenDepth = max(0, parenDepth - 1)
                current.append(ch)
            } else if ch.isWhitespace && parenDepth == 0 {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    private static func isValidIdentifier(_ s: String) -> Bool {
        guard let first = s.first, first.isLetter || first == "_" else { return false }
        return s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    // MARK: - Human-Readable Formatter

    public static func formatReport(_ report: CompatReport) -> String {
        var lines: [String] = []
        lines.append("Piki Compatibility Report")
        lines.append("=========================")
        lines.append("Project:         \(report.projectPath) (\(report.projectKind))")
        lines.append("Targets:         \(report.targetCount)")
        lines.append("Swift files:     \(report.swiftFileCount)")
        lines.append("Local packages:  \(report.localPackageCount)")
        lines.append("Remote packages: \(report.remotePackageCount)")
        lines.append("")

        let groups: [(String, String)] = [
            ("missing", "Missing Modules (needs shim)"),
            ("shim", "Piki Framework Shims"),
            ("supported", "Supported Swift / Foundation Modules"),
            ("spm", "External SwiftPM Dependencies"),
            ("project", "Project-Local Modules"),
        ]

        for (status, title) in groups {
            let entries = report.modules.filter { $0.status == status }
            guard !entries.isEmpty else { continue }
            lines.append("\(title) (\(entries.count)):")
            for entry in entries {
                let tag = status.uppercased().padding(toLength: 9, withPad: " ", startingAt: 0)
                lines.append("  [\(tag)] \(entry.moduleName) (\(entry.importCount) imports across \(entry.files.count) files)")
            }
            lines.append("")
        }

        if !report.missingSymbols.isEmpty {
            lines.append("Missing Symbols (\(report.missingSymbols.count)):")
            for sym in report.missingSymbols {
                lines.append("  - \(sym.symbol) (\(sym.errorCount)x): \(sym.sampleMessage)")
            }
            lines.append("")
        }

        let missingCount = report.modules.filter { $0.status == "missing" }.count
        let shimCount = report.modules.filter { $0.status == "shim" }.count
        let supportedCount = report.modules.filter { $0.status == "supported" }.count
        lines.append("Summary: \(supportedCount) supported, \(shimCount) shimmed, \(missingCount) missing external Apple modules.")
        return lines.joined(separator: "\n")
    }
}
