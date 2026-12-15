import Foundation

/// Expands an Xcode target's `Info.plist` using resolved build settings (`App.xcconfig` + `project.pbxproj`),
/// evaluates `INFOPLIST_PREPROCESS` `#if` / `#else` / `#endif` directives, and synthesizes standard
/// `GENERATE_INFOPLIST_FILE` keys (`CFBundleShortVersionString`, `CFBundleVersion`, `CFBundleIdentifier`,
/// `CFBundleExecutable`, `CFBundleName`, `INFOPLIST_KEY_*`).
public enum InfoPlistExpander {
    public static func expand(
        targetName: String,
        projectDir: String,
        buildSettings: [String: String]
    ) throws -> Data {
        let xcParser = XCConfigParser()
        var settings = buildSettings
        if settings["PRODUCT_NAME"] == nil {
            settings["PRODUCT_NAME"] = targetName
        }
        if settings["EXECUTABLE_NAME"] == nil {
            settings["EXECUTABLE_NAME"] = targetName
        }

        // 1. Load & preprocess raw Info.plist if INFOPLIST_FILE is present
        var plistDict: [String: Any] = [:]
        if let rawPlistRel = settings["INFOPLIST_FILE"], !rawPlistRel.isEmpty {
            let expandedRel = xcParser.expandVariables(in: rawPlistRel, table: settings)
            let plistPath = expandedRel.hasPrefix("/")
                ? expandedRel
                : BuildPathUtils.resolve(expandedRel, relativeTo: projectDir)
            if let rawText = try? String(contentsOfFile: plistPath, encoding: .utf8) {
                let preprocessed: String
                if settings["INFOPLIST_PREPROCESS"]?.uppercased() == "YES" || rawText.contains("\n#if ") || rawText.hasPrefix("#if ") {
                    let defines = parsePreprocessorDefines(settings["INFOPLIST_PREPROCESSOR_DEFINITIONS"] ?? "")
                    preprocessed = preprocessDirectives(rawText, defines: defines)
                } else {
                    preprocessed = rawText
                }

                // Expand $(VAR) and ${VAR} references, replacing unresolved ones with empty string
                // (matching Xcode's behavior for empty optional settings like APP_STORE_ID in Debug).
                let expanded = expandPlistVariables(in: preprocessed, settings: settings, xcParser: xcParser)
                if let data = expanded.data(using: .utf8),
                   let parsed = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
                {
                    plistDict = parsed
                }
            }
        }

        // 2. Apply INFOPLIST_KEY_* build settings (when GENERATE_INFOPLIST_FILE = YES or not set in file)
        for (key, value) in settings where key.hasPrefix("INFOPLIST_KEY_") {
            let plistKey = String(key.dropFirst("INFOPLIST_KEY_".count))
            guard !plistKey.isEmpty, plistDict[plistKey] == nil else { continue }
            let expandedVal = expandPlistVariables(in: value, settings: settings, xcParser: xcParser)
            if expandedVal.uppercased() == "YES" {
                plistDict[plistKey] = true
            } else if expandedVal.uppercased() == "NO" {
                plistDict[plistKey] = false
            } else {
                plistDict[plistKey] = expandedVal
            }
        }

        // 3. Inject standard bundle metadata keys if missing
        let bundleName = expandPlistVariables(in: settings["PRODUCT_NAME"] ?? targetName, settings: settings, xcParser: xcParser)
        let executable = expandPlistVariables(in: settings["EXECUTABLE_NAME"] ?? targetName, settings: settings, xcParser: xcParser)
        let bundleId = expandPlistVariables(
            in: settings["PRODUCT_BUNDLE_IDENTIFIER"] ?? "com.piki.\(targetName.lowercased())",
            settings: settings,
            xcParser: xcParser
        )
        let shortVersion = expandPlistVariables(in: settings["MARKETING_VERSION"] ?? "1.0.0", settings: settings, xcParser: xcParser)
        let bundleVersion = expandPlistVariables(in: settings["CURRENT_PROJECT_VERSION"] ?? "1", settings: settings, xcParser: xcParser)

        if plistDict["CFBundleName"] == nil { plistDict["CFBundleName"] = bundleName }
        if plistDict["CFBundleExecutable"] == nil { plistDict["CFBundleExecutable"] = executable }
        if plistDict["CFBundleIdentifier"] == nil { plistDict["CFBundleIdentifier"] = bundleId }
        if plistDict["CFBundleShortVersionString"] == nil { plistDict["CFBundleShortVersionString"] = shortVersion }
        if plistDict["CFBundleVersion"] == nil { plistDict["CFBundleVersion"] = bundleVersion }
        if plistDict["CFBundlePackageType"] == nil { plistDict["CFBundlePackageType"] = "APPL" }
        if plistDict["CFBundleInfoDictionaryVersion"] == nil { plistDict["CFBundleInfoDictionaryVersion"] = "6.0" }

        return try PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0)
    }

    // MARK: - Helpers

    static func parsePreprocessorDefines(_ raw: String) -> [String: String] {
        var defs: [String: String] = [:]
        for token in raw.split(whereSeparator: { $0.isWhitespace }) {
            let str = String(token)
            if str.isEmpty || str.hasPrefix("$(") { continue }
            if let eq = str.firstIndex(of: "=") {
                let k = String(str[..<eq])
                let v = String(str[str.index(after: eq)...])
                defs[k] = v
            } else {
                defs[str] = "1"
            }
        }
        return defs
    }

    static func preprocessDirectives(_ text: String, defines: [String: String]) -> String {
        var output: [String] = []
        // Stack of (parentActive, thisBranchActive, anyBranchTaken)
        var stack: [(parent: Bool, active: Bool, taken: Bool)] = []

        func isActive() -> Bool {
            stack.last?.active ?? true
        }

        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#ifdef ") {
                let sym = trimmed.dropFirst("#ifdef ".count).trimmingCharacters(in: .whitespaces)
                let parent = isActive()
                let cond = defines[sym] != nil
                stack.append((parent, parent && cond, cond))
            } else if trimmed.hasPrefix("#ifndef ") {
                let sym = trimmed.dropFirst("#ifndef ".count).trimmingCharacters(in: .whitespaces)
                let parent = isActive()
                let cond = defines[sym] == nil
                stack.append((parent, parent && cond, cond))
            } else if trimmed.hasPrefix("#if ") {
                let expr = trimmed.dropFirst("#if ".count).trimmingCharacters(in: .whitespaces)
                let parent = isActive()
                let cond = evaluateCondition(expr, defines: defines)
                stack.append((parent, parent && cond, cond))
            } else if trimmed.hasPrefix("#elif ") {
                let expr = trimmed.dropFirst("#elif ".count).trimmingCharacters(in: .whitespaces)
                if var top = stack.popLast() {
                    let cond = !top.taken && evaluateCondition(expr, defines: defines)
                    top.active = top.parent && cond
                    top.taken = top.taken || cond
                    stack.append(top)
                }
            } else if trimmed == "#else" {
                if var top = stack.popLast() {
                    top.active = top.parent && !top.taken
                    top.taken = true
                    stack.append(top)
                }
            } else if trimmed == "#endif" {
                _ = stack.popLast()
            } else if isActive() {
                output.append(line)
            }
        }
        return output.joined(separator: "\n")
    }

    private static func evaluateCondition(_ expr: String, defines: [String: String]) -> Bool {
        var e = expr.trimmingCharacters(in: .whitespaces)
        var negated = false
        if e.hasPrefix("!") {
            negated = true
            e = String(e.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        if e.hasPrefix("defined(") && e.hasSuffix(")") {
            let sym = String(e.dropFirst("defined(".count).dropLast()).trimmingCharacters(in: .whitespaces)
            let defined = defines[sym] != nil
            return negated ? !defined : defined
        }
        if let val = defines[e] {
            let truthy = (val != "0" && val.lowercased() != "false" && !val.isEmpty)
            return negated ? !truthy : truthy
        }
        if let num = Int(e) {
            let truthy = num != 0
            return negated ? !truthy : truthy
        }
        return negated
    }

    private static func expandPlistVariables(
        in text: String,
        settings: [String: String],
        xcParser: XCConfigParser
    ) -> String {
        let firstPass = xcParser.expandVariables(in: text, table: settings)
        // Clear any remaining unresolved $(VAR) / ${VAR} placeholders so plist XML stays valid
        // and optional empty xcconfig settings (e.g. APP_STORE_ID in Debug) resolve to "".
        var result = ""
        var i = firstPass.startIndex
        while i < firstPass.endIndex {
            if firstPass[i] == "$" {
                let next = firstPass.index(after: i)
                if next < firstPass.endIndex && (firstPass[next] == "(" || firstPass[next] == "{") {
                    let close: Character = firstPass[next] == "(" ? ")" : "}"
                    let bodyStart = firstPass.index(after: next)
                    if let closeIdx = firstPass[bodyStart...].firstIndex(of: close) {
                        i = firstPass.index(after: closeIdx)
                        continue
                    }
                }
            }
            result.append(firstPass[i])
            i = firstPass.index(after: i)
        }
        return result
    }
}
