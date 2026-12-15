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

struct OpenOptions: Sendable {
    let projectPath: String
    let deviceId: String
    let explicitSimId: String?
    let headless: Bool
    let watch: Bool
    let port: UInt16
    let explicitPort: Bool
    let background: Bool
    let jsonOutput: Bool
    let targetName: String?
    let configuration: String
    let envVars: [String: String]
}

struct OpenResultJSON: Codable, Sendable {
    let simId: String
    let pid: Int32
    let appName: String
    let deviceId: String
    let socketPath: String
    let sandboxDir: String
    let viewerUrl: String?
    let cacheHit: Bool
}

final class SimLauncher: @unchecked Sendable {
    let registry: SimRegistry
    let compiler: AppCompiler

    init(registry: SimRegistry = SimRegistry()) {
        self.registry = registry
        self.compiler = AppCompiler(registry: registry)
    }

    func launch(_ options: OpenOptions) throws {
        let stdProjectPath = BuildPathUtils.standardize(options.projectPath)
        guard FileManager.default.fileExists(atPath: stdProjectPath) else {
            throw CLIError.invalidUsage("Project path does not exist: \(stdProjectPath)")
        }

        if DeviceProfile.named(options.deviceId) == nil {
            let valid = DeviceProfile.allPresets.map(\.id).joined(separator: ", ")
            throw CLIError.invalidUsage("Unknown device '\(options.deviceId)'. Available presets: \(valid)")
        }

        if !options.jsonOutput {
            printStderr("Building Piki SDK & target app...")
        }

        let compileOpts = AppCompileOptions(
            targetName: options.targetName,
            configuration: options.configuration
        )
        let compiled = try compiler.compile(projectPath: stdProjectPath, options: compileOpts)
        if !options.jsonOutput {
            let tag = compiled.cacheHit ? "cached" : "compiled"
            printStderr("Ready: \(compiled.appName) (\(tag))")
        }

        let simId = options.explicitSimId ?? registry.generateSimId()
        let sandboxDir = registry.sandboxDir(for: simId)
        let socketPath = registry.socketPath(for: simId)
        let snapshotPath = registry.stateSnapshotPath(for: simId)
        try FileManager.default.createDirectory(atPath: sandboxDir, withIntermediateDirectories: true)

        // Prevent duplicate --id process leaks: cleanly replace any active sim with the same ID.
        if let existing = registry.listActive().first(where: { $0.id == simId }) {
            if !options.jsonOutput {
                printStderr("Replacing running simulator '\(simId)' (pid \(existing.pid))...")
            }
            terminateProcess(pid: existing.pid, socketPath: existing.socketPath)
            registry.unregister(id: simId)
        }

        let child = try spawnAppProcess(
            compiled: compiled,
            simId: simId,
            sandboxDir: sandboxDir,
            socketPath: socketPath,
            deviceId: options.deviceId,
            snapshotPath: FileManager.default.fileExists(atPath: snapshotPath) ? snapshotPath : nil,
            extraEnv: options.envVars
        )

        let reg = SimRegistration(
            id: simId,
            pid: child.processIdentifier,
            appName: compiled.appName,
            projectPath: stdProjectPath,
            socketPath: socketPath,
            sandboxDir: sandboxDir,
            deviceId: options.deviceId
        )
        try registry.register(reg)

        do {
            try waitForPing(socketPath: socketPath, child: child, sandboxDir: sandboxDir, timeoutSeconds: 15.0)
        } catch {
            terminateProcess(pid: child.processIdentifier, socketPath: socketPath)
            registry.unregister(id: simId)
            throw error
        }

        // Background mode: print info and exit immediately leaving child running
        if options.background {
            if options.jsonOutput {
                let out = OpenResultJSON(
                    simId: simId,
                    pid: child.processIdentifier,
                    appName: compiled.appName,
                    deviceId: options.deviceId,
                    socketPath: socketPath,
                    sandboxDir: sandboxDir,
                    viewerUrl: nil,
                    cacheHit: compiled.cacheHit
                )
                try printJSON(out)
            } else {
                print(simId)
            }
            return
        }

        // Foreground mode: optionally start PikiViewerServer, optionally watch files
        let viewer: PikiViewerServer?
        if !options.headless {
            viewer = try startViewerServer(
                preferredPort: options.port,
                allowFallback: !options.explicitPort,
                registry: registry,
                focusedSimId: simId
            )
        } else {
            viewer = nil
        }

        if options.jsonOutput {
            let out = OpenResultJSON(
                simId: simId,
                pid: child.processIdentifier,
                appName: compiled.appName,
                deviceId: options.deviceId,
                socketPath: socketPath,
                sandboxDir: sandboxDir,
                viewerUrl: viewer?.urlString,
                cacheHit: compiled.cacheHit
            )
            try printJSON(out)
        } else {
            print("Simulator: \(simId) (\(compiled.appName) on \(options.deviceId), pid \(child.processIdentifier))")
            if let viewer {
                print("Web UI:    \(viewer.urlString)")
            }
            if options.watch {
                print("Watching:  \(stdProjectPath) (hot reload enabled)")
            }
            print("Press Ctrl-C to stop.")
            fflush(nil)
        }

        final class RunState: @unchecked Sendable {
            private let lock = NSLock()
            private var child: Process
            private var exiting = false

            init(child: Process) {
                self.child = child
            }

            var currentChild: Process {
                lock.lock()
                defer { lock.unlock() }
                return child
            }

            func setChild(_ next: Process) {
                lock.lock()
                child = next
                lock.unlock()
            }

            var isExiting: Bool {
                lock.lock()
                defer { lock.unlock() }
                return exiting
            }

            func beginExit() -> Int32? {
                lock.lock()
                defer { lock.unlock() }
                if exiting { return nil }
                exiting = true
                return child.processIdentifier
            }
        }

        let runState = RunState(child: child)

        let cleanupAndExit: @Sendable () -> Void = {
            guard let pid = runState.beginExit() else { return }
            viewer?.stop()
            self.terminateProcess(pid: pid, socketPath: socketPath)
            self.registry.unregister(id: simId)
            exit(0)
        }

        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)
        let sigIntSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        sigIntSource.setEventHandler(handler: cleanupAndExit)
        sigIntSource.resume()
        let sigTermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        sigTermSource.setEventHandler(handler: cleanupAndExit)
        sigTermSource.resume()

