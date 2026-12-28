import Foundation

public enum StandardButton: Int, CaseIterable, Codable, Sendable, Hashable, Identifiable {
    case a = 0
    case b = 1
    case x = 2
    case y = 3
    case lb = 4
    case rb = 5
    case lt = 6
    case rt = 7
    case select = 8
    case start = 9
    case l3 = 10
    case r3 = 11
    case dpadUp = 12
    case dpadDown = 13
    case dpadLeft = 14
    case dpadRight = 15
    case home = 16

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .a: return "A (South)"
        case .b: return "B (East)"
        case .x: return "X (West)"
        case .y: return "Y (North)"
        case .lb: return "LB (Left Bumper)"
        case .rb: return "RB (Right Bumper)"
        case .lt: return "LT (Left Trigger)"
        case .rt: return "RT (Right Trigger)"
        case .select: return "Select / Back"
        case .start: return "Start / Menu"
        case .l3: return "L3 (Left Stick)"
        case .r3: return "R3 (Right Stick)"
        case .dpadUp: return "D-Pad Up"
        case .dpadDown: return "D-Pad Down"
        case .dpadLeft: return "D-Pad Left"
        case .dpadRight: return "D-Pad Right"
        case .home: return "Home / Guide"
        }
    }

    public var shortLabel: String {
        switch self {
        case .a: return "A"
        case .b: return "B"
        case .x: return "X"
        case .y: return "Y"
        case .lb: return "LB"
        case .rb: return "RB"
        case .lt: return "LT"
        case .rt: return "RT"
        case .select: return "SEL"
        case .start: return "STA"
        case .l3: return "L3"
        case .r3: return "R3"
        case .dpadUp: return "UP"
        case .dpadDown: return "DN"
        case .dpadLeft: return "LT"
        case .dpadRight: return "RT"
        case .home: return "HOME"
        }
    }

    public static let calibratableButtons: [StandardButton] = [
        .a, .b, .x, .y, .lb, .rb, .lt, .rt, .select, .start, .l3, .r3, .home
    ]
}

public struct KeyBinding: Codable, Sendable, Equatable, Hashable {
    public var keyCode: UInt16
    public var label: String

    public init(keyCode: UInt16, label: String) {
        self.keyCode = keyCode
        self.label = label
    }
}

public struct StickSettings: Codable, Sendable, Equatable {
    public var deadzone: Float
    public var invertLX: Bool
    public var invertLY: Bool
    public var invertRX: Bool
    public var invertRY: Bool
    public var mirrorDpadToLeftStick: Bool
    public var useAnalogTriggersIfActive: Bool

    public init(
        deadzone: Float = 0.15,
        invertLX: Bool = false,
        invertLY: Bool = false,
        invertRX: Bool = false,
        invertRY: Bool = false,
        mirrorDpadToLeftStick: Bool = false,
        useAnalogTriggersIfActive: Bool = true
    ) {
        self.deadzone = deadzone
        self.invertLX = invertLX
        self.invertLY = invertLY
        self.invertRX = invertRX
        self.invertRY = invertRY
        self.mirrorDpadToLeftStick = mirrorDpadToLeftStick
        self.useAnalogTriggersIfActive = useAnalogTriggersIfActive
    }
}

public struct ControllerProfile: Codable, Sendable, Equatable {
    public var buttonMap: [Int: StandardButton]
    public var stickSettings: StickSettings
    public var swapPlayers: Bool
    public var player1Keys: [StandardButton: KeyBinding]
    public var player2Keys: [StandardButton: KeyBinding]
    public var stickToDpadKeysP1: Bool
    public var stickToDpadKeysP2: Bool
    public var webSocketPort: UInt16
    public var launchAtLogin: Bool
    public var keepRunningInBackground: Bool

    public init(
        buttonMap: [Int: StandardButton],
        stickSettings: StickSettings,
        swapPlayers: Bool,
        player1Keys: [StandardButton: KeyBinding],
        player2Keys: [StandardButton: KeyBinding],
        stickToDpadKeysP1: Bool,
        stickToDpadKeysP2: Bool,
        webSocketPort: UInt16,
        launchAtLogin: Bool = true,
        keepRunningInBackground: Bool = true
    ) {
        self.buttonMap = buttonMap
        self.stickSettings = stickSettings
        self.swapPlayers = swapPlayers
        self.player1Keys = player1Keys
        self.player2Keys = player2Keys
        self.stickToDpadKeysP1 = stickToDpadKeysP1
        self.stickToDpadKeysP2 = stickToDpadKeysP2
        self.webSocketPort = webSocketPort
        self.launchAtLogin = launchAtLogin
        self.keepRunningInBackground = keepRunningInBackground
    }

