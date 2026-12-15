import Foundation

struct ParsedArgs: Sendable {
    let positionals: [String]
    let flags: Set<String>
    let options: [String: [String]]

    func hasFlag(_ name: String) -> Bool {
        flags.contains(name)
    }

    func option(_ name: String) -> String? {
        options[name]?.last
    }

    func allOptions(_ name: String) -> [String] {
        options[name] ?? []
    }

    func validate(
        allowedFlags: Set<String>,
        allowedOptions: Set<String>,
        commandName: String,
        suggestions: [String: String] = [:]
    ) throws {
        let validFlags = allowedFlags.union(["--help"])
        for flag in flags.sorted() where !validFlags.contains(flag) {
            if let hint = suggestions[flag] {
                throw CLIError.invalidUsage("Unknown flag '\(flag)' for `piki \(commandName)`. \(hint)")
            }
            if let closest = Self.closestMatch(for: flag, in: validFlags.union(allowedOptions)) {
                throw CLIError.invalidUsage("Unknown flag '\(flag)' for `piki \(commandName)`. Did you mean '\(closest)'? Run `piki \(commandName) --help`.")
            }
            throw CLIError.invalidUsage("Unknown flag '\(flag)' for `piki \(commandName)`. Run `piki \(commandName) --help` for valid options.")
        }
        for opt in options.keys.sorted() where !allowedOptions.contains(opt) {
            if let hint = suggestions[opt] {
                throw CLIError.invalidUsage("Unknown option '\(opt)' for `piki \(commandName)`. \(hint)")
            }
            if let closest = Self.closestMatch(for: opt, in: allowedOptions.union(validFlags)) {
                throw CLIError.invalidUsage("Unknown option '\(opt)' for `piki \(commandName)`. Did you mean '\(closest)'? Run `piki \(commandName) --help`.")
            }
            throw CLIError.invalidUsage("Unknown option '\(opt)' for `piki \(commandName)`. Run `piki \(commandName) --help` for valid options.")
        }
    }

    private static func closestMatch(for target: String, in candidates: Set<String>) -> String? {
        var best: (String, Int)?
        for candidate in candidates.sorted() {
            let d = levenshtein(target, candidate)
            if d <= 3 {
                if best == nil || d < best!.1 {
                    best = (candidate, d)
                }
            }
        }
        return best?.0
    }

    private static func levenshtein(_ a: String, _ b: String) -> Int {
        let s = Array(a)
        let t = Array(b)
        if s.isEmpty { return t.count }
        if t.isEmpty { return s.count }
        var prev = Array(0...t.count)
        var curr = Array(repeating: 0, count: t.count + 1)
        for i in 1...s.count {
            curr[0] = i
            for j in 1...t.count {
                let cost = s[i - 1] == t[j - 1] ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            prev = curr
        }
        return prev[t.count]
    }
}

enum CLIError: Error, LocalizedError, Sendable {
    case invalidUsage(String)
    case missingOptionValue(String)
    case rpcFailed(String)
    case simFailedToStart(String)
    case ioError(String)

    var errorDescription: String? {
        switch self {
        case .invalidUsage(let msg): return msg
        case .missingOptionValue(let flag): return "Missing value for option '\(flag)'"
        case .rpcFailed(let msg): return "Simulator RPC error: \(msg)"
        case .simFailedToStart(let msg): return "Simulator failed to start: \(msg)"
        case .ioError(let msg): return msg
        }
    }
}

enum ArgParser {
    static let valueOptions: Set<String> = [
        "--device", "-d",
        "--id",
        "--sim", "-s",
        "--port", "-p",
        "--env", "-e",
        "--ref",
        "--scale",
        "--since",
        "--target",
        "--config",
        "--package",
        "--filter",
        "--scratch",
        "--text",
        "--timeout",
        "--cache",
        "--output", "-o",
        "--out",
        "--ios-sim",
        "--threshold",
    ]

    static func parse(_ args: [String], extraValueOptions: Set<String> = []) throws -> ParsedArgs {
        let valued = valueOptions.union(extraValueOptions)
        var positionals: [String] = []
        var flags = Set<String>()
        var options: [String: [String]] = [:]

        var i = 0
        var literalMode = false
        while i < args.count {
            let arg = args[i]
            if literalMode {
                positionals.append(arg)
                i += 1
                continue
            }
            if arg == "--" {
                literalMode = true
                i += 1
                continue
            }

            // Treat negative numbers like "-200" or "-12.5" as positional arguments
            if arg.hasPrefix("-"), arg.count > 1, Double(arg) != nil {
                positionals.append(arg)
                i += 1
                continue
            }

            // Handle --key=value
            if arg.hasPrefix("--"), let eqIdx = arg.firstIndex(of: "=") {
                let key = normalizeOption(String(arg[..<eqIdx]))
                let val = String(arg[arg.index(after: eqIdx)...])
                options[key, default: []].append(val)
                i += 1
                continue
            }

            if arg.hasPrefix("-") && arg != "-" {
                let normalized = normalizeOption(arg)
                if valued.contains(arg) || valued.contains(normalized) {
                    guard i + 1 < args.count else {
                        throw CLIError.missingOptionValue(arg)
                    }
                    options[normalized, default: []].append(args[i + 1])
                    i += 2
                } else {
                    flags.insert(normalized)
                    i += 1
                }
                continue
            }

            positionals.append(arg)
            i += 1
        }

        return ParsedArgs(positionals: positionals, flags: flags, options: options)
    }

    private static func normalizeOption(_ opt: String) -> String {
        switch opt {
        case "-d": return "--device"
        case "-s": return "--sim"
        case "-p": return "--port"
        case "-e": return "--env"
        case "-o": return "--output"
        case "-h": return "--help"
        case "-v": return "--version"
        default: return opt
        }
    }
}
