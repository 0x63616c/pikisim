import Foundation

// MARK: - OpenStep / ASCII Plist Parser

public enum OpenStepPlistValue: Sendable, Equatable {
    case string(String)
    case array([OpenStepPlistValue])
    case dictionary([String: OpenStepPlistValue])
    case data(Data)

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var arrayValue: [OpenStepPlistValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    public var dictValue: [String: OpenStepPlistValue]? {
        if case .dictionary(let d) = self { return d }
        return nil
    }

    public subscript(key: String) -> OpenStepPlistValue? {
        dictValue?[key]
    }
}

public enum PBXProjError: Error, LocalizedError, Sendable {
    case fileNotFound(String)
    case parseError(line: Int, column: Int, message: String)
    case invalidStructure(String)

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let path):
            return "Xcode project file not found: \(path)"
        case .parseError(let line, let col, let msg):
            return "pbxproj parse error at \(line):\(col): \(msg)"
        case .invalidStructure(let msg):
            return "Invalid pbxproj structure: \(msg)"
        }
    }
}

public struct OpenStepPlistParser: Sendable {
    public init() {}

    public func parse(_ input: String) throws -> OpenStepPlistValue {
        var cursor = Cursor(input)
        cursor.skipTrivia()
        let value = try parseValue(&cursor)
        cursor.skipTrivia()
        return value
    }

    private struct Cursor {
        let bytes: [UInt8]
        var index: Int = 0
        var line: Int = 1
        var column: Int = 1

        init(_ string: String) {
            self.bytes = Array(string.utf8)
        }

        var isAtEnd: Bool { index >= bytes.count }

        func peek(_ offset: Int = 0) -> UInt8? {
            let pos = index + offset
            return pos < bytes.count ? bytes[pos] : nil
        }

        @discardableResult
        mutating func advance() -> UInt8? {
            guard index < bytes.count else { return nil }
            let b = bytes[index]
            index += 1
            if b == 0x0A { // '\n'
                line += 1
                column = 1
            } else {
                column += 1
            }
            return b
        }

        mutating func skipTrivia() {
            while !isAtEnd {
                guard let b = peek() else { break }
                if b == 0x20 || b == 0x09 || b == 0x0D || b == 0x0A {
                    advance()
                    continue
                }
                if b == 0x2F, let next = peek(1) { // '/'
                    if next == 0x2F { // '//'
                        advance()
                        advance()
                        while let c = peek(), c != 0x0A {
                            advance()
                        }
                        continue
                    } else if next == 0x2A { // '/*'
                        advance()
                        advance()
                        while !isAtEnd {
                            if peek() == 0x2A && peek(1) == 0x2F {
                                advance()
                                advance()
                                break
                            }
                            advance()
                        }
                        continue
                    }
                }
                break
            }
        }
    }

    private func parseValue(_ cursor: inout Cursor) throws -> OpenStepPlistValue {
        cursor.skipTrivia()
        guard let b = cursor.peek() else {
            throw PBXProjError.parseError(line: cursor.line, column: cursor.column, message: "Unexpected end of input")
        }
        switch b {
        case 0x7B: // '{'
            return try parseDictionary(&cursor)
        case 0x28: // '('
            return try parseArray(&cursor)
        case 0x3C: // '<'
            return try parseData(&cursor)
        case 0x22: // '"'
            return .string(try parseQuotedString(&cursor))
        default:
            return .string(try parseUnquotedString(&cursor))
        }
    }

    private func parseDictionary(_ cursor: inout Cursor) throws -> OpenStepPlistValue {
        _ = cursor.advance() // '{'
        var dict: [String: OpenStepPlistValue] = [:]
        while true {
            cursor.skipTrivia()
            guard let b = cursor.peek() else {
                throw PBXProjError.parseError(line: cursor.line, column: cursor.column, message: "Unterminated dictionary")
            }
            if b == 0x7D { // '}'
                _ = cursor.advance()
                return .dictionary(dict)
            }
            let key = try parseKey(&cursor)
            cursor.skipTrivia()
            guard cursor.peek() == 0x3D else { // '='
                throw PBXProjError.parseError(
                    line: cursor.line,
                    column: cursor.column,
                    message: "Expected '=' after key '\(key)'"
                )
            }
            _ = cursor.advance()
            let value = try parseValue(&cursor)
            dict[key] = value
            cursor.skipTrivia()
            if cursor.peek() == 0x3B { // ';'
                _ = cursor.advance()
            } else if cursor.peek() != 0x7D {
                throw PBXProjError.parseError(
                    line: cursor.line,
                    column: cursor.column,
                    message: "Expected ';' after dictionary entry '\(key)'"
                )
            }
        }
    }