    private enum CodingKeys: String, CodingKey {
        case buttonMap
        case stickSettings
        case swapPlayers
        case player1Keys
        case player2Keys
        case stickToDpadKeysP1
        case stickToDpadKeysP2
        case webSocketPort
        case launchAtLogin
        case keepRunningInBackground
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let rawButtonMap = try container.decode([String: StandardButton].self, forKey: .buttonMap)
        var parsedButtonMap: [Int: StandardButton] = [:]
        for (key, value) in rawButtonMap {
            if let bit = Int(key), (0...14).contains(bit) {
                parsedButtonMap[bit] = value
            }
        }
        self.buttonMap = parsedButtonMap
        self.stickSettings = try container.decode(StickSettings.self, forKey: .stickSettings)
        self.swapPlayers = try container.decode(Bool.self, forKey: .swapPlayers)

        let rawP1 = try container.decode([String: KeyBinding].self, forKey: .player1Keys)
        self.player1Keys = Self.decodeKeyMap(rawP1)

        let rawP2 = try container.decode([String: KeyBinding].self, forKey: .player2Keys)
        self.player2Keys = Self.decodeKeyMap(rawP2)

        self.stickToDpadKeysP1 = try container.decode(Bool.self, forKey: .stickToDpadKeysP1)
        self.stickToDpadKeysP2 = try container.decode(Bool.self, forKey: .stickToDpadKeysP2)
        self.webSocketPort = try container.decode(UInt16.self, forKey: .webSocketPort)
        self.launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? true
        self.keepRunningInBackground = try container.decodeIfPresent(Bool.self, forKey: .keepRunningInBackground) ?? true
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        var encodedButtonMap: [String: StandardButton] = [:]
        for (bit, button) in buttonMap {
            encodedButtonMap[String(bit)] = button
        }
        try container.encode(encodedButtonMap, forKey: .buttonMap)
        try container.encode(stickSettings, forKey: .stickSettings)
        try container.encode(swapPlayers, forKey: .swapPlayers)
        try container.encode(Self.encodeKeyMap(player1Keys), forKey: .player1Keys)
        try container.encode(Self.encodeKeyMap(player2Keys), forKey: .player2Keys)
        try container.encode(stickToDpadKeysP1, forKey: .stickToDpadKeysP1)
        try container.encode(stickToDpadKeysP2, forKey: .stickToDpadKeysP2)
        try container.encode(webSocketPort, forKey: .webSocketPort)
        try container.encode(launchAtLogin, forKey: .launchAtLogin)
        try container.encode(keepRunningInBackground, forKey: .keepRunningInBackground)
    }

    private static func decodeKeyMap(_ raw: [String: KeyBinding]) -> [StandardButton: KeyBinding] {
        var result: [StandardButton: KeyBinding] = [:]
        for (key, value) in raw {
            if let rawValue = Int(key), let button = StandardButton(rawValue: rawValue) {
                result[button] = value
            }
        }
        return result
    }

    private static func encodeKeyMap(_ map: [StandardButton: KeyBinding]) -> [String: KeyBinding] {
        var result: [String: KeyBinding] = [:]
        for (button, binding) in map {
            result[String(button.rawValue)] = binding
        }
        return result
    }
}

public struct StandardGamepadState: Sendable, Equatable {
    public var connected: Bool
    public var interfaceNumber: Int
    public var buttons: [Float]
    public var axes: [Float]
    public var rawHex: String
    public var rawButtonsMask: UInt16
    public var rawHat: UInt8
    public var reportRateHz: Double