        // Watch loop (500ms mtime polling) or wait until child exits
        if options.watch {
            var lastSnapshot = scanSwiftMtimes(in: stdProjectPath)
            while true {
                Thread.sleep(forTimeInterval: 0.5)
                if runState.isExiting { break }

                let currentSnapshot = scanSwiftMtimes(in: stdProjectPath)
                if currentSnapshot != lastSnapshot {
                    lastSnapshot = currentSnapshot
                    printStderr("\n[watch] Change detected — rebuilding \(compiled.appName)...")

                    // 1. Capture live state snapshot from running simulator
                    let client = UnixSocketClient(socketPath: socketPath)
                    if let resp = try? client.send(.snapshotState),
                       resp.ok,
                       case .stateSnapshot(let snap) = resp.payload,
                       let data = try? JSONEncoder().encode(snap)
                    {
                        try? data.write(to: URL(fileURLWithPath: snapshotPath), options: .atomic)
                    }

                    // 2. Recompile
                    do {
                        let rebuilt = try compiler.compile(projectPath: stdProjectPath, options: compileOpts)
                        // 3. Stop old process
                        let oldPid = runState.currentChild.processIdentifier
                        terminateProcess(pid: oldPid, socketPath: socketPath)

                        // 4. Relaunch restoring state snapshot
                        let nextChild = try spawnAppProcess(
                            compiled: rebuilt,
                            simId: simId,
                            sandboxDir: sandboxDir,
                            socketPath: socketPath,
                            deviceId: options.deviceId,
                            snapshotPath: FileManager.default.fileExists(atPath: snapshotPath) ? snapshotPath : nil,
                            extraEnv: options.envVars
                        )
                        runState.setChild(nextChild)

                        let updatedReg = SimRegistration(
                            id: simId,
                            pid: nextChild.processIdentifier,
                            appName: rebuilt.appName,
                            projectPath: stdProjectPath,
                            socketPath: socketPath,
                            sandboxDir: sandboxDir,
                            deviceId: options.deviceId
                        )
                        try registry.register(updatedReg)
                        try waitForPing(socketPath: socketPath, child: nextChild, sandboxDir: sandboxDir, timeoutSeconds: 15.0)
                        printStderr("[watch] Reloaded \(rebuilt.appName) (pid \(nextChild.processIdentifier))")
                    } catch {
                        printStderr("[watch] Reload failed: \(error.localizedDescription)")
                    }
                }
            }
        } else {
            runState.currentChild.waitUntilExit()
            viewer?.stop()
            registry.unregister(id: simId)
        }
    }

    // MARK: - Process Management

    func startViewerServer(
        preferredPort: UInt16,
        allowFallback: Bool,
        registry: SimRegistry,
        focusedSimId: String?
    ) throws -> PikiViewerServer {
        let maxAttempts = allowFallback ? 20 : 1
        var lastError: Error?
        for offset in 0..<maxAttempts {
            let candidate = UInt32(preferredPort) + UInt32(offset)
            guard candidate <= UInt32(UInt16.max) else { break }
            let server = PikiViewerServer(port: UInt16(candidate), registry: registry, focusedSimId: focusedSimId)
            do {
                try server.start()
                return server
            } catch {
                lastError = error
            }
        }
        throw lastError ?? CLIError.ioError("Failed to start Web UI server on port \(preferredPort)")
    }

    private func spawnAppProcess(
        compiled: CompiledApp,
        simId: String,
        sandboxDir: String,
        socketPath: String,
        deviceId: String,
        snapshotPath: String?,
        extraEnv: [String: String]
    ) throws -> Process {
        let fm = FileManager.default
        let stdoutLogPath = (sandboxDir as NSString).appendingPathComponent("stdout.log")
        let stderrLogPath = (sandboxDir as NSString).appendingPathComponent("stderr.log")
        _ = fm.createFile(atPath: stdoutLogPath, contents: nil)
        _ = fm.createFile(atPath: stderrLogPath, contents: nil)

        guard let outHandle = FileHandle(forWritingAtPath: stdoutLogPath),
              let errHandle = FileHandle(forWritingAtPath: stderrLogPath)
        else {
            throw CLIError.ioError("Failed to open log files in \(sandboxDir)")
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: compiled.executablePath)
        proc.currentDirectoryURL = URL(fileURLWithPath: sandboxDir)

        var env = ProcessInfo.processInfo.environment
        env["PIKI_SIM_ID"] = simId
        env["PIKI_SOCKET"] = socketPath
        env["PIKI_SANDBOX_DIR"] = sandboxDir
        env["PIKI_DEVICE"] = deviceId
        if !compiled.resourceDirs.isEmpty {
            env["PIKI_RESOURCES_DIR"] = compiled.resourceDirs.joined(separator: ":")
        }
        #if os(macOS)
        let prevDyld = env["DYLD_LIBRARY_PATH"]
        env["DYLD_LIBRARY_PATH"] = prevDyld.map { "\(compiled.sdkDir):\($0)" } ?? compiled.sdkDir
        #else
        let prevLd = env["LD_LIBRARY_PATH"]
        env["LD_LIBRARY_PATH"] = prevLd.map { "\(compiled.sdkDir):\($0)" } ?? compiled.sdkDir
        #endif
        if let snapshotPath {
            env["PIKI_STATE_SNAPSHOT"] = snapshotPath
        } else {
            env.removeValue(forKey: "PIKI_STATE_SNAPSHOT")
        }
        for (k, v) in extraEnv {
            env[k] = v
        }
        proc.environment = env

        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = outHandle
        proc.standardError = errHandle

        try proc.run()
        try? outHandle.close()
        try? errHandle.close()
        return proc
    }

    private func waitForPing(
        socketPath: String,
        child: Process,
        sandboxDir: String,
        timeoutSeconds: Double
    ) throws {
        let client = UnixSocketClient(socketPath: socketPath)
        let deadline = Date().addingTimeInterval(timeoutSeconds)

        while Date() < deadline {
            if !child.isRunning {
                let stderrPath = (sandboxDir as NSString).appendingPathComponent("stderr.log")
                let errLog = (try? String(contentsOfFile: stderrPath, encoding: .utf8)) ?? ""
                let detail = errLog.trimmingCharacters(in: .whitespacesAndNewlines)
                throw CLIError.simFailedToStart(
                    "App process exited immediately with code \(child.terminationStatus)"
                        + (detail.isEmpty ? "" : ":\n\(detail)")
                )
            }
            if let resp = try? client.send(.ping), resp.ok {
                return
            }
            Thread.sleep(forTimeInterval: 0.05)
        }

        let stderrPath = (sandboxDir as NSString).appendingPathComponent("stderr.log")
        let errLog = (try? String(contentsOfFile: stderrPath, encoding: .utf8)) ?? ""
        throw CLIError.simFailedToStart(
            "Timed out waiting for simulator socket at \(socketPath)."
                + (errLog.isEmpty ? "" : "\nstderr:\n\(errLog)")
        )
    }

    func terminateProcess(pid: Int32, socketPath: String) {
        let client = UnixSocketClient(socketPath: socketPath)
        _ = try? client.send(.shutdown)

        let graceDeadline = Date().addingTimeInterval(0.6)
        while Date() < graceDeadline && SimRegistry.isProcessAlive(pid) {
            Thread.sleep(forTimeInterval: 0.05)
        }

        if SimRegistry.isProcessAlive(pid) {
            _ = kill(pid, SIGTERM)
            let killDeadline = Date().addingTimeInterval(0.5)
            while Date() < killDeadline && SimRegistry.isProcessAlive(pid) {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if SimRegistry.isProcessAlive(pid) {
                _ = kill(pid, SIGKILL)
            }
        }
    }

    private func scanSwiftMtimes(in path: String) -> [String: TimeInterval] {
        var isDir: ObjCBool = false
        let fm = FileManager.default
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return [:] }

        let files: [String]
        if isDir.boolValue {
            files = BuildPathUtils.collectSwiftFiles(in: path)
        } else {
            files = [path]
        }

        var map: [String: TimeInterval] = [:]
        for f in files {
            if let attrs = try? fm.attributesOfItem(atPath: f),
               let mdate = attrs[.modificationDate] as? Date
            {
                map[f] = mdate.timeIntervalSince1970
            }
        }
        return map
    }
}
