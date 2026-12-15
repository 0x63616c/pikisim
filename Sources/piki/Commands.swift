import Foundation
import PikiBuild
import PikiProtocol
import PikiViewer

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

let pikiVersion = "0.1.0"

func printStderr(_ message: String) {
    if let data = (message + "\n").data(using: .utf8) {
        FileHandle.standardError.write(data)
    }
}

func printJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(value)
    if let str = String(data: data, encoding: .utf8) {
        print(str)
    }
}

enum PikiCLI {
    static func run(arguments: [String]) -> Int32 {
        do {
            try dispatch(arguments: arguments)
            return 0
        } catch {
            printStderr("Error: \(error.localizedDescription)")
            return 1
        }
    }

    private static func dispatch(arguments: [String]) throws {
        guard let first = arguments.first else {
            printHelp()
            return
        }

        switch first {
        case "--version", "-v", "version":
            print("piki \(pikiVersion)")
            return
        case "--help", "-h", "help":
            printHelp()
            return
        default:
            break
        }

        let rest = Array(arguments.dropFirst())
        switch first {
        case "open":
            try cmdOpen(rest)
        case "list", "ls":
            try cmdList(rest)
        case "describe", "tree":
            try cmdDescribe(rest)
        case "tap":
            try cmdTap(rest)
        case "type":
            try cmdType(rest)
        case "key":
            try cmdKey(rest)
        case "scroll":
            try cmdScroll(rest)
        case "back":
            try cmdBack(rest)
        case "screenshot", "shot":
            try cmdScreenshot(rest)
        case "logs":
            try cmdLogs(rest)
        case "network", "net":
            try cmdNetwork(rest)
        case "device":
            try cmdDevice(rest)
        case "compat":
            try cmdCompat(rest)
        case "test":
            try cmdTest(rest)
        case "wait":
            try cmdWait(rest)
        case "ui":
            try cmdUI(rest)
        case "close", "stop":
            try cmdClose(rest)
        default:
            throw CLIError.invalidUsage("Unknown command '\(first)'. Run `piki help` for usage.")
        }
    }

    // MARK: - Subcommands

    private static func cmdOpen(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        if parsed.hasFlag("--help") {
            print("""
            Usage: piki open [path] [options]

            Compiles and runs a SwiftPM package or Xcode project (defaults to current directory).

            Options:
              --device, -d <id>    Simulated device (iphone-18-pro, iphone-17-pro, iphone-16-pro,
                                   iphone-16, iphone-se, iphone-duo-outside, iphone-duo-inside, ipad-pro-13)
              --id <sim-id>        Custom session ID (default: auto-generated sim-xxxxxx)
              --headless           Run without starting the browser Web UI
              --background         Start detached in the background and print the session ID
              --watch              Rebuild and reload while preserving @State on file edits
              --port, -p <port>    Web UI port (default: 7454)
              --env, -e KEY=VALUE  Pass environment variable to the app (repeatable)
              --target <name>      Xcode application target name
              --config <name>      Build configuration (default: Debug)
              --json               Print structured JSON output

            Examples:
              piki open .
              piki open ./MyApp.xcodeproj --device iphone-16-pro
              piki open ./Examples/TodoApp --background --headless --id agent-1
            """)
            return
        }
        let path = parsed.positionals.first ?? "."

        let deviceId = parsed.option("--device") ?? DeviceProfile.iPhone16Pro.id
        let portStr = parsed.option("--port") ?? "7454"
        guard let port = UInt16(portStr) else {
            throw CLIError.invalidUsage("Invalid port number: '\(portStr)'")
        }

        var envVars: [String: String] = [:]
        for kv in parsed.allOptions("--env") {
            guard let eq = kv.firstIndex(of: "=") else {
                throw CLIError.invalidUsage("Invalid --env format '\(kv)'. Expected KEY=VALUE.")
            }
            let k = String(kv[..<eq])
            let v = String(kv[kv.index(after: eq)...])
            envVars[k] = v
        }

        let options = OpenOptions(
            projectPath: path,
            deviceId: deviceId,
            explicitSimId: parsed.option("--id"),
            headless: parsed.hasFlag("--headless"),
            watch: parsed.hasFlag("--watch"),
            port: port,
            background: parsed.hasFlag("--background"),
            jsonOutput: parsed.hasFlag("--json"),
            targetName: parsed.option("--target"),
            configuration: parsed.option("--config") ?? "Debug",
            envVars: envVars
        )
        try SimLauncher().launch(options)
    }