    private func parseArray(_ cursor: inout Cursor) throws -> OpenStepPlistValue {
        _ = cursor.advance() // '('
        var items: [OpenStepPlistValue] = []
        while true {
            cursor.skipTrivia()
            guard let b = cursor.peek() else {
                throw PBXProjError.parseError(line: cursor.line, column: cursor.column, message: "Unterminated array")
            }
            if b == 0x29 { // ')'
                _ = cursor.advance()
                return .array(items)
            }
            let elem = try parseValue(&cursor)
            items.append(elem)
            cursor.skipTrivia()
            if cursor.peek() == 0x2C { // ','
                _ = cursor.advance()
            } else if cursor.peek() == 0x29 {
                _ = cursor.advance()
                return .array(items)
            } else {
                throw PBXProjError.parseError(
                    line: cursor.line,
                    column: cursor.column,
                    message: "Expected ',' or ')' in array"
                )
            }
        }
    }

    private func parseData(_ cursor: inout Cursor) throws -> OpenStepPlistValue {
        _ = cursor.advance() // '<'
        var hexChars: [UInt8] = []
        while let b = cursor.peek() {
            _ = cursor.advance()
            if b == 0x3E { // '>'
                var bytes: [UInt8] = []
                var i = 0
                while i + 1 < hexChars.count {
                    let s = String(bytes: [hexChars[i], hexChars[i + 1]], encoding: .ascii) ?? "00"
                    bytes.append(UInt8(s, radix: 16) ?? 0)
                    i += 2
                }
                return .data(Data(bytes))
            }
            if b != 0x20 && b != 0x09 && b != 0x0A && b != 0x0D {
                hexChars.append(b)
            }
        }
        throw PBXProjError.parseError(line: cursor.line, column: cursor.column, message: "Unterminated data literal")
    }

    private func parseKey(_ cursor: inout Cursor) throws -> String {
        cursor.skipTrivia()
        if cursor.peek() == 0x22 {
            return try parseQuotedString(&cursor)
        }
        return try parseUnquotedString(&cursor)
    }

    private func parseQuotedString(_ cursor: inout Cursor) throws -> String {
        _ = cursor.advance() // '"'
        var outBytes: [UInt8] = []
        while let b = cursor.peek() {
            _ = cursor.advance()
            if b == 0x22 { // '"'
                return String(decoding: outBytes, as: UTF8.self)
            }
            if b == 0x5C { // '\'
                guard let esc = cursor.advance() else {
                    throw PBXProjError.parseError(line: cursor.line, column: cursor.column, message: "Unterminated escape in string")
                }
                switch esc {
                case 0x6E: outBytes.append(0x0A) // \n
                case 0x72: outBytes.append(0x0D) // \r
                case 0x74: outBytes.append(0x09) // \t
                case 0x22: outBytes.append(0x22) // \"
                case 0x5C: outBytes.append(0x5C) // \\
                case 0x61: outBytes.append(0x07) // \a
                case 0x62: outBytes.append(0x08) // \b
                case 0x66: outBytes.append(0x0C) // \f
                case 0x76: outBytes.append(0x0B) // \v
                case 0x55: // \Uxxxx
                    var hex: [UInt8] = []
                    for _ in 0..<4 {
                        if let h = cursor.advance() { hex.append(h) }
                    }
                    let hexStr = String(decoding: hex, as: UTF8.self)
                    if let scalarVal = UInt32(hexStr, radix: 16), let scalar = UnicodeScalar(scalarVal) {
                        outBytes.append(contentsOf: String(scalar).utf8)
                    }
                case 0x30...0x37: // octal \ddd
                    var oct: [UInt8] = [esc]
                    for _ in 0..<2 {
                        if let next = cursor.peek(), next >= 0x30 && next <= 0x37 {
                            oct.append(cursor.advance()!)
                        } else {
                            break
                        }
                    }
                    let octStr = String(decoding: oct, as: UTF8.self)
                    if let val = UInt8(octStr, radix: 8) {
                        outBytes.append(val)
                    }
                default:
                    outBytes.append(esc)
                }
            } else {
                outBytes.append(b)
            }
        }
        throw PBXProjError.parseError(line: cursor.line, column: cursor.column, message: "Unterminated quoted string")
    }

    private func parseUnquotedString(_ cursor: inout Cursor) throws -> String {
        let startLine = cursor.line
        let startCol = cursor.column
        var outBytes: [UInt8] = []
        while let b = cursor.peek() {
            if isUnquotedTerminator(b) {
                break
            }
            // Stop before // or /* comments
            if b == 0x2F, let next = cursor.peek(1), next == 0x2F || next == 0x2A {
                break
            }
            outBytes.append(b)
            _ = cursor.advance()
        }
        guard !outBytes.isEmpty else {
            throw PBXProjError.parseError(line: startLine, column: startCol, message: "Expected value")
        }
        return String(decoding: outBytes, as: UTF8.self)
    }

