import XCTest
@testable import TwinPadCore

final class HIDReportDecoderTests: XCTestCase {
    private let profile = DefaultProfiles.standard()

    func testNeutralReport() throws {
        let report: [UInt8] = [0x00, 0x00, 0x0f, 0x80, 0x80, 0x80, 0x80, 0x00, 0x00]
        let state = try XCTUnwrap(HIDReportDecoder.decode(report: report, interfaceNumber: 0, profile: profile, reportRateHz: 125))

        XCTAssertTrue(state.connected)
        XCTAssertEqual(state.interfaceNumber, 0)
        XCTAssertEqual(state.buttons.count, 17)
        XCTAssertTrue(state.buttons.allSatisfy { $0 == 0.0 })
        XCTAssertEqual(state.axes, [0.0, 0.0, 0.0, 0.0])
        XCTAssertEqual(state.rawHex, "00 00 0f 80 80 80 80 00 00")
        XCTAssertEqual(state.rawButtonsMask, 0)
        XCTAssertEqual(state.rawHat, 0x0f)
        XCTAssertEqual(state.reportRateHz, 125)
    }

    func testShortReportReturnsNil() {
        XCTAssertNil(HIDReportDecoder.decode(report: [0, 0, 0], interfaceNumber: 0, profile: profile))
    }

    func testDefaultButtonMappings() throws {
        // Test each documented default hardware mapping B1..B15
        let cases: [(bit: Int, expected: StandardButton)] = [
            (0, .a),       // B1
            (1, .b),       // B2
            (3, .x),       // B4
            (4, .y),       // B5
            (6, .lb),      // B7
            (7, .rb),      // B8
            (8, .lt),      // B9
            (9, .rt),      // B10
            (10, .select), // B11
            (11, .start),  // B12
            (12, .home),   // B13
            (13, .l3),     // B14
            (14, .r3)      // B15
        ]

        for entry in cases {
            let mask = UInt16(1) << entry.bit
            let b0 = UInt8(mask & 0xff)
            let b1 = UInt8((mask >> 8) & 0xff)
            let report: [UInt8] = [b0, b1, 0x0f, 0x80, 0x80, 0x80, 0x80, 0x00, 0x00]
            let state = try XCTUnwrap(HIDReportDecoder.decode(report: report, interfaceNumber: 1, profile: profile))

            XCTAssertEqual(state.rawButtonsMask, mask)
            for button in StandardButton.allCases {
                let expectedVal: Float = button == entry.expected ? 1.0 : 0.0
                XCTAssertEqual(state.buttons[button.rawValue], expectedVal, "bit \(entry.bit) -> \(button)")
            }
        }
    }

    func testBit15IsMaskedOut() throws {
        let report: [UInt8] = [0x00, 0x80, 0x0f, 0x80, 0x80, 0x80, 0x80, 0x00, 0x00]
        let state = try XCTUnwrap(HIDReportDecoder.decode(report: report, interfaceNumber: 0, profile: profile))
        XCTAssertEqual(state.rawButtonsMask, 0)
        XCTAssertTrue(state.buttons.allSatisfy { $0 == 0.0 })
    }

    func testAllHatDirections() throws {
        let expected: [(UInt8, [StandardButton])] = [
            (0, [.dpadUp]),
            (1, [.dpadUp, .dpadRight]),
            (2, [.dpadRight]),
            (3, [.dpadDown, .dpadRight]),
            (4, [.dpadDown]),
            (5, [.dpadDown, .dpadLeft]),
            (6, [.dpadLeft]),
            (7, [.dpadUp, .dpadLeft]),
            (0x0f, [])
        ]

        for (hat, pressedButtons) in expected {
            let report: [UInt8] = [0x00, 0x00, hat, 0x80, 0x80, 0x80, 0x80, 0x00, 0x00]
            let state = try XCTUnwrap(HIDReportDecoder.decode(report: report, interfaceNumber: 0, profile: profile))
            XCTAssertEqual(state.rawHat, hat)
            for button in [StandardButton.dpadUp, .dpadDown, .dpadLeft, .dpadRight] {
                let want: Float = pressedButtons.contains(button) ? 1.0 : 0.0
                XCTAssertEqual(state.buttons[button.rawValue], want, "hat \(hat) button \(button)")
            }
        }
    }

