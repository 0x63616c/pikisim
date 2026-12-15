import Foundation
import PikiProtocol

public struct CompiledSDK: Codable, Sendable, Equatable {
    public let hash: String
    public let sdkDir: String
    public let pikiRoot: String
    public let swiftVersion: String
    public let coreModules: [String]
    public let shimModules: [String]
    public let cacheHit: Bool

    public var allModules: [String] {
        coreModules + shimModules
    }

    public init(
        hash: String,
        sdkDir: String,
        pikiRoot: String,
        swiftVersion: String,
        coreModules: [String],
        shimModules: [String],
        cacheHit: Bool
    ) {
        self.hash = hash
        self.sdkDir = sdkDir
        self.pikiRoot = pikiRoot
        self.swiftVersion = swiftVersion
        self.coreModules = coreModules
        self.shimModules = shimModules
        self.cacheHit = cacheHit
    }
}

public enum SDKCompilerError: Error, LocalizedError, Sendable {
    case pikiRootNotFound
    case stepFailed(module: String, command: String, exitCode: Int32, stderr: String)

    public var errorDescription: String? {
        switch self {
        case .pikiRootNotFound:
            return "Could not locate Piki repository Sources/ root. Set PIKI_ROOT environment variable."
        case .stepFailed(let mod, _, let code, let stderr):
            return "Failed to compile Piki SDK module '\(mod)' (exit \(code)):\n\(stderr)"
        }
    }
}

public struct SDKCompiler: Sendable {
    public let registry: SimRegistry
    public let explicitPikiRoot: String?

    public init(registry: SimRegistry = SimRegistry(), pikiRoot: String? = nil) {
        self.registry = registry
        self.explicitPikiRoot = pikiRoot
    }

    public static var dynamicLibExtension: String {
        #if os(Linux)
        return "so"
        #else
        return "dylib"
        #endif
    }

