import Foundation
import PikiProtocol

// MARK: - Structured Missing-API Compiler Error Parser

public enum SwiftCompilerErrorParser {
    public static func parseMissingSymbols(from stderr: String) -> [MissingSymbolEntry] {
        struct Accumulator {
            var count: Int = 0
            var sampleMessage: String
            var files: Set<String> = []
        }

        var buckets: [String: Accumulator] = [:]

        for rawLine in stderr.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard let errRange = line.range(of: ": error: ") else { continue }

            let locationPrefix = String(line[..<errRange.lowerBound])
            let message = String(line[errRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            let file = extractFilePath(from: locationPrefix)

            if let symbol = extractSymbolKey(from: message) {
                if var acc = buckets[symbol] {
                    acc.count += 1
                    if let file { acc.files.insert(file) }
                    buckets[symbol] = acc
                } else {
                    var acc = Accumulator(count: 1, sampleMessage: message)
                    if let file { acc.files.insert(file) }
                    buckets[symbol] = acc
                }
            }
        }

        return buckets.map { symbol, acc in
            MissingSymbolEntry(
                symbol: symbol,
                errorCount: acc.count,
                sampleMessage: acc.sampleMessage,
                files: acc.files.sorted()
            )
        }.sorted { lhs, rhs in
            if lhs.errorCount != rhs.errorCount {
                return lhs.errorCount > rhs.errorCount
            }
            return lhs.symbol < rhs.symbol
        }
    }

    private static func extractFilePath(from prefix: String) -> String? {
        // Format: /path/to/File.swift:42:13
        let parts = prefix.split(separator: ":")
        guard !parts.isEmpty else { return nil }
        return String(parts[0])
    }

    private static func extractSymbolKey(from message: String) -> String? {
        // 1. no such module 'Foo'
        if let mod = extractSingleQuoted(after: "no such module ", in: message) {
            return "module:\(mod)"
        }
        // 2. cannot find 'Foo' in scope / cannot find type 'Foo' in scope
        if let name = extractSingleQuoted(after: "cannot find type ", in: message), message.contains("in scope") {
            return name
        }
        if let name = extractSingleQuoted(after: "cannot find ", in: message), message.contains("in scope") {
            return name
        }
        // 3. value of type 'Foo' has no member 'bar' / type 'Foo' has no member 'bar'
        if let typeName = extractSingleQuoted(after: "value of type ", in: message),
           let member = extractSingleQuoted(after: "has no member ", in: message)
        {
            return "\(typeName).\(member)"
        }
        if let typeName = extractSingleQuoted(after: "type ", in: message),
           let member = extractSingleQuoted(after: "has no member ", in: message)
        {
            return "\(typeName).\(member)"
        }
        // 4. cannot infer contextual base in reference to member 'foo'
        if let member = extractSingleQuoted(after: "reference to member ", in: message) {
            return ".\(member)"
        }
        // 5. cannot find operator 'foo' in scope
        if let op = extractSingleQuoted(after: "cannot find operator ", in: message) {
            return "operator:\(op)"
        }
        // 6. extra argument 'foo' in call / missing argument for parameter 'foo'
        if let arg = extractSingleQuoted(after: "extra argument ", in: message) {
            return "extraArg:\(arg)"
        }
        if let param = extractSingleQuoted(after: "missing argument for parameter ", in: message) {
            return "missingParam:\(param)"
        }
        return nil
    }

    private static func extractSingleQuoted(after prefix: String, in text: String) -> String? {
        guard let range = text.range(of: prefix) else { return nil }
        let rest = text[range.upperBound...]
        guard let open = rest.firstIndex(of: "'") else { return nil }
        let innerStart = rest.index(after: open)
        guard let close = rest[innerStart...].firstIndex(of: "'") else { return nil }
        return String(rest[innerStart..<close])
    }
}

// MARK: - App Compiler

public struct CompiledApp: Sendable, Equatable {
    public let appName: String
    public let executablePath: String
    public let projectPath: String
    public let sourceFiles: [String]
    public let sdkDir: String
    public let buildHash: String
    public let cacheHit: Bool
    public let resourceDirs: [String]

