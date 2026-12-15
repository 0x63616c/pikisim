import Foundation

public enum XCConfigError: Error, LocalizedError, Sendable, Equatable {
    case fileNotFound(String)
    case invalidSyntax(file: String, line: Int, detail: String)
    case includeCycle([String])

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let path):
            return "xcconfig file not found: \(path)"
        case .invalidSyntax(let file, let line, let detail):
            return "\(file):\(line): invalid xcconfig syntax: \(detail)"
        case .includeCycle(let chain):
            return "Circular #include in xcconfig: \(chain.joined(separator: " -> "))"
        }
    }
}

public struct XCConfigCondition: Codable, Sendable, Equatable, Hashable {
    public let attribute: String // e.g. "config", "sdk", "arch"
    public let pattern: String   // e.g. "Debug", "iphonesimulator*"

    public init(attribute: String, pattern: String) {
        self.attribute = attribute
        self.pattern = pattern
    }

    public func matches(context: XCConfigContext) -> Bool {
        let candidate: String?
        switch attribute.lowercased() {
        case "config":
            candidate = context.configuration
        case "sdk":
            candidate = context.sdk
        case "arch":
            candidate = context.arch
        default:
            candidate = context.extraAttributes[attribute.lowercased()]
        }
        guard let candidate else { return false }
        return Self.globMatch(pattern: pattern, text: candidate)
    }

    public static func globMatch(pattern: String, text: String) -> Bool {
        let p = Array(pattern.lowercased())
        let t = Array(text.lowercased())
        var pi = 0
        var ti = 0
        var starIdx = -1
        var matchIdx = 0

        while ti < t.count {
            if pi < p.count && (p[pi] == "?" || p[pi] == t[ti]) {
                pi += 1
                ti += 1
            } else if pi < p.count && p[pi] == "*" {
                starIdx = pi
                matchIdx = ti
                pi += 1
            } else if starIdx != -1 {
                pi = starIdx + 1
                matchIdx += 1
                ti = matchIdx
            } else {
                return false
            }
        }
        while pi < p.count && p[pi] == "*" {
            pi += 1
        }
        return pi == p.count
    }
}

public struct XCConfigAssignment: Codable, Sendable, Equatable {
    public let key: String
    public let conditions: [XCConfigCondition]
    public let rawValue: String
    public let sourceFile: String?
    public let line: Int

    public init(
        key: String,
        conditions: [XCConfigCondition] = [],
        rawValue: String,
        sourceFile: String? = nil,
        line: Int = 0
    ) {
        self.key = key
        self.conditions = conditions
        self.rawValue = rawValue
        self.sourceFile = sourceFile
        self.line = line
    }
}

public struct XCConfigContext: Sendable, Equatable {
    public var configuration: String?
    public var sdk: String?
    public var arch: String?
    public var baseVariables: [String: String]
    public var extraAttributes: [String: String]

    public init(
        configuration: String? = "Debug",
        sdk: String? = "iphonesimulator",
        arch: String? = nil,
        baseVariables: [String: String] = [:],
        extraAttributes: [String: String] = [:]
    ) {
        self.configuration = configuration
        self.sdk = sdk
        #if arch(arm64)
        self.arch = arch ?? "arm64"
        #else
        self.arch = arch ?? "x86_64"
        #endif
        self.baseVariables = baseVariables
        self.extraAttributes = extraAttributes
    }
}

public struct XCConfigFile: Sendable, Equatable {
    public let path: String?
    public let assignments: [XCConfigAssignment]

    public init(path: String?, assignments: [XCConfigAssignment]) {
        self.path = path
        self.assignments = assignments
    }
}

public struct XCConfigParser: Sendable {
    public init() {}

    public func parse(filePath: String) throws -> XCConfigFile {
        let stdPath = BuildPathUtils.standardize(filePath)
        var visited: [String] = []
        let assignments = try parseFileInternal(path: stdPath, visited: &visited)
        return XCConfigFile(path: stdPath, assignments: assignments)
    }