    public func locatePikiRoot() throws -> String {
        let fm = FileManager.default
        func isValidRoot(_ dir: String) -> Bool {
            let proto = (dir as NSString).appendingPathComponent("Sources/PikiProtocol/Protocol.swift")
            return fm.fileExists(atPath: proto)
        }

        // 1. Explicit parameter
        if let explicitPikiRoot, isValidRoot(explicitPikiRoot) {
            return BuildPathUtils.standardize(explicitPikiRoot)
        }

        // 2. PIKI_ROOT environment variable
        if let envRoot = ProcessInfo.processInfo.environment["PIKI_ROOT"], !envRoot.isEmpty, isValidRoot(envRoot) {
            return BuildPathUtils.standardize(envRoot)
        }

        // 2b. ~/.piki/piki-root pointer file (written by scripts/install.sh)
        let rootPointer = (registry.rootDir as NSString).appendingPathComponent("piki-root")
        if let saved = try? String(contentsOfFile: rootPointer, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !saved.isEmpty,
           isValidRoot(saved)
        {
            return BuildPathUtils.standardize(saved)
        }

        // 3. Executable path ancestors (e.g. .build/debug/piki -> repo root)
        if let execPath = ProcessInfo.processInfo.arguments.first {
            let resolvedExec = URL(fileURLWithPath: execPath).resolvingSymlinksInPath().path
            if let found = walkUpForRoot(startingAt: resolvedExec, isValid: isValidRoot) {
                return found
            }
        }

        // 4. Current working directory and ancestors
        let cwd = fm.currentDirectoryPath
        if let found = walkUpForRoot(startingAt: cwd, isValid: isValidRoot) {
            return found
        }

        // 5. Compile-time source file fallback (handy for `swift test` and local dev)
        let compileFile = #filePath
        if let found = walkUpForRoot(startingAt: compileFile, isValid: isValidRoot) {
            return found
        }

        throw SDKCompilerError.pikiRootNotFound
    }

    private func walkUpForRoot(startingAt path: String, isValid: (String) -> Bool) -> String? {
        var current = BuildPathUtils.standardize(path)
        var isDir: ObjCBool = false
        if !FileManager.default.fileExists(atPath: current, isDirectory: &isDir) || !isDir.boolValue {
            current = (current as NSString).deletingLastPathComponent
        }
        for _ in 0..<12 {
            if isValid(current) { return current }
            let parent = (current as NSString).deletingLastPathComponent
            if parent == current || parent.isEmpty { break }
            current = parent
        }
        return nil
    }

    public func ensureCompiledSDK(forceRebuild: Bool = false) throws -> CompiledSDK {
        let pikiRoot = try locatePikiRoot()
        let swiftVersion = try detectSwiftVersion()
        let hash = try computeSDKHash(pikiRoot: pikiRoot, swiftVersion: swiftVersion)
        let shortHash = String(hash.prefix(16))
        let canonicalCacheDir = URL(fileURLWithPath: registry.cacheDir).resolvingSymlinksInPath().path
        let sdkDir = ((canonicalCacheDir as NSString).appendingPathComponent("sdk") as NSString)
            .appendingPathComponent(shortHash)
        let manifestPath = (sdkDir as NSString).appendingPathComponent("manifest.json")

        if !forceRebuild,
           let data = try? Data(contentsOf: URL(fileURLWithPath: manifestPath)),
           let cached = try? JSONDecoder().decode(CompiledSDK.self, from: data),
           cached.hash == hash,
           verifyArtifactsExist(sdkDir: sdkDir, modules: cached.allModules)
        {
            return CompiledSDK(
                hash: cached.hash,
                sdkDir: cached.sdkDir,
                pikiRoot: pikiRoot,
                swiftVersion: cached.swiftVersion,
                coreModules: cached.coreModules,
                shimModules: cached.shimModules,
                cacheHit: true
            )
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: sdkDir) {
            try? fm.removeItem(atPath: sdkDir)
        }
        try fm.createDirectory(atPath: sdkDir, withIntermediateDirectories: true)

        let sourcesDir = (pikiRoot as NSString).appendingPathComponent("Sources")
        var coreModules: [String] = []
        var shimModules: [String] = []

        // 1. CPikiRaster (C static library)
        let cRasterDir = (sourcesDir as NSString).appendingPathComponent("CPikiRaster")
        let cRasterInclude = (cRasterDir as NSString).appendingPathComponent("include")
        let cRasterSource = (cRasterDir as NSString).appendingPathComponent("piki_raster.c")
        let cRasterLib = (sdkDir as NSString).appendingPathComponent("libCPikiRaster.a")
        if fm.fileExists(atPath: cRasterSource) {
            try compileCRaster(source: cRasterSource, includeDir: cRasterInclude, sdkDir: sdkDir, archivePath: cRasterLib)
        }

        // 2. PikiProtocol
        let protoFiles = collectRealSwiftFiles(in: (sourcesDir as NSString).appendingPathComponent("PikiProtocol"))
        if !protoFiles.isEmpty {
            try compileSwiftModule(
                name: "PikiProtocol",
                files: protoFiles,
                sdkDir: sdkDir,
                extraIncludeDirs: [],
                linkLibraries: [],
                extraLinkerFlags: [],
                defines: []
            )
            coreModules.append("PikiProtocol")
        }

        // 3. PikiRaster (linked with libCPikiRaster.a + PikiProtocol)
        let rasterFiles = collectRealSwiftFiles(in: (sourcesDir as NSString).appendingPathComponent("PikiRaster"))
        if !rasterFiles.isEmpty {
            var extraLinker: [String] = []
            let cRasterObj = (sdkDir as NSString).appendingPathComponent("piki_raster.o")
            if fm.fileExists(atPath: cRasterObj) {
                extraLinker.append(cRasterObj)
            } else if fm.fileExists(atPath: cRasterLib) {
                extraLinker.append(cRasterLib)
            }
            #if os(Linux)
            extraLinker.append("-lm")
            #endif
            try compileSwiftModule(
                name: "PikiRaster",
                files: rasterFiles,
                sdkDir: sdkDir,
                extraIncludeDirs: [],
                linkLibraries: coreModules,
                extraLinkerFlags: extraLinker,
                defines: [],
                optimize: true
            )
            coreModules.append("PikiRaster")
        }

        // 4. PikiRuntime
        let runtimeFiles = collectRealSwiftFiles(in: (sourcesDir as NSString).appendingPathComponent("PikiRuntime"))
        if !runtimeFiles.isEmpty {
            try compileSwiftModule(
                name: "PikiRuntime",
                files: runtimeFiles,
                sdkDir: sdkDir,
                extraIncludeDirs: [],
                linkLibraries: coreModules,
                extraLinkerFlags: [],
                defines: []
            )
            coreModules.append("PikiRuntime")
        }

        let sdkSourcesDir = (sourcesDir as NSString).appendingPathComponent("SDK")

        // 5. On Linux: PikiLinuxFoundation + CoreGraphics + _Testing_CoreGraphics overlay
        #if os(Linux)
        let linuxFoundationFiles = collectRealSwiftFiles(in: (sdkSourcesDir as NSString).appendingPathComponent("LinuxFoundation"))
        if !linuxFoundationFiles.isEmpty {
            try compileSwiftModule(
                name: "PikiLinuxFoundation",
                files: linuxFoundationFiles,
                sdkDir: sdkDir,
                extraIncludeDirs: [],
                linkLibraries: coreModules,
                extraLinkerFlags: [],
                defines: ["PIKI_SDK_BUILD"]
            )
            coreModules.append("PikiLinuxFoundation")
        }

        let cgFiles = collectRealSwiftFiles(in: (sdkSourcesDir as NSString).appendingPathComponent("CoreGraphics"))
        if !cgFiles.isEmpty {
            try compileSwiftModule(
                name: "CoreGraphics",
                files: cgFiles,
                sdkDir: sdkDir,
                extraIncludeDirs: [],
                linkLibraries: coreModules,
                extraLinkerFlags: [],
                defines: ["PIKI_SDK_BUILD"],
                optimize: true
            )
            coreModules.append("CoreGraphics")

            // Swift Testing on Linux declares cross-import overlays for CoreGraphics & UIKit.
            // Emit minimal overlay modules so `import Testing` + `import CoreGraphics`/`UIKit` works cleanly.
            let overlaySrc = (sdkDir as NSString).appendingPathComponent("_Testing_CoreGraphics.swift")
            try "import CoreGraphics\n".write(toFile: overlaySrc, atomically: true, encoding: .utf8)
            try compileSwiftModule(
                name: "_Testing_CoreGraphics",
                files: [overlaySrc],
                sdkDir: sdkDir,
                extraIncludeDirs: [],
                linkLibraries: coreModules,
                extraLinkerFlags: [],
                defines: ["PIKI_SDK_BUILD"]
            )
            coreModules.append("_Testing_CoreGraphics")
        }
        #endif

        // 6. UIKit
        let uikitFiles = collectRealSwiftFiles(in: (sdkSourcesDir as NSString).appendingPathComponent("UIKit"))
        if !uikitFiles.isEmpty {
            try compileSwiftModule(
                name: "UIKit",
                files: uikitFiles,
                sdkDir: sdkDir,
                extraIncludeDirs: [],
                linkLibraries: coreModules,
                extraLinkerFlags: [],
                defines: ["PIKI_SDK_BUILD"]
            )
            coreModules.append("UIKit")

            #if os(Linux)
            let uiOverlaySrc = (sdkDir as NSString).appendingPathComponent("_Testing_UIKit.swift")
            try "import UIKit\n".write(toFile: uiOverlaySrc, atomically: true, encoding: .utf8)
            try compileSwiftModule(
                name: "_Testing_UIKit",
                files: [uiOverlaySrc],
                sdkDir: sdkDir,
                extraIncludeDirs: [],
                linkLibraries: coreModules,
                extraLinkerFlags: [],
                defines: ["PIKI_SDK_BUILD"]
            )
            coreModules.append("_Testing_UIKit")
            #endif
        }

        // 7. SwiftUI
        let swiftuiFiles = collectRealSwiftFiles(in: (sdkSourcesDir as NSString).appendingPathComponent("SwiftUI"))
        if !swiftuiFiles.isEmpty {
            try compileSwiftModule(
                name: "SwiftUI",
                files: swiftuiFiles,
                sdkDir: sdkDir,
                extraIncludeDirs: [],
                linkLibraries: coreModules,
                extraLinkerFlags: [],
                defines: ["PIKI_SDK_BUILD"]
            )
            coreModules.append("SwiftUI")
        }

        // 8. Per-framework SystemShims subdirectories (topologically sorted by inter-shim imports)
        let shimsRoot = (sdkSourcesDir as NSString).appendingPathComponent("SystemShims")
        if let entries = try? fm.contentsOfDirectory(atPath: shimsRoot).sorted() {
            var shimFilesByName: [String: [String]] = [:]
            for entry in entries {
                let subdir = (shimsRoot as NSString).appendingPathComponent(entry)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: subdir, isDirectory: &isDir), isDir.boolValue else {
                    continue
                }
                let shimFiles = collectRealSwiftFiles(in: subdir)
                guard !shimFiles.isEmpty else { continue }
                shimFilesByName[entry] = shimFiles
            }

            let orderedShims = topologicalSortShims(shimFilesByName)
            #if os(macOS)
            // On macOS, Darwin's Foundation transitively imports Security (and CryptoKit is native);
            // shadowing them in a shared -I directory creates a circular module dependency.
            let macOSNativeShims: Set<String> = ["Security", "CryptoKit"]
            #else
            let macOSNativeShims: Set<String> = []
            #endif
            for entry in orderedShims {
                if macOSNativeShims.contains(entry) { continue }
                guard let shimFiles = shimFilesByName[entry] else { continue }
                try compileSwiftModule(
                    name: entry,
                    files: shimFiles,
                    sdkDir: sdkDir,
                    extraIncludeDirs: [],
                    linkLibraries: coreModules + shimModules,
                    extraLinkerFlags: [],
                    defines: ["PIKI_SDK_BUILD"]
                )
                shimModules.append(entry)
            }
        }

        let built = CompiledSDK(
            hash: hash,
            sdkDir: sdkDir,
            pikiRoot: pikiRoot,
            swiftVersion: swiftVersion,
            coreModules: coreModules,
            shimModules: shimModules,
            cacheHit: false
        )
        let manifestData = try JSONEncoder().encode(built)
        try manifestData.write(to: URL(fileURLWithPath: manifestPath), options: .atomic)
        return built
    }

