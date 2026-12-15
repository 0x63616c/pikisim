import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import PikiProtocol
import PikiViewer
import XCTest

final class PikiViewerServerTests: XCTestCase {
    func testViewerServerServesWebAssetsAndSimsAPI() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("piki-viewer-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let registry = SimRegistry(rootDir: tmpDir.path)
        let server = PikiViewerServer(port: 0, registry: registry, focusedSimId: "sim-test-1")
        try server.start()
        defer { server.stop() }

        let baseURL = server.urlString
        XCTAssertTrue(baseURL.hasPrefix("http://127.0.0.1:"))

        // Verify GET / serves index.html with linked assets and focused sim injection
        let indexResp = try fetch(url: "\(baseURL)/")
        XCTAssertEqual(indexResp.statusCode, 200)
        XCTAssertTrue(indexResp.contentType.contains("text/html"))
        XCTAssertTrue(indexResp.body.contains("Piki"))
        XCTAssertTrue(indexResp.body.contains(#"href="/styles.css""#))
        XCTAssertTrue(indexResp.body.contains(#"src="/renderer.js""#))
        XCTAssertTrue(indexResp.body.contains(#"src="/app.js""#))
        XCTAssertTrue(indexResp.body.contains(#"window.__PIKI_INITIAL_FOCUSED_SIM__ = "sim-test-1";"#))
        XCTAssertTrue(indexResp.body.contains(#"data-tab="tree""#))
        XCTAssertTrue(indexResp.body.contains(#"data-tab="device""#))
        XCTAssertTrue(indexResp.body.contains(#"data-tab="logs""#))
        XCTAssertTrue(indexResp.body.contains(#"data-tab="network""#))

        // Verify GET /styles.css
        let cssResp = try fetch(url: "\(baseURL)/styles.css")
        XCTAssertEqual(cssResp.statusCode, 200)
        XCTAssertTrue(cssResp.contentType.contains("text/css"))
        XCTAssertTrue(cssResp.body.contains("color-scheme: dark"))
        XCTAssertTrue(cssResp.body.contains(".device-meta-bar"))
        XCTAssertTrue(cssResp.body.contains(".net-table"))

        // Verify GET /renderer.js
        let rendererResp = try fetch(url: "\(baseURL)/renderer.js")
        XCTAssertEqual(rendererResp.statusCode, 200)
        XCTAssertTrue(rendererResp.contentType.contains("application/javascript"))
        XCTAssertTrue(rendererResp.body.contains("window.PikiRenderer"))
        XCTAssertTrue(rendererResp.body.contains("triggerRipple"))

        // Verify GET /app.js
        let appResp = try fetch(url: "\(baseURL)/app.js")
        XCTAssertEqual(appResp.statusCode, 200)
        XCTAssertTrue(appResp.contentType.contains("application/javascript"))
        XCTAssertTrue(appResp.body.contains("window.__PIKI_INITIAL_FOCUSED_SIM__"))
        XCTAssertTrue(appResp.body.contains("<canvas"))
        XCTAssertTrue(appResp.body.contains("renderNetworkTab"))

        // Verify GET /api/sims returns valid JSON
        let simsResp = try fetch(url: "\(baseURL)/api/sims")
        XCTAssertEqual(simsResp.statusCode, 200)
        XCTAssertTrue(simsResp.contentType.contains("application/json"))
        XCTAssertTrue(simsResp.body.contains(#""sims""#))
        XCTAssertTrue(simsResp.body.contains(#""sim-test-1""#))

        // Verify security headers and absence of wildcard CORS
        XCTAssertNil(simsResp.headers["access-control-allow-origin"])
        XCTAssertEqual(simsResp.headers["x-frame-options"], "DENY")
        XCTAssertEqual(simsResp.headers["x-content-type-options"], "nosniff")
    }

    func testViewerServerBlocksDNSRebindingAndCrossOriginCSRF() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("piki-viewer-sec-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let registry = SimRegistry(rootDir: tmpDir.path)
        let server = PikiViewerServer(port: 0, registry: registry, focusedSimId: "sim-sec-1")
        try server.start()
        defer { server.stop() }

        let baseURL = server.urlString
        let port = UInt16(URL(string: baseURL)!.port!)

        // 1. DNS rebinding: raw HTTP/1.1 request with non-loopback Host header must be rejected with 403
        let rawRebind = try sendRawHTTP(
            port: port,
            rawRequest: "GET /api/sims HTTP/1.1\r\nHost: evil.example.com:\(port)\r\nConnection: close\r\n\r\n"
        )
        XCTAssertTrue(rawRebind.hasPrefix("HTTP/1.1 403 "), "Expected 403 Forbidden, got: \(rawRebind)")

        // 2. Cross-origin POST: external Origin header must be rejected with 403
        let crossOriginResp = try fetch(
            url: "\(baseURL)/api/sim/sim-sec-1/action",
            method: "POST",
            headers: [
                "Origin": "https://evil.example.com",
                "Content-Type": "application/json",
            ],
            body: Data(#"{"describe":{}}"#.utf8)
        )
        XCTAssertEqual(crossOriginResp.statusCode, 403)

        // 3. Sandboxed iframe Origin: null must be rejected with 403
        let nullOriginResp = try fetch(
            url: "\(baseURL)/api/sim/sim-sec-1/action",
            method: "POST",
            headers: [
                "Origin": "null",
                "Content-Type": "application/json",
            ],
            body: Data(#"{"describe":{}}"#.utf8)
        )
        XCTAssertEqual(nullOriginResp.statusCode, 403)

        // 4. Drive-by no-cors POST with text/plain must be rejected with 415
        let plainPostResp = try fetch(
            url: "\(baseURL)/api/sim/sim-sec-1/action",
            method: "POST",
            headers: ["Content-Type": "text/plain"],
            body: Data(#"{"describe":{}}"#.utf8)
        )
        XCTAssertEqual(plainPostResp.statusCode, 415)

        // 5. Same-origin loopback POST with application/json passes security checks (404 sim not found)
        let validLoopbackResp = try fetch(
            url: "\(baseURL)/api/sim/sim-sec-1/action",
            method: "POST",
            headers: [
                "Origin": baseURL,
                "Content-Type": "application/json",
            ],
            body: Data(#"{"describe":{}}"#.utf8)
        )
        XCTAssertEqual(validLoopbackResp.statusCode, 404)
    }

    private struct FetchedResponse {
        let statusCode: Int
        let contentType: String
        let headers: [String: String]
        let body: String
    }

    private func sendRawHTTP(port: UInt16, rawRequest: String) throws -> String {
        #if canImport(Darwin)
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        #else
        let fd = Glibc.socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        XCTAssertGreaterThanOrEqual(fd, 0)
        defer {
            #if canImport(Darwin)
            Darwin.close(fd)
            #else
            Glibc.close(fd)
            #endif
        }
        var addr = sockaddr_in()
        #if canImport(Darwin)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: UInt32(INADDR_LOOPBACK).bigEndian)
        let rc = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                #if canImport(Darwin)
                Darwin.connect(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                #else
                Glibc.connect(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                #endif
            }
        }
        XCTAssertEqual(rc, 0)
        let reqBytes = Array(rawRequest.utf8)
        _ = reqBytes.withUnsafeBytes { buf in
            #if canImport(Darwin)
            Darwin.write(fd, buf.baseAddress!, buf.count)
            #else
            Glibc.write(fd, buf.baseAddress!, buf.count)
            #endif
        }
        var out = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            #if canImport(Darwin)
            let n = Darwin.read(fd, &chunk, chunk.count)
            #else
            let n = Glibc.read(fd, &chunk, chunk.count)
            #endif
            if n <= 0 { break }
            out.append(contentsOf: chunk[0..<n])
        }
        return String(data: out, encoding: .utf8) ?? ""
    }

    private func fetch(
        url: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil
    ) throws -> FetchedResponse {
        let sem = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable {
            var data: Data?
            var response: HTTPURLResponse?
            var error: Error?
        }
        let box = Box()
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = method
        req.httpBody = body
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        URLSession.shared.dataTask(with: req) { data, response, error in
            box.data = data
            box.response = response as? HTTPURLResponse
            box.error = error
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 5)
        if let error = box.error { throw error }
        let statusCode = box.response?.statusCode ?? 0
        let contentType = box.response?.value(forHTTPHeaderField: "Content-Type") ?? ""
        var lowerHeaders: [String: String] = [:]
        for (k, v) in box.response?.allHeaderFields ?? [:] {
            lowerHeaders[String(describing: k).lowercased()] = String(describing: v)
        }
        let respBody = String(data: box.data ?? Data(), encoding: .utf8) ?? ""
        return FetchedResponse(statusCode: statusCode, contentType: contentType, headers: lowerHeaders, body: respBody)
    }
}
