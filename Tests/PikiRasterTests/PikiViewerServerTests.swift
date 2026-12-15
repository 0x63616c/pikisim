import Foundation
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
    }

    private struct FetchedResponse {
        let statusCode: Int
        let contentType: String
        let body: String
    }

    private func fetch(url: String) throws -> FetchedResponse {
        let sem = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable {
            var data: Data?
            var response: HTTPURLResponse?
            var error: Error?
        }
        let box = Box()
        URLSession.shared.dataTask(with: URL(string: url)!) { data, response, error in
            box.data = data
            box.response = response as? HTTPURLResponse
            box.error = error
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 5)
        if let error = box.error { throw error }
        let statusCode = box.response?.statusCode ?? 0
        let contentType = box.response?.value(forHTTPHeaderField: "Content-Type") ?? ""
        let body = String(data: box.data ?? Data(), encoding: .utf8) ?? ""
        return FetchedResponse(statusCode: statusCode, contentType: contentType, body: body)
    }
}