    private static func cmdList(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        let registry = SimRegistry()
        let active = registry.listActive()

        if parsed.hasFlag("--json") {
            try printJSON(active)
            return
        }

        if active.isEmpty {
            print("No running Piki simulators.")
            return
        }

        print("ID          PID     APP               DEVICE          PROJECT")
        for sim in active {
            let idCol = sim.id.padding(toLength: 11, withPad: " ", startingAt: 0)
            let pidCol = String(sim.pid).padding(toLength: 7, withPad: " ", startingAt: 0)
            let appCol = sim.appName.padding(toLength: 17, withPad: " ", startingAt: 0)
            let devCol = sim.deviceId.padding(toLength: 15, withPad: " ", startingAt: 0)
            print("\(idCol) \(pidCol) \(appCol) \(devCol) \(sim.projectPath)")
        }
    }

    private static func cmdDescribe(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        let response = try sendRPC(.describe, simId: parsed.option("--sim"))
        guard case .tree(let tree) = response.payload else {
            throw CLIError.rpcFailed("Unexpected response payload for describe")
        }
        if parsed.hasFlag("--json") {
            try printJSON(tree)
        } else {
            print(tree.formatCompact())
        }
    }

    private static func cmdTap(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        let req: ControlRequest
        if parsed.positionals.count >= 2,
           let x = Double(parsed.positionals[0]),
           let y = Double(parsed.positionals[1])
        {
            req = .tap(ref: nil, x: x, y: y)
        } else if let refOpt = parsed.option("--ref") {
            req = .tap(ref: refOpt, x: nil, y: nil)
        } else if let first = parsed.positionals.first {
            // Accepts both @e1 refs and accessibility identifiers (e.g. "increment-btn")
            req = .tap(ref: first, x: nil, y: nil)
        } else {
            throw CLIError.invalidUsage("Usage: piki tap <@ref | id | x y> [--sim <id>]")
        }

        let response = try sendRPC(req, simId: parsed.option("--sim"))
        try printActionResponse(response, json: parsed.hasFlag("--json"), defaultMsg: "Tapped")
    }

    private static func cmdType(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        var ref = parsed.option("--ref")
        var textParts = parsed.positionals
        if ref == nil, let first = textParts.first, first.hasPrefix("@") {
            ref = first
            textParts.removeFirst()
        }
        let text = textParts.joined(separator: " ")
        guard !text.isEmpty || parsed.hasFlag("--clear") else {
            throw CLIError.invalidUsage("Usage: piki type [@ref] <text> [--clear] [--sim <id>]")
        }
        let clearFirst = parsed.hasFlag("--clear") ? true : nil
        let response = try sendRPC(.type(ref: ref, text: text, clearFirst: clearFirst), simId: parsed.option("--sim"))
        try printActionResponse(response, json: parsed.hasFlag("--json"), defaultMsg: "Typed")
    }

    private static func cmdKey(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        guard let keyName = parsed.positionals.first else {
            throw CLIError.invalidUsage("Usage: piki key <enter|backspace|escape|tab> [--sim <id>]")
        }
        let response = try sendRPC(.key(name: keyName.lowercased()), simId: parsed.option("--sim"))
        try printActionResponse(response, json: parsed.hasFlag("--json"), defaultMsg: "Sent key '\(keyName)'")
    }