    private func isUnquotedTerminator(_ b: UInt8) -> Bool {
        switch b {
        case 0x20, 0x09, 0x0D, 0x0A, // whitespace
             0x7B, 0x7D, 0x28, 0x29, // { } ( )
             0x3D, 0x3B, 0x2C,       // = ; ,
             0x22, 0x3C, 0x3E:       // " < >
            return true
        default:
            return false
        }
    }
}

// MARK: - Xcode Project Model

public struct XcodeSyncedGroup: Codable, Sendable, Equatable {
    public let id: String
    public let path: String
    public let resolvedPath: String
    public let membershipExceptions: [String]

    public init(id: String, path: String, resolvedPath: String, membershipExceptions: [String] = []) {
        self.id = id
        self.path = path
        self.resolvedPath = resolvedPath
        self.membershipExceptions = membershipExceptions
    }
}

public struct XcodeShellScriptPhase: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let shellPath: String
    public let shellScript: String
    public let inputPaths: [String]
    public let outputPaths: [String]

    public init(
        id: String,
        name: String,
        shellPath: String,
        shellScript: String,
        inputPaths: [String] = [],
        outputPaths: [String] = []
    ) {
        self.id = id
        self.name = name
        self.shellPath = shellPath
        self.shellScript = shellScript
        self.inputPaths = inputPaths
        self.outputPaths = outputPaths
    }
}

public struct XcodeBuildConfiguration: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let baseConfigurationPath: String?
    public let buildSettings: [String: String]
    public let arrayBuildSettings: [String: [String]]

    public init(
        id: String,
        name: String,
        baseConfigurationPath: String? = nil,
        buildSettings: [String: String] = [:],
        arrayBuildSettings: [String: [String]] = [:]
    ) {
        self.id = id
        self.name = name
        self.baseConfigurationPath = baseConfigurationPath
        self.buildSettings = buildSettings
        self.arrayBuildSettings = arrayBuildSettings
    }
}

public struct XcodeLocalPackage: Codable, Sendable, Equatable {
    public let id: String
    public let relativePath: String
    public let resolvedPath: String

    public init(id: String, relativePath: String, resolvedPath: String) {
        self.id = id
        self.relativePath = relativePath
        self.resolvedPath = resolvedPath
    }
}

public struct XcodeRemotePackage: Codable, Sendable, Equatable {
    public let id: String
    public let repositoryURL: String
    public let requirement: String?

    public init(id: String, repositoryURL: String, requirement: String? = nil) {
        self.id = id
        self.repositoryURL = repositoryURL
        self.requirement = requirement
    }
}

public struct XcodePackageProductDependency: Codable, Sendable, Equatable {
    public let id: String
    public let productName: String
    public let packageId: String?

    public init(id: String, productName: String, packageId: String? = nil) {
        self.id = id
        self.productName = productName
        self.packageId = packageId
    }
}

public struct ResolvedPackagePin: Codable, Sendable, Equatable {
    public let identity: String
    public let kind: String
    public let location: String
    public let revision: String?
    public let version: String?
    public let branch: String?

    public init(
        identity: String,
        kind: String,
        location: String,
        revision: String? = nil,
        version: String? = nil,
        branch: String? = nil
    ) {
        self.identity = identity
        self.kind = kind
        self.location = location
        self.revision = revision
        self.version = version
        self.branch = branch
    }
}

public struct XcodeTarget: Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let productName: String?
    public let productType: String?
    public let fileSystemSynchronizedGroups: [XcodeSyncedGroup]
    public let explicitSwiftFiles: [String]
    public let syncedSwiftFiles: [String]
    public let resourceFiles: [String]
    public let shellScriptPhases: [XcodeShellScriptPhase]
    public let dependencies: [String]
    public let packageProductDependencies: [XcodePackageProductDependency]
    public let buildConfigurations: [XcodeBuildConfiguration]

    public var isAppTarget: Bool {
        productType == "com.apple.product-type.application"
    }

    public var isTestTarget: Bool {
        guard let pt = productType else { return false }
        return pt.contains("unit-test") || pt.contains("ui-testing")
    }

    public var allSwiftFiles: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for path in explicitSwiftFiles + syncedSwiftFiles {
            if seen.insert(path).inserted {
                result.append(path)
            }
        }
        return result.sorted()
    }

    public init(
        id: String,
        name: String,
        productName: String?,
        productType: String?,
        fileSystemSynchronizedGroups: [XcodeSyncedGroup],
        explicitSwiftFiles: [String],
        syncedSwiftFiles: [String],
        resourceFiles: [String],
        shellScriptPhases: [XcodeShellScriptPhase],
        dependencies: [String],
        packageProductDependencies: [XcodePackageProductDependency],
        buildConfigurations: [XcodeBuildConfiguration]
    ) {
        self.id = id
        self.name = name
        self.productName = productName
        self.productType = productType
        self.fileSystemSynchronizedGroups = fileSystemSynchronizedGroups
        self.explicitSwiftFiles = explicitSwiftFiles
        self.syncedSwiftFiles = syncedSwiftFiles
        self.resourceFiles = resourceFiles
        self.shellScriptPhases = shellScriptPhases
        self.dependencies = dependencies
        self.packageProductDependencies = packageProductDependencies
        self.buildConfigurations = buildConfigurations
    }
}

