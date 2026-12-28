import ApplicationServices
import CoreGraphics
import Foundation

public struct KeyEvent: Sendable, Equatable {
    public let keyCode: UInt16
    public let isDown: Bool

    public init(keyCode: UInt16, isDown: Bool) {
        self.keyCode = keyCode
        self.isDown = isDown
    }
}

public struct KeyboardStateDiff: Sendable {
    public private(set) var currentlyPressed: Set<UInt16> = []

    public init() {}

    /// Computes minimal edge-triggered keyUp / keyDown events with no repeat while held.
    public mutating func computeEvents(desiredKeys: Set<UInt16>) -> [KeyEvent] {
        let toRelease = currentlyPressed.subtracting(desiredKeys).sorted()
        let toPress = desiredKeys.subtracting(currentlyPressed).sorted()

        currentlyPressed = desiredKeys

        var events: [KeyEvent] = []
        events.reserveCapacity(toRelease.count + toPress.count)
        for key in toRelease {
            events.append(KeyEvent(keyCode: key, isDown: false))
        }
        for key in toPress {
            events.append(KeyEvent(keyCode: key, isDown: true))
        }
        return events
    }

    public static func desiredKeys(
        for state: StandardGamepadState,
        bindings: [StandardButton: KeyBinding],
        stickToDpad: Bool,
        buttonThreshold: Float = 0.5,
        stickThreshold: Float = 0.5
    ) -> Set<UInt16> {
        guard state.connected else {
            return []
        }

        var keys: Set<UInt16> = []

        for (button, binding) in bindings {
            let idx = button.rawValue
            if idx >= 0 && idx < state.buttons.count && state.buttons[idx] >= buttonThreshold {
                keys.insert(binding.keyCode)
            }
        }

        if stickToDpad && state.axes.count >= 2 {
            let lx = state.axes[0]
            let ly = state.axes[1]
            if lx <= -stickThreshold, let binding = bindings[.dpadLeft] {
                keys.insert(binding.keyCode)
            }
            if lx >= stickThreshold, let binding = bindings[.dpadRight] {
                keys.insert(binding.keyCode)
            }
            if ly <= -stickThreshold, let binding = bindings[.dpadUp] {
                keys.insert(binding.keyCode)
            }
            if ly >= stickThreshold, let binding = bindings[.dpadDown] {
                keys.insert(binding.keyCode)
            }
        }

        return keys
    }
}

public protocol KeyboardEventEmitting: Sendable {
    func isAccessibilityTrusted() -> Bool
    func postKey(keyCode: UInt16, isDown: Bool)
}

public struct CGEventKeyboardEmitter: KeyboardEventEmitting {
    public init() {}

    public func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public func postKey(keyCode: UInt16, isDown: Bool) {
        guard AXIsProcessTrusted() else { return }
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown) else {
            return
        }
        event.post(tap: .cghidEventTap)
    }
}

@MainActor
public final class KeyboardMapper {
    private var diff = KeyboardStateDiff()
    private let emitter: any KeyboardEventEmitting

    public var heldKeyCodes: Set<UInt16> {
        diff.currentlyPressed
    }

    public init(emitter: any KeyboardEventEmitting = CGEventKeyboardEmitter()) {
        self.emitter = emitter
    }

    public func isAccessibilityTrusted() -> Bool {
        emitter.isAccessibilityTrusted()
    }

    public func apply(
        player1: StandardGamepadState,
        player2: StandardGamepadState,
        profile: ControllerProfile,
        enabled: Bool
    ) {
        guard enabled else {
            releaseAllKeys()
            return
        }

        guard emitter.isAccessibilityTrusted() else {
            releaseAllKeys()
            return
        }

        var desired = KeyboardStateDiff.desiredKeys(
            for: player1,
            bindings: profile.player1Keys,
            stickToDpad: profile.stickToDpadKeysP1
        )
        desired.formUnion(
            KeyboardStateDiff.desiredKeys(
                for: player2,
                bindings: profile.player2Keys,
                stickToDpad: profile.stickToDpadKeysP2
            )
        )

        let events = diff.computeEvents(desiredKeys: desired)
        for event in events {
            emitter.postKey(keyCode: event.keyCode, isDown: event.isDown)
        }
    }

    public func releaseAllKeys() {
        let events = diff.computeEvents(desiredKeys: [])
        for event in events {
            emitter.postKey(keyCode: event.keyCode, isDown: event.isDown)
        }
    }
}
