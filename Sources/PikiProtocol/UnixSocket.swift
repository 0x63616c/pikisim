import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum UnixSocketError: Error, LocalizedError, Sendable {
    case socketCreationFailed(Int32)
    case pathTooLong(String)
    case bindFailed(String, Int32)
    case listenFailed(Int32)
    case connectFailed(String, Int32)
    case ioFailed(String)

    public var errorDescription: String? {
        switch self {
        case .socketCreationFailed(let e): return "socket() failed with errno \(e)"
        case .pathTooLong(let p): return "Unix socket path too long: \(p)"
        case .bindFailed(let p, let e): return "bind(\(p)) failed with errno \(e)"
        case .listenFailed(let e): return "listen() failed with errno \(e)"
        case .connectFailed(let p, let e): return "connect(\(p)) failed with errno \(e)"
        case .ioFailed(let m): return "Socket I/O failed: \(m)"
        }
    }
}

private func makeSockAddrUn(path: String) throws -> sockaddr_un {
    var addr = sockaddr_un()
    #if canImport(Darwin)
    addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    addr.sun_family = sa_family_t(AF_UNIX)
    #else
    addr.sun_family = sa_family_t(AF_UNIX)
    #endif

    let utf8 = Array(path.utf8)
    let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
    guard utf8.count < maxLen else {
        throw UnixSocketError.pathTooLong(path)
    }

    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
        for (i, byte) in utf8.enumerated() {
            raw[i] = byte
        }
        raw[utf8.count] = 0
    }
    return addr
}

private func writeAll(fd: Int32, data: Data) throws {
    try data.withUnsafeBytes { rawBuf in
        guard let base = rawBuf.baseAddress else { return }
        var total = 0
        while total < rawBuf.count {
            #if canImport(Darwin)
            let written = Darwin.write(fd, base.advanced(by: total), rawBuf.count - total)
            #else
            let written = Glibc.write(fd, base.advanced(by: total), rawBuf.count - total)
            #endif
            if written <= 0 {
                if errno == EINTR { continue }
                throw UnixSocketError.ioFailed("write failed with errno \(errno)")
            }
            total += written
        }
    }
}

private func readLine(fd: Int32, maxBytes: Int = 32 * 1024 * 1024) throws -> Data {
    var result = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while result.count < maxBytes {
        #if canImport(Darwin)
        let n = Darwin.read(fd, &buffer, buffer.count)
        #else
        let n = Glibc.read(fd, &buffer, buffer.count)
        #endif
        if n < 0 {
            if errno == EINTR { continue }
            throw UnixSocketError.ioFailed("read failed with errno \(errno)")
        }
        if n == 0 {
            break
        }
        if let newlineIdx = buffer[0..<n].firstIndex(of: 0x0A) {
            result.append(contentsOf: buffer[0..<newlineIdx])
            return result
        }
        result.append(contentsOf: buffer[0..<n])
    }
    return result
}

public final class UnixSocketClient: Sendable {
    public let socketPath: String

    public init(socketPath: String) {
        self.socketPath = socketPath
    }

    public func send(_ request: ControlRequest) throws -> ControlResponse {
        #if canImport(Darwin)
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        #else
        let fd = Glibc.socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard fd >= 0 else {
            throw UnixSocketError.socketCreationFailed(errno)
        }
        defer {
            #if canImport(Darwin)
            Darwin.close(fd)
            #else
            Glibc.close(fd)
            #endif
        }

        var addr = try makeSockAddrUn(path: socketPath)
        let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
        let connected = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                #if canImport(Darwin)
                Darwin.connect(fd, sa, addrLen)
                #else
                Glibc.connect(fd, sa, addrLen)
                #endif
            }
        }
        guard connected == 0 else {
            throw UnixSocketError.connectFailed(socketPath, errno)
        }

        let encoder = JSONEncoder()
        var payload = try encoder.encode(request)
        payload.append(0x0A)
        try writeAll(fd: fd, data: payload)

        let replyData = try readLine(fd: fd)
        guard !replyData.isEmpty else {
            throw UnixSocketError.ioFailed("Empty reply from simulator")
        }
        return try JSONDecoder().decode(ControlResponse.self, from: replyData)
    }
}

public final class UnixSocketServer: @unchecked Sendable {
    public let socketPath: String
    private var listenFD: Int32 = -1
    private var running = false
    private let lock = NSLock()
    private let handler: @Sendable (ControlRequest) -> ControlResponse

    public init(socketPath: String, handler: @escaping @Sendable (ControlRequest) -> ControlResponse) {
        self.socketPath = socketPath
        self.handler = handler
    }

    public func start() throws {
        let dir = (socketPath as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(
            atPath: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        unlink(socketPath)

        #if canImport(Darwin)
        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        #else
        let fd = Glibc.socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard fd >= 0 else {
            throw UnixSocketError.socketCreationFailed(errno)
        }

        var addr = try makeSockAddrUn(path: socketPath)
        let addrLen = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                #if canImport(Darwin)
                Darwin.bind(fd, sa, addrLen)
                #else
                Glibc.bind(fd, sa, addrLen)
                #endif
            }
        }
        guard bound == 0 else {
            let err = errno
            #if canImport(Darwin)
            Darwin.close(fd)
            #else
            Glibc.close(fd)
            #endif
            throw UnixSocketError.bindFailed(socketPath, err)
        }
        _ = chmod(socketPath, 0o600)

        #if canImport(Darwin)
        let listened = Darwin.listen(fd, 64)
        #else
        let listened = Glibc.listen(fd, 64)
        #endif
        guard listened == 0 else {
            let err = errno
            #if canImport(Darwin)
            Darwin.close(fd)
            #else
            Glibc.close(fd)
            #endif
            throw UnixSocketError.listenFailed(err)
        }

        lock.lock()
        listenFD = fd
        running = true
        lock.unlock()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.acceptLoop(listenFD: fd)
        }
    }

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

            let handle = handler
            DispatchQueue.global(qos: .userInitiated).async {
                defer {
                    #if canImport(Darwin)
                    Darwin.close(clientFD)
                    #else
                    Glibc.close(clientFD)
                    #endif
                }
                do {
                    let line = try readLine(fd: clientFD)
                    guard !line.isEmpty else { return }
                    let request = try JSONDecoder().decode(ControlRequest.self, from: line)
                    let response = handle(request)
                    var out = try JSONEncoder().encode(response)
                    out.append(0x0A)
                    try writeAll(fd: clientFD, data: out)
                } catch {
                    let response = ControlResponse.failure("RPC decode/IO error: \(error.localizedDescription)")
                    if var out = try? JSONEncoder().encode(response) {
                        out.append(0x0A)
                        try? writeAll(fd: clientFD, data: out)
                    }
                }
            }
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
            Darwin.close(fd)
            #else
            Glibc.close(fd)
            #endif
        }
        unlink(socketPath)
    }

    deinit {
        stop()
    }
}