public struct XcodeProjectModel: Codable, Sendable, Equatable {
    public let projectName: String
    public let projectPath: String
    public let projectDir: String
    public let targets: [XcodeTarget]
    public let localPackages: [XcodeLocalPackage]
    public let remotePackages: [XcodeRemotePackage]
    public let resolvedPins: [ResolvedPackagePin]
    public let buildConfigurations: [XcodeBuildConfiguration]

    public init(
        projectName: String,
        projectPath: String,
        projectDir: String,
        targets: [XcodeTarget],
        localPackages: [XcodeLocalPackage],
        remotePackages: [XcodeRemotePackage],
        resolvedPins: [ResolvedPackagePin],
        buildConfigurations: [XcodeBuildConfiguration]
    ) {
        self.projectName = projectName
        self.projectPath = projectPath
        self.projectDir = projectDir
        self.targets = targets
        self.localPackages = localPackages
        self.remotePackages = remotePackages
        self.resolvedPins = resolvedPins
        self.buildConfigurations = buildConfigurations
    }

    /// Resolves effective build settings for a given target & configuration name,
    /// layering project xcconfig -> project buildSettings -> target xcconfig -> target buildSettings.
    public func resolvedBuildSettings(
        forTarget targetName: String,
        configuration: String = "Debug",
        sdk: String = "iphonesimulator"
    ) -> [String: String] {
        let xcconfigParser = XCConfigParser()
        var settings: [String: String] = [
            "SRCROOT": projectDir,
            "PROJECT_DIR": projectDir,
            "PROJECT_NAME": projectName,
            "TARGET_NAME": targetName,
            "CONFIGURATION": configuration,
        ]

        func applyConfig(_ cfg: XcodeBuildConfiguration) {
            if let basePath = cfg.baseConfigurationPath,
               let parsed = try? xcconfigParser.parse(filePath: basePath)
            {
                let ctx = XCConfigContext(configuration: configuration, sdk: sdk, baseVariables: settings)
                settings = xcconfigParser.evaluate(parsed, context: ctx)
            }
            for (k, v) in cfg.buildSettings {
                let prev = settings[k] ?? ""
                let withInherited = v
                    .replacingOccurrences(of: "$(inherited)", with: prev)
                    .replacingOccurrences(of: "${inherited}", with: prev)
                    .trimmingCharacters(in: .whitespaces)
                settings[k] = withInherited
            }
            for (k, arr) in cfg.arrayBuildSettings {
                let prev = settings[k] ?? ""
                let joined = arr
                    .map { item in
                        item
                            .replacingOccurrences(of: "$(inherited)", with: prev)
                            .replacingOccurrences(of: "${inherited}", with: prev)
                    }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                settings[k] = joined
            }
        }

        if let projCfg = buildConfigurations.first(where: { $0.name == configuration }) {
            applyConfig(projCfg)
        }
        if let target = targets.first(where: { $0.name == targetName }),
           let targetCfg = target.buildConfigurations.first(where: { $0.name == configuration })
        {
            applyConfig(targetCfg)
        }

        var expanded: [String: String] = [:]
        for (k, v) in settings {
            expanded[k] = xcconfigParser.expandVariables(in: v, table: settings)
        }
        return expanded
    }
}

// MARK: - PBXProjParser

public struct PBXProjParser: Sendable {
    public init() {}

    /// Parse an `.xcodeproj` directory OR a direct `project.pbxproj` file path.
    public func parse(path: String) throws -> XcodeProjectModel {
        let stdPath = BuildPathUtils.standardize(path)
        let xcodeprojPath: String
        let pbxprojPath: String

        if stdPath.hasSuffix(".pbxproj") {
            pbxprojPath = stdPath
            xcodeprojPath = (stdPath as NSString).deletingLastPathComponent
        } else if stdPath.hasSuffix(".xcodeproj") {
            xcodeprojPath = stdPath
            pbxprojPath = (stdPath as NSString).appendingPathComponent("project.pbxproj")
        } else {
            // Check if path contains project.pbxproj directly
            let direct = (stdPath as NSString).appendingPathComponent("project.pbxproj")
            if FileManager.default.fileExists(atPath: direct) {
                xcodeprojPath = stdPath
                pbxprojPath = direct
            } else {
                throw PBXProjError.fileNotFound(stdPath)
            }
        }

        guard FileManager.default.fileExists(atPath: pbxprojPath),
              let content = try? String(contentsOfFile: pbxprojPath, encoding: .utf8)
        else {
            throw PBXProjError.fileNotFound(pbxprojPath)
        }

        let projectDir = (xcodeprojPath as NSString).deletingLastPathComponent
        let projectName = ((xcodeprojPath as NSString).lastPathComponent as NSString).deletingPathExtension
        let resolvedPins = parsePackageResolved(xcodeprojPath: xcodeprojPath, projectDir: projectDir)

        return try parse(
            pbxprojContent: content,
            projectName: projectName,
            projectPath: xcodeprojPath,
            projectDir: projectDir,
            resolvedPins: resolvedPins
        )
    }

