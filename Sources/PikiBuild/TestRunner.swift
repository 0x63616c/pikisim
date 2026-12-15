import Foundation
import PikiProtocol

public struct PackageTestResult: Codable, Sendable, Equatable {
    public let packageName: String
    public let packagePath: String
    public let passed: Bool
    public let exitCode: Int32
    public let swiftTestingPassed: Int
    public let swiftTestingFailed: Int
    public let xctestExecuted: Int
    public let xctestFailed: Int
    public let durationSeconds: Double
    public let missingSymbols: [MissingSymbolEntry]
    public let outputTail: String

    public var totalPassed: Int {
        swiftTestingPassed + max(0, xctestExecuted - xctestFailed)
    }

    public var totalFailed: Int {
        swiftTestingFailed + xctestFailed
    }
}

public struct TestRunSummary: Codable, Sendable, Equatable {
    public let projectPath: String
    public let sdkDir: String
    public let results: [PackageTestResult]

    public var allPassed: Bool {
        !results.isEmpty && results.allSatisfy(\.passed)
    }

    public var passedPackages: Int {
        results.filter(\.passed).count
    }

    public var totalTestsPassed: Int {
        results.reduce(0) { $0 + $1.totalPassed }
    }

    public var totalTestsFailed: Int {
        results.reduce(0) { $0 + $1.totalFailed }
    }
}

public struct PikiTestOptions: Sendable {
    public var packageFilter: String?
    public var testFilter: String?
    public var scratchRoot: String?
    public var forceSDKRebuild: Bool
    public var continueOnFailure: Bool

    public init(
        packageFilter: String? = nil,
        testFilter: String? = nil,
        scratchRoot: String? = nil,
        forceSDKRebuild: Bool = false,
        continueOnFailure: Bool = true
    ) {
        self.packageFilter = packageFilter
        self.testFilter = testFilter
        self.scratchRoot = scratchRoot
        self.forceSDKRebuild = forceSDKRebuild
        self.continueOnFailure = continueOnFailure
    }
}

public struct PikiTestRunner: Sendable {
    public let registry: SimRegistry
    public let sdkCompiler: SDKCompiler

    public init(registry: SimRegistry = SimRegistry(), pikiRoot: String? = nil) {
        self.registry = registry
        self.sdkCompiler = SDKCompiler(registry: registry, pikiRoot: pikiRoot)
    }

    /// Runs `swift test` with Piki's clean-room SDK injected on a SwiftPM package,
    /// an `.xcodeproj` (its local Swift packages in topological order), or a `Packages/` folder.
    public func runTests(at path: String, options: PikiTestOptions = PikiTestOptions()) throws -> TestRunSummary {
        let sdk = try sdkCompiler.ensureCompiledSDK(forceRebuild: options.forceSDKRebuild)
        let stdPath = BuildPathUtils.standardize(path)
        let packages = try discoverPackages(at: stdPath, filterName: options.packageFilter)
        guard !packages.isEmpty else {
            throw AppCompileError.noSwiftFiles(stdPath)
        }

        let scratchBase = options.scratchRoot
            ?? (registry.cacheDir as NSString).appendingPathComponent("test-scratch")
        try FileManager.default.createDirectory(atPath: scratchBase, withIntermediateDirectories: true)

        let stager = PackageStager(registry: registry)
        let stagedByOriginal = try stager.stageAll(packagePaths: packages.map(\.path))

        // Share a single scratch path per staged workspace root so transitive dependencies
        // (e.g. CoreAPI, DesignKit, GRDB) are compiled once across all packages in the repo.
        let sharedScratchDir: String?
        if let firstStaged = stagedByOriginal.values.first {
            let rootHash = String(PikiHasher.sha256Hex(Data(firstStaged.stagingRoot.utf8)).prefix(12))
            sharedScratchDir = (scratchBase as NSString).appendingPathComponent("workspace-\(rootHash)")
        } else {
            sharedScratchDir = nil
        }

        var results: [PackageTestResult] = []
        for pkg in packages {
            let stagedPath = stagedByOriginal[pkg.path]?.stagedPath ?? pkg.path
            let res = try runSinglePackageTest(
                packageName: pkg.name,
                originalPackagePath: pkg.path,
                stagedPackagePath: stagedPath,
                sdk: sdk,
                scratchDir: sharedScratchDir ?? (scratchBase as NSString).appendingPathComponent("\(pkg.name)-\(String(PikiHasher.sha256Hex(Data(pkg.path.utf8)).prefix(10)))"),
                testFilter: options.testFilter
            )
            results.append(res)
            if !res.passed && !options.continueOnFailure {
                break
            }
        }

        return TestRunSummary(projectPath: stdPath, sdkDir: sdk.sdkDir, results: results)
    }

