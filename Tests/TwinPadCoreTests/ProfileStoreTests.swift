import XCTest
@testable import TwinPadCore

final class ProfileStoreTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TwinPadProfileStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testMissingFileReturnsDefaults() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ProfileStore(baseURL: dir)
        let result = store.load()
        XCTAssertEqual(result.profile, DefaultProfiles.standard())
        XCTAssertFalse(result.recoveredFromCorruption)
        XCTAssertNil(result.warning)
    }

    func testSaveAndReloadRoundTrip() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ProfileStore(baseURL: dir)
        var custom = DefaultProfiles.standard()
        custom.swapPlayers = true
        custom.stickSettings.deadzone = 0.25
        custom.stickSettings.invertLY = true
        custom.stickToDpadKeysP2 = false
        custom.webSocketPort = 47210
        custom.buttonMap = [0: .b, 1: .a, 3: .y, 4: .x]
        custom.player1Keys[.a] = KeyBinding(keyCode: 49, label: "Space")

        try store.save(custom)
        let reloaded = store.load()
        XCTAssertFalse(reloaded.recoveredFromCorruption)
        XCTAssertEqual(reloaded.profile, custom)
    }

    func testCorruptFileRecoveryCreatesBackup() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ProfileStore(baseURL: dir)
        try Data("{ invalid json !!!".utf8).write(to: store.fileURL)

        let result = store.load()
        XCTAssertTrue(result.recoveredFromCorruption)
        XCTAssertNotNil(result.warning)
        XCTAssertEqual(result.profile, DefaultProfiles.standard())

        let contents = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(contents.contains(where: { $0.hasPrefix("profiles.corrupt-") }))
    }

    func testSanitizesOutOfBoundsDeadzoneAndZeroPort() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ProfileStore(baseURL: dir)
        var profile = DefaultProfiles.standard()
        profile.stickSettings.deadzone = 1.8
        profile.webSocketPort = 0

        try store.save(profile)
        let loaded = store.load().profile
        XCTAssertEqual(loaded.stickSettings.deadzone, 0.90, accuracy: 0.001)
        XCTAssertEqual(loaded.webSocketPort, DefaultProfiles.defaultWebSocketPort)
    }
}