    private static func cmdScroll(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        let ref = parsed.option("--ref")
        guard let first = parsed.positionals.first else {
            throw CLIError.invalidUsage("Usage: piki scroll <up|down|left|right|dx dy> [--ref @e1] [--sim <id>]")
        }

        let dx: Double
        let dy: Double
        let amount = parsed.positionals.count >= 2 ? (Double(parsed.positionals[1]) ?? 240.0) : 240.0
        switch first.lowercased() {
        case "up":
            dx = 0; dy = -abs(amount)
        case "down":
            dx = 0; dy = abs(amount)
        case "left":
            dx = -abs(amount); dy = 0
        case "right":
            dx = abs(amount); dy = 0
        default:
            guard parsed.positionals.count >= 2,
                  let parsedX = Double(first),
                  let parsedY = Double(parsed.positionals[1])
            else {
                throw CLIError.invalidUsage("Usage: piki scroll <up|down|left|right|dx dy> [--ref @e1] [--sim <id>]")
            }
            dx = parsedX
            dy = parsedY
        }

        let response = try sendRPC(.scroll(ref: ref, dx: dx, dy: dy), simId: parsed.option("--sim"))
        try printActionResponse(response, json: parsed.hasFlag("--json"), defaultMsg: "Scrolled (\(Int(dx)), \(Int(dy)))")
    }

    private static func cmdBack(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        let response = try sendRPC(.back, simId: parsed.option("--sim"))
        try printActionResponse(response, json: parsed.hasFlag("--json"), defaultMsg: "Navigated back")
    }

    private static func cmdScreenshot(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        guard let outPath = parsed.positionals.first else {
            throw CLIError.invalidUsage("Usage: piki screenshot <output.png> [--sim <id>] [--scale <n>]")
        }
        let scale: Double?
        if let s = parsed.option("--scale") {
            guard let val = Double(s), val > 0 else {
                throw CLIError.invalidUsage("Invalid scale: '\(s)'")
            }
            scale = val
        } else {
            scale = nil
        }

        let response = try sendRPC(.screenshot(scale: scale), simId: parsed.option("--sim"))
        guard case .screenshot(let pngBase64, let width, let height) = response.payload else {
            throw CLIError.rpcFailed("Unexpected response payload for screenshot")
        }
        guard let pngData = Data(base64Encoded: pngBase64) else {
            throw CLIError.ioError("Failed to decode base64 PNG from simulator")
        }

        let stdOut = BuildPathUtils.standardize(outPath)
        let parentDir = (stdOut as NSString).deletingLastPathComponent
        if !parentDir.isEmpty {
            try FileManager.default.createDirectory(atPath: parentDir, withIntermediateDirectories: true)
        }
        try pngData.write(to: URL(fileURLWithPath: stdOut), options: .atomic)

        if parsed.hasFlag("--json") {
            struct ShotResult: Codable {
                let path: String
                let width: Int
                let height: Int
                let bytes: Int
            }
            try printJSON(ShotResult(path: stdOut, width: width, height: height, bytes: pngData.count))
        } else {
            print("Saved screenshot to \(stdOut) (\(width)x\(height), \(pngData.count) bytes)")
        }
    }

    private static func cmdLogs(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        let sinceId = parsed.option("--since").flatMap(Int.init)
        let response = try sendRPC(.logs(sinceId: sinceId), simId: parsed.option("--sim"))
        guard case .logs(let entries) = response.payload else {
            throw CLIError.rpcFailed("Unexpected response payload for logs")
        }
        if parsed.hasFlag("--json") {
            try printJSON(entries)
            return
        }
        if entries.isEmpty {
            print("No log entries.")
            return
        }
        for e in entries {
            print("#\(e.id) [\(e.level.uppercased())] [\(e.subsystem)/\(e.category)] \(e.message)")
        }
    }