    public func parse(
        pbxprojContent: String,
        projectName: String,
        projectPath: String,
        projectDir: String,
        resolvedPins: [ResolvedPackagePin] = []
    ) throws -> XcodeProjectModel {
        let rootVal = try OpenStepPlistParser().parse(pbxprojContent)
        guard let rootDict = rootVal.dictValue,
              let objects = rootDict["objects"]?.dictValue,
              let rootObjectId = rootDict["rootObject"]?.stringValue,
              let projectObj = objects[rootObjectId]?.dictValue
        else {
            throw PBXProjError.invalidStructure("Missing objects table or rootObject")
        }

        // Build map from PBXGroup / PBXFileReference / PBXFileSystemSynchronizedRootGroup ID -> resolved disk path
        var resolvedPaths: [String: String] = [:]
        if let mainGroupId = projectObj["mainGroup"]?.stringValue {
            resolveGroupPaths(
                groupId: mainGroupId,
                currentDir: projectDir,
                objects: objects,
                resolvedPaths: &resolvedPaths
            )
        }

        // Parse project-level build configurations
        let projectConfigs = parseConfigurationList(
            id: projectObj["buildConfigurationList"]?.stringValue,
            objects: objects,
            resolvedPaths: resolvedPaths,
            projectDir: projectDir
        )

        // Parse local & remote Swift package references
        var localPackages: [XcodeLocalPackage] = []
        var remotePackages: [XcodeRemotePackage] = []
        if let pkgRefIds = projectObj["packageReferences"]?.arrayValue?.compactMap(\.stringValue) {
            for pkgId in pkgRefIds {
                guard let pkgObj = objects[pkgId]?.dictValue,
                      let isa = pkgObj["isa"]?.stringValue
                else { continue }

                if isa == "XCLocalSwiftPackageReference",
                   let relPath = pkgObj["relativePath"]?.stringValue
                {
                    let resolved = BuildPathUtils.resolve(relPath, relativeTo: projectDir)
                    localPackages.append(XcodeLocalPackage(id: pkgId, relativePath: relPath, resolvedPath: resolved))
                } else if isa == "XCRemoteSwiftPackageReference",
                          let repoURL = pkgObj["repositoryURL"]?.stringValue
                {
                    let req = describePackageRequirement(pkgObj["requirement"])
                    remotePackages.append(XcodeRemotePackage(id: pkgId, repositoryURL: repoURL, requirement: req))
                }
            }
        }

        // Also scan objects table in case packages were declared without project.packageReferences
        let seenLocalIds = Set(localPackages.map(\.id))
        let seenRemoteIds = Set(remotePackages.map(\.id))
        for (objId, val) in objects {
            guard let dict = val.dictValue, let isa = dict["isa"]?.stringValue else { continue }
            if isa == "XCLocalSwiftPackageReference", !seenLocalIds.contains(objId),
               let relPath = dict["relativePath"]?.stringValue
            {
                let resolved = BuildPathUtils.resolve(relPath, relativeTo: projectDir)
                localPackages.append(XcodeLocalPackage(id: objId, relativePath: relPath, resolvedPath: resolved))
            } else if isa == "XCRemoteSwiftPackageReference", !seenRemoteIds.contains(objId),
                      let repoURL = dict["repositoryURL"]?.stringValue
            {
                let req = describePackageRequirement(dict["requirement"])
                remotePackages.append(XcodeRemotePackage(id: objId, repositoryURL: repoURL, requirement: req))
            }
        }

        // Parse targets
        var targets: [XcodeTarget] = []
        let targetIds = projectObj["targets"]?.arrayValue?.compactMap(\.stringValue) ?? []
        for targetId in targetIds {
            guard let targetObj = objects[targetId]?.dictValue,
                  let targetName = targetObj["name"]?.stringValue
            else { continue }

            let productName = targetObj["productName"]?.stringValue
            let productType = targetObj["productType"]?.stringValue

            // Build phases: explicit Swift sources, resources, shell scripts
            var explicitSwiftFiles: [String] = []
            var resourceFiles: [String] = []
            var shellScriptPhases: [XcodeShellScriptPhase] = []

            let phaseIds = targetObj["buildPhases"]?.arrayValue?.compactMap(\.stringValue) ?? []
            for phaseId in phaseIds {
                guard let phaseObj = objects[phaseId]?.dictValue,
                      let isa = phaseObj["isa"]?.stringValue
                else { continue }

                if isa == "PBXSourcesBuildPhase" {
                    let buildFileIds = phaseObj["files"]?.arrayValue?.compactMap(\.stringValue) ?? []
                    for bfId in buildFileIds {
                        guard let bf = objects[bfId]?.dictValue,
                              let fileRefId = bf["fileRef"]?.stringValue
                        else { continue }
                        if let filePath = resolveFileRefPath(
                            fileRefId: fileRefId,
                            objects: objects,
                            resolvedPaths: resolvedPaths,
                            projectDir: projectDir
                        ), filePath.hasSuffix(".swift") {
                            explicitSwiftFiles.append(filePath)
                        }
                    }
                } else if isa == "PBXResourcesBuildPhase" {
                    let buildFileIds = phaseObj["files"]?.arrayValue?.compactMap(\.stringValue) ?? []
                    for bfId in buildFileIds {
                        guard let bf = objects[bfId]?.dictValue,
                              let fileRefId = bf["fileRef"]?.stringValue
                        else { continue }
                        if let filePath = resolveFileRefPath(
                            fileRefId: fileRefId,
                            objects: objects,
                            resolvedPaths: resolvedPaths,
                            projectDir: projectDir
                        ) {
                            resourceFiles.append(filePath)
                        }
                    }
                } else if isa == "PBXShellScriptBuildPhase" {
                    let name = phaseObj["name"]?.stringValue ?? "Run Script"
                    let shellPath = phaseObj["shellPath"]?.stringValue ?? "/bin/sh"
                    let script = phaseObj["shellScript"]?.stringValue ?? ""
                    let inputs = phaseObj["inputPaths"]?.arrayValue?.compactMap(\.stringValue) ?? []
                    let outputs = phaseObj["outputPaths"]?.arrayValue?.compactMap(\.stringValue) ?? []
                    shellScriptPhases.append(
                        XcodeShellScriptPhase(
                            id: phaseId,
                            name: name,
                            shellPath: shellPath,
                            shellScript: script,
                            inputPaths: inputs,
                            outputPaths: outputs
                        )
                    )
                }
            }

            // File system synchronized groups (Xcode 16+)
            var syncedGroups: [XcodeSyncedGroup] = []
            var syncedSwiftFiles: [String] = []
            let syncedGroupIds = targetObj["fileSystemSynchronizedGroups"]?.arrayValue?.compactMap(\.stringValue) ?? []
            for sgId in syncedGroupIds {
                guard let sgObj = objects[sgId]?.dictValue else { continue }
                let groupPath = sgObj["path"]?.stringValue ?? ""
                let resolvedDir = resolvedPaths[sgId] ?? BuildPathUtils.resolve(groupPath, relativeTo: projectDir)

                // Gather membershipExceptions for this target from exception sets
                var exceptions: [String] = []
                let excIds = sgObj["exceptions"]?.arrayValue?.compactMap(\.stringValue) ?? []
                for excId in excIds {
                    guard let excObj = objects[excId]?.dictValue else { continue }
                    let excTarget = excObj["target"]?.stringValue
                    if excTarget == nil || excTarget == targetId {
                        let memExcs = excObj["membershipExceptions"]?.arrayValue?.compactMap(\.stringValue) ?? []
                        exceptions.append(contentsOf: memExcs)
                    }
                }

                syncedGroups.append(
                    XcodeSyncedGroup(
                        id: sgId,
                        path: groupPath,
                        resolvedPath: resolvedDir,
                        membershipExceptions: exceptions
                    )
                )

                // Walk disk if directory exists
                if FileManager.default.fileExists(atPath: resolvedDir) {
                    let excSet = Set(exceptions)
                    let (swifts, resources) = walkSyncedGroup(directory: resolvedDir, exceptions: excSet)
                    syncedSwiftFiles.append(contentsOf: swifts)
                    resourceFiles.append(contentsOf: resources)
                }
            }

            // Dependencies
            var dependencies: [String] = []
            let depIds = targetObj["dependencies"]?.arrayValue?.compactMap(\.stringValue) ?? []
            for depId in depIds {
                guard let depObj = objects[depId]?.dictValue else { continue }
                if let depTargetId = depObj["target"]?.stringValue,
                   let depTargetObj = objects[depTargetId]?.dictValue,
                   let depName = depTargetObj["name"]?.stringValue
                {
                    dependencies.append(depName)
                } else if let proxyId = depObj["targetProxy"]?.stringValue,
                          let proxyObj = objects[proxyId]?.dictValue,
                          let remoteInfo = proxyObj["remoteInfo"]?.stringValue
                {
                    dependencies.append(remoteInfo)
                } else if let name = depObj["name"]?.stringValue {
                    dependencies.append(name)
                }
            }

            // Package product dependencies
            var packageProductDeps: [XcodePackageProductDependency] = []
            let pkgProdIds = targetObj["packageProductDependencies"]?.arrayValue?.compactMap(\.stringValue) ?? []
            for prodId in pkgProdIds {
                guard let prodObj = objects[prodId]?.dictValue,
                      let productName = prodObj["productName"]?.stringValue
                else { continue }
                packageProductDeps.append(
                    XcodePackageProductDependency(
                        id: prodId,
                        productName: productName,
                        packageId: prodObj["package"]?.stringValue
                    )
                )
            }

            let targetConfigs = parseConfigurationList(
                id: targetObj["buildConfigurationList"]?.stringValue,
                objects: objects,
                resolvedPaths: resolvedPaths,
                projectDir: projectDir
            )

            targets.append(
                XcodeTarget(
                    id: targetId,
                    name: targetName,
                    productName: productName,
                    productType: productType,
                    fileSystemSynchronizedGroups: syncedGroups,
                    explicitSwiftFiles: explicitSwiftFiles.sorted(),
                    syncedSwiftFiles: syncedSwiftFiles.sorted(),
                    resourceFiles: Array(Set(resourceFiles)).sorted(),
                    shellScriptPhases: shellScriptPhases,
                    dependencies: dependencies,
                    packageProductDependencies: packageProductDeps,
                    buildConfigurations: targetConfigs
                )
            )
        }

        return XcodeProjectModel(
            projectName: projectName,
            projectPath: projectPath,
            projectDir: projectDir,
            targets: targets,
            localPackages: localPackages,
            remotePackages: remotePackages,
            resolvedPins: resolvedPins,
            buildConfigurations: projectConfigs
        )
    }