    public func parse(
        content: String,
        baseDir: String? = nil,
        sourceFile: String? = nil
    ) throws -> XCConfigFile {
        var visited: [String] = []
        if let sourceFile {
            visited.append(BuildPathUtils.standardize(sourceFile))
        }
        let assignments = try parseContentInternal(
            content: content,
            baseDir: baseDir,
            sourceFile: sourceFile ?? "<memory>",
            visited: &visited
        )
        return XCConfigFile(path: sourceFile, assignments: assignments)
    }

    private func parseFileInternal(path: String, visited: inout [String]) throws -> [XCConfigAssignment] {
        let stdPath = BuildPathUtils.standardize(path)
        if visited.contains(stdPath) {
            throw XCConfigError.includeCycle(visited + [stdPath])
        }
        guard FileManager.default.fileExists(atPath: stdPath),
              let content = try? String(contentsOfFile: stdPath, encoding: .utf8)
        else {
            throw XCConfigError.fileNotFound(stdPath)
        }
        visited.append(stdPath)
        defer { visited.removeLast() }

        let baseDir = (stdPath as NSString).deletingLastPathComponent
        return try parseContentInternal(
            content: content,
            baseDir: baseDir,
            sourceFile: stdPath,
            visited: &visited
        )
    }

    private func parseContentInternal(
        content: String,
        baseDir: String?,
        sourceFile: String,
        visited: inout [String]
    ) throws -> [XCConfigAssignment] {
        var assignments: [XCConfigAssignment] = []
        let lines = content.components(separatedBy: .newlines)

        for (index, rawLine) in lines.enumerated() {
            let lineNum = index + 1
            let cleaned = stripLineComment(rawLine).trimmingCharacters(in: .whitespaces)
            if cleaned.isEmpty { continue }

            // Handle #include and #include?
            if cleaned.hasPrefix("#include") {
                let afterDirective = cleaned.dropFirst("#include".count)
                let optional: Bool
                let rest: Substring
                if afterDirective.hasPrefix("?") {
                    optional = true
                    rest = afterDirective.dropFirst().trimmingCharacters(in: .whitespaces)[...]
                } else {
                    optional = false
                    rest = afterDirective.trimmingCharacters(in: .whitespaces)[...]
                }

                let includePath = extractIncludePath(String(rest))
                guard let includePath, !includePath.isEmpty else {
                    throw XCConfigError.invalidSyntax(
                        file: sourceFile,
                        line: lineNum,
                        detail: "Expected quoted path after #include"
                    )
                }

                let resolved: String
                if includePath.hasPrefix("/") {
                    resolved = BuildPathUtils.standardize(includePath)
                } else if let baseDir {
                    resolved = BuildPathUtils.resolve(includePath, relativeTo: baseDir)
                } else {
                    resolved = BuildPathUtils.standardize(includePath)
                }

                if FileManager.default.fileExists(atPath: resolved) {
                    let included = try parseFileInternal(path: resolved, visited: &visited)
                    assignments.append(contentsOf: included)
                } else if !optional {
                    throw XCConfigError.fileNotFound(resolved)
                }
                continue
            }

            // Parse assignment: KEY[cond=val][...] = VALUE
            guard let eqIndex = findAssignmentEquals(in: cleaned) else {
                throw XCConfigError.invalidSyntax(
                    file: sourceFile,
                    line: lineNum,
                    detail: "Missing '=' in assignment: \(cleaned)"
                )
            }

            let lhs = cleaned[..<eqIndex].trimmingCharacters(in: .whitespaces)
            var rhs = cleaned[cleaned.index(after: eqIndex)...].trimmingCharacters(in: .whitespaces)
            if rhs.hasSuffix(";") {
                rhs = String(rhs.dropLast()).trimmingCharacters(in: .whitespaces)
            }

            let (key, conditions) = try parseLHS(lhs, file: sourceFile, line: lineNum)
            assignments.append(
                XCConfigAssignment(
                    key: key,
                    conditions: conditions,
                    rawValue: rhs,
                    sourceFile: sourceFile,
                    line: lineNum
                )
            )
        }

        return assignments
    }