    public init(
        connected: Bool,
        interfaceNumber: Int,
        buttons: [Float] = Array(repeating: 0, count: 17),
        axes: [Float] = Array(repeating: 0, count: 4),
        rawHex: String = "00 00 0f 80 80 80 80 00 00",
        rawButtonsMask: UInt16 = 0,
        rawHat: UInt8 = 0x0f,
        reportRateHz: Double = 0
    ) {
        self.connected = connected
        self.interfaceNumber = interfaceNumber
        if buttons.count == 17 {
            self.buttons = buttons
        } else {
            var padded = Array(repeating: Float(0), count: 17)
            for idx in 0..<min(17, buttons.count) {
                padded[idx] = buttons[idx]
            }
            self.buttons = padded
        }
        if axes.count == 4 {
            self.axes = axes
        } else {
            var padded = Array(repeating: Float(0), count: 4)
            for idx in 0..<min(4, axes.count) {
                padded[idx] = axes[idx]
            }
            self.axes = padded
        }
        self.rawHex = rawHex
        self.rawButtonsMask = rawButtonsMask
        self.rawHat = rawHat
        self.reportRateHz = reportRateHz
    }

    public static func disconnected(interfaceNumber: Int) -> StandardGamepadState {
        StandardGamepadState(
            connected: false,
            interfaceNumber: interfaceNumber,
            buttons: Array(repeating: 0, count: 17),
            axes: Array(repeating: 0, count: 4),
            rawHex: "--",
            rawButtonsMask: 0,
            rawHat: 0x0f,
            reportRateHz: 0
        )
    }
}

public struct InterfaceDiagnostic: Sendable, Identifiable, Equatable {
    public var id: Int
    public var interfaceNumber: Int
    public var registryID: UInt64
    public var locationID: UInt32
    public var connected: Bool
    public var reportRateHz: Double
    public var gameControllerSupported: Bool?
    public var productName: String
    public var vendorID: Int
    public var productID: Int
    public var rawHex: String

    public init(
        id: Int,
        interfaceNumber: Int,
        registryID: UInt64 = 0,
        locationID: UInt32 = 0,
        connected: Bool = false,
        reportRateHz: Double = 0,
        gameControllerSupported: Bool? = nil,
        productName: String = "Twin USB Joystick",
        vendorID: Int = DefaultProfiles.vendorID,
        productID: Int = DefaultProfiles.productID,
        rawHex: String = "--"
    ) {
        self.id = id
        self.interfaceNumber = interfaceNumber
        self.registryID = registryID
        self.locationID = locationID
        self.connected = connected
        self.reportRateHz = reportRateHz
        self.gameControllerSupported = gameControllerSupported
        self.productName = productName
        self.vendorID = vendorID
        self.productID = productID
        self.rawHex = rawHex
    }
}

public struct CalibrationSession: Identifiable, Sendable, Equatable {
    public var id: UUID
    public var playerIndex: Int
    public var interfaceNumber: Int
    public var steps: [StandardButton]
    public var currentStepIndex: Int
    public var recordedMap: [Int: StandardButton]
    public var lastCapturedRawBit: Int?

    public var currentPrompt: StandardButton? {
        guard currentStepIndex >= 0 && currentStepIndex < steps.count else {
            return nil
        }
        return steps[currentStepIndex]
    }

    public var isComplete: Bool {
        currentStepIndex >= steps.count
    }

    public init(
        id: UUID = UUID(),
        playerIndex: Int,
        interfaceNumber: Int,
        steps: [StandardButton] = StandardButton.calibratableButtons,
        currentStepIndex: Int = 0,
        recordedMap: [Int: StandardButton] = [:],
        lastCapturedRawBit: Int? = nil
    ) {
        self.id = id
        self.playerIndex = playerIndex
        self.interfaceNumber = interfaceNumber
        self.steps = steps
        self.currentStepIndex = currentStepIndex
        self.recordedMap = recordedMap
        self.lastCapturedRawBit = lastCapturedRawBit
    }
}

