import XCTest
@testable import TwinPadCore

final class KeyboardMapperDiffTests: XCTestCase {
    func testPressHoldReleaseNoRepeat() {
        var diff = KeyboardStateDiff()

        // Press F (3) and W (13)
        let e1 = diff.computeEvents(desiredKeys: [3, 13])
        XCTAssertEqual(e1, [KeyEvent(keyCode: 3, isDown: true), KeyEvent(keyCode: 13, isDown: true)])

        // Hold same keys -> zero events (no key repeat)
        let e2 = diff.computeEvents(desiredKeys: [3, 13])
        XCTAssertTrue(e2.isEmpty)

        // Release F (3), keep W (13), press G (5)
        let e3 = diff.computeEvents(desiredKeys: [5, 13])
        XCTAssertEqual(e3, [KeyEvent(keyCode: 3, isDown: false), KeyEvent(keyCode: 5, isDown: true)])

        // Release all
        let e4 = diff.computeEvents(desiredKeys: [])
        XCTAssertEqual(e4, [KeyEvent(keyCode: 5, isDown: false), KeyEvent(keyCode: 13, isDown: false)])
        XCTAssertTrue(diff.currentlyPressed.isEmpty)
    }

    func testDesiredKeysForConnectedAndDisconnected() {
        let profile = DefaultProfiles.standard()
        var state = StandardGamepadState(connected: true, interfaceNumber: 0)
        state.buttons[StandardButton.a.rawValue] = 1.0
        state.axes = [-1.0, 0.0, 0.0, 0.0] // Left stick left -> W/A/S/D 'A' (keyCode 0)

        let keysWithStick = KeyboardStateDiff.desiredKeys(
            for: state,
            bindings: profile.player1Keys,
            stickToDpad: true
        )
        XCTAssertEqual(keysWithStick, [3, 0]) // F (3) + A (0)

        let keysWithoutStick = KeyboardStateDiff.desiredKeys(
            for: state,
            bindings: profile.player1Keys,
            stickToDpad: false
        )
        XCTAssertEqual(keysWithoutStick, [3])

        let disconnected = StandardGamepadState.disconnected(interfaceNumber: 0)
        XCTAssertTrue(
            KeyboardStateDiff.desiredKeys(
                for: disconnected,
                bindings: profile.player1Keys,
                stickToDpad: true
            ).isEmpty
        )
    }

    @MainActor
    func testKeyboardMapperReleasesOnDisableAndSwap() {
        final class FakeEmitter: KeyboardEventEmitting, @unchecked Sendable {
            var trusted = true
            var events: [KeyEvent] = []
            func isAccessibilityTrusted() -> Bool { trusted }
            func postKey(keyCode: UInt16, isDown: Bool) {
                events.append(KeyEvent(keyCode: keyCode, isDown: isDown))
            }
        }

        let emitter = FakeEmitter()
        let mapper = KeyboardMapper(emitter: emitter)
        let profile = DefaultProfiles.standard()

        var p1 = StandardGamepadState(connected: true, interfaceNumber: 0)
        p1.buttons[StandardButton.a.rawValue] = 1.0
        let p2 = StandardGamepadState.disconnected(interfaceNumber: 1)

        // Disabled -> emits nothing
        mapper.apply(player1: p1, player2: p2, profile: profile, enabled: false)
        XCTAssertTrue(emitter.events.isEmpty)

        // Enabled -> keyDown F (3)
        mapper.apply(player1: p1, player2: p2, profile: profile, enabled: true)
        XCTAssertEqual(emitter.events, [KeyEvent(keyCode: 3, isDown: true)])

        // Held -> no repeat
        mapper.apply(player1: p1, player2: p2, profile: profile, enabled: true)
        XCTAssertEqual(emitter.events.count, 1)

        // Disable -> keyUp F (3)
        mapper.apply(player1: p1, player2: p2, profile: profile, enabled: false)
        XCTAssertEqual(emitter.events, [
            KeyEvent(keyCode: 3, isDown: true),
            KeyEvent(keyCode: 3, isDown: false)
        ])

        // Re-enable then lose trust -> releases cleanly
        mapper.apply(player1: p1, player2: p2, profile: profile, enabled: true)
        emitter.trusted = false
        mapper.apply(player1: p1, player2: p2, profile: profile, enabled: true)
        XCTAssertEqual(emitter.events.last, KeyEvent(keyCode: 3, isDown: false))
        XCTAssertTrue(mapper.heldKeyCodes.isEmpty)
    }
}