    private static func cmdNetwork(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        let sinceId = parsed.option("--since").flatMap(Int.init)
        let response = try sendRPC(.network(sinceId: sinceId), simId: parsed.option("--sim"))
        guard case .network(let entries) = response.payload else {
            throw CLIError.rpcFailed("Unexpected response payload for network")
        }
        if parsed.hasFlag("--json") {
            try printJSON(entries)
            return
        }
        if entries.isEmpty {
            print("No network requests recorded.")
            return
        }
        for e in entries {
            let status = e.statusCode.map(String.init) ?? (e.error != nil ? "ERR" : "...")
            let dur = e.durationMs.map { String(format: "%.0fms", $0) } ?? "-"
            let errSuffix = e.error.map { " error=\"\($0)\"" } ?? ""
            print("#\(e.id) \(e.method) \(e.url) -> \(status) (\(dur))\(errSuffix)")
        }
    }

    private static func cmdDevice(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        if parsed.hasFlag("--help") {
            let presets = DeviceProfile.allPresets.map(\.id).joined(separator: ", ")
            print("""
            Usage: piki device <action> [--sim <id>] [--json]

            Actions:
              state                Show current device state
              offline | online     Toggle simulated airplane / offline mode
              dark | light         Switch system light or dark appearance
              portrait | landscape Set device orientation
              rotate               Toggle between portrait and landscape
              fold                 Switch to iPhone Duo outside cover screen (portrait)
              unfold               Switch to iPhone Duo inside unfolded screen (landscape)
              preset <id>          Switch device preset
                                   Available: \(presets)
              photo <path>         Inject a photo into the simulator library
              push <title> <body>  Deliver a simulated push notification
            """)
            return
        }
        guard let sub = parsed.positionals.first?.lowercased() else {
            throw CLIError.invalidUsage(
                "Usage: piki device <state|offline|online|dark|light|portrait|landscape|rotate|fold|unfold|preset <id>|photo <path>|push <title> <body>> [--sim <id>]"
            )
        }

        let simId = parsed.option("--sim")
        let action: DeviceAction
        switch sub {
        case "state":
            action = .getState
        case "offline":
            action = .setOffline(true)
        case "online":
            action = .setOffline(false)
        case "dark":
            action = .setAppearance(.dark)
        case "light":
            action = .setAppearance(.light)
        case "portrait":
            action = .setOrientation(.portrait)
        case "landscape":
            action = .setOrientation(.landscape)
        case "rotate":
            let currentResp = try sendRPC(.device(.getState), simId: simId)
            if case .deviceState(let current) = currentResp.payload {
                action = .setOrientation(current.orientation == .landscape ? .portrait : .landscape)
            } else {
                action = .setOrientation(.landscape)
            }
        case "fold":
            action = .setDevice(DeviceProfile.iPhoneDuoOutside.id)
        case "unfold":
            action = .setDevice(DeviceProfile.iPhoneDuoInside.id)
        case "preset":
            guard parsed.positionals.count >= 2 else {
                let presets = DeviceProfile.allPresets.map(\.id).joined(separator: ", ")
                throw CLIError.invalidUsage("Usage: piki device preset <id>\nAvailable: \(presets)")
            }
            action = .setDevice(parsed.positionals[1])
        case "photo":
            guard parsed.positionals.count >= 2 else {
                throw CLIError.invalidUsage("Usage: piki device photo <path>")
            }
            let photoPath = BuildPathUtils.standardize(parsed.positionals[1])
            action = .injectPhoto(photoPath)
        case "push":
            guard parsed.positionals.count >= 3 else {
                throw CLIError.invalidUsage("Usage: piki device push <title> <body>")
            }
            let title = parsed.positionals[1]
            let body = parsed.positionals.dropFirst(2).joined(separator: " ")
            action = .sendPush(title: title, body: body, userInfo: [:])
        default:
            throw CLIError.invalidUsage("Unknown device action '\(sub)'")
        }

        let response = try sendRPC(.device(action), simId: simId)
        if parsed.hasFlag("--json") {
            try printJSON(response)
            return
        }
        if case .deviceState(let st) = response.payload {
            print("Device:      \(st.deviceId)")
            print("Orientation: \(st.orientation.rawValue)")
            print("Appearance:  \(st.colorScheme.rawValue)")
            print("Offline:     \(st.isOffline)")
            print("Photos:      \(st.injectedPhotos.count)")
            print("Pushes:      \(st.pendingPushes.count)")
        } else {
            try printActionResponse(response, json: false, defaultMsg: "Updated device state")
        }
    }

