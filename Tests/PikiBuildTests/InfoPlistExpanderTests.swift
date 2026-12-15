import Foundation
import Testing
@testable import PikiBuild

@Suite("InfoPlistExpander")
struct InfoPlistExpanderTests {
    @Test("Preprocesses #if blocks and expands build settings")
    func preprocessesAndExpands() throws {
        let tmpDir = NSTemporaryDirectory() + "piki-plist-test-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tmpDir) }

        let rawPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>AppAPIBaseURL</key>
            <string>$(APP_API_BASE_URL)</string>
            <key>AppStoreID</key>
            <string>$(APP_STORE_ID)</string>
        #if APP_ACCESS_TOKEN
            <key>AppAccessClientID</key>
            <string>secret</string>
        #endif
        #if APP_LOCAL_API
            <key>NSLocalNetworkUsageDescription</key>
            <string>Local dev</string>
        #endif
        </dict>
        </plist>
        """
        let plistPath = (tmpDir as NSString).appendingPathComponent("Info.plist")
        try rawPlist.write(toFile: plistPath, atomically: true, encoding: .utf8)

        let data = try InfoPlistExpander.expand(
            targetName: "Kanso",
            projectDir: tmpDir,
            buildSettings: [
                "INFOPLIST_FILE": "Info.plist",
                "INFOPLIST_PREPROCESS": "YES",
                "INFOPLIST_PREPROCESSOR_DEFINITIONS": "APP_LOCAL_API=1",
                "INFOPLIST_KEY_CFBundleDisplayName": "Kanso Dev",
                "MARKETING_VERSION": "0.1.0",
                "CURRENT_PROJECT_VERSION": "1",
                "PRODUCT_BUNDLE_IDENTIFIER": "dev.piki.kanso.dev",
                "APP_API_BASE_URL": "http://localhost:8080",
            ]
        )

        let parsed = try #require(
            try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
        )
        #expect(parsed["AppAPIBaseURL"] as? String == "http://localhost:8080")
        #expect(parsed["AppStoreID"] as? String == "")
        #expect(parsed["AppAccessClientID"] == nil)
        #expect(parsed["NSLocalNetworkUsageDescription"] as? String == "Local dev")
        #expect(parsed["CFBundleDisplayName"] as? String == "Kanso Dev")
        #expect(parsed["CFBundleShortVersionString"] as? String == "0.1.0")
        #expect(parsed["CFBundleVersion"] as? String == "1")
        #expect(parsed["CFBundleIdentifier"] as? String == "dev.piki.kanso.dev")
    }
}
