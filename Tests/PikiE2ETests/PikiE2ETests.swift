import Foundation
import PikiBuild
import PikiProtocol
import XCTest

final class PikiE2ETests: XCTestCase {
    private func locateRepoRoot() -> String {
        var dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        for _ in 0..<8 {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent("Package.swift").path) {
                return dir.path
            }
            dir = dir.deletingLastPathComponent()
        }
        return FileManager.default.currentDirectoryPath
    }

    private func locatePikiBinary(repoRoot: String) throws -> String {
        if let envBin = ProcessInfo.processInfo.environment["PIKI_BIN"],
           FileManager.default.isExecutableFile(atPath: envBin)
        {
            return envBin
        }
        // Check right beside the running test binary first (works with custom --build-path on Linux & macOS)
        if let argv0 = ProcessInfo.processInfo.arguments.first {
            let testDir = (argv0 as NSString).deletingLastPathComponent
            let siblingBin = (testDir as NSString).appendingPathComponent("piki")
            if FileManager.default.isExecutableFile(atPath: siblingBin) {
                return siblingBin
            }
        }
        let candidates = [
            "\(repoRoot)/.build/debug/piki",
            "\(repoRoot)/.build/arm64-apple-macosx/debug/piki",
            "\(repoRoot)/.build/x86_64-unknown-linux-gnu/debug/piki",
            "\(repoRoot)/.build/aarch64-unknown-linux-gnu/debug/piki",
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        let build = try BuildProcessRunner.run(
            executable: "swift",
            arguments: ["build", "--product", "piki"],
            currentDirectory: repoRoot
        )
        XCTAssertEqual(build.exitCode, 0, "Failed to build piki CLI: \(build.stderr)")
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        throw NSError(domain: "PikiE2ETests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not find built piki binary"])
    }

    func testCounterAndTodoAppEndToEndCLIWorkflow() throws {
        let repoRoot = locateRepoRoot()
        let pikiBin = try locatePikiBinary(repoRoot: repoRoot)

        let tmpHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("piki-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpHome, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpHome) }

        // Reuse the shared SDK cache dir if available so E2E runs in ~2 seconds!
        let defaultCache = (NSHomeDirectory() as NSString).appendingPathComponent(".piki/cache")
        let tmpCache = tmpHome.appendingPathComponent("cache").path
        if FileManager.default.fileExists(atPath: defaultCache) {
            try? FileManager.default.createSymbolicLink(atPath: tmpCache, withDestinationPath: defaultCache)
        }

        let env: [String: String] = [
            "PIKI_HOME": tmpHome.path,
            "PIKI_ROOT": repoRoot,
        ]

        func runPiki(_ args: [String]) throws -> ProcessRunResult {
            try BuildProcessRunner.run(
                executable: pikiBin,
                arguments: args,
                currentDirectory: repoRoot,
                environment: env
            )
        }

        // 1. Launch CounterApp in background
        let openCounter = try runPiki(["open", "Examples/CounterApp", "--background", "--headless", "--id", "e2e-counter"])
        XCTAssertEqual(openCounter.exitCode, 0, "open CounterApp failed:\n\(openCounter.stderr)")
        defer { _ = try? runPiki(["close", "--all"]) }

        let desc0 = try runPiki(["describe", "--sim", "e2e-counter"])
        XCTAssertEqual(desc0.exitCode, 0, desc0.stderr)
        XCTAssertTrue(desc0.stdout.contains("Tapped 0 times"), desc0.stdout)

        let tap1 = try runPiki(["tap", "increment-btn", "--sim", "e2e-counter"])
        XCTAssertEqual(tap1.exitCode, 0, tap1.stderr)
        let tap2 = try runPiki(["tap", "increment-btn", "--sim", "e2e-counter"])
        XCTAssertEqual(tap2.exitCode, 0, tap2.stderr)

        let desc2 = try runPiki(["describe", "--sim", "e2e-counter"])
        XCTAssertTrue(desc2.stdout.contains("Tapped 2 times"), desc2.stdout)

        // Toggle dark appearance & capture PNG screenshot
        let darkRes = try runPiki(["device", "dark", "--sim", "e2e-counter"])
        XCTAssertEqual(darkRes.exitCode, 0, darkRes.stderr)

        let pngPath = tmpHome.appendingPathComponent("counter-dark.png").path
        let shotRes = try runPiki(["screenshot", pngPath, "--sim", "e2e-counter"])
        XCTAssertEqual(shotRes.exitCode, 0, shotRes.stderr)
        let pngData = try Data(contentsOf: URL(fileURLWithPath: pngPath))
        XCTAssertGreaterThan(pngData.count, 5_000)
        XCTAssertEqual(Array(pngData.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

        // 2. Launch a second sim in parallel (TodoApp) to test multi-sim isolation
        let openTodo = try runPiki(["open", "Examples/TodoApp", "--background", "--headless", "--id", "e2e-todo"])
        XCTAssertEqual(openTodo.exitCode, 0, "open TodoApp failed:\n\(openTodo.stderr)")

        let listRes = try runPiki(["list"])
        XCTAssertTrue(listRes.stdout.contains("e2e-counter"), listRes.stdout)
        XCTAssertTrue(listRes.stdout.contains("e2e-todo"), listRes.stdout)

        let typeRes = try runPiki(["type", "--ref", "new-task-field", "Parallel sim works", "--sim", "e2e-todo"])
        XCTAssertEqual(typeRes.exitCode, 0, typeRes.stderr)
        let addRes = try runPiki(["tap", "add-task-btn", "--sim", "e2e-todo"])
        XCTAssertEqual(addRes.exitCode, 0, addRes.stderr)

        let todoDesc = try runPiki(["describe", "--sim", "e2e-todo"])
        XCTAssertTrue(todoDesc.stdout.contains("Parallel sim works"), todoDesc.stdout)

        // 3. Close all and verify zero leaked sims
        let closeAll = try runPiki(["close", "--all"])
        XCTAssertEqual(closeAll.exitCode, 0, closeAll.stderr)

        let listAfter = try runPiki(["list"])
        XCTAssertTrue(listAfter.stdout.contains("No running"), listAfter.stdout)
    }
}
