import Foundation
import PikiProtocol
import PikiRaster

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum PikiViewerError: Error, LocalizedError, Sendable {
    case socketFailed(Int32)
    case bindFailed(UInt16, Int32)
    case listenFailed(Int32)

    public var errorDescription: String? {
        switch self {
        case .socketFailed(let e): return "HTTP socket() failed with errno \(e)"
        case .bindFailed(let p, let e): return "HTTP bind(127.0.0.1:\(p)) failed with errno \(e)"
        case .listenFailed(let e): return "HTTP listen() failed with errno \(e)"
        }
    }
}

/// Embedded zero-dependency POSIX HTTP/1.1 server hosting the Piki shadcn-style multi-sim Web UI.
public final class PikiViewerServer: @unchecked Sendable {
    public let port: UInt16
    public let registry: SimRegistry
    public let focusedSimId: String?

    private let lock = NSLock()
    private var listenFD: Int32 = -1
    private var boundPort: UInt16
    private var running = false
    private var frameCache: [String: (key: String, data: Data)] = [:]
    private let acceptQueue = DispatchQueue(label: "piki.viewer.accept", qos: .userInitiated)
    private let workerQueue = DispatchQueue(label: "piki.viewer.worker", qos: .userInitiated, attributes: .concurrent)

    public init(port: UInt16 = 7454, registry: SimRegistry = SimRegistry(), focusedSimId: String? = nil) {
        self.port = port
        self.boundPort = port
        self.registry = registry
        self.focusedSimId = focusedSimId
    }

    public var urlString: String {
        lock.lock()
        let p = boundPort
        lock.unlock()
        return "http://127.0.0.1:\(p)"
    }