    // MARK: - Build Steps

    /// Minimum macOS deployment target matching the current host SDK (26.1 on macOS 26+/27+, 15.0 on macOS 15).
    public static var hostMacOSDeploymentTarget: String {
        #if os(macOS)
        let v = ProcessInfo.processInfo.operatingSystemVersion
        if v.majorVersion >= 26 {
            return "26.1"
        }
        return "15.0"
        #else
        return "15.0"
        #endif
    }

    private func compileCRaster(source: String, includeDir: String, sdkDir: String, archivePath: String) throws {
        // Copy CPikiRaster's public header and module.modulemap into sdkDir so `-I sdkDir`
        // automatically satisfies transitive `import CPikiRaster` for downstream modules & user apps.
        let fm = FileManager.default
        for headerFile in ["module.modulemap", "piki_raster.h"] {
            let src = (includeDir as NSString).appendingPathComponent(headerFile)
            let dst = (sdkDir as NSString).appendingPathComponent(headerFile)
            if fm.fileExists(atPath: src) {
                try? fm.removeItem(atPath: dst)
                try fm.copyItem(atPath: src, toPath: dst)
            }
        }

        let objPath = (sdkDir as NSString).appendingPathComponent("piki_raster.o")
        #if os(macOS)
        #if arch(arm64)
        let macTarget = "arm64-apple-macos\(Self.hostMacOSDeploymentTarget)"
        #else
        let macTarget = "x86_64-apple-macos\(Self.hostMacOSDeploymentTarget)"
        #endif
        let clangArgs = ["-c", "-O2", "-fPIC", "-target", macTarget, "-I", includeDir, "-o", objPath, source]
        #else
        let clangArgs = ["-c", "-O2", "-fPIC", "-I", includeDir, "-o", objPath, source]
        #endif
        let clangRes = try BuildProcessRunner.run(executable: "clang", arguments: clangArgs)
        guard clangRes.exitCode == 0 else {
            throw SDKCompilerError.stepFailed(
                module: "CPikiRaster",
                command: "clang " + clangArgs.joined(separator: " "),
                exitCode: clangRes.exitCode,
                stderr: clangRes.stderr
            )
        }
        let arArgs = ["rcs", archivePath, objPath]
        let arRes = try BuildProcessRunner.run(executable: "ar", arguments: arArgs)
        guard arRes.exitCode == 0 else {
            throw SDKCompilerError.stepFailed(
                module: "CPikiRaster",
                command: "ar " + arArgs.joined(separator: " "),
                exitCode: arRes.exitCode,
                stderr: arRes.stderr
            )
        }
    }