    public init(
        appName: String,
        executablePath: String,
        projectPath: String,
        sourceFiles: [String],
        sdkDir: String,
        buildHash: String,
        cacheHit: Bool,
        resourceDirs: [String] = []
    ) {
        self.appName = appName
        self.executablePath = executablePath
        self.projectPath = projectPath
        self.sourceFiles = sourceFiles
        self.sdkDir = sdkDir
        self.buildHash = buildHash
        self.cacheHit = cacheHit
        self.resourceDirs = resourceDirs
    }
}

public enum AppCompileError: Error, LocalizedError, Sendable {
    case projectNotFound(String)
    case noBuildableTarget(String)
    case noSwiftFiles(String)
    case compilationFailed(target: String, command: String, exitCode: Int32, stderr: String, missingSymbols: [MissingSymbolEntry])

    public var errorDescription: String? {
        switch self {
        case .projectNotFound(let p):
            return "No SwiftPM package or Xcode project found at '\(p)'"
        case .noBuildableTarget(let p):
            return "No executable or application target found in '\(p)'"
        case .noSwiftFiles(let name):
            return "No .swift source files found for target '\(name)'"
        case .compilationFailed(let target, _, let code, let stderr, let missing):
            var msg = "Compilation of '\(target)' failed (exit \(code))."
            if !missing.isEmpty {
                msg += "\nMissing APIs (\(missing.count)):"
                for entry in missing.prefix(15) {
                    msg += "\n  - \(entry.symbol) (\(entry.errorCount)x): \(entry.sampleMessage)"
                }
            }
            if !stderr.isEmpty {
                let allLines = stderr.components(separatedBy: .newlines)
                let errorLines = allLines.filter { $0.contains("error:") || $0.contains("fatal:") }
                let preview: String
                if !errorLines.isEmpty {
                    preview = errorLines.prefix(40).joined(separator: "\n")
                } else {
                    preview = allLines.suffix(40).joined(separator: "\n")
                }
                msg += "\n\nCompiler output:\n\(preview)"
            }
            return msg
        }
    }
}

public struct AppCompileOptions: Sendable {
    public var targetName: String?
    public var configuration: String
    public var extraDefines: [String]
    public var forceRebuild: Bool
    public var forceSDKRebuild: Bool

    public init(
        targetName: String? = nil,
        configuration: String = "Debug",
        extraDefines: [String] = [],
        forceRebuild: Bool = false,
        forceSDKRebuild: Bool = false
    ) {
        self.targetName = targetName
        self.configuration = configuration
        self.extraDefines = extraDefines
        self.forceRebuild = forceRebuild
        self.forceSDKRebuild = forceSDKRebuild
    }
}

public struct AppCompiler: Sendable {
    public let registry: SimRegistry
    public let sdkCompiler: SDKCompiler

    public init(registry: SimRegistry = SimRegistry(), pikiRoot: String? = nil) {
        self.registry = registry
        self.sdkCompiler = SDKCompiler(registry: registry, pikiRoot: pikiRoot)
    }

    public func compile(projectPath: String, options: AppCompileOptions = AppCompileOptions()) throws -> CompiledApp {
        let sdk = try sdkCompiler.ensureCompiledSDK(forceRebuild: options.forceSDKRebuild)
        let stdPath = BuildPathUtils.standardize(projectPath)
        let fm = FileManager.default

        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: stdPath, isDirectory: &isDir) else {
            throw AppCompileError.projectNotFound(stdPath)
        }

        // Case 1: Single .swift file
        if !isDir.boolValue && stdPath.hasSuffix(".swift") {
            let appName = ((stdPath as NSString).lastPathComponent as NSString).deletingPathExtension
            return try compileExecutable(
                appName: appName,
                projectPath: stdPath,
                swiftFiles: [stdPath],
                localDepPackages: [],
                defines: ["DEBUG"] + options.extraDefines,
                sdk: sdk,
                options: options
            )
        }

        // Case 2: .xcodeproj directly
        if stdPath.hasSuffix(".xcodeproj") || stdPath.hasSuffix(".pbxproj") {
            return try compileXcodeProject(path: stdPath, sdk: sdk, options: options)
        }

        // Case 3: Directory containing Package.swift
        let packageSwift = (stdPath as NSString).appendingPathComponent("Package.swift")
        if fm.fileExists(atPath: packageSwift) {
            return try compileSwiftPMPackage(directory: stdPath, sdk: sdk, options: options)
        }

        // Case 4: Directory containing a *.xcodeproj
        if let entries = try? fm.contentsOfDirectory(atPath: stdPath),
           let xcodeproj = entries.sorted().first(where: { $0.hasSuffix(".xcodeproj") })
        {
            let fullProj = (stdPath as NSString).appendingPathComponent(xcodeproj)
            return try compileXcodeProject(path: fullProj, sdk: sdk, options: options)
        }

        throw AppCompileError.projectNotFound(stdPath)
    }