    private func discoverPackages(at stdPath: String, filterName: String?) throws -> [(name: String, path: String)] {
        let fm = FileManager.default
        var rawPackages: [(name: String, path: String)] = []

        // 1. Direct SwiftPM package directory
        let directManifest = (stdPath as NSString).appendingPathComponent("Package.swift")
        if fm.fileExists(atPath: directManifest) {
            let name = (stdPath as NSString).lastPathComponent
            return [(name: name, path: stdPath)]
        }

        // 2. .xcodeproj or folder containing .xcodeproj
        var xcodeprojPath: String?
        if stdPath.hasSuffix(".xcodeproj") || stdPath.hasSuffix(".pbxproj") {
            xcodeprojPath = stdPath
        } else if let entries = try? fm.contentsOfDirectory(atPath: stdPath) {
            if let proj = entries.first(where: { $0.hasSuffix(".xcodeproj") }) {
                xcodeprojPath = (stdPath as NSString).appendingPathComponent(proj)
            }
        }

        if let proj = xcodeprojPath {
            let model = try PBXProjParser().parse(path: proj)
            for localPkg in model.localPackages {
                let resolved = BuildPathUtils.standardize(localPkg.resolvedPath)
                let manifest = (resolved as NSString).appendingPathComponent("Package.swift")
                if fm.fileExists(atPath: manifest) {
                    let name = (resolved as NSString).lastPathComponent
                    rawPackages.append((name: name, path: resolved))
                }
            }
        }

        // 3. Fallback: scan immediate subdirectories (e.g. apps/ios/Packages)
        if rawPackages.isEmpty, let entries = try? fm.contentsOfDirectory(atPath: stdPath).sorted() {
            for entry in entries {
                let candidate = (stdPath as NSString).appendingPathComponent(entry)
                let manifest = (candidate as NSString).appendingPathComponent("Package.swift")
                if fm.fileExists(atPath: manifest) {
                    rawPackages.append((name: entry, path: candidate))
                }
            }
        }

        let ordered = topologicalSortPackages(rawPackages)
        if let filterName, !filterName.isEmpty {
            let wanted = Set(filterName.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
            return ordered.filter { wanted.contains($0.name.lowercased()) }
        }
        return ordered
    }

    private func topologicalSortPackages(_ packages: [(name: String, path: String)]) -> [(name: String, path: String)] {
        let byName = Dictionary(uniqueKeysWithValues: packages.map { ($0.name, $0.path) })
        let allNames = Set(byName.keys)
        var deps: [String: Set<String>] = [:]

        for pkg in packages {
            let manifest = (pkg.path as NSString).appendingPathComponent("Package.swift")
            let content = (try? String(contentsOfFile: manifest, encoding: .utf8)) ?? ""
            var pkgDeps = Set<String>()
            // Match .package(path: "../OtherPkg")
            let pattern = #"\.package\s*\(\s*path\s*:\s*"([^"]+)""#
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let ns = content as NSString
                for match in regex.matches(in: content, range: NSRange(location: 0, length: ns.length)) {
                    let relPath = ns.substring(with: match.range(at: 1))
                    let depName = (relPath as NSString).lastPathComponent
                    if depName != pkg.name && allNames.contains(depName) {
                        pkgDeps.insert(depName)
                    }
                }
            }
            deps[pkg.name] = pkgDeps
        }

        var visited = Set<String>()
        var result: [(name: String, path: String)] = []
        func visit(_ name: String) {
            if visited.contains(name) { return }
            visited.insert(name)
            for dep in (deps[name] ?? []).sorted() {
                visit(dep)
            }
            if let path = byName[name] {
                result.append((name: name, path: path))
            }
        }
        for pkg in packages.sorted(by: { $0.name < $1.name }) {
            visit(pkg.name)
        }
        return result
    }