    private static func cmdCompat(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        if parsed.hasFlag("--help") {
            print("""
            Usage: piki compat [path] [--json]

            Scans a SwiftPM package or Xcode project (default: '.') and reports Apple framework coverage.
            """)
            return
        }
        let path = parsed.positionals.first ?? "."
        let report = try CompatAnalyzer().analyze(path: path)
        if parsed.hasFlag("--json") {
            try printJSON(report)
        } else {
            print(CompatAnalyzer.formatReport(report))
        }
    }

    private static func cmdTest(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        if parsed.hasFlag("--help") {
            print("""
            Usage: piki test [path] [options]

            Runs Swift Testing and XCTest suites against Piki's clean-room iOS SDK on Linux or macOS.
            Defaults to current directory ('.').

            Options:
              --package <a,b>      Comma-separated local package names to test
              --filter <pattern>   Filter test names passed to `swift test --filter`
              --scratch <dir>      Custom SwiftPM scratch build cache directory
              --fail-fast          Stop after the first failing package
              --rebuild-sdk        Force clean rebuild of Piki's cached SDK
              --json               Output structured JSON test summary

            Examples:
              piki test .
              piki test ./MyApp.xcodeproj --package CoreKit,APIKit,SyncKit
            """)
            return
        }
        let path = parsed.positionals.first ?? "."
        let options = PikiTestOptions(
            packageFilter: parsed.option("--package"),
            testFilter: parsed.option("--filter"),
            scratchRoot: parsed.option("--scratch"),
            forceSDKRebuild: parsed.hasFlag("--rebuild-sdk"),
            continueOnFailure: !parsed.hasFlag("--fail-fast")
        )
        let runner = PikiTestRunner()
        let summary = try runner.runTests(at: path, options: options)
        if parsed.hasFlag("--json") {
            try printJSON(summary)
        } else {
            print(PikiTestRunner.formatHumanReadable(summary))
        }
        if !summary.allPassed {
            throw CLIError.rpcFailed("\(summary.results.count - summary.passedPackages) package(s) failed")
        }
    }

