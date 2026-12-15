import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public struct SimRegistration: Codable, Sendable, Equatable {
    public var id: String
    public var pid: Int32
    public var appName: String
    public var projectPath: String
    public var socketPath: String
    public var sandboxDir: String
    public var deviceId: String
    public var startedAt: Double

    public init(
        id: String,
        pid: Int32,
        appName: String,
        projectPath: String,
        socketPath: String,
        sandboxDir: String,
        deviceId: String,
        startedAt: Double = Date().timeIntervalSince1970
    ) {
        self.id = id
        self.pid = pid
        self.appName = appName
        self.projectPath = projectPath
        self.socketPath = socketPath
        self.sandboxDir = sandboxDir
        self.deviceId = deviceId
        self.startedAt = startedAt
    }
}

public enum SimRegistryError: Error, LocalizedError, Sendable {
    case noRunningSims
    case ambiguousSim([SimRegistration])
    case simNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .noRunningSims:
            return "No running Piki simulators found. Start one with `piki open <path>`."
        case .ambiguousSim(let sims):
            let ids = sims.map { "\($0.id) (\($0.appName))" }.joined(separator: ", ")
            return "Multiple simulators running: \(ids). Pass `--sim <id>` or set `PIKI_SIM=<id>`."
        case .simNotFound(let id):
            return "Simulator '\(id)' not found. Run `piki list` to inspect active simulators."
        }
    }
}

public struct SimRegistry: Sendable {
    public let rootDir: String

    public init(rootDir: String? = nil) {
        if let rootDir {
            self.rootDir = rootDir
        } else if let env = ProcessInfo.processInfo.environment["PIKI_HOME"], !env.isEmpty {
            self.rootDir = env
        } else {
            self.rootDir = (NSHomeDirectory() as NSString).appendingPathComponent(".piki")
        }
    }

    public var simsDir: String {
        (rootDir as NSString).appendingPathComponent("sims")
    }

    public var cacheDir: String {
        (rootDir as NSString).appendingPathComponent("cache")
    }

    public func sandboxDir(for id: String) -> String {
        (simsDir as NSString).appendingPathComponent(id)
    }

    public func socketPath(for id: String) -> String {
        // Keep Unix socket path short (<104 chars on macOS)
        let candidate = (sandboxDir(for: id) as NSString).appendingPathComponent("ctrl.sock")
        if candidate.utf8.count < 96 {
            return candidate
        }
        return "/tmp/piki-\(id).sock"
    }

    public func metaPath(for id: String) -> String {
        (sandboxDir(for: id) as NSString).appendingPathComponent("meta.json")
    }

    public func stateSnapshotPath(for id: String) -> String {
        (sandboxDir(for: id) as NSString).appendingPathComponent("state.json")
    }

    public func generateSimId() -> String {
        let chars = Array("abcdefghjkmnpqrstuvwxyz23456789")
        let suffix = (0..<6).map { _ in chars.randomElement()! }
        return "sim-\(String(suffix))"
    }

    public func register(_ entry: SimRegistration) throws {
        try FileManager.default.createDirectory(
            atPath: rootDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        _ = chmod(rootDir, 0o700)
        let dir = sandboxDir(for: entry.id)
        try FileManager.default.createDirectory(
            atPath: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        _ = chmod(dir, 0o700)
        let data = try JSONEncoder().encode(entry)
        let metaURL = URL(fileURLWithPath: metaPath(for: entry.id))
        try data.write(to: metaURL, options: .atomic)
        _ = chmod(metaURL.path, 0o600)
    }

    public func unregister(id: String, removeSandbox: Bool = false) {
        let meta = metaPath(for: id)
        try? FileManager.default.removeItem(atPath: meta)
        let sock = socketPath(for: id)
        try? FileManager.default.removeItem(atPath: sock)
        if removeSandbox {
            try? FileManager.default.removeItem(atPath: sandboxDir(for: id))
        }
    }

    public static func isProcessAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    public func listActive(pruneStale: Bool = true) -> [SimRegistration] {
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: simsDir) else {
            return []
        }
        var active: [SimRegistration] = []
        for id in entries.sorted() {
            let path = metaPath(for: id)
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let reg = try? JSONDecoder().decode(SimRegistration.self, from: data)
            else {
                continue
            }
            if Self.isProcessAlive(reg.pid) {
                active.append(reg)
            } else if pruneStale {
                unregister(id: id, removeSandbox: false)
            }
        }
        return active.sorted { $0.startedAt < $1.startedAt }
    }

    public func resolve(explicitId: String?) throws -> SimRegistration {
        let targetId = explicitId ?? ProcessInfo.processInfo.environment["PIKI_SIM"]
        let active = listActive()
        if let targetId, !targetId.isEmpty {
            guard let match = active.first(where: { $0.id == targetId }) else {
                throw SimRegistryError.simNotFound(targetId)
            }
            return match
        }
        if active.isEmpty {
            throw SimRegistryError.noRunningSims
        }
        if active.count == 1 {
            return active[0]
        }
        throw SimRegistryError.ambiguousSim(active)
    }
}