    // MARK: - SwiftPM App Compilation

    private func compileSwiftPMPackage(
        directory: String,
        sdk: CompiledSDK,
        options: AppCompileOptions
    ) throws -> CompiledApp {
        let pkg = try SwiftPMLoader().load(directory: directory)
        let target: SwiftPMTarget
        if let requested = options.targetName {
            guard let found = pkg.targets.first(where: { $0.name == requested }) else {
                throw AppCompileError.noBuildableTarget("Target '\(requested)' not found in \(directory)")
            }
            target = found
        } else if let exec = pkg.executableTargets.first {
            target = exec
        } else if let reg = pkg.nonTestTargets.first {
            target = reg
        } else {
            throw AppCompileError.noBuildableTarget(directory)
        }

        guard !target.swiftFiles.isEmpty else {
            throw AppCompileError.noSwiftFiles(target.name)
        }

        // Build any in-package library targets that this executable depends on
        let depLibraries = pkg.libraryTargets.filter { target.dependencies.contains($0.name) }
        var extraLocalPkgs: [(name: String, files: [String], deps: [String])] = []
        for lib in depLibraries where !lib.swiftFiles.isEmpty {
            extraLocalPkgs.append((lib.name, lib.swiftFiles, lib.dependencies))
        }

        let defines = (options.configuration.lowercased() == "debug" ? ["DEBUG"] : []) + options.extraDefines
        return try compileExecutable(
            appName: target.name,
            projectPath: directory,
            swiftFiles: target.swiftFiles,
            localDepPackages: extraLocalPkgs,
            defines: defines,
            sdk: sdk,
            options: options,
            resourceDirs: [directory]
        )
    }

    // MARK: - Xcode Project App Compilation

