import XCTest
@testable import TwinPadCore

final class WebSocketPayloadTests: XCTestCase {
    func testPayloadMatchesExactSchema() throws {
        var p1 = StandardGamepadState(connected: true, interfaceNumber: 0)
        p1.buttons[StandardButton.a.rawValue] = 1.0
        p1.buttons[StandardButton.lt.rawValue] = 0.75
        p1.buttons[StandardButton.rt.rawValue] = 0.25
        p1.axes = [-0.5, 0.25, 0.0, 1.0]

        let p2 = StandardGamepadState.disconnected(interfaceNumber: 1)

        let data = try WebSocketPayloadEncoder.encodeJSON(
            seq: 42,
            timestamp: 123456.5,
            player1: p1,
            player2: p2
        )

        let jsonText = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(jsonText.contains("\n"), "Payload must be compact single-line JSON")

        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["type"] as? String, "state")
        XCTAssertEqual(object["seq"] as? Int, 42)
        XCTAssertEqual(object["timestamp"] as? Double, 123456.5)

        let gamepads = try XCTUnwrap(object["gamepads"] as? [[String: Any]])
        XCTAssertEqual(gamepads.count, 2)

        let gp0 = gamepads[0]
        XCTAssertEqual(gp0["index"] as? Int, 0)
        XCTAssertEqual(gp0["id"] as? String, "TwinPad Player 1 (STANDARD GAMEPAD Vendor: 20bc Product: 5500)")
        XCTAssertEqual(gp0["mapping"] as? String, "standard")
        XCTAssertEqual(gp0["connected"] as? Bool, true)
        XCTAssertEqual(gp0["interfaceNumber"] as? Int, 0)

        let gp0Axes = try XCTUnwrap(gp0["axes"] as? [Double])
        XCTAssertEqual(gp0Axes.count, 4)
        XCTAssertEqual(gp0Axes[0], -0.5, accuracy: 0.001)
        XCTAssertEqual(gp0Axes[1], 0.25, accuracy: 0.001)
        XCTAssertEqual(gp0Axes[2], 0.0, accuracy: 0.001)
        XCTAssertEqual(gp0Axes[3], 1.0, accuracy: 0.001)

        let gp0Buttons = try XCTUnwrap(gp0["buttons"] as? [[String: Any]])
        XCTAssertEqual(gp0Buttons.count, 17)
        XCTAssertEqual(gp0Buttons[0]["pressed"] as? Bool, true)
        XCTAssertEqual(gp0Buttons[0]["value"] as? Double ?? 0, 1.0, accuracy: 0.001)
        XCTAssertEqual(gp0Buttons[StandardButton.lt.rawValue]["pressed"] as? Bool, true)
        XCTAssertEqual(gp0Buttons[StandardButton.lt.rawValue]["value"] as? Double ?? 0, 0.75, accuracy: 0.001)
        XCTAssertEqual(gp0Buttons[StandardButton.rt.rawValue]["pressed"] as? Bool, false)
        XCTAssertEqual(gp0Buttons[StandardButton.rt.rawValue]["value"] as? Double ?? 0, 0.25, accuracy: 0.001)

        let gp1 = gamepads[1]
        XCTAssertEqual(gp1["index"] as? Int, 1)
        XCTAssertEqual(gp1["id"] as? String, "TwinPad Player 2 (STANDARD GAMEPAD Vendor: 20bc Product: 5500)")
        XCTAssertEqual(gp1["mapping"] as? String, "standard")
        XCTAssertEqual(gp1["connected"] as? Bool, false)
        XCTAssertEqual(gp1["interfaceNumber"] as? Int, 1)
        XCTAssertEqual((gp1["buttons"] as? [[String: Any]])?.count, 17)
        XCTAssertEqual((gp1["axes"] as? [Double])?.count, 4)
    }

    func testOriginValidation() {
        XCTAssertTrue(WebSocketPayloadEncoder.isAllowedOrigin(nil))
        XCTAssertTrue(WebSocketPayloadEncoder.isAllowedOrigin(""))
        XCTAssertTrue(WebSocketPayloadEncoder.isAllowedOrigin("chrome-extension://abcdefghijklmnop"))
        XCTAssertTrue(WebSocketPayloadEncoder.isAllowedOrigin("http://localhost"))
        XCTAssertTrue(WebSocketPayloadEncoder.isAllowedOrigin("http://localhost:3000"))
        XCTAssertTrue(WebSocketPayloadEncoder.isAllowedOrigin("http://127.0.0.1"))
        XCTAssertTrue(WebSocketPayloadEncoder.isAllowedOrigin("http://127.0.0.1:8080"))

        XCTAssertFalse(WebSocketPayloadEncoder.isAllowedOrigin("https://evil.example.com"))
        XCTAssertFalse(WebSocketPayloadEncoder.isAllowedOrigin("http://localhost.evil.com"))
        XCTAssertFalse(WebSocketPayloadEncoder.isAllowedOrigin("http://127.0.0.1.evil.com"))
        XCTAssertFalse(WebSocketPayloadEncoder.isAllowedOrigin("null"))
    }
}
