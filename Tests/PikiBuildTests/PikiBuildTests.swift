import Foundation
import XCTest
@testable import PikiBuild
import PikiProtocol

final class PikiBuildTests: XCTestCase {
    private func repoRoot() throws -> String {
        try SDKCompiler().locatePikiRoot()
    }

    // MARK: - Hasher

    func testSHA256StandardVector() {
        XCTAssertEqual(
            PikiHasher.sha256Hex("abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
        XCTAssertEqual(
            PikiHasher.sha256Hex(""),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
    }

    // MARK: - XCConfigParser

    func testXCConfigConditionalsAndVariableExpansion() throws {
        let content = """
        // Base configuration
        TEAM_PREFIX = com.example.app
        API_URL = https://api.example.com
        BUNDLE_ID = $(TEAM_PREFIX)
        BUNDLE_ID[config=Debug] = $(TEAM_PREFIX).dev
        BUNDLE_ID[config=Release] = $(TEAM_PREFIX)

        OTHER_SWIFT_FLAGS = $(inherited) -DPIKI_BASE
        OTHER_SWIFT_FLAGS[config=Debug] = $(inherited) -DDEBUG_EXTRA
        OTHER_SWIFT_FLAGS[sdk=iphonesimulator*] = $(inherited) -DSIMULATOR

        APP_ATTEST = NO
        APP_ATTEST[config=Release] = YES
        """

        let parser = XCConfigParser()
        let config = try parser.parse(content: content)

        let debugVals = parser.evaluate(
            config,
            context: XCConfigContext(
                configuration: "Debug",
                sdk: "iphonesimulator18.2",
                baseVariables: ["OTHER_SWIFT_FLAGS": "-DROOT"]
            )
        )
        XCTAssertEqual(debugVals["API_URL"], "https://api.example.com")
        XCTAssertEqual(debugVals["BUNDLE_ID"], "com.example.app.dev")
        XCTAssertEqual(debugVals["APP_ATTEST"], "NO")
        XCTAssertEqual(debugVals["OTHER_SWIFT_FLAGS"], "-DROOT -DPIKI_BASE -DDEBUG_EXTRA -DSIMULATOR")

        let releaseVals = parser.evaluate(
            config,
            context: XCConfigContext(
                configuration: "Release",
                sdk: "iphoneos18.2",
                baseVariables: [:]
            )
        )
        XCTAssertEqual(releaseVals["BUNDLE_ID"], "com.example.app")
        XCTAssertEqual(releaseVals["APP_ATTEST"], "YES")
        XCTAssertEqual(releaseVals["OTHER_SWIFT_FLAGS"], "-DPIKI_BASE")
    }

    func testXCConfigIncludesAndOptionalIncludes() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("piki-xcconfig-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let baseFile = tmpDir.appendingPathComponent("Base.xcconfig")
        let childFile = tmpDir.appendingPathComponent("App.xcconfig")

        try """
        FOO = base_val
        FLAGS = -DBASE
        """.write(to: baseFile, atomically: true, encoding: .utf8)

        try """
        #include "Base.xcconfig"
        #include? "DoesNotExist.xcconfig"
        FLAGS = $(inherited) -DCHILD
        DERIVED = $(FOO)_suffix
        """.write(to: childFile, atomically: true, encoding: .utf8)

        let parser = XCConfigParser()
        let parsed = try parser.parse(filePath: childFile.path)
        let eval = parser.evaluate(parsed)

        XCTAssertEqual(eval["FOO"], "base_val")
        XCTAssertEqual(eval["FLAGS"], "-DBASE -DCHILD")
        XCTAssertEqual(eval["DERIVED"], "base_val_suffix")
    }

    // MARK: - PBXProjParser

    func testSyntheticPBXProjParser() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("piki-pbx-\(UUID().uuidString)")
        let xcodeprojDir = tmpDir.appendingPathComponent("Demo.xcodeproj")
        let syncedDir = tmpDir.appendingPathComponent("DemoSources")
        try FileManager.default.createDirectory(at: xcodeprojDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: syncedDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        try "import SwiftUI\nstruct AppView {}\n".write(
            to: syncedDir.appendingPathComponent("AppView.swift"),
            atomically: true,
            encoding: .utf8
        )
        try "ignored".write(
            to: syncedDir.appendingPathComponent("Info.plist"),
            atomically: true,
            encoding: .utf8
        )

        let pbx = """
        // !$*UTF8*$!
        {
            archiveVersion = 1;
            objectVersion = 77;
            objects = {
                /* File refs */
                F1 = { isa = PBXFileReference; path = Extra.swift; sourceTree = "<group>"; };
                B1 = { isa = PBXBuildFile; fileRef = F1; };
                E1 = {
                    isa = PBXFileSystemSynchronizedBuildFileExceptionSet;
                    membershipExceptions = ( Info.plist, );
                    target = T1;
                };
                SG1 = {
                    isa = PBXFileSystemSynchronizedRootGroup;
                    exceptions = ( E1, );
                    path = DemoSources;
                    sourceTree = "<group>";
                };
                G1 = {
                    isa = PBXGroup;
                    children = ( F1, SG1, );
                    sourceTree = "<group>";
                };
                SP1 = { isa = PBXSourcesBuildPhase; files = ( B1, ); };
                SH1 = {
                    isa = PBXShellScriptBuildPhase;
                    name = "Codegen";
                    shellPath = /bin/sh;
                    shellScript = "echo \\"hello\\"\\n";
                    inputPaths = ( "$(SRCROOT)/in.txt", );
                    outputPaths = ( "$(DERIVED_FILE_DIR)/out.swift", );
                };
                C1 = {
                    isa = XCBuildConfiguration;
                    name = Debug;
                    buildSettings = {
                        PRODUCT_NAME = Demo;
                        SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG FEATURE_X";
                    };
                };
                CL1 = { isa = XCConfigurationList; buildConfigurations = ( C1, ); };
                LP1 = { isa = XCLocalSwiftPackageReference; relativePath = Packages/CoreKit; };
                RP1 = {
                    isa = XCRemoteSwiftPackageReference;
                    repositoryURL = "https://github.com/example/Networking.git";
                    requirement = { kind = upToNextMajorVersion; minimumVersion = 2.1.0; };
                };
                PD1 = { isa = XCSwiftPackageProductDependency; productName = CoreKit; };
                T1 = {
                    isa = PBXNativeTarget;
                    name = Demo;
                    productName = Demo;
                    productType = "com.apple.product-type.application";
                    buildConfigurationList = CL1;
                    buildPhases = ( SP1, SH1, );
                    fileSystemSynchronizedGroups = ( SG1, );
                    packageProductDependencies = ( PD1, );
                    dependencies = ( );
                };
                P1 = {
                    isa = PBXProject;
                    mainGroup = G1;
                    buildConfigurationList = CL1;
                    packageReferences = ( LP1, RP1, );
                    targets = ( T1, );
                };
            };
            rootObject = P1;
        }
        """

        try pbx.write(to: xcodeprojDir.appendingPathComponent("project.pbxproj"), atomically: true, encoding: .utf8)

        let model = try PBXProjParser().parse(path: xcodeprojDir.path)
        XCTAssertEqual(model.projectName, "Demo")
        XCTAssertEqual(model.targets.count, 1)
        XCTAssertEqual(model.localPackages.count, 1)
        XCTAssertEqual(model.localPackages[0].relativePath, "Packages/CoreKit")
        XCTAssertEqual(model.remotePackages.count, 1)
        XCTAssertEqual(model.remotePackages[0].repositoryURL, "https://github.com/example/Networking.git")
        XCTAssertEqual(model.remotePackages[0].requirement, "from: 2.1.0")

        let target = model.targets[0]
        XCTAssertEqual(target.name, "Demo")
        XCTAssertTrue(target.isAppTarget)
        XCTAssertEqual(target.explicitSwiftFiles.count, 1)
        XCTAssertEqual(target.syncedSwiftFiles.count, 1)
        XCTAssertTrue(target.syncedSwiftFiles[0].hasSuffix("AppView.swift"))
        XCTAssertFalse(target.resourceFiles.contains { $0.hasSuffix("Info.plist") })
        XCTAssertEqual(target.shellScriptPhases.count, 1)
        XCTAssertEqual(target.shellScriptPhases[0].name, "Codegen")
        XCTAssertEqual(target.shellScriptPhases[0].shellScript, "echo \"hello\"\n")
        XCTAssertEqual(target.packageProductDependencies.map(\.productName), ["CoreKit"])
    }

    // MARK: - SwiftPMLoader

    func testSwiftPMLoaderOnExampleApps() throws {
        let root = try repoRoot()
        let loader = SwiftPMLoader()

        let counterDir = (root as NSString).appendingPathComponent("Examples/CounterApp")
        let counterPkg = try loader.load(directory: counterDir, allowDumpPackage: false)
        XCTAssertEqual(counterPkg.name, "CounterApp")
        XCTAssertEqual(counterPkg.executableTargets.count, 1)
        XCTAssertEqual(counterPkg.executableTargets[0].name, "CounterApp")
        XCTAssertEqual(counterPkg.executableTargets[0].swiftFiles.count, 1)
        XCTAssertTrue(counterPkg.executableTargets[0].swiftFiles[0].hasSuffix("CounterApp.swift"))

        let todoDir = (root as NSString).appendingPathComponent("Examples/TodoApp")
        let todoPkg = try loader.load(directory: todoDir, allowDumpPackage: false)
        XCTAssertEqual(todoPkg.name, "TodoApp")
        XCTAssertEqual(todoPkg.executableTargets.count, 1)
        XCTAssertEqual(todoPkg.executableTargets[0].swiftFiles.count, 1)
        XCTAssertTrue(todoPkg.executableTargets[0].swiftFiles[0].hasSuffix("TodoApp.swift"))

        let kansoDir = (root as NSString).appendingPathComponent("Examples/KansoApp")
        let kansoPkg = try loader.load(directory: kansoDir, allowDumpPackage: false)
        XCTAssertEqual(kansoPkg.name, "KansoApp")
        XCTAssertEqual(kansoPkg.executableTargets.count, 1)
        XCTAssertEqual(kansoPkg.executableTargets[0].swiftFiles.count, 1)
        XCTAssertTrue(kansoPkg.executableTargets[0].swiftFiles[0].hasSuffix("KansoApp.swift"))
    }

    // MARK: - CompatAnalyzer & Missing Symbol Parser

    func testImportExtraction() {
        let sample = """
        // import NotAnImport
        /*
         import AlsoCommented
        */
        import Foundation
        @testable import MyKit
        @_exported import struct SwiftUI.Text
        public import OSLog // trailing comment
        @preconcurrency import Security
        """
        let imports = CompatAnalyzer.extractImports(from: sample)
        XCTAssertEqual(imports, ["Foundation", "MyKit", "SwiftUI", "OSLog", "Security"])
    }

    func testCompatAnalyzerOnExamples() throws {
        let root = try repoRoot()
        let analyzer = CompatAnalyzer()

        let todoDir = (root as NSString).appendingPathComponent("Examples/TodoApp")
        let todoReport = try analyzer.analyze(path: todoDir)
        XCTAssertEqual(todoReport.projectKind, "swiftpm")
        XCTAssertEqual(todoReport.swiftFileCount, 1)
        XCTAssertEqual(todoReport.modules.first { $0.moduleName == "Observation" }?.status, "supported")
        XCTAssertEqual(todoReport.modules.first { $0.moduleName == "SwiftUI" }?.status, "shim")
        XCTAssertTrue(todoReport.modules.filter { $0.status == "missing" }.isEmpty)

        let kansoDir = (root as NSString).appendingPathComponent("Examples/KansoApp")
        let kansoReport = try analyzer.analyze(path: kansoDir)
        XCTAssertEqual(kansoReport.projectKind, "swiftpm")
        XCTAssertEqual(kansoReport.swiftFileCount, 1)
        XCTAssertEqual(kansoReport.modules.first { $0.moduleName == "SwiftUI" }?.status, "shim")
        XCTAssertEqual(kansoReport.modules.first { $0.moduleName == "OSLog" }?.status, "shim")
        XCTAssertTrue(kansoReport.modules.filter { $0.status == "missing" }.isEmpty)
        let formatted = CompatAnalyzer.formatReport(kansoReport)
        XCTAssertTrue(formatted.contains("Piki Compatibility Report"))
    }

    func testMissingSymbolErrorParser() {
        let stderr = """
        /tmp/App.swift:1:8: error: no such module 'MapKit'
        /tmp/App.swift:12:5: error: cannot find 'NavigationSplitView' in scope
        /tmp/Other.swift:20:5: error: cannot find 'NavigationSplitView' in scope
        /tmp/App.swift:18:14: error: value of type 'Text' has no member 'kerning'
        /tmp/App.swift:24:10: error: cannot find type 'UIImpactFeedbackGenerator' in scope
        """

        let entries = SwiftCompilerErrorParser.parseMissingSymbols(from: stderr)
        XCTAssertEqual(entries.count, 4)

        let navSplit = entries.first { $0.symbol == "NavigationSplitView" }
        XCTAssertEqual(navSplit?.errorCount, 2)
        XCTAssertEqual(navSplit?.files, ["/tmp/App.swift", "/tmp/Other.swift"])

        XCTAssertEqual(entries.first { $0.symbol == "module:MapKit" }?.errorCount, 1)
        XCTAssertEqual(entries.first { $0.symbol == "Text.kerning" }?.errorCount, 1)
        XCTAssertEqual(entries.first { $0.symbol == "UIImpactFeedbackGenerator" }?.errorCount, 1)
    }
}
