import Foundation

public enum DefaultProfiles {
    public static let vendorID: Int = 0x20bc
    public static let productID: Int = 0x5500
    public static let defaultWebSocketPort: UInt16 = 47200
    public static let supportedInterfaces: [Int] = [0, 1]

    /// Default 0-based raw bit -> standard button mapping.
    /// Hardware label Bn corresponds to rawBit (n - 1):
    /// B1->a, B2->b, B4->x, B5->y, B7->lb, B8->rb, B9->lt, B10->rt,
    /// B11->select, B12->start, B14->l3, B15->r3, B13->home.
    public static let defaultButtonMap: [Int: StandardButton] = [
        0: .a,       // B1
        1: .b,       // B2
        3: .x,       // B4
        4: .y,       // B5
        6: .lb,      // B7
        7: .rb,      // B8
        8: .lt,      // B9
        9: .rt,      // B10
        10: .select, // B11
        11: .start,  // B12
        12: .home,   // B13
        13: .l3,     // B14
        14: .r3      // B15
    ]

    public static let player1DefaultKeys: [StandardButton: KeyBinding] = [
        .dpadUp: KeyBinding(keyCode: 13, label: MacKeyCodes.label(for: 13)),     // W
        .dpadDown: KeyBinding(keyCode: 1, label: MacKeyCodes.label(for: 1)),    // S
        .dpadLeft: KeyBinding(keyCode: 0, label: MacKeyCodes.label(for: 0)),    // A
        .dpadRight: KeyBinding(keyCode: 2, label: MacKeyCodes.label(for: 2)),   // D
        .a: KeyBinding(keyCode: 3, label: MacKeyCodes.label(for: 3)),           // F
        .b: KeyBinding(keyCode: 5, label: MacKeyCodes.label(for: 5)),           // G
        .x: KeyBinding(keyCode: 15, label: MacKeyCodes.label(for: 15)),         // R
        .y: KeyBinding(keyCode: 17, label: MacKeyCodes.label(for: 17)),         // T
        .lb: KeyBinding(keyCode: 12, label: MacKeyCodes.label(for: 12)),        // Q
        .rb: KeyBinding(keyCode: 14, label: MacKeyCodes.label(for: 14)),        // E
        .lt: KeyBinding(keyCode: 6, label: MacKeyCodes.label(for: 6)),          // Z
        .rt: KeyBinding(keyCode: 8, label: MacKeyCodes.label(for: 8)),          // C
        .select: KeyBinding(keyCode: 48, label: MacKeyCodes.label(for: 48)),    // Tab
        .start: KeyBinding(keyCode: 36, label: MacKeyCodes.label(for: 36)),     // Return
        .l3: KeyBinding(keyCode: 18, label: MacKeyCodes.label(for: 18)),        // 1
        .r3: KeyBinding(keyCode: 19, label: MacKeyCodes.label(for: 19))         // 2
    ]

    public static let player2DefaultKeys: [StandardButton: KeyBinding] = [
        .dpadUp: KeyBinding(keyCode: 126, label: MacKeyCodes.label(for: 126)),    // Up Arrow
        .dpadDown: KeyBinding(keyCode: 125, label: MacKeyCodes.label(for: 125)),  // Down Arrow
        .dpadLeft: KeyBinding(keyCode: 123, label: MacKeyCodes.label(for: 123)),  // Left Arrow
        .dpadRight: KeyBinding(keyCode: 124, label: MacKeyCodes.label(for: 124)), // Right Arrow
        .a: KeyBinding(keyCode: 38, label: MacKeyCodes.label(for: 38)),           // J
        .b: KeyBinding(keyCode: 40, label: MacKeyCodes.label(for: 40)),           // K
        .x: KeyBinding(keyCode: 32, label: MacKeyCodes.label(for: 32)),           // U
        .y: KeyBinding(keyCode: 34, label: MacKeyCodes.label(for: 34)),           // I
        .lb: KeyBinding(keyCode: 31, label: MacKeyCodes.label(for: 31)),          // O
        .rb: KeyBinding(keyCode: 35, label: MacKeyCodes.label(for: 35)),          // P
        .lt: KeyBinding(keyCode: 45, label: MacKeyCodes.label(for: 45)),          // N
        .rt: KeyBinding(keyCode: 46, label: MacKeyCodes.label(for: 46)),          // M
        .select: KeyBinding(keyCode: 11, label: MacKeyCodes.label(for: 11)),      // B
        .start: KeyBinding(keyCode: 49, label: MacKeyCodes.label(for: 49)),       // Space
        .l3: KeyBinding(keyCode: 20, label: MacKeyCodes.label(for: 20)),          // 3
        .r3: KeyBinding(keyCode: 21, label: MacKeyCodes.label(for: 21))           // 4
    ]

    public static func standard() -> ControllerProfile {
        ControllerProfile(
            buttonMap: defaultButtonMap,
            stickSettings: StickSettings(
                deadzone: 0.15,
                invertLX: false,
                invertLY: false,
                invertRX: false,
                invertRY: false,
                mirrorDpadToLeftStick: false,
                useAnalogTriggersIfActive: true
            ),
            swapPlayers: false,
            player1Keys: player1DefaultKeys,
            player2Keys: player2DefaultKeys,
            stickToDpadKeysP1: true,
            stickToDpadKeysP2: true,
            webSocketPort: defaultWebSocketPort
        )
    }
}