    // MARK: - Helpers

    private func resolveGroupPaths(
        groupId: String,
        currentDir: String,
        objects: [String: OpenStepPlistValue],
        resolvedPaths: inout [String: String]
    ) {
        guard let obj = objects[groupId]?.dictValue else { return }
        let sourceTree = obj["sourceTree"]?.stringValue ?? "<group>"
        let pathComponent = obj["path"]?.stringValue

        let myDir: String
        if let pathComponent, !pathComponent.isEmpty {
            switch sourceTree {
            case "<absolute>":
                myDir = BuildPathUtils.standardize(pathComponent)
            case "SOURCE_ROOT":
                myDir = BuildPathUtils.resolve(pathComponent, relativeTo: currentDir)
            default:
                myDir = BuildPathUtils.resolve(pathComponent, relativeTo: currentDir)
            }
        } else {
            myDir = currentDir
        }

        resolvedPaths[groupId] = myDir

        if let children = obj["children"]?.arrayValue?.compactMap(\.stringValue) {
            for childId in children {
                resolveGroupPaths(
                    groupId: childId,
                    currentDir: myDir,
                    objects: objects,
                    resolvedPaths: &resolvedPaths
                )
            }
        }
    }

    private func resolveFileRefPath(
        fileRefId: String,
        objects: [String: OpenStepPlistValue],
        resolvedPaths: [String: String],
        projectDir: String
    ) -> String? {
        if let resolved = resolvedPaths[fileRefId] {
            return resolved
        }
        guard let obj = objects[fileRefId]?.dictValue,
              let path = obj["path"]?.stringValue
        else { return nil }
        return BuildPathUtils.resolve(path, relativeTo: projectDir)
    }