    private static func cmdWait(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        let simId = parsed.option("--sim")
        let timeoutSec = Double(parsed.option("--timeout") ?? "10") ?? 10.0
        let wantText = parsed.option("--text") ?? parsed.positionals.first(where: { $0 != "ready" })
        let wantRef = parsed.option("--ref")
        let deadline = Date().addingTimeInterval(timeoutSec)

        while Date() < deadline {
            if let response = try? sendRPC(.describe, simId: simId),
               case .tree(let tree) = response.payload
            {
                if wantText == nil && wantRef == nil {
                    print("Ready (rev=\(tree.revision))")
                    return
                }
                let compact = tree.formatCompact()
                var matched = true
                if let wantText, !compact.localizedCaseInsensitiveContains(wantText) {
                    matched = false
                }
                if let wantRef, tree.find(ref: wantRef) == nil && !compact.contains("id=\(wantRef)") {
                    matched = false
                }
                if matched {
                    print("Matched (rev=\(tree.revision))")
                    return
                }
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        throw CLIError.rpcFailed("Timed out after \(Int(timeoutSec))s waiting for condition")
    }

    private static func cmdUI(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        let portStr = parsed.option("--port") ?? "7454"
        guard let port = UInt16(portStr) else {
            throw CLIError.invalidUsage("Invalid port number: '\(portStr)'")
        }
        let registry = SimRegistry()
        let server = PikiViewerServer(port: port, registry: registry, focusedSimId: parsed.option("--sim"))
        try server.start()

        let active = registry.listActive()
        print("Piki Viewer running at \(server.urlString) (\(active.count) active simulator(s))")
        print("Press Ctrl-C to stop.")
        fflush(nil)

        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        let stopHandler: @Sendable () -> Void = {
            server.stop()
            exit(0)
        }
        let s1 = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        s1.setEventHandler(handler: stopHandler)
        s1.resume()
        let s2 = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        s2.setEventHandler(handler: stopHandler)
        s2.resume()

        dispatchMain()
    }

    private static func cmdClose(_ rawArgs: [String]) throws {
        let parsed = try ArgParser.parse(rawArgs)
        let registry = SimRegistry()
        let launcher = SimLauncher(registry: registry)

        let targets: [SimRegistration]
        if parsed.hasFlag("--all") {
            targets = registry.listActive()
        } else {
            let reg = try registry.resolve(explicitId: parsed.option("--sim") ?? parsed.positionals.first)
            targets = [reg]
        }

        var closedIds: [String] = []
        for sim in targets {
            launcher.terminateProcess(pid: sim.pid, socketPath: sim.socketPath)
            registry.unregister(id: sim.id)
            closedIds.append(sim.id)
        }

        if parsed.hasFlag("--json") {
            try printJSON(["closed": closedIds])
        } else if closedIds.isEmpty {
            print("No simulators to close.")
        } else {
            print("Closed: \(closedIds.joined(separator: ", "))")
        }
    }

    // MARK: - RPC Helpers

    private static func sendRPC(_ request: ControlRequest, simId: String?) throws -> ControlResponse {
        let registry = SimRegistry()
        let sim = try registry.resolve(explicitId: simId)
        let client = UnixSocketClient(socketPath: sim.socketPath)
        let response = try client.send(request)
        guard response.ok else {
            throw CLIError.rpcFailed(response.error ?? "Unknown error")
        }
        return response
    }

    private static func printActionResponse(_ response: ControlResponse, json: Bool, defaultMsg: String) throws {
        if json {
            try printJSON(response)
            return
        }
        switch response.payload {
        case .ok(let msg):
            print(msg ?? defaultMsg)
        case .tree(let tree):
            print(tree.formatCompact())
        default:
            print(defaultMsg)
        }
    }

    // MARK: - Help

    private static func printHelp() {
        print("""
        piki \(pikiVersion) — Lightweight cross-platform iOS / SwiftUI simulator

        USAGE:
          piki <command> [arguments] [options]

        COMMANDS:
          open <path>          Compile and run a SwiftPM or Xcode iOS app
                               Options: --device <id>, --id <sim-id>, --headless,
                                        --watch, --port <port>, --env K=V,
                                        --background, --target <name>, --config <cfg>, --json
          list                 List all running simulators [--json]
          describe             Print semantic accessibility tree [--sim <id>] [--json]
          tap <@ref | x y>     Tap an element ref or screen coordinate [--sim <id>]
          type [@ref] <text>   Type text into focused or referenced field [--clear] [--sim <id>]
          key <name>           Send key (enter|backspace|escape|tab) [--sim <id>]
          scroll <dir|dx dy>   Scroll up|down|left|right or by delta [--ref @e1] [--sim <id>]
          back                 Navigate back / dismiss sheet [--sim <id>]
          screenshot <out.png> Render and save Retina PNG screenshot [--sim <id>] [--scale <n>]
          logs                 Print captured OSLog entries [--sim <id>] [--since <id>] [--json]
          network              Print captured HTTP requests [--sim <id>] [--since <id>] [--json]
          device <action>      Control device: state | offline | online | dark | light |
                               portrait | landscape | rotate | fold | unfold |
                               preset <id> | photo <path> | push <title> <body>
          compat <path>        Analyze Xcode / SwiftPM project compatibility [--json]
          test <path>          Run Swift Testing / XCTest suites on Linux/macOS [--package <name>] [--filter <pat>]
          wait [ready|text]    Wait until sim is ready or text/ref appears [--text <str>] [--ref <id>] [--timeout <sec>]
          ui                   Start Web UI viewer for all active sims [--port <port>]
          close                Stop a simulator [--sim <id> | --all]
          help                 Show this help message
          --version            Show piki version
        """)
    }
}
