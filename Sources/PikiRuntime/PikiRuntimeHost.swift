import Foundation
import PikiProtocol

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Process host invoked by `SwiftUI.App.main()` to run a simulated iOS app process
/// with a Unix socket control server, sandbox directory, and state snapshot persistence.
public enum PikiRuntimeHost {
    public static func run(
        appName: String,
        rootBuilder: @escaping () -> RenderNode
    ) -> Never {
        let env = ProcessInfo.processInfo.environment
        let simId = env["PIKI_SIM_ID"] ?? "sim-local"
        let socketPath = env["PIKI_SOCKET"]
        let sandboxDir = env["PIKI_SANDBOX_DIR"]
        let deviceId = env["PIKI_DEVICE"]
        let snapshotPath = env["PIKI_STATE_SNAPSHOT"]
        let resourcesEnv = env["PIKI_RESOURCES_DIR"]

        if let sandboxDir, !sandboxDir.isEmpty {
            PikiSandbox.shared.configure(rootDir: sandboxDir)
        }

        PikiNetworkInterceptor.register()
        PikiLogStore.shared.append(
            subsystem: "piki.runtime",
            category: "lifecycle",
            level: "info",
            message: "Launched \(appName) (sim=\(simId))"
        )

        var device = DeviceProfile.iPhone16Pro
        if let deviceId, !deviceId.isEmpty, let matched = DeviceProfile.named(deviceId) {
            device = matched
            _ = PikiDeviceStateStore.shared.setDevice(matched.id)
        }

        // Honor explicit PIKI_COLOR_SCHEME env var or Info.plist UIUserInterfaceStyle
        if let schemeEnv = env["PIKI_COLOR_SCHEME"]?.lowercased() {
            if schemeEnv == "dark" {
                PikiDeviceStateStore.shared.colorScheme = .dark
            } else if schemeEnv == "light" {
                PikiDeviceStateStore.shared.colorScheme = .light
            }
        } else if let plistStyle = Bundle.main.object(forInfoDictionaryKey: "UIUserInterfaceStyle") as? String,
                  plistStyle.lowercased() == "dark"
        {
            PikiDeviceStateStore.shared.colorScheme = .dark
        }

        let resourceDirs: [String]
        if let resourcesEnv, !resourcesEnv.isEmpty {
            resourceDirs = resourcesEnv.split(separator: ":").map(String.init)
        } else {
            resourceDirs = []
        }

        let host = ViewHost(
            simId: simId,
            appName: appName,
            device: device,
            colorScheme: PikiDeviceStateStore.shared.colorScheme,
            includeDeviceChrome: true,
            syncDeviceStore: true,
            resourceDirs: resourceDirs,
            rootBuilder: rootBuilder
        )

        // Restore persisted StateSnapshot if present
        if let snapshotPath, !snapshotPath.isEmpty,
           let data = try? Data(contentsOf: URL(fileURLWithPath: snapshotPath)),
           let snapshot = try? JSONDecoder().decode(StateSnapshot.self, from: data)
        {
            host.restoreState(snapshot)
        } else {
            host.render()
        }

        final class StopFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var stopped = false
            var isStopped: Bool {
                lock.lock()
                defer { lock.unlock() }
                return stopped
            }
            func stop() {
                lock.lock()
                stopped = true
                lock.unlock()
            }
        }

        let stopFlag = StopFlag()
        var server: UnixSocketServer?

        let persistAndStop: @Sendable () -> Void = {
            if let snapshotPath, !snapshotPath.isEmpty {
                let snap = host.snapshotState()
                let dir = (snapshotPath as NSString).deletingLastPathComponent
                try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                if let data = try? JSONEncoder().encode(snap) {
                    try? data.write(to: URL(fileURLWithPath: snapshotPath), options: .atomic)
                }
            }
            stopFlag.stop()
        }

        host.onShutdownRequested = persistAndStop

        if let socketPath, !socketPath.isEmpty {
            let srv = UnixSocketServer(socketPath: socketPath) { request in
                if case .screenshot(let scale) = request {
                    let dl: DisplayList = Thread.isMainThread
                        ? host.displayList()
                        : DispatchQueue.main.sync { host.displayList() }
                    return host.rasterizeScreenshot(displayList: dl, scale: scale)
                }
                if Thread.isMainThread {
                    return host.handle(request)
                }
                return DispatchQueue.main.sync {
                    host.handle(request)
                }
            }
            do {
                try srv.start()
                server = srv
            } catch {
                let msg = "PikiRuntimeHost failed to start UnixSocketServer at \(socketPath): \(error)\n"
                FileHandle.standardError.write(Data(msg.utf8))
            }
        }

        // Handle SIGTERM & SIGINT cleanly
        let activeServer = server
        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        termSource.setEventHandler {
            persistAndStop()
            #if os(Linux)
            activeServer?.stop()
            exit(0)
            #endif
        }
        termSource.resume()

        let intSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        intSource.setEventHandler {
            persistAndStop()
            #if os(Linux)
            activeServer?.stop()
            exit(0)
            #endif
        }
        intSource.resume()

        #if os(Linux)
        host.onShutdownRequested = {
            persistAndStop()
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) {
                activeServer?.stop()
                exit(0)
            }
        }
        // On Linux, dispatchMain() pumps both DispatchQueue.main and Swift Concurrency MainActor.
        dispatchMain()
        #else
        // On macOS, RunLoop.main pumps RunLoop sources, DispatchQueue.main, and MainActor.
        while !stopFlag.isStopped {
            _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }

        termSource.cancel()
        intSource.cancel()
        activeServer?.stop()
        exit(0)
        #endif
    }
}