    private func parseConfigurationList(
        id: String?,
        objects: [String: OpenStepPlistValue],
        resolvedPaths: [String: String],
        projectDir: String
    ) -> [XcodeBuildConfiguration] {
        guard let id,
              let listObj = objects[id]?.dictValue,
              let cfgIds = listObj["buildConfigurations"]?.arrayValue?.compactMap(\.stringValue)
        else { return [] }

        var configs: [XcodeBuildConfiguration] = []
        for cfgId in cfgIds {
            guard let cfgObj = objects[cfgId]?.dictValue,
                  let name = cfgObj["name"]?.stringValue
            else { continue }

            let baseConfigPath: String?
            if let baseRef = cfgObj["baseConfigurationReference"]?.stringValue {
                baseConfigPath = resolveFileRefPath(
                    fileRefId: baseRef,
                    objects: objects,
                    resolvedPaths: resolvedPaths,
                    projectDir: projectDir
                )
            } else {
                baseConfigPath = nil
            }

            var scalarSettings: [String: String] = [:]
            var arraySettings: [String: [String]] = [:]
            if let settingsDict = cfgObj["buildSettings"]?.dictValue {
                for (k, v) in settingsDict {
                    if let s = v.stringValue {
                        scalarSettings[k] = s
                    } else if let arr = v.arrayValue {
                        arraySettings[k] = arr.compactMap(\.stringValue)
                    }
                }
            }

            configs.append(
                XcodeBuildConfiguration(
                    id: cfgId,
                    name: name,
                    baseConfigurationPath: baseConfigPath,
                    buildSettings: scalarSettings,
                    arrayBuildSettings: arraySettings
                )
            )
        }
        return configs
    }