    public func start() throws {
        lock.lock()
        if running {
            lock.unlock()
            return
        }
        lock.unlock()

        #if canImport(Darwin)
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        #else
        let fd = Glibc.socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard fd >= 0 else {
            throw PikiViewerError.socketFailed(errno)
        }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        #if canImport(Darwin)
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        #endif

        var addr = sockaddr_in()
        #if canImport(Darwin)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: UInt32(INADDR_LOOPBACK).bigEndian)

        let bound: Int32 = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                #if canImport(Darwin)
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                #else
                Glibc.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                #endif
            }
        }
        guard bound == 0 else {
            let err = errno
            Self.closeFD(fd)
            throw PikiViewerError.bindFailed(port, err)
        }

        #if canImport(Darwin)
        let listened = Darwin.listen(fd, 64)
        #else
        let listened = Glibc.listen(fd, 64)
        #endif
        guard listened == 0 else {
            let err = errno
            Self.closeFD(fd)
            throw PikiViewerError.listenFailed(err)
        }

        // Resolve actual port (especially when port == 0)
        var actualAddr = sockaddr_in()
        var actualLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let gotName: Int32 = withUnsafeMutablePointer(to: &actualAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(fd, sa, &actualLen)
            }
        }
        let resolvedPort: UInt16 = (gotName == 0) ? UInt16(bigEndian: actualAddr.sin_port) : port

        lock.lock()
        self.listenFD = fd
        self.boundPort = resolvedPort
        self.running = true
        lock.unlock()

        acceptQueue.async { [weak self] in
            self?.acceptLoop(listenFD: fd)
        }
    }

    public func stop() {
        lock.lock()
        running = false
        let fd = listenFD
        listenFD = -1
        lock.unlock()

        if fd >= 0 {
            #if canImport(Darwin)
            _ = Darwin.shutdown(fd, SHUT_RDWR)
            #else
            _ = Glibc.shutdown(fd, Int32(SHUT_RDWR))
            #endif
            Self.closeFD(fd)
        }
    }

    deinit {
        stop()
    }

    // MARK: - Accept & Connection Loop

    private func acceptLoop(listenFD: Int32) {
        while true {
            lock.lock()
            let isRunning = running
            lock.unlock()
            if !isRunning { break }

            #if canImport(Darwin)
            let clientFD = Darwin.accept(listenFD, nil, nil)
            #else
            let clientFD = Glibc.accept(listenFD, nil, nil)
            #endif
            if clientFD < 0 {
                if errno == EINTR { continue }
                break
            }

            #if canImport(Darwin)
            var noSigPipe: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            #endif

            var timeout = timeval(tv_sec: 5, tv_usec: 0)
            setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

            workerQueue.async { [weak self] in
                defer { Self.closeFD(clientFD) }
                guard let self else { return }
                self.handleConnection(clientFD: clientFD)
            }
        }
    }

    private func handleConnection(clientFD: Int32) {
        guard let req = Self.readHTTPRequest(fd: clientFD) else {
            return
        }
        let response = route(request: req)
        Self.writeHTTPResponse(fd: clientFD, response: response)
    }

    // MARK: - Routing

    private struct HTTPRequest {
        let method: String
        let path: String
        let query: [String: String]
        let headers: [String: String]
        let body: Data
    }

    private struct HTTPResponse {
        let status: Int
        let statusText: String
        let contentType: String
        let body: Data
        let extraHeaders: [(String, String)]

        static func html(_ html: String) -> HTTPResponse {
            HTTPResponse(
                status: 200,
                statusText: "OK",
                contentType: "text/html; charset=utf-8",
                body: Data(html.utf8),
                extraHeaders: [("Cache-Control", "no-store")]
            )
        }

        static func asset(_ data: Data, contentType: String) -> HTTPResponse {
            HTTPResponse(
                status: 200,
                statusText: "OK",
                contentType: contentType,
                body: data,
                extraHeaders: [("Cache-Control", "no-store")]
            )
        }

        static func json<T: Encodable>(_ value: T, status: Int = 200, statusText: String = "OK") -> HTTPResponse {
            let encoder = JSONEncoder()
            let data = (try? encoder.encode(value)) ?? Data("{}".utf8)
            return HTTPResponse(
                status: status,
                statusText: statusText,
                contentType: "application/json; charset=utf-8",
                body: data,
                extraHeaders: [("Cache-Control", "no-store")]
            )
        }

        static func error(_ status: Int, _ statusText: String, message: String) -> HTTPResponse {
            json(["error": message], status: status, statusText: statusText)
        }

        static func png(_ data: Data, filename: String) -> HTTPResponse {
            HTTPResponse(
                status: 200,
                statusText: "OK",
                contentType: "image/png",
                body: data,
                extraHeaders: [
                    ("Cache-Control", "no-store"),
                    ("Content-Disposition", "inline; filename=\"\(filename)\""),
                ]
            )
        }

        static var noContent: HTTPResponse {
            HTTPResponse(
                status: 204,
                statusText: "No Content",
                contentType: "text/plain",
                body: Data(),
                extraHeaders: []
            )
        }
    }

    private struct SimsListPayload: Codable {
        let focusedSimId: String?
        let sims: [SimRegistration]
    }

    private struct ViewerSimState: Codable {
        var sim: SimRegistration
        var displayList: DisplayList?
        var tree: SemanticTree?
        var deviceState: DeviceState?
        var logs: [LogEntry]
        var network: [NetworkEntry]
        var error: String?
    }

    private struct ActionResultPayload: Codable {
        let response: ControlResponse
        let state: ViewerSimState
    }

    private func route(request: HTTPRequest) -> HTTPResponse {
        // Block DNS-rebinding attacks against the loopback HTTP server
        guard Self.isLoopbackHost(request.headers["host"]) else {
            return .error(403, "Forbidden", message: "Rejected non-loopback Host header")
        }

        // Enforce same-origin loopback checks on state-mutating / preflight requests
        if request.method != "GET" && request.method != "HEAD" {
            if let origin = request.headers["origin"], !Self.isLoopbackOrigin(origin) {
                return .error(403, "Forbidden", message: "Cross-origin requests are not permitted")
            }
        }

        if request.method == "OPTIONS" {
            return .noContent
        }

        if request.method == "POST" {
            let contentType = request.headers["content-type"]?.lowercased() ?? ""
            guard contentType.contains("application/json") else {
                return .error(415, "Unsupported Media Type", message: "Expected Content-Type: application/json")
            }
        }

        if request.method == "GET" && (request.path == "/" || request.path == "/index.html") {
            return renderIndexHTML()
        }

        if request.method == "GET" && request.path == "/styles.css" {
            return serveStaticAsset(named: "styles.css", contentType: "text/css; charset=utf-8")
        }

        if request.method == "GET" && request.path == "/renderer.js" {
            return serveStaticAsset(named: "renderer.js", contentType: "application/javascript; charset=utf-8")
        }

        if request.method == "GET" && request.path == "/app.js" {
            return serveStaticAsset(named: "app.js", contentType: "application/javascript; charset=utf-8")
        }

        if request.method == "GET" && request.path == "/api/sims" {
            let sims = registry.listActive(pruneStale: true)
            return .json(SimsListPayload(focusedSimId: focusedSimId, sims: sims))
        }

        if request.method == "GET" && request.path == "/api/ios-sims" {
            return listAppleIOSSimulators()
        }

        if request.method == "GET" && request.path == "/api/ios-sims/capture" {
            let udid = request.query["udid"]
            return captureAppleIOSSimulatorScreenshot(udid: udid)
        }

        if request.method == "POST" && request.path == "/api/ios-sims/tap" {
            return tapAppleIOSSimulator(body: request.body)
        }

        // /api/sim/:id/(state|screenshot.png|action)
        let components = request.path.split(separator: "/").map(String.init)
        if components.count == 4 && components[0] == "api" && components[1] == "sim" {
            let simId = components[2].removingPercentEncoding ?? components[2]
            let subroute = components[3]

            guard let sim = findSim(id: simId) else {
                return .error(404, "Not Found", message: "Simulator '\(simId)' not found")
            }

            if request.method == "GET" && subroute == "state" {
                let state = fetchSimState(sim: sim)
                return .json(state)
            }

            if request.method == "GET" && subroute == "screenshot.png" {
                let scale = request.query["scale"].flatMap(Double.init)
                let revKey = request.query["rev"]
                return fetchSimScreenshot(sim: sim, scale: scale, cacheKey: revKey)
            }

            if request.method == "POST" && subroute == "action" {
                guard !request.body.isEmpty else {
                    return .error(400, "Bad Request", message: "Empty request body")
                }
                let controlRequest: ControlRequest
                do {
                    controlRequest = try JSONDecoder().decode(ControlRequest.self, from: request.body)
                } catch {
                    return .error(400, "Bad Request", message: "Invalid ControlRequest JSON: \(error.localizedDescription)")
                }

                let client = UnixSocketClient(socketPath: sim.socketPath)
                let controlResponse: ControlResponse
                do {
                    controlResponse = try client.send(controlRequest)
                } catch {
                    controlResponse = .failure(error.localizedDescription)
                }
                let updatedState = fetchSimState(sim: sim)
                return .json(ActionResultPayload(response: controlResponse, state: updatedState))
            }
        }

        return .error(404, "Not Found", message: "Route not found: \(request.method) \(request.path)")
    }

    private func findSim(id: String) -> SimRegistration? {
        registry.listActive(pruneStale: false).first { $0.id == id }
    }

    // MARK: - Web Assets

    private static func loadWebAsset(named filename: String) -> Data? {
        #if SWIFT_PACKAGE
        if let url = Bundle.module.url(forResource: filename, withExtension: nil, subdirectory: "Resources"),
           let data = try? Data(contentsOf: url) {
            return data
        }
        if let url = Bundle.module.url(forResource: filename, withExtension: nil),
           let data = try? Data(contentsOf: url) {
            return data
        }
        #endif

        let sourceDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let diskURL = sourceDir.appendingPathComponent("Resources").appendingPathComponent(filename)
        return try? Data(contentsOf: diskURL)
    }

    private func renderIndexHTML() -> HTTPResponse {
        guard let data = Self.loadWebAsset(named: "index.html"),
              let template = String(data: data, encoding: .utf8) else {
            return .error(500, "Internal Server Error", message: "Missing web asset: index.html")
        }

        let initialFocusJSON: String
        if let focusedSimId,
           let encoded = try? JSONEncoder().encode(focusedSimId),
           let str = String(data: encoded, encoding: .utf8) {
            initialFocusJSON = str
        } else {
            initialFocusJSON = "null"
        }

        let html = template.replacingOccurrences(of: "__INITIAL_FOCUSED_SIM__", with: initialFocusJSON)
        return .html(html)
    }

    private func serveStaticAsset(named filename: String, contentType: String) -> HTTPResponse {
        guard let data = Self.loadWebAsset(named: filename) else {
            return .error(404, "Not Found", message: "Missing web asset: \(filename)")
        }
        return .asset(data, contentType: contentType)
    }

    private func fetchSimState(sim: SimRegistration) -> ViewerSimState {
        let client = UnixSocketClient(socketPath: sim.socketPath)
        var snapshot = ViewerSimState(
            sim: sim,
            displayList: nil,
            tree: nil,
            deviceState: nil,
            logs: [],
            network: [],
            error: nil
        )

        do {
            let dlResp = try client.send(.displayList)
            if case .displayList(let dl) = dlResp.payload {
                snapshot.displayList = dl
            } else if let err = dlResp.error {
                snapshot.error = err
            }
        } catch {
            snapshot.error = error.localizedDescription
            return snapshot
        }

        if let treeResp = try? client.send(.describe),
           case .tree(let tree) = treeResp.payload {
            snapshot.tree = tree
        }

        if let devResp = try? client.send(.device(.getState)),
           case .deviceState(let ds) = devResp.payload {
            snapshot.deviceState = ds
        }

        if let logsResp = try? client.send(.logs(sinceId: nil)),
           case .logs(let entries) = logsResp.payload {
            snapshot.logs = entries
        }

        if let netResp = try? client.send(.network(sinceId: nil)),
           case .network(let entries) = netResp.payload {
            snapshot.network = entries
        }

        return snapshot
    }

    private func fetchSimScreenshot(sim: SimRegistration, scale: Double?, cacheKey: String?) -> HTTPResponse {
        let fullKey = cacheKey.map { "\($0)-\(scale ?? 0)" }
        if let fullKey {
            lock.lock()
            let cached = frameCache[sim.id]
            lock.unlock()
            if let cached, cached.key == fullKey {
                return .png(cached.data, filename: "\(sim.id).png")
            }
        }

        let client = UnixSocketClient(socketPath: sim.socketPath)

        if let resp = try? client.send(.screenshot(scale: scale)),
           resp.ok,
           case .screenshot(let b64, _, _) = resp.payload,
           let pngData = Data(base64Encoded: b64),
           !pngData.isEmpty {
            if let fullKey {
                lock.lock()
                frameCache[sim.id] = (fullKey, pngData)
                lock.unlock()
            }
            return .png(pngData, filename: "\(sim.id).png")
        }

        // Fallback: render DisplayList locally via PikiRasterizer
        if let dlResp = try? client.send(.displayList),
           case .displayList(let dl) = dlResp.payload {
            let rasterizer = PikiRasterizer()
            let rendered = rasterizer.renderPNG(displayList: dl, scaleOverride: scale)
            if !rendered.data.isEmpty {
                if let fullKey {
                    lock.lock()
                    frameCache[sim.id] = (fullKey, rendered.data)
                    lock.unlock()
                }
                return .png(rendered.data, filename: "\(sim.id).png")
            }
        }

        return .error(502, "Bad Gateway", message: "Failed to capture screenshot from simulator '\(sim.id)'")
    }

    // MARK: - Apple iOS Simulator Reference Bridge (macOS only)

    private struct AppleSimInfo: Codable {
        let udid: String
        let name: String
        let state: String
        let runtime: String
    }

    private struct AppleSimsPayload: Codable {
        let supported: Bool
        let booted: [AppleSimInfo]
        let available: [AppleSimInfo]
    }

    private func listAppleIOSSimulators() -> HTTPResponse {
        #if os(macOS)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["simctl", "list", "devices", "available", "-j"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0,
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let devicesByRuntime = root["devices"] as? [String: [[String: Any]]]
            else {
                return .json(AppleSimsPayload(supported: true, booted: [], available: []))
            }
            var booted: [AppleSimInfo] = []
            var available: [AppleSimInfo] = []
            for (runtime, list) in devicesByRuntime where runtime.contains("iOS") {
                let shortRuntime = runtime.components(separatedBy: ".").last ?? runtime
                for dev in list {
                    guard let udid = dev["udid"] as? String,
                          let name = dev["name"] as? String,
                          let state = dev["state"] as? String
                    else { continue }
                    let info = AppleSimInfo(udid: udid, name: name, state: state, runtime: shortRuntime)
                    available.append(info)
                    if state == "Booted" {
                        booted.append(info)
                    }
                }
            }
            return .json(AppleSimsPayload(
                supported: true,
                booted: booted.sorted { $0.name < $1.name },
                available: available.sorted { $0.name < $1.name }
            ))
        } catch {
            return .json(AppleSimsPayload(supported: true, booted: [], available: []))
        }
        #else
        return .json(AppleSimsPayload(supported: false, booted: [], available: []))
        #endif
    }

    private func preferredBootedIOSSimulatorUDID() -> String? {
        #if os(macOS)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["simctl", "list", "devices", "booted", "-j"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0,
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let devicesByRuntime = root["devices"] as? [String: [[String: Any]]]
            else { return nil }
            var firstBooted: String?
            for (_, list) in devicesByRuntime {
                for dev in list {
                    guard let state = dev["state"] as? String, state == "Booted",
                          let udid = dev["udid"] as? String else { continue }
                    let name = (dev["name"] as? String) ?? ""
                    if name.lowercased().contains("piki compare") {
                        return udid
                    }
                    if firstBooted == nil { firstBooted = udid }
                }
            }
            return firstBooted
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    private func captureAppleIOSSimulatorScreenshot(udid: String?) -> HTTPResponse {
        #if os(macOS)
        let target: String
        if let udid, !udid.isEmpty {
            target = udid
        } else {
            target = preferredBootedIOSSimulatorUDID() ?? "booted"
        }
        // Validate UDID/target to prevent flag injection
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        guard target.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return .error(400, "Bad Request", message: "Invalid iOS Simulator target '\(target)'")
        }

        let tmpPath = (NSTemporaryDirectory() as NSString)
            .appendingPathComponent("piki-ios-ref-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        proc.arguments = ["simctl", "io", target, "screenshot", "--type=png", tmpPath]
        let errPipe = Pipe()
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = errPipe
        do {
            try proc.run()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0,
                  let pngData = try? Data(contentsOf: URL(fileURLWithPath: tmpPath)),
                  !pngData.isEmpty
            else {
                let errMsg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? "No booted iOS Simulator found."
                return .error(409, "Conflict", message: errMsg.isEmpty ? "No booted iOS Simulator found. Boot a simulator in Xcode first." : errMsg)
            }
            return .png(pngData, filename: "ios-simulator-ref.png")
        } catch {
            return .error(500, "Internal Server Error", message: error.localizedDescription)
        }
        #else
        return .error(501, "Not Implemented", message: "Capturing from Apple iOS Simulator requires macOS with Xcode installed.")
        #endif
    }

    private struct AppleSimTapRequest: Codable {
        let x: Double
        let y: Double
        let udid: String?
    }

    private struct AppleSimTapResult: Codable {
        let ok: Bool
        let x: Double
        let y: Double
        let udid: String
    }

    private static func resolveAXeExecutablePath() -> String? {
        #if os(macOS)
        let candidates = [
            "/opt/homebrew/bin/axe",
            "/usr/local/bin/axe",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for dir in envPath.split(separator: ":") {
                let candidate = "\(dir)/axe"
                if FileManager.default.isExecutableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        #endif
        return nil
    }

    private func tapAppleIOSSimulator(body: Data) -> HTTPResponse {
        #if os(macOS)
        guard let req = try? JSONDecoder().decode(AppleSimTapRequest.self, from: body) else {
            return .error(400, "Bad Request", message: "Invalid JSON payload. Expected {\"x\": number, \"y\": number}.")
        }
        guard req.x.isFinite, req.y.isFinite, req.x >= 0, req.y >= 0, req.x <= 4000, req.y <= 4000 else {
            return .error(400, "Bad Request", message: "Tap coordinates out of range.")
        }
        guard let axePath = Self.resolveAXeExecutablePath() else {
            return .error(501, "Not Implemented", message: "AXe CLI not found. Install it with: brew install cameroncooke/axe/axe")
        }
        guard let target = (req.udid?.isEmpty == false ? req.udid : preferredBootedIOSSimulatorUDID()) else {
            return .error(409, "Conflict", message: "No booted iOS Simulator found.")
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        guard target.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return .error(400, "Bad Request", message: "Invalid iOS Simulator target '\(target)'")
        }

        let rx = (req.x * 10).rounded() / 10
        let ry = (req.y * 10).rounded() / 10
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: axePath)
        proc.arguments = ["tap", "-x", String(format: "%.1f", rx), "-y", String(format: "%.1f", ry), "--udid", target]
        let errPipe = Pipe()
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = errPipe
        do {
            try proc.run()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else {
                let errMsg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "axe tap failed"
                return .error(502, "Bad Gateway", message: errMsg.isEmpty ? "axe tap failed" : errMsg)
            }
            return .json(AppleSimTapResult(ok: true, x: rx, y: ry, udid: target))
        } catch {
            return .error(500, "Internal Server Error", message: error.localizedDescription)
        }
        #else
        return .error(501, "Not Implemented", message: "Tapping Apple iOS Simulator requires macOS.")
        #endif
    }

    // MARK: - Low-Level HTTP I/O

    private static func readHTTPRequest(fd: Int32) -> HTTPRequest? {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 8192)
        let headerDelimiter = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n
        let maxHeaderBytes = 64 * 1024
        let maxTotalBytes = 8 * 1024 * 1024

        var headerEndRange: Range<Data.Index>?
        while headerEndRange == nil && buffer.count < maxHeaderBytes {
            #if canImport(Darwin)
            let n = Darwin.read(fd, &chunk, chunk.count)
            #else
            let n = Glibc.read(fd, &chunk, chunk.count)
            #endif
            if n < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if n == 0 { break }
            buffer.append(contentsOf: chunk[0..<n])
            headerEndRange = buffer.range(of: headerDelimiter)
        }

        guard let delimiterRange = headerEndRange else { return nil }
        let headerData = buffer[..<delimiterRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else { return nil }

        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])

        let path: String
        var query: [String: String] = [:]
        if let qIdx = rawTarget.firstIndex(of: "?") {
            path = String(rawTarget[..<qIdx])
            let queryStr = String(rawTarget[rawTarget.index(after: qIdx)...])
            for pair in queryStr.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1)
                let k = String(kv[0]).removingPercentEncoding ?? String(kv[0])
                let v = kv.count > 1 ? (String(kv[1]).removingPercentEncoding ?? String(kv[1])) : ""
                query[k] = v
            }
        } else {
            path = rawTarget
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = val
        }

        let contentLength = min(Int(headers["content-length"] ?? "0") ?? 0, maxTotalBytes)
        var body = Data(buffer[delimiterRange.upperBound...])
        while body.count < contentLength {
            let remaining = contentLength - body.count
            let toRead = min(remaining, chunk.count)
            #if canImport(Darwin)
            let n = Darwin.read(fd, &chunk, toRead)
            #else
            let n = Glibc.read(fd, &chunk, toRead)
            #endif
            if n < 0 {
                if errno == EINTR { continue }
                break
            }
            if n == 0 { break }
            body.append(contentsOf: chunk[0..<n])
        }
        if body.count > contentLength && contentLength > 0 {
            body = Data(body.prefix(contentLength))
        }

        return HTTPRequest(method: method, path: path, query: query, headers: headers, body: body)
    }

    private static func isLoopbackHost(_ rawHost: String?) -> Bool {
        guard let raw = rawHost?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else {
            return false
        }
        if raw.hasPrefix("[") {
            guard let closeIdx = raw.firstIndex(of: "]") else { return false }
            let bracketed = String(raw[...closeIdx])
            let rest = raw[raw.index(after: closeIdx)...]
            guard bracketed == "[::1]" else { return false }
            if rest.isEmpty { return true }
            guard rest.first == ":", let port = UInt16(rest.dropFirst()), port > 0 else { return false }
            return true
        }
        let parts = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return false }
        let host = parts[0]
        guard host == "127.0.0.1" || host == "localhost" else { return false }
        if parts.count == 2 {
            guard let port = UInt16(parts[1]), port > 0 else { return false }
        }
        return true
    }

    private static func isLoopbackOrigin(_ rawOrigin: String) -> Bool {
        let trimmed = rawOrigin.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.hasPrefix("http://") else { return false }
        let hostPart = String(trimmed.dropFirst("http://".count))
        guard !hostPart.contains("/"), !hostPart.contains("?"), !hostPart.contains("@") else {
            return false
        }
        return isLoopbackHost(hostPart)
    }

    private static func writeHTTPResponse(fd: Int32, response: HTTPResponse) {
        var headerLines = [
            "HTTP/1.1 \(response.status) \(response.statusText)",
            "Content-Type: \(response.contentType)",
            "Content-Length: \(response.body.count)",
            "X-Content-Type-Options: nosniff",
            "X-Frame-Options: DENY",
            "Content-Security-Policy: frame-ancestors 'none'",
            "Referrer-Policy: no-referrer",
            "Connection: close",
        ]
        for (k, v) in response.extraHeaders {
            headerLines.append("\(k): \(v)")
        }
        let headerBlock = headerLines.joined(separator: "\r\n") + "\r\n\r\n"
        var wire = Data(headerBlock.utf8)
        wire.append(response.body)
        writeAll(fd: fd, data: wire)
    }

    private static func writeAll(fd: Int32, data: Data) {
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var sent = 0
            while sent < rawBuf.count {
                #if canImport(Darwin)
                let n = Darwin.send(fd, base.advanced(by: sent), rawBuf.count - sent, 0)
                #else
                let n = Glibc.send(fd, base.advanced(by: sent), rawBuf.count - sent, Int32(MSG_NOSIGNAL))
                #endif
                if n <= 0 {
                    if errno == EINTR { continue }
                    return
                }
                sent += n
            }
        }
    }

    private static func closeFD(_ fd: Int32) {
        #if canImport(Darwin)
        Darwin.close(fd)
        #else
        Glibc.close(fd)
        #endif
    }
}