    private func compileSwiftModule(
        name: String,
        files: [String],
        sdkDir: String,
        extraIncludeDirs: [String],
        linkLibraries: [String],
        extraLinkerFlags: [String],
        defines: [String],
        optimize: Bool = false
    ) throws {
        let ext = Self.dynamicLibExtension
        let libFileName = "lib\(name).\(ext)"
        let outputLib = (sdkDir as NSString).appendingPathComponent(libFileName)
        let outputModule = (sdkDir as NSString).appendingPathComponent("\(name).swiftmodule")

        var args: [String] = [
            "-emit-library",
            "-emit-module",
            "-parse-as-library",
            "-module-name", name,
            "-emit-module-path", outputModule,
            "-o", outputLib,
            "-I", sdkDir,
            "-L", sdkDir,
        ]
        if optimize {
            args.append("-O")
        }

        for inc in extraIncludeDirs {
            args.append(contentsOf: ["-I", inc])
        }
        for def in defines {
            args.append("-D\(def)")
        }

        #if os(macOS)
        #if arch(arm64)
        args.append(contentsOf: ["-target", "arm64-apple-macos\(Self.hostMacOSDeploymentTarget)"])
        #else
        args.append(contentsOf: ["-target", "x86_64-apple-macos\(Self.hostMacOSDeploymentTarget)"])
        #endif
        args.append(contentsOf: ["-Xlinker", "-install_name", "-Xlinker", "@rpath/\(libFileName)"])
        #else
        args.append(contentsOf: ["-Xlinker", "-soname", "-Xlinker", libFileName])
        #endif
        args.append(contentsOf: ["-Xlinker", "-rpath", "-Xlinker", sdkDir])

        for lib in linkLibraries {
            // Link directly via explicit dylib path so we never accidentally resolve a macOS system library
            let libPath = (sdkDir as NSString).appendingPathComponent("lib\(lib).\(ext)")
            args.append(libPath)
        }
        args.append(contentsOf: extraLinkerFlags)
        args.append(contentsOf: files)

        let res = try BuildProcessRunner.run(executable: "swiftc", arguments: args)
        guard res.exitCode == 0 else {
            throw SDKCompilerError.stepFailed(
                module: name,
                command: "swiftc " + args.joined(separator: " "),
                exitCode: res.exitCode,
                stderr: res.stderr
            )
        }
    }