    private func runSinglePackageTest(
        packageName: String,
        originalPackagePath: String,
        stagedPackagePath: String,
        sdk: CompiledSDK,
        scratchDir: String,
        testFilter: String?
    ) throws -> PackageTestResult {
        var args: [String] = [
            "test",
            "--package-path", stagedPackagePath,
            "--scratch-path", scratchDir,
            "-Xswiftc", "-I", "-Xswiftc", sdk.sdkDir,
            "-Xlinker", "-L\(sdk.sdkDir)",
            "-Xlinker", "-rpath", "-Xlinker", sdk.sdkDir,
        ]

        #if os(Linux)
        args.append(contentsOf: [
            "-Xswiftc", "-Xfrontend", "-Xswiftc", "-import-module",
            "-Xswiftc", "-Xfrontend", "-Xswiftc", "PikiLinuxFoundation",
            "-Xlinker", "--no-as-needed",
        ])
        #endif
        for mod in sdk.allModules {
            args.append(contentsOf: ["-Xlinker", "-l\(mod)"])
        }
        #if os(Linux)
        args.append(contentsOf: ["-Xlinker", "--as-needed"])
        #endif

        if let testFilter, !testFilter.isEmpty {
            args.append(contentsOf: ["--filter", testFilter])
        }

        let start = Date()
        let runRes = try BuildProcessRunner.run(executable: "swift", arguments: args)
        let elapsed = Date().timeIntervalSince(start)
        let combined = runRes.stdout + "\n" + runRes.stderr

        let (stPassed, stFailed) = parseSwiftTestingCounts(combined)
        let (xcExec, xcFailed) = parseXCTestCounts(combined)
        let missing = runRes.exitCode == 0 ? [] : SwiftCompilerErrorParser.parseMissingSymbols(from: combined)
        let allLines = combined.components(separatedBy: .newlines)
        let errorLines = allLines.filter { $0.contains(": error:") || $0.contains("error:") || $0.contains("✘ ") || $0.contains("failed") }
        let tailLines: String
        if !errorLines.isEmpty && runRes.exitCode != 0 {
            tailLines = (errorLines.prefix(60) + ["---"] + allLines.suffix(15)).joined(separator: "\n")
        } else {
            tailLines = allLines.suffix(40).joined(separator: "\n")
        }

        return PackageTestResult(
            packageName: packageName,
            packagePath: originalPackagePath,
            passed: runRes.exitCode == 0,
            exitCode: runRes.exitCode,
            swiftTestingPassed: stPassed,
            swiftTestingFailed: stFailed,
            xctestExecuted: xcExec,
            xctestFailed: xcFailed,
            durationSeconds: elapsed,
            missingSymbols: missing,
            outputTail: tailLines
        )
    }

    private func parseSwiftTestingCounts(_ output: String) -> (passed: Int, failed: Int) {
        // Matches: "Test run with 34 tests in 7 suites passed" or "failed after 0.002 seconds with 2 issues"
        var passed = 0
        var failed = 0
        let passPattern = #"Test run with (\d+) tests?(?: in \d+ suites?)? passed"#
        if let rx = try? NSRegularExpression(pattern: passPattern) {
            let ns = output as NSString
            for m in rx.matches(in: output, range: NSRange(location: 0, length: ns.length)) {
                passed += Int(ns.substring(with: m.range(at: 1))) ?? 0
            }
        }
        let failPattern = #"Test run with (\d+) tests?(?: in \d+ suites?)? failed(?: after [0-9.]+ seconds?)? with (\d+) issues?"#
        if let rx = try? NSRegularExpression(pattern: failPattern) {
            let ns = output as NSString
            for m in rx.matches(in: output, range: NSRange(location: 0, length: ns.length)) {
                let total = Int(ns.substring(with: m.range(at: 1))) ?? 0
                let issues = Int(ns.substring(with: m.range(at: 2))) ?? 0
                failed += max(1, issues)
                passed += max(0, total - issues)
            }
        }
        return (passed, failed)
    }

    private func parseXCTestCounts(_ output: String) -> (executed: Int, failed: Int) {
        // Matches final "Executed N tests, with M failures" inside "Test Suite 'All tests'"
        let pattern = #"Executed (\d+) tests?, with (\d+) failures?"#
        guard let rx = try? NSRegularExpression(pattern: pattern) else { return (0, 0) }
        let ns = output as NSString
        let matches = rx.matches(in: output, range: NSRange(location: 0, length: ns.length))
        guard let last = matches.last else { return (0, 0) }
        let exec = Int(ns.substring(with: last.range(at: 1))) ?? 0
        let fail = Int(ns.substring(with: last.range(at: 2))) ?? 0
        return (exec, fail)
    }

    public static func formatHumanReadable(_ summary: TestRunSummary) -> String {
        var lines: [String] = []
        lines.append("Piki Test Summary")
        lines.append("=================")
        lines.append("Project:  \(summary.projectPath)")
        lines.append("Packages: \(summary.passedPackages)/\(summary.results.count) passed")
        lines.append("Tests:    \(summary.totalTestsPassed) passed, \(summary.totalTestsFailed) failed")
        lines.append("")
        for res in summary.results {
            let badge = res.passed ? "PASS" : "FAIL"
            let dur = String(format: "%.2fs", res.durationSeconds)
            lines.append("  [\(badge)] \(res.packageName.padding(toLength: 20, withPad: " ", startingAt: 0)) \(res.totalPassed) passed, \(res.totalFailed) failed (\(dur))")
            if !res.passed && !res.missingSymbols.isEmpty {
                for sym in res.missingSymbols.prefix(5) {
                    lines.append("         - missing: \(sym.symbol) (\(sym.errorCount)x)")
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}
