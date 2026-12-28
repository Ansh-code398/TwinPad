import XCTest
@testable import TwinPadCore

final class LoginItemManagerTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TwinPadLoginItemTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testMakeLaunchAgentPlistSchemaAndXML() throws {
        let data = try LoginItemManager.makeLaunchAgentPlistData(
            executablePath: "/Applications/TwinPad.app/Contents/MacOS/TwinPad",
            logsDirectoryPath: "/Users/test/Library/Logs/TwinPad"
        )
        let xml = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(xml.hasPrefix("<?xml"))

        var format = PropertyListSerialization.PropertyListFormat.xml
        let raw = try PropertyListSerialization.propertyList(from: data, options: [], format: &format)
        let dict = try XCTUnwrap(raw as? [String: Any])

        XCTAssertEqual(dict["Label"] as? String, "com.local.twinpad")
        XCTAssertEqual(
            dict["ProgramArguments"] as? [String],
            ["/Applications/TwinPad.app/Contents/MacOS/TwinPad", "--background"]
        )
        XCTAssertEqual(dict["RunAtLoad"] as? Bool, true)
        XCTAssertEqual(dict["KeepAlive"] as? Bool, false)
        XCTAssertEqual(dict["LimitLoadToSessionType"] as? String, "Aqua")
        XCTAssertEqual(dict["ProcessType"] as? String, "Interactive")
        XCTAssertEqual(dict["AssociatedBundleIdentifiers"] as? [String], ["com.local.twinpad"])
        XCTAssertEqual(dict["StandardOutPath"] as? String, "/Users/test/Library/Logs/TwinPad/twinpad.out.log")
        XCTAssertEqual(dict["StandardErrorPath"] as? String, "/Users/test/Library/Logs/TwinPad/twinpad.err.log")
    }

    func testWriteStatusAndRemoveAgainstTempPlist() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let plistURL = dir.appendingPathComponent("LaunchAgents/com.local.twinpad.plist")
        let logsURL = dir.appendingPathComponent("Logs/TwinPad")
        let manager = LoginItemManager(plistURL: plistURL, logsDirectoryURL: logsURL)

        XCTAssertEqual(manager.currentStatus(checkSMAppService: false), .disabled)

        let enabledStatus = manager.enable(
            preferredExecutablePath: "/Applications/TwinPad.app/Contents/MacOS/TwinPad",
            runLaunchctl: false
        )
        XCTAssertEqual(enabledStatus, .enabledViaLaunchAgent)
        XCTAssertTrue(enabledStatus.isEnabled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: plistURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: logsURL.path))
        XCTAssertEqual(manager.currentStatus(checkSMAppService: false), .enabledViaLaunchAgent)

        let disabledStatus = manager.disable(runLaunchctl: false)
        XCTAssertEqual(disabledStatus, .disabled)
        XCTAssertFalse(disabledStatus.isEnabled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: plistURL.path))
    }

    func testControllerProfileBackwardCompatibleDefaults() throws {
        // Legacy JSON missing launchAtLogin and keepRunningInBackground
        let legacyJSON = """
        {
          "buttonMap": { "0": 0, "1": 1 },
          "stickSettings": {
            "deadzone": 0.15,
            "invertLX": false,
            "invertLY": false,
            "invertRX": false,
            "invertRY": false,
            "mirrorDpadToLeftStick": false,
            "useAnalogTriggersIfActive": true
          },
          "swapPlayers": false,
          "player1Keys": { "0": { "keyCode": 3, "label": "F" } },
          "player2Keys": { "0": { "keyCode": 38, "label": "J" } },
          "stickToDpadKeysP1": true,
          "stickToDpadKeysP2": true,
          "webSocketPort": 47200
        }
        """

        let decoded = try JSONDecoder().decode(ControllerProfile.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(decoded.launchAtLogin)
        XCTAssertTrue(decoded.keepRunningInBackground)

        // Explicit false round-trip
        var updated = decoded
        updated.launchAtLogin = false
        updated.keepRunningInBackground = false
        let encoded = try JSONEncoder().encode(updated)
        let roundTripped = try JSONDecoder().decode(ControllerProfile.self, from: encoded)
        XCTAssertFalse(roundTripped.launchAtLogin)
        XCTAssertFalse(roundTripped.keepRunningInBackground)
    }
}