    func testAxesDeadzoneAndInversion() throws {
        // Cardinal digital extremes: 0 -> -1, 128 -> 0, 255 -> +1
        let cardinal1: [UInt8] = [0x00, 0x00, 0x0f, 0x00, 0x80, 0xff, 0x80, 0x00, 0x00]
        let c1State = try XCTUnwrap(HIDReportDecoder.decode(report: cardinal1, interfaceNumber: 0, profile: profile))
        XCTAssertEqual(c1State.axes[0], -1.0, accuracy: 0.001)
        XCTAssertEqual(c1State.axes[1], 0.0, accuracy: 0.001)
        XCTAssertEqual(c1State.axes[2], 1.0, accuracy: 0.001)
        XCTAssertEqual(c1State.axes[3], 0.0, accuracy: 0.001)

        let cardinal2: [UInt8] = [0x00, 0x00, 0x0f, 0x80, 0xff, 0x80, 0x00, 0x00, 0x00]
        let c2State = try XCTUnwrap(HIDReportDecoder.decode(report: cardinal2, interfaceNumber: 0, profile: profile))
        XCTAssertEqual(c2State.axes[0], 0.0, accuracy: 0.001)
        XCTAssertEqual(c2State.axes[1], 1.0, accuracy: 0.001)
        XCTAssertEqual(c2State.axes[2], 0.0, accuracy: 0.001)
        XCTAssertEqual(c2State.axes[3], -1.0, accuracy: 0.001)

        // Diagonal extremes normalized by radial deadzone to unit circle (sqrt(2)/2)
        let diagonal: [UInt8] = [0x00, 0x00, 0x0f, 0x00, 0xff, 0xff, 0x00, 0x00, 0x00]
        let diagState = try XCTUnwrap(HIDReportDecoder.decode(report: diagonal, interfaceNumber: 0, profile: profile))
        let diagUnit = Float(2.0).squareRoot() / 2.0
        XCTAssertEqual(diagState.axes[0], -diagUnit, accuracy: 0.001)
        XCTAssertEqual(diagState.axes[1], diagUnit, accuracy: 0.001)
        XCTAssertEqual(diagState.axes[2], diagUnit, accuracy: 0.001)
        XCTAssertEqual(diagState.axes[3], -diagUnit, accuracy: 0.001)

        // Small jitter within deadzone (0.15) should snap to 0
        let jitter: [UInt8] = [0x00, 0x00, 0x0f, 134, 122, 128, 128, 0x00, 0x00]
        let jitterState = try XCTUnwrap(HIDReportDecoder.decode(report: jitter, interfaceNumber: 0, profile: profile))
        XCTAssertEqual(jitterState.axes, [0.0, 0.0, 0.0, 0.0])

        // Invert flags on cardinal & diagonal
        var inverted = profile
        inverted.stickSettings.invertLX = true
        inverted.stickSettings.invertLY = true
        inverted.stickSettings.invertRX = true
        inverted.stickSettings.invertRY = true
        let invState = try XCTUnwrap(HIDReportDecoder.decode(report: diagonal, interfaceNumber: 0, profile: inverted))
        XCTAssertEqual(invState.axes[0], diagUnit, accuracy: 0.001)
        XCTAssertEqual(invState.axes[1], -diagUnit, accuracy: 0.001)
        XCTAssertEqual(invState.axes[2], -diagUnit, accuracy: 0.001)
        XCTAssertEqual(invState.axes[3], diagUnit, accuracy: 0.001)
    }

    func testAnalogTriggersFallback() throws {
        let report: [UInt8] = [0x00, 0x00, 0x0f, 0x80, 0x80, 0x80, 0x80, 128, 255]
        let state = try XCTUnwrap(HIDReportDecoder.decode(report: report, interfaceNumber: 0, profile: profile))
        XCTAssertEqual(state.buttons[StandardButton.lt.rawValue], Float(128) / 255.0, accuracy: 0.001)
        XCTAssertEqual(state.buttons[StandardButton.rt.rawValue], 1.0, accuracy: 0.001)

        var disabledAnalog = profile
        disabledAnalog.stickSettings.useAnalogTriggersIfActive = false
        let offState = try XCTUnwrap(HIDReportDecoder.decode(report: report, interfaceNumber: 0, profile: disabledAnalog))
        XCTAssertEqual(offState.buttons[StandardButton.lt.rawValue], 0.0)
        XCTAssertEqual(offState.buttons[StandardButton.rt.rawValue], 0.0)
    }

    func testMirrorDpadToLeftStick() throws {
        var mirrored = profile
        mirrored.stickSettings.mirrorDpadToLeftStick = true
        // Hat = 7 (NW -> Up + Left)
        let report: [UInt8] = [0x00, 0x00, 0x07, 0x80, 0x80, 0x80, 0x80, 0x00, 0x00]
        let state = try XCTUnwrap(HIDReportDecoder.decode(report: report, interfaceNumber: 0, profile: mirrored))
        XCTAssertEqual(state.axes[0], -1.0, accuracy: 0.001)
        XCTAssertEqual(state.axes[1], -1.0, accuracy: 0.001)
    }

    func testNewlyPressedRawBitsEdgeDetection() {
        XCTAssertEqual(HIDReportDecoder.newlyPressedRawBits(previousMask: 0x0001, currentMask: 0x0005), [2])
        XCTAssertEqual(HIDReportDecoder.newlyPressedRawBits(previousMask: 0x0005, currentMask: 0x0005), [])
        XCTAssertEqual(HIDReportDecoder.newlyPressedRawBits(previousMask: 0x0005, currentMask: 0x0001), [])
        XCTAssertEqual(HIDReportDecoder.newlyPressedRawBits(previousMask: 0x0000, currentMask: 0x4001), [0, 14])
    }
}
