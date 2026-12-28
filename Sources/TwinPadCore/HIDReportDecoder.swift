import Foundation

public enum HIDReportDecoder {
    public static let expectedReportLength = 9
    public static let buttonCount = 17
    public static let axisCount = 4
    public static let rawButtonBitCount = 15

    /// Decodes a 9-byte Twin USB Joystick (0x20bc:0x5500) HID input report into a W3C standard gamepad state.
    public static func decode(
        report: [UInt8],
        interfaceNumber: Int,
        profile: ControllerProfile,
        reportRateHz: Double = 0
    ) -> StandardGamepadState? {
        guard report.count >= expectedReportLength else {
            return nil
        }

        let slice = Array(report.prefix(expectedReportLength))
        let rawButtonsMask = (UInt16(slice[0]) | (UInt16(slice[1]) << 8)) & 0x7fff
        let rawHat = slice[2] & 0x0f

        var buttons = Array(repeating: Float(0), count: buttonCount)

        // Decode 15-bit button mask B1..B15 (bit 0..14) via active profile map
        for bit in 0..<rawButtonBitCount {
            if (rawButtonsMask & (UInt16(1) << bit)) != 0,
               let mapped = profile.buttonMap[bit] {
                buttons[mapped.rawValue] = 1.0
            }
        }

        // Decode hat switch (0=N, 1=NE, 2=E, 3=SE, 4=S, 5=SW, 6=W, 7=NW, 0x0f=neutral)
        let dpad = decodeHat(rawHat)
        if dpad.up { buttons[StandardButton.dpadUp.rawValue] = 1.0 }
        if dpad.down { buttons[StandardButton.dpadDown.rawValue] = 1.0 }
        if dpad.left { buttons[StandardButton.dpadLeft.rawValue] = 1.0 }
        if dpad.right { buttons[StandardButton.dpadRight.rawValue] = 1.0 }

        // Fallback analog triggers on bytes 7 (LT) and 8 (RT) when non-zero
        if profile.stickSettings.useAnalogTriggersIfActive {
            let analogLT = slice[7]
            let analogRT = slice[8]
            if analogLT > 0 {
                let value = Float(analogLT) / 255.0
                buttons[StandardButton.lt.rawValue] = max(buttons[StandardButton.lt.rawValue], value)
            }
            if analogRT > 0 {
                let value = Float(analogRT) / 255.0
                buttons[StandardButton.rt.rawValue] = max(buttons[StandardButton.rt.rawValue], value)
            }
        }

        // Decode sticks LX, LY, RX, RY (unsigned 0..255, 128=center)
        let settings = profile.stickSettings
        let deadzone = min(max(settings.deadzone, 0.0), 0.95)

        let rawLX = normalizeAxis(slice[3])
        let rawLY = normalizeAxis(slice[4])
        let rawRX = normalizeAxis(slice[5])
        let rawRY = normalizeAxis(slice[6])

        let leftStick = applyRadialDeadzone(x: rawLX, y: rawLY, deadzone: deadzone)
        let rightStick = applyRadialDeadzone(x: rawRX, y: rawRY, deadzone: deadzone)

        var lx = cleanZero(settings.invertLX ? -leftStick.x : leftStick.x)
        var ly = cleanZero(settings.invertLY ? -leftStick.y : leftStick.y)
        let rx = cleanZero(settings.invertRX ? -rightStick.x : rightStick.x)
        let ry = cleanZero(settings.invertRY ? -rightStick.y : rightStick.y)

        if settings.mirrorDpadToLeftStick {
            let dx = (dpad.right ? Float(1.0) : 0.0) - (dpad.left ? Float(1.0) : 0.0)
            let dy = (dpad.down ? Float(1.0) : 0.0) - (dpad.up ? Float(1.0) : 0.0)
            if dx != 0 { lx = dx }
            if dy != 0 { ly = dy }
        }

        return StandardGamepadState(
            connected: true,
            interfaceNumber: interfaceNumber,
            buttons: buttons,
            axes: [lx, ly, rx, ry],
            rawHex: formatHex(slice),
            rawButtonsMask: rawButtonsMask,
            rawHat: rawHat,
            reportRateHz: reportRateHz
        )
    }

    public static func decodeHat(_ rawHat: UInt8) -> (up: Bool, down: Bool, left: Bool, right: Bool) {
        switch rawHat & 0x0f {
        case 0: return (true, false, false, false)
        case 1: return (true, false, false, true)
        case 2: return (false, false, false, true)
        case 3: return (false, true, false, true)
        case 4: return (false, true, false, false)
        case 5: return (false, true, true, false)
        case 6: return (false, false, true, false)
        case 7: return (true, false, true, false)
        default: return (false, false, false, false)
        }
    }

    public static func normalizeAxis(_ byte: UInt8) -> Float {
        if byte == 128 { return 0.0 }
        let raw: Float
        if byte < 128 {
            raw = (Float(byte) - 128.0) / 128.0
        } else {
            raw = (Float(byte) - 128.0) / 127.0
        }
        return min(max(raw, -1.0), 1.0)
    }

    public static func applyRadialDeadzone(x: Float, y: Float, deadzone: Float) -> (x: Float, y: Float) {
        let clampedDZ = min(max(deadzone, 0.0), 0.95)
        let mag = (x * x + y * y).squareRoot()
        if mag <= clampedDZ || mag == 0 {
            return (0.0, 0.0)
        }
        if clampedDZ == 0 {
            return (min(max(x, -1.0), 1.0), min(max(y, -1.0), 1.0))
        }
        let scaledMag = min(1.0, (mag - clampedDZ) / (1.0 - clampedDZ))
        let factor = scaledMag / mag
        return (
            cleanZero(min(max(x * factor, -1.0), 1.0)),
            cleanZero(min(max(y * factor, -1.0), 1.0))
        )
    }

    public static func newlyPressedRawBits(previousMask: UInt16, currentMask: UInt16) -> [Int] {
        let edges = (currentMask & ~previousMask) & 0x7fff
        guard edges != 0 else { return [] }
        var bits: [Int] = []
        for bit in 0..<rawButtonBitCount {
            if (edges & (UInt16(1) << bit)) != 0 {
                bits.append(bit)
            }
        }
        return bits
    }

    public static func formatHex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private static func cleanZero(_ value: Float) -> Float {
        abs(value) < 1e-6 ? 0.0 : value
    }
}