    private func compileXcodeProject(
        path: String,
        sdk: CompiledSDK,
        options: AppCompileOptions
    ) throws -> CompiledApp {
        let model = try PBXProjParser().parse(path: path)
        let target: XcodeTarget
        if let requested = options.targetName {
            guard let found = model.targets.first(where: { $0.name == requested }) else {
                throw AppCompileError.noBuildableTarget("Target '\(requested)' not found in \(path)")
            }
            target = found
        } else if let app = model.targets.first(where: \.isAppTarget) {
            target = app
        } else if let nonTest = model.targets.first(where: { !$0.isTestTarget }) {
            target = nonTest
        } else {
            throw AppCompileError.noBuildableTarget(path)
        }

        let swiftFiles = target.allSwiftFiles
        guard !swiftFiles.isEmpty else {
            throw AppCompileError.noSwiftFiles(target.name)
        }

        let settings = model.resolvedBuildSettings(forTarget: target.name, configuration: options.configuration)
        var defines: [String] = []
        if let activeConds = settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] {
            defines.append(contentsOf: activeConds.split(separator: " ").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("$") })
        }
        if options.configuration.lowercased() == "debug" && !defines.contains("DEBUG") {
            defines.append("DEBUG")
        }
        defines.append(contentsOf: options.extraDefines)

        // If this Xcode project depends on local SwiftPM packages (which may themselves have
        // remote dependencies, resources, .xcassets, .xcstrings, and Swift 6.2 settings),
        // stage them with PackageStager and build via a generated umbrella SwiftPM executable package.
        if !model.localPackages.isEmpty {
            return try compileStagedXcodeApp(
                model: model,
                target: target,
                swiftFiles: swiftFiles,
                settings: settings,
                defines: defines,
                sdk: sdk,
                options: options
            )
        }

        // Load local packages referenced by the project
        let spmLoader = SwiftPMLoader()
        var localMods: [(name: String, files: [String], deps: [String])] = []
        for localPkg in model.localPackages {
            if let loaded = try? spmLoader.load(directory: localPkg.resolvedPath, allowDumpPackage: false) {
                for libTarget in loaded.nonTestTargets where !libTarget.swiftFiles.isEmpty {
                    localMods.append((libTarget.name, libTarget.swiftFiles, libTarget.dependencies))
                }
            }
        }

        let sortedLocalMods = topologicalSortModules(localMods)
        return try compileExecutable(
            appName: target.name,
            projectPath: model.projectPath,
            swiftFiles: swiftFiles,
            localDepPackages: sortedLocalMods,
            defines: defines,
            sdk: sdk,
            options: options
        )
    }

    private func compileStagedXcodeApp(
        model: XcodeProjectModel,
        target: XcodeTarget,
        swiftFiles: [String],
        settings: [String: String],
        defines: [String],
        sdk: CompiledSDK,
        options: AppCompileOptions
    ) throws -> CompiledApp {
        let fm = FileManager.default
        let sanitizedName = target.name.replacingOccurrences(of: " ", with: "_")
        let stager = PackageStager(registry: registry)
        let localPkgPaths = model.localPackages.map(\.resolvedPath)
        let stagedMap = try stager.stageAll(packagePaths: localPkgPaths)
        guard let firstStaged = stagedMap.values.first else {
            throw AppCompileError.noBuildableTarget("Failed to stage local packages for '\(target.name)'")
        }

        // Umbrella package lives right beside the staged packages so relative paths & shared scratch work cleanly
        let umbrellaDir = (firstStaged.stagingRoot as NSString).appendingPathComponent("piki-app-\(sanitizedName)")
        let sourcesDir = ((umbrellaDir as NSString).appendingPathComponent("Sources") as NSString)
            .appendingPathComponent(sanitizedName)
        try fm.createDirectory(atPath: sourcesDir, withIntermediateDirectories: true)

        // Stage app target .swift files (preserving subdirectories & applying @Entry / Linux ObjC lowering)
        let targetRootDir = (model.projectDir as NSString).appendingPathComponent(target.name)
        var keepFiles = Set<String>()
        for srcFile in swiftFiles {
            let rel: String
            if srcFile.hasPrefix(targetRootDir + "/") {
                rel = String(srcFile.dropFirst(targetRootDir.count + 1))
            } else {
                rel = (srcFile as NSString).lastPathComponent
            }
            let dstFile = (sourcesDir as NSString).appendingPathComponent(rel)
            try fm.createDirectory(atPath: (dstFile as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            if let raw = try? String(contentsOfFile: srcFile, encoding: .utf8) {
                let transformed = PackageStager.transformSwiftSource(raw, lowerObjCInterop: stager.lowerObjCInterop)
                let newData = Data(transformed.utf8)
                if (try? Data(contentsOf: URL(fileURLWithPath: dstFile))) != newData {
                    try newData.write(to: URL(fileURLWithPath: dstFile), options: .atomic)
                }
                keepFiles.insert(dstFile)
            }
        }

        // Generate .xcassets and .xcstrings symbols for the app target itself (using Bundle.main)
        let appSearchDir = fm.fileExists(atPath: targetRootDir) ? targetRootDir : model.projectDir
        var xcassetsPaths: [String] = []
        var xcstringsPaths: [String] = []
        if let enumerator = fm.enumerator(atPath: appSearchDir) {
            while let rel = enumerator.nextObject() as? String {
                let full = (appSearchDir as NSString).appendingPathComponent(rel)
                if rel.hasSuffix(".xcassets") {
                    xcassetsPaths.append(full)
                    enumerator.skipDescendants()
                } else if rel.hasSuffix(".xcstrings") {
                    xcstringsPaths.append(full)
                }
            }
        }
        if !xcassetsPaths.isEmpty {
            let assetGen = AssetCatalogGenerator()
            let scanned = try assetGen.scan(catalogPaths: xcassetsPaths.sorted())
            if !scanned.images.isEmpty || !scanned.colors.isEmpty {
                let swiftSrc = assetGen.generateSwiftSource(for: scanned, bundleExpression: "Bundle.main")
                let outPath = (sourcesDir as NSString).appendingPathComponent("PikiGeneratedAssetSymbols.swift")
                let newData = Data(swiftSrc.utf8)
                if (try? Data(contentsOf: URL(fileURLWithPath: outPath))) != newData {
                    try newData.write(to: URL(fileURLWithPath: outPath), options: .atomic)
                }
                keepFiles.insert(outPath)
            }
        }
        if !xcstringsPaths.isEmpty {
            let stringGen = StringCatalogGenerator()
            let scanned = try stringGen.scan(catalogPaths: xcstringsPaths.sorted())
            if !scanned.entries.isEmpty {
                let swiftSrc = stringGen.generateSwiftSource(for: scanned, bundleExpression: "Bundle.main")
                let outPath = (sourcesDir as NSString).appendingPathComponent("PikiGeneratedStringSymbols.swift")
                let newData = Data(swiftSrc.utf8)
                if (try? Data(contentsOf: URL(fileURLWithPath: outPath))) != newData {
                    try newData.write(to: URL(fileURLWithPath: outPath), options: .atomic)
                }
                keepFiles.insert(outPath)
            }
        }

        // Remove stale files from previous staging runs inside Sources/<sanitizedName>
        if let enumerator = fm.enumerator(atPath: sourcesDir) {
            var stale: [String] = []
            while let rel = enumerator.nextObject() as? String {
                let full = (sourcesDir as NSString).appendingPathComponent(rel)
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: full, isDirectory: &isDir), !isDir.boolValue, !keepFiles.contains(full) {
                    stale.append(full)
                }
            }
            for f in stale {
                try? fm.removeItem(atPath: f)
            }
        }

        // Build umbrella Package.swift pulling in all staged local packages
        var pkgDepLines: [String] = []
        var targetDepLines: [String] = []
        let spmLoader = SwiftPMLoader()
        for localPkg in model.localPackages.sorted(by: { $0.resolvedPath < $1.resolvedPath }) {
            guard let staged = stagedMap[BuildPathUtils.standardize(localPkg.resolvedPath)] else { continue }
            let pkgDirName = (staged.stagedPath as NSString).lastPathComponent
            pkgDepLines.append("    .package(path: \"\(staged.stagedPath)\"),")
            if let loaded = try? spmLoader.load(directory: staged.stagedPath, allowDumpPackage: false) {
                let libNames = loaded.libraryTargets.map { $0.name }
                if libNames.isEmpty {
                    targetDepLines.append("        .product(name: \"\(pkgDirName)\", package: \"\(pkgDirName)\"),")
                } else {
                    for lib in libNames {
                        targetDepLines.append("        .product(name: \"\(lib)\", package: \"\(pkgDirName)\"),")
                    }
                }
            } else {
                targetDepLines.append("        .product(name: \"\(pkgDirName)\", package: \"\(pkgDirName)\"),")
            }
        }

        var swiftSettingsLines: [String] = []
        if settings["SWIFT_DEFAULT_ACTOR_ISOLATION"]?.lowercased() == "mainactor" {
            swiftSettingsLines.append("        .defaultIsolation(MainActor.self),")
        }
        for def in defines {
            swiftSettingsLines.append("        .define(\"\(def)\"),")
        }

        let manifest = """
        // swift-tools-version: 6.2
        import PackageDescription

        let package = Package(
          name: "\(sanitizedName)PikiApp",
          platforms: [.macOS("\(SDKCompiler.hostMacOSDeploymentTarget)")],
          dependencies: [
        \(pkgDepLines.joined(separator: "\n"))
          ],
          targets: [
            .executableTarget(
              name: "\(sanitizedName)",
              dependencies: [
        \(targetDepLines.joined(separator: "\n"))
              ],
              path: "Sources/\(sanitizedName)",
              swiftSettings: [
        \(swiftSettingsLines.joined(separator: "\n"))
              ]
            )
          ]
        )
        """
        let manifestPath = (umbrellaDir as NSString).appendingPathComponent("Package.swift")
        let manifestData = Data(manifest.utf8)
        if (try? Data(contentsOf: URL(fileURLWithPath: manifestPath))) != manifestData {
            try manifestData.write(to: URL(fileURLWithPath: manifestPath), options: .atomic)
        }

        // Reuse the same workspace scratch directory as `piki test` so shared dependencies stay cached
        let rootHash = String(PikiHasher.sha256Hex(Data(firstStaged.stagingRoot.utf8)).prefix(12))
        let scratchDir = ((registry.cacheDir as NSString).appendingPathComponent("app-scratch") as NSString)
            .appendingPathComponent("workspace-\(rootHash)")
        try fm.createDirectory(atPath: scratchDir, withIntermediateDirectories: true)

        var buildArgs: [String] = [
            "build",
            "--package-path", umbrellaDir,
            "--scratch-path", scratchDir,
            "--product", sanitizedName,
            "-Xswiftc", "-I", "-Xswiftc", sdk.sdkDir,
            "-Xlinker", "-L\(sdk.sdkDir)",
            "-Xlinker", "-rpath", "-Xlinker", sdk.sdkDir,
        ]
        #if os(Linux)
        buildArgs.append(contentsOf: [
            "-Xswiftc", "-Xfrontend", "-Xswiftc", "-import-module",
            "-Xswiftc", "-Xfrontend", "-Xswiftc", "PikiLinuxFoundation",
            "-Xlinker", "--no-as-needed",
        ])
        #endif
        for mod in sdk.allModules {
            buildArgs.append(contentsOf: ["-Xlinker", "-l\(mod)"])
        }
        #if os(Linux)
        buildArgs.append(contentsOf: ["-Xlinker", "--as-needed"])
        #endif

        let buildRes = try BuildProcessRunner.run(executable: "swift", arguments: buildArgs)
        guard buildRes.exitCode == 0 else {
            let combined = buildRes.stdout + "\n" + buildRes.stderr
            let missing = SwiftCompilerErrorParser.parseMissingSymbols(from: combined)
            throw AppCompileError.compilationFailed(
                target: target.name,
                command: "swift " + buildArgs.joined(separator: " "),
                exitCode: buildRes.exitCode,
                stderr: combined,
                missingSymbols: missing
            )
        }

        // Locate built binary & resource bundles in scratchDir/debug
        let binDirRes = try BuildProcessRunner.run(
            executable: "swift",
            arguments: ["build", "--package-path", umbrellaDir, "--scratch-path", scratchDir, "--show-bin-path"]
        )
        let binDir = binDirRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let builtBinary = (binDir as NSString).appendingPathComponent(sanitizedName)
        guard fm.isExecutableFile(atPath: builtBinary) else {
            throw AppCompileError.compilationFailed(
                target: target.name,
                command: "swift build",
                exitCode: 1,
                stderr: "Built executable not found at \(builtBinary)",
                missingSymbols: []
            )
        }

        // Assemble a real .app bundle so Bundle.main.infoDictionary, Bundle.main.url(forResource:),
        // and SwiftPM Bundle.module resource bundles work natively on both macOS and Linux.
        let bundleRoot = ((registry.cacheDir as NSString).appendingPathComponent("apps") as NSString)
            .appendingPathComponent("\(sanitizedName)-\(rootHash).app")
        #if os(macOS)
        let contentsDir = (bundleRoot as NSString).appendingPathComponent("Contents")
        let macOSDir = (contentsDir as NSString).appendingPathComponent("MacOS")
        let resourcesDir = (contentsDir as NSString).appendingPathComponent("Resources")
        let plistPath = (contentsDir as NSString).appendingPathComponent("Info.plist")
        let finalExec = (macOSDir as NSString).appendingPathComponent(sanitizedName)
        #else
        let macOSDir = bundleRoot
        let resourcesDir = (bundleRoot as NSString).appendingPathComponent("Resources")
        let plistPath = (bundleRoot as NSString).appendingPathComponent("Info.plist")
        let finalExec = (bundleRoot as NSString).appendingPathComponent(sanitizedName)
        #endif

        try fm.createDirectory(atPath: macOSDir, withIntermediateDirectories: true)
        try fm.createDirectory(atPath: resourcesDir, withIntermediateDirectories: true)

        try? fm.removeItem(atPath: finalExec)
        try fm.copyItem(atPath: builtBinary, toPath: finalExec)

        // Write expanded Info.plist
        let plistData = try InfoPlistExpander.expand(
            targetName: target.name,
            projectDir: model.projectDir,
            buildSettings: settings
        )
        try plistData.write(to: URL(fileURLWithPath: plistPath), options: .atomic)

        // Link SwiftPM resource bundles (*.bundle / *.resources) into BOTH bundle root & MacOS/Resources
        var resourceDirs: [String] = [resourcesDir, appSearchDir]
        if let binEntries = try? fm.contentsOfDirectory(atPath: binDir) {
            for entry in binEntries where entry.hasSuffix(".bundle") || entry.hasSuffix(".resources") {
                let srcBundle = (binDir as NSString).appendingPathComponent(entry)
                for destParent in [macOSDir, resourcesDir, bundleRoot] {
                    let dst = (destParent as NSString).appendingPathComponent(entry)
                    try? fm.removeItem(atPath: dst)
                    try? fm.createSymbolicLink(atPath: dst, withDestinationPath: srcBundle)
                }
                resourceDirs.append(srcBundle)
            }
        }

        // Also add all local packages' Sources/ directories to resourceDirs so FontManager & SVGRasterizer
        // find custom .ttf/.otf fonts and .xcassets/.svg icons directly.
        for localPkg in model.localPackages {
            let pkgSources = (localPkg.resolvedPath as NSString).appendingPathComponent("Sources")
            if fm.fileExists(atPath: pkgSources) {
                resourceDirs.append(pkgSources)
            }
        }

        // Synthesize placeholder .mlmodelc directories for any .mlpackage/.mlmodel referenced by pbxproj
        // when the compiled model isn't present in the repo (CoreML is shimmed in Piki).
        let pbxPath = (model.projectPath as NSString).appendingPathComponent("project.pbxproj")
        if let pbxText = try? String(contentsOfFile: pbxPath, encoding: .utf8),
           let mlRegex = try? NSRegularExpression(pattern: #"([A-Za-z0-9_-]+)\.(?:mlpackage|mlmodel)\b"#)
        {
            let ns = pbxText as NSString
            var seenModels = Set<String>()
            for m in mlRegex.matches(in: pbxText, range: NSRange(location: 0, length: ns.length)) {
                let modelName = ns.substring(with: m.range(at: 1))
                guard seenModels.insert(modelName).inserted else { continue }
                let mlmodelcDir = (resourcesDir as NSString).appendingPathComponent("\(modelName).mlmodelc")
                if !fm.fileExists(atPath: mlmodelcDir) {
                    try? fm.createDirectory(atPath: mlmodelcDir, withIntermediateDirectories: true)
                }
            }
        }

        return CompiledApp(
            appName: target.name,
            executablePath: finalExec,
            projectPath: model.projectPath,
            sourceFiles: swiftFiles,
            sdkDir: sdk.sdkDir,
            buildHash: rootHash,
            cacheHit: false,
            resourceDirs: resourceDirs
        )
    }

    // MARK: - Core Compilation & Incremental Cache

    private func compileExecutable(
        appName: String,
        projectPath: String,
        swiftFiles: [String],
        localDepPackages: [(name: String, files: [String], deps: [String])],
        defines: [String],
        sdk: CompiledSDK,
        options: AppCompileOptions,
        resourceDirs: [String] = []
    ) throws -> CompiledApp {
        let buildHash = computeAppHash(
            sdkHash: sdk.hash,
            configuration: options.configuration,
            defines: defines,
            swiftFiles: swiftFiles,
            localDepPackages: localDepPackages
        )
        let shortHash = String(buildHash.prefix(16))
        let sanitizedName = appName.replacingOccurrences(of: " ", with: "_")
        let appCacheDir = ((registry.cacheDir as NSString).appendingPathComponent("apps") as NSString)
            .appendingPathComponent("\(sanitizedName)-\(shortHash)")
        let executablePath = (appCacheDir as NSString).appendingPathComponent(sanitizedName)

        let fm = FileManager.default
        if !options.forceRebuild && fm.isExecutableFile(atPath: executablePath) {
            return CompiledApp(
                appName: appName,
                executablePath: executablePath,
                projectPath: projectPath,
                sourceFiles: swiftFiles,
                sdkDir: sdk.sdkDir,
                buildHash: buildHash,
                cacheHit: true,
                resourceDirs: resourceDirs
            )
        }

        try fm.createDirectory(atPath: appCacheDir, withIntermediateDirectories: true)

        let ext = SDKCompiler.dynamicLibExtension
        let depsDir = (appCacheDir as NSString).appendingPathComponent("deps")
        var builtDepNames: [String] = []

        if !localDepPackages.isEmpty {
            try fm.createDirectory(atPath: depsDir, withIntermediateDirectories: true)
            for mod in localDepPackages {
                let libName = "lib\(mod.name).\(ext)"
                let outLib = (depsDir as NSString).appendingPathComponent(libName)
                let outMod = (depsDir as NSString).appendingPathComponent("\(mod.name).swiftmodule")

                var depArgs: [String] = [
                    "-emit-library",
                    "-emit-module",
                    "-parse-as-library",
                    "-module-name", mod.name,
                    "-emit-module-path", outMod,
                    "-o", outLib,
                    "-I", sdk.sdkDir,
                    "-L", sdk.sdkDir,
                    "-I", depsDir,
                    "-L", depsDir,
                ]
                for def in defines {
                    depArgs.append("-D\(def)")
                }
                #if os(macOS)
                depArgs.append(contentsOf: ["-Xlinker", "-install_name", "-Xlinker", "@rpath/\(libName)"])
                #else
                depArgs.append(contentsOf: ["-Xlinker", "-soname", "-Xlinker", libName])
                #endif
                depArgs.append(contentsOf: ["-Xlinker", "-rpath", "-Xlinker", sdk.sdkDir])
                depArgs.append(contentsOf: ["-Xlinker", "-rpath", "-Xlinker", depsDir])

                for sdkMod in sdk.allModules {
                    depArgs.append((sdk.sdkDir as NSString).appendingPathComponent("lib\(sdkMod).\(ext)"))
                }
                for prevDep in builtDepNames {
                    depArgs.append((depsDir as NSString).appendingPathComponent("lib\(prevDep).\(ext)"))
                }
                depArgs.append(contentsOf: mod.files)

                let res = try BuildProcessRunner.run(executable: "swiftc", arguments: depArgs)
                guard res.exitCode == 0 else {
                    let missing = SwiftCompilerErrorParser.parseMissingSymbols(from: res.stderr)
                    throw AppCompileError.compilationFailed(
                        target: mod.name,
                        command: "swiftc " + depArgs.joined(separator: " "),
                        exitCode: res.exitCode,
                        stderr: res.stderr,
                        missingSymbols: missing
                    )
                }
                builtDepNames.append(mod.name)
            }
        }

        // Determine whether to pass -parse-as-library (required when compiling a single file with @main)
        let hasMainSwift = swiftFiles.contains { ($0 as NSString).lastPathComponent == "main.swift" }
        let hasAtMain = swiftFiles.contains { path in
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return false }
            return text.contains("@main") || text.contains("@UIApplicationMain")
        }

        var args: [String] = []
        if !hasMainSwift && (hasAtMain || swiftFiles.count > 1) {
            args.append("-parse-as-library")
        }
        args.append(contentsOf: [
            "-module-name", sanitizedName,
            "-o", executablePath,
            "-I", sdk.sdkDir,
            "-L", sdk.sdkDir,
        ])
        if !builtDepNames.isEmpty {
            args.append(contentsOf: ["-I", depsDir, "-L", depsDir])
        }
        for def in defines {
            args.append("-D\(def)")
        }
        args.append(contentsOf: ["-Xlinker", "-rpath", "-Xlinker", sdk.sdkDir])
        if !builtDepNames.isEmpty {
            args.append(contentsOf: ["-Xlinker", "-rpath", "-Xlinker", depsDir])
        }

        // Link all built SDK modules by explicit path for fast, unambiguous linking
        for sdkMod in sdk.allModules {
            args.append((sdk.sdkDir as NSString).appendingPathComponent("lib\(sdkMod).\(ext)"))
        }
        for depMod in builtDepNames {
            args.append((depsDir as NSString).appendingPathComponent("lib\(depMod).\(ext)"))
        }

        args.append(contentsOf: swiftFiles)

        let res = try BuildProcessRunner.run(executable: "swiftc", arguments: args)
        guard res.exitCode == 0 else {
            let missing = SwiftCompilerErrorParser.parseMissingSymbols(from: res.stderr)
            throw AppCompileError.compilationFailed(
                target: appName,
                command: "swiftc " + args.joined(separator: " "),
                exitCode: res.exitCode,
                stderr: res.stderr,
                missingSymbols: missing
            )
        }

        return CompiledApp(
            appName: appName,
            executablePath: executablePath,
            projectPath: projectPath,
            sourceFiles: swiftFiles,
            sdkDir: sdk.sdkDir,
            buildHash: buildHash,
            cacheHit: false,
            resourceDirs: resourceDirs
        )
    }

    private func computeAppHash(
        sdkHash: String,
        configuration: String,
        defines: [String],
        swiftFiles: [String],
        localDepPackages: [(name: String, files: [String], deps: [String])]
    ) -> String {
        var data = Data()
        data.append(Data("piki-app-v1\n".utf8))
        data.append(Data(sdkHash.utf8))
        data.append(Data("\n\(configuration)\n".utf8))
        data.append(Data(defines.sorted().joined(separator: ",").utf8))
        data.append(Data("\n".utf8))

        let allFiles = (swiftFiles + localDepPackages.flatMap(\.files)).sorted()
        for path in allFiles {
            data.append(Data(path.utf8))
            data.append(Data("\0".utf8))
            if let fileData = try? Data(contentsOf: URL(fileURLWithPath: path)) {
                data.append(fileData)
            }
            data.append(Data("\0".utf8))
        }
        return PikiHasher.sha256Hex(data)
    }

    private func topologicalSortModules(
        _ modules: [(name: String, files: [String], deps: [String])]
    ) -> [(name: String, files: [String], deps: [String])] {
        var map: [String: (name: String, files: [String], deps: [String])] = [:]
        for m in modules { map[m.name] = m }

        var visited = Set<String>()
        var temp = Set<String>()
        var result: [(name: String, files: [String], deps: [String])] = []

        func visit(_ name: String) {
            guard !visited.contains(name), !temp.contains(name), let mod = map[name] else { return }
            temp.insert(name)
            for dep in mod.deps {
                visit(dep)
            }
            temp.remove(name)
            visited.insert(name)
            result.append(mod)
        }

        for m in modules.sorted(by: { $0.name < $1.name }) {
            visit(m.name)
        }
        return result
    }
}