    private func stripLineComment(_ line: String) -> String {
        let chars = Array(line)
        var i = 0
        var inDoubleQuote = false
        while i < chars.count {
            let c = chars[i]
            if c == "\"" {
                inDoubleQuote.toggle()
                i += 1
                continue
            }
            if !inDoubleQuote && c == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                // Preserve URL schemes like http:// or https:// when preceded by ':'
                if i > 0 && chars[i - 1] == ":" {
                    i += 2
                    continue
                }
                return String(chars[0..<i])
            }
            i += 1
        }
        return line
    }

    private func extractIncludePath(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("\"") {
            let inner = trimmed.dropFirst()
            if let endQuote = inner.firstIndex(of: "\"") {
                return String(inner[..<endQuote])
            }
        }
        if trimmed.hasPrefix("<") {
            let inner = trimmed.dropFirst()
            if let endAngle = inner.firstIndex(of: ">") {
                return String(inner[..<endAngle])
            }
        }
        return nil
    }

    private func findAssignmentEquals(in line: String) -> String.Index? {
        var bracketDepth = 0
        var idx = line.startIndex
        while idx < line.endIndex {
            let ch = line[idx]
            if ch == "[" {
                bracketDepth += 1
            } else if ch == "]" {
                bracketDepth = max(0, bracketDepth - 1)
            } else if ch == "=" && bracketDepth == 0 {
                return idx
            }
            idx = line.index(after: idx)
        }
        return nil
    }

    private func parseLHS(
        _ lhs: String,
        file: String,
        line: Int
    ) throws -> (String, [XCConfigCondition]) {
        guard let firstBracket = lhs.firstIndex(of: "[") else {
            let key = lhs.trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else {
                throw XCConfigError.invalidSyntax(file: file, line: line, detail: "Empty key")
            }
            return (key, [])
        }

        let key = lhs[..<firstBracket].trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else {
            throw XCConfigError.invalidSyntax(file: file, line: line, detail: "Empty key before '['")
        }

        var conditions: [XCConfigCondition] = []
        var idx = firstBracket
        while idx < lhs.endIndex {
            if lhs[idx].isWhitespace {
                idx = lhs.index(after: idx)
                continue
            }
            guard lhs[idx] == "[" else {
                throw XCConfigError.invalidSyntax(
                    file: file,
                    line: line,
                    detail: "Unexpected character '\(lhs[idx])' in key conditions"
                )
            }
            let start = lhs.index(after: idx)
            guard let end = lhs[start...].firstIndex(of: "]") else {
                throw XCConfigError.invalidSyntax(file: file, line: line, detail: "Unclosed '[' in key")
            }
            let body = lhs[start..<end].trimmingCharacters(in: .whitespaces)
            // Conditions inside [...] can be comma-separated or single key=val
            let parts = body.split(separator: ",")
            for part in parts {
                let p = part.trimmingCharacters(in: .whitespaces)
                guard let eq = p.firstIndex(of: "=") else {
                    throw XCConfigError.invalidSyntax(
                        file: file,
                        line: line,
                        detail: "Condition '\(p)' missing '='"
                    )
                }
                let attr = p[..<eq].trimmingCharacters(in: .whitespaces)
                let pat = p[p.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                conditions.append(XCConfigCondition(attribute: attr, pattern: pat))
            }
            idx = lhs.index(after: end)
        }

        return (key, conditions)
    }

    // MARK: - Evaluation & Variable Expansion

    public func evaluate(_ config: XCConfigFile, context: XCConfigContext = XCConfigContext()) -> [String: String] {
        var resolved = context.baseVariables

        // Apply unconditional assignments first (in file order), then matching conditional
        // assignments sorted by specificity (number of conditions) while preserving file order.
        let matching = config.assignments.enumerated().filter { _, assignment in
            assignment.conditions.allSatisfy { $0.matches(context: context) }
        }

        let ordered = matching.sorted { lhs, rhs in
            if lhs.element.conditions.count != rhs.element.conditions.count {
                return lhs.element.conditions.count < rhs.element.conditions.count
            }
            return lhs.offset < rhs.offset
        }

        for (_, assignment) in ordered {
            let previous = resolved[assignment.key]
            let withInherited = expandInherited(in: assignment.rawValue, previousValue: previous)
            resolved[assignment.key] = withInherited
        }

        // Expand $(VAR) and ${VAR} references across all resolved keys.
        var expanded: [String: String] = [:]
        for (key, value) in resolved {
            expanded[key] = expandVariables(in: value, table: resolved, depth: 0)
        }
        return expanded
    }

    public func expandVariables(in value: String, table: [String: String], depth: Int = 0) -> String {
        guard depth < 16 else { return value }
        guard value.contains("$(") || value.contains("${") else { return value }

        var result = ""
        var i = value.startIndex
        while i < value.endIndex {
            if value[i] == "$" {
                let next = value.index(after: i)
                if next < value.endIndex && (value[next] == "(" || value[next] == "{") {
                    let openChar = value[next]
                    let closeChar: Character = openChar == "(" ? ")" : "}"
                    let bodyStart = value.index(after: next)
                    if let closeIdx = findMatchingDelimiter(in: value, from: bodyStart, open: openChar, close: closeChar) {
                        let expr = String(value[bodyStart..<closeIdx])
                        if expr.isEmpty {
                            // Xcode's $() empty-string escape (used e.g. in https:/$()/example.com)
                            i = value.index(after: closeIdx)
                            continue
                        }
                        let (varName, modifiers) = splitVariableModifiers(expr)
                        if varName == "inherited" {
                            // Already handled during layering; if still present, resolve to empty.
                            i = value.index(after: closeIdx)
                            continue
                        }
                        if let rawVal = table[varName] {
                            var sub = expandVariables(in: rawVal, table: table, depth: depth + 1)
                            sub = applyModifiers(modifiers, to: sub)
                            result.append(sub)
                        } else {
                            // Preserve unresolved $(VAR) so callers know it was external.
                            result.append(String(value[i...closeIdx]))
                        }
                        i = value.index(after: closeIdx)
                        continue
                    }
                }
            }
            result.append(value[i])
            i = value.index(after: i)
        }
        return result
    }

    private func expandInherited(in rawValue: String, previousValue: String?) -> String {
        let prev = previousValue ?? ""
        var out = rawValue
            .replacingOccurrences(of: "$(inherited)", with: prev)
            .replacingOccurrences(of: "${inherited}", with: prev)
        if prev.isEmpty {
            // Clean up stray double spaces left when $(inherited) was empty
            while out.contains("  ") {
                out = out.replacingOccurrences(of: "  ", with: " ")
            }
            out = out.trimmingCharacters(in: .whitespaces)
        }
        return out
    }

    private func findMatchingDelimiter(
        in text: String,
        from start: String.Index,
        open: Character,
        close: Character
    ) -> String.Index? {
        var depth = 1
        var idx = start
        while idx < text.endIndex {
            let ch = text[idx]
            if ch == open {
                depth += 1
            } else if ch == close {
                depth -= 1
                if depth == 0 { return idx }
            }
            idx = text.index(after: idx)
        }
        return nil
    }

    private func splitVariableModifiers(_ expr: String) -> (String, [String]) {
        let parts = expr.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard let first = parts.first else { return (expr, []) }
        return (first, Array(parts.dropFirst()))
    }

    private func applyModifiers(_ modifiers: [String], to value: String) -> String {
        var current = value
        for mod in modifiers {
            switch mod.lowercased() {
            case "lower":
                current = current.lowercased()
            case "upper":
                current = current.uppercased()
            case "rfc1034identifier":
                current = current.map { ch -> Character in
                    ch.isLetter || ch.isNumber || ch == "-" || ch == "." ? ch : "-"
                }.reduce(into: "") { $0.append($1) }
            case "c99extidentifier":
                current = current.map { ch -> Character in
                    ch.isLetter || ch.isNumber || ch == "_" ? ch : "_"
                }.reduce(into: "") { $0.append($1) }
            default:
                break
            }
        }
        return current
    }
}