    // MARK: - Hashing & Helpers

    private func detectSwiftVersion() throws -> String {
        let res = try BuildProcessRunner.run(executable: "swiftc", arguments: ["--version"])
        return res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func collectRealSwiftFiles(in dir: String) -> [String] {
        guard FileManager.default.fileExists(atPath: dir) else { return [] }
        return BuildPathUtils.collectSwiftFiles(in: dir, ignorePlaceholders: true)
    }

    private func computeSDKHash(pikiRoot: String, swiftVersion: String) throws -> String {
        var combined = Data()
        combined.append(Data("piki-sdk-v7-\(Self.hostMacOSDeploymentTarget)\n".utf8))
        combined.append(Data(swiftVersion.utf8))
        combined.append(Data("\n".utf8))

        let sourcesDir = (pikiRoot as NSString).appendingPathComponent("Sources")
        let trackedDirs = [
            "CPikiRaster",
            "PikiProtocol",
            "PikiRaster",
            "PikiRuntime",
            "SDK",
        ]

        let fm = FileManager.default
        for relDir in trackedDirs {
            let fullDir = (sourcesDir as NSString).appendingPathComponent(relDir)
            guard fm.fileExists(atPath: fullDir),
                  let enumerator = fm.enumerator(
                      at: URL(fileURLWithPath: fullDir),
                      includingPropertiesForKeys: [.isDirectoryKey],
                      options: [.skipsHiddenFiles]
                  )
            else { continue }

            var filePaths: [String] = []
            while let url = enumerator.nextObject() as? URL {
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if !isDir {
                    let ext = url.pathExtension
                    if ext == "swift" || ext == "c" || ext == "h" || ext == "modulemap" {
                        filePaths.append(url.standardizedFileURL.path)
                    }
                }
            }
            for path in filePaths.sorted() {
                let rel = path.hasPrefix(pikiRoot + "/") ? String(path.dropFirst(pikiRoot.count + 1)) : path
                combined.append(Data(rel.utf8))
                combined.append(Data("\0".utf8))
                if let fileData = try? Data(contentsOf: URL(fileURLWithPath: path)) {
                    combined.append(fileData)
                }
                combined.append(Data("\0".utf8))
            }
        }

        return PikiHasher.sha256Hex(combined)
    }

    private func topologicalSortShims(_ shimsByName: [String: [String]]) -> [String] {
        let allNames = Set(shimsByName.keys)
        var deps: [String: [String]] = [:]
        for (name, files) in shimsByName {
            var imports = Set<String>()
            for f in files {
                if let text = try? String(contentsOfFile: f, encoding: .utf8) {
                    imports.formUnion(CompatAnalyzer.extractImports(from: text))
                }
            }
            deps[name] = imports.intersection(allNames).subtracting([name]).sorted()
        }

        var visited = Set<String>()
        var temp = Set<String>()
        var result: [String] = []

        func visit(_ name: String) {
            guard !visited.contains(name), !temp.contains(name) else { return }
            temp.insert(name)
            for dep in deps[name] ?? [] {
                visit(dep)
            }
            temp.remove(name)
            visited.insert(name)
            result.append(name)
        }

        for name in shimsByName.keys.sorted() {
            visit(name)
        }
        return result
    }

    private func verifyArtifactsExist(sdkDir: String, modules: [String]) -> Bool {
        let fm = FileManager.default
        let ext = Self.dynamicLibExtension
        for mod in modules {
            let lib = (sdkDir as NSString).appendingPathComponent("lib\(mod).\(ext)")
            let swiftmod = (sdkDir as NSString).appendingPathComponent("\(mod).swiftmodule")
            if !fm.fileExists(atPath: lib) || !fm.fileExists(atPath: swiftmod) {
                return false
            }
        }
        return true
    }
}