    private func describePackageRequirement(_ val: OpenStepPlistValue?) -> String? {
        guard let dict = val?.dictValue, let kind = dict["kind"]?.stringValue else { return nil }
        switch kind {
        case "upToNextMajorVersion":
            if let v = dict["minimumVersion"]?.stringValue { return "from: \(v)" }
        case "upToNextMinorVersion":
            if let v = dict["minimumVersion"]?.stringValue { return "minor: \(v)" }
        case "exactVersion":
            if let v = dict["version"]?.stringValue { return "exact: \(v)" }
        case "branch":
            if let b = dict["branch"]?.stringValue { return "branch: \(b)" }
        case "revision":
            if let r = dict["revision"]?.stringValue { return "revision: \(r)" }
        case "versionRange":
            if let lo = dict["minimumVersion"]?.stringValue, let hi = dict["maximumVersion"]?.stringValue {
                return "\(lo)..<\(hi)"
            }
        default:
            break
        }
        return kind
    }

    private func walkSyncedGroup(directory: String, exceptions: Set<String>) -> (swift: [String], resources: [String]) {
        let fm = FileManager.default
        let baseURL = URL(fileURLWithPath: directory).standardizedFileURL
        guard let enumerator = fm.enumerator(
            at: baseURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return ([], [])
        }

        var swiftFiles: [String] = []
        var resources: [String] = []
        let basePath = baseURL.path

        while let url = enumerator.nextObject() as? URL {
            let fullPath = url.standardizedFileURL.path
            let relPath = fullPath.hasPrefix(basePath + "/")
                ? String(fullPath.dropFirst(basePath.count + 1))
                : url.lastPathComponent

            if exceptions.contains(relPath) || exceptions.contains(url.lastPathComponent) {
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    enumerator.skipDescendants()
                }
                continue
            }

            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                let ext = url.pathExtension
                if ext == "xcassets" || ext == "bundle" || ext == "mlpackage" || ext == "lproj" {
                    resources.append(fullPath)
                    enumerator.skipDescendants()
                }
                continue
            }

            if url.pathExtension == "swift" {
                swiftFiles.append(fullPath)
            } else {
                resources.append(fullPath)
            }
        }
        return (swiftFiles.sorted(), resources.sorted())
    }

    // MARK: - Package.resolved

    public func parsePackageResolved(xcodeprojPath: String, projectDir: String) -> [ResolvedPackagePin] {
        let candidates = [
            (xcodeprojPath as NSString).appendingPathComponent("project.xcworkspace/xcshareddata/swiftpm/Package.resolved"),
            (projectDir as NSString).appendingPathComponent("Package.resolved"),
        ]
        for candidate in candidates {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: candidate)) {
                let pins = decodePackageResolved(data: data)
                if !pins.isEmpty { return pins }
            }
        }
        return []
    }

    public func decodePackageResolved(data: Data) -> [ResolvedPackagePin] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        // Format v2 / v3: { "pins": [ { "identity", "kind", "location", "state": { "revision", "version", "branch" } } ] }
        if let pinsArray = json["pins"] as? [[String: Any]] {
            return pinsArray.compactMap { item -> ResolvedPackagePin? in
                guard let identity = item["identity"] as? String else { return nil }
                let kind = item["kind"] as? String ?? "remoteSourceControl"
                let location = item["location"] as? String ?? ""
                let state = item["state"] as? [String: Any]
                return ResolvedPackagePin(
                    identity: identity,
                    kind: kind,
                    location: location,
                    revision: state?["revision"] as? String,
                    version: state?["version"] as? String,
                    branch: state?["branch"] as? String
                )
            }
        }

        // Format v1: { "object": { "pins": [ { "package", "repositoryURL", "state": { ... } } ] } }
        if let object = json["object"] as? [String: Any],
           let pinsArray = object["pins"] as? [[String: Any]]
        {
            return pinsArray.compactMap { item -> ResolvedPackagePin? in
                guard let pkg = item["package"] as? String else { return nil }
                let location = item["repositoryURL"] as? String ?? ""
                let state = item["state"] as? [String: Any]
                return ResolvedPackagePin(
                    identity: pkg.lowercased(),
                    kind: "remoteSourceControl",
                    location: location,
                    revision: state?["revision"] as? String,
                    version: state?["version"] as? String,
                    branch: state?["branch"] as? String
                )
            }
        }

        return []
    }
}