public enum MacKeyCodes {
    public static let allChoices: [KeyBinding] = [
        KeyBinding(keyCode: 0, label: "A"),
        KeyBinding(keyCode: 11, label: "B"),
        KeyBinding(keyCode: 8, label: "C"),
        KeyBinding(keyCode: 2, label: "D"),
        KeyBinding(keyCode: 14, label: "E"),
        KeyBinding(keyCode: 3, label: "F"),
        KeyBinding(keyCode: 5, label: "G"),
        KeyBinding(keyCode: 4, label: "H"),
        KeyBinding(keyCode: 34, label: "I"),
        KeyBinding(keyCode: 38, label: "J"),
        KeyBinding(keyCode: 40, label: "K"),
        KeyBinding(keyCode: 37, label: "L"),
        KeyBinding(keyCode: 46, label: "M"),
        KeyBinding(keyCode: 45, label: "N"),
        KeyBinding(keyCode: 31, label: "O"),
        KeyBinding(keyCode: 35, label: "P"),
        KeyBinding(keyCode: 12, label: "Q"),
        KeyBinding(keyCode: 15, label: "R"),
        KeyBinding(keyCode: 1, label: "S"),
        KeyBinding(keyCode: 17, label: "T"),
        KeyBinding(keyCode: 32, label: "U"),
        KeyBinding(keyCode: 9, label: "V"),
        KeyBinding(keyCode: 13, label: "W"),
        KeyBinding(keyCode: 7, label: "X"),
        KeyBinding(keyCode: 16, label: "Y"),
        KeyBinding(keyCode: 6, label: "Z"),
        KeyBinding(keyCode: 29, label: "0"),
        KeyBinding(keyCode: 18, label: "1"),
        KeyBinding(keyCode: 19, label: "2"),
        KeyBinding(keyCode: 20, label: "3"),
        KeyBinding(keyCode: 21, label: "4"),
        KeyBinding(keyCode: 23, label: "5"),
        KeyBinding(keyCode: 22, label: "6"),
        KeyBinding(keyCode: 26, label: "7"),
        KeyBinding(keyCode: 28, label: "8"),
        KeyBinding(keyCode: 25, label: "9"),
        KeyBinding(keyCode: 49, label: "Space"),
        KeyBinding(keyCode: 36, label: "Return"),
        KeyBinding(keyCode: 48, label: "Tab"),
        KeyBinding(keyCode: 53, label: "Escape"),
        KeyBinding(keyCode: 51, label: "Delete"),
        KeyBinding(keyCode: 126, label: "Up Arrow"),
        KeyBinding(keyCode: 125, label: "Down Arrow"),
        KeyBinding(keyCode: 123, label: "Left Arrow"),
        KeyBinding(keyCode: 124, label: "Right Arrow"),
        KeyBinding(keyCode: 56, label: "Left Shift"),
        KeyBinding(keyCode: 60, label: "Right Shift"),
        KeyBinding(keyCode: 59, label: "Left Control"),
        KeyBinding(keyCode: 62, label: "Right Control"),
        KeyBinding(keyCode: 58, label: "Left Option"),
        KeyBinding(keyCode: 61, label: "Right Option"),
        KeyBinding(keyCode: 55, label: "Left Command"),
        KeyBinding(keyCode: 54, label: "Right Command"),
        KeyBinding(keyCode: 27, label: "-"),
        KeyBinding(keyCode: 24, label: "="),
        KeyBinding(keyCode: 33, label: "["),
        KeyBinding(keyCode: 30, label: "]"),
        KeyBinding(keyCode: 41, label: ";"),
        KeyBinding(keyCode: 39, label: "'"),
        KeyBinding(keyCode: 43, label: ","),
        KeyBinding(keyCode: 47, label: "."),
        KeyBinding(keyCode: 44, label: "/"),
        KeyBinding(keyCode: 42, label: "\\"),
        KeyBinding(keyCode: 50, label: "`"),
        KeyBinding(keyCode: 122, label: "F1"),
        KeyBinding(keyCode: 120, label: "F2"),
        KeyBinding(keyCode: 99, label: "F3"),
        KeyBinding(keyCode: 118, label: "F4"),
        KeyBinding(keyCode: 96, label: "F5"),
        KeyBinding(keyCode: 97, label: "F6"),
        KeyBinding(keyCode: 98, label: "F7"),
        KeyBinding(keyCode: 100, label: "F8"),
        KeyBinding(keyCode: 101, label: "F9"),
        KeyBinding(keyCode: 109, label: "F10"),
        KeyBinding(keyCode: 103, label: "F11"),
        KeyBinding(keyCode: 111, label: "F12")
    ]

    private static let labelsByCode: [UInt16: String] = {
        Dictionary(uniqueKeysWithValues: allChoices.map { ($0.keyCode, $0.label) })
    }()

    public static func label(for keyCode: UInt16) -> String {
        labelsByCode[keyCode] ?? "Key(\(keyCode))"
    }
}
