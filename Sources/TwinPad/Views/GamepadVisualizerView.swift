import SwiftUI
import TwinPadCore

struct GamepadVisualizerView: View {
    let state: StandardGamepadState
    let accentColor: Color
    var deadzone: Float = 0.08
    var playerLabel: String? = nil

    @Environment(\.colorScheme) private var colorScheme

    private func button(_ stdButton: StandardButton) -> Float {
        let index = stdButton.rawValue
        guard index >= 0 && index < state.buttons.count else { return 0 }
        return min(max(state.buttons[index], 0), 1)
    }

    private func axis(_ index: Int) -> Float {
        guard index >= 0 && index < state.axes.count else { return 0 }
        return min(max(state.axes[index], -1), 1)
    }

    private var accessibilitySummary: String {
        guard state.connected else {
            return "\(playerLabel ?? "Controller") disconnected"
        }
        let active = StandardButton.allCases
            .filter { button($0) > 0.5 }
            .map(\.shortLabel)
        let activeText = active.isEmpty ? "no buttons pressed" : "pressed: \(active.joined(separator: ", "))"
        return "\(playerLabel ?? "Controller") connected on IF\(state.interfaceNumber), \(activeText)"
    }

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let scale = min(w / 320, h / 206)
            let originX = (w - 320 * scale) / 2
            let originY = (h - 206 * scale) / 2

            context.translateBy(x: originX, y: originY)
            context.scaleBy(x: scale, y: scale)

            let bodyAlpha: Double = state.connected ? 1.0 : 0.48
            context.opacity = bodyAlpha

            // Triggers (LT / RT) fill bars at top
            drawTrigger(
                in: &context,
                rect: CGRect(x: 56, y: 8, width: 58, height: 14),
                value: button(.lt),
                label: "LT",
                accent: accentColor
            )
            drawTrigger(
                in: &context,
                rect: CGRect(x: 206, y: 8, width: 58, height: 14),
                value: button(.rt),
                label: "RT",
                accent: accentColor
            )

            // Bumpers (LB / RB)
            drawBumper(
                in: &context,
                rect: CGRect(x: 50, y: 26, width: 70, height: 16),
                pressed: button(.lb) > 0.5,
                label: "LB",
                accent: accentColor
            )
            drawBumper(
                in: &context,
                rect: CGRect(x: 200, y: 26, width: 70, height: 16),
                pressed: button(.rb) > 0.5,
                label: "RB",
                accent: accentColor
            )

            // Extended Gamepad ergonomic body silhouette
            let shellPath = gamepadShellPath()
            let shellGradient: Gradient = colorScheme == .dark
                ? Gradient(colors: [Color(white: 0.24), Color(white: 0.14)])
                : Gradient(colors: [Color(white: 0.94), Color(white: 0.84)])

            context.fill(
                shellPath,
                with: .linearGradient(
                    shellGradient,
                    startPoint: CGPoint(x: 160, y: 38),
                    endPoint: CGPoint(x: 160, y: 200)
                )
            )
            context.stroke(
                shellPath,
                with: .color(
                    state.connected
                        ? accentColor.opacity(0.45)
                        : (colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.16))
                ),
                lineWidth: 1.8
            )

            // Subtle inner contour lines on grips
            var leftGripLine = Path()
            leftGripLine.move(to: CGPoint(x: 68, y: 128))
            leftGripLine.addQuadCurve(to: CGPoint(x: 42, y: 184), control: CGPoint(x: 46, y: 152))
            context.stroke(leftGripLine, with: .color(.primary.opacity(0.08)), lineWidth: 1.2)

            var rightGripLine = Path()
            rightGripLine.move(to: CGPoint(x: 252, y: 128))
            rightGripLine.addQuadCurve(to: CGPoint(x: 278, y: 184), control: CGPoint(x: 274, y: 152))
            context.stroke(rightGripLine, with: .color(.primary.opacity(0.08)), lineWidth: 1.2)

            // Left Stick (top-left) + L3 highlight
            drawStick(
                in: &context,
                center: CGPoint(x: 92, y: 88),
                radius: 26,
                x: axis(0),
                y: axis(1),
                clicked: button(.l3) > 0.5,
                deadzone: deadzone,
                label: "L",
                accent: accentColor
            )

            // D-Pad (lower-left)
            drawDPad(
                in: &context,
                center: CGPoint(x: 122, y: 140),
                up: button(.dpadUp) > 0.5,
                down: button(.dpadDown) > 0.5,
                left: button(.dpadLeft) > 0.5,
                right: button(.dpadRight) > 0.5,
                accent: accentColor
            )

            // Right Stick (lower-right) + R3 highlight
            drawStick(
                in: &context,
                center: CGPoint(x: 198, y: 140),
                radius: 26,
                x: axis(2),
                y: axis(3),
                clicked: button(.r3) > 0.5,
                deadzone: deadzone,
                label: "R",
                accent: accentColor
            )

            // Center cluster: Select / Home / Start
            drawSystemPill(
                in: &context,
                center: CGPoint(x: 138, y: 84),
                pressed: button(.select) > 0.5,
                label: "SEL",
                accent: accentColor
            )
            drawHomeButton(
                in: &context,
                center: CGPoint(x: 160, y: 66),
                pressed: button(.home) > 0.5,
                accent: accentColor
            )
            drawSystemPill(
                in: &context,
                center: CGPoint(x: 182, y: 84),
                pressed: button(.start) > 0.5,
                label: "STR",
                accent: accentColor
            )

            // ABXY diamond cluster (top-right)
            drawFaceButton(
                in: &context,
                center: CGPoint(x: 228, y: 66),
                label: "Y",
                pressed: button(.y) > 0.5,
                color: Color(red: 0.96, green: 0.72, blue: 0.14)
            )
            drawFaceButton(
                in: &context,
                center: CGPoint(x: 207, y: 87),
                label: "X",
                pressed: button(.x) > 0.5,
                color: Color(red: 0.22, green: 0.56, blue: 0.98)
            )
            drawFaceButton(
                in: &context,
                center: CGPoint(x: 249, y: 87),
                label: "B",
                pressed: button(.b) > 0.5,
                color: Color(red: 0.93, green: 0.29, blue: 0.29)
            )
            drawFaceButton(
                in: &context,
                center: CGPoint(x: 228, y: 108),
                label: "A",
                pressed: button(.a) > 0.5,
                color: Color(red: 0.20, green: 0.78, blue: 0.45)
            )
        }
        .overlay {
            if !state.connected {
                Text("Waiting for Controller")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private func gamepadShellPath() -> Path {
        var p = Path()
        // Top bridge & shoulder arcs
        p.move(to: CGPoint(x: 106, y: 42))
        p.addLine(to: CGPoint(x: 214, y: 42))
        p.addCurve(
            to: CGPoint(x: 274, y: 74),
            control1: CGPoint(x: 246, y: 42),
            control2: CGPoint(x: 266, y: 50)
        )
        // Right grip outer curve
        p.addCurve(
            to: CGPoint(x: 294, y: 170),
            control1: CGPoint(x: 288, y: 112),
            control2: CGPoint(x: 298, y: 146)
        )
        // Right grip bottom tip
        p.addCurve(
            to: CGPoint(x: 254, y: 194),
            control1: CGPoint(x: 290, y: 190),
            control2: CGPoint(x: 270, y: 202)
        )
        // Right grip inner curve to belly
        p.addCurve(
            to: CGPoint(x: 212, y: 162),
            control1: CGPoint(x: 236, y: 184),
            control2: CGPoint(x: 226, y: 168)
        )
        // Bottom belly
        p.addCurve(
            to: CGPoint(x: 108, y: 162),
            control1: CGPoint(x: 188, y: 156),
            control2: CGPoint(x: 132, y: 156)
        )
        // Left grip inner curve
        p.addCurve(
            to: CGPoint(x: 66, y: 194),
            control1: CGPoint(x: 94, y: 168),
            control2: CGPoint(x: 84, y: 184)
        )
        // Left grip bottom tip
        p.addCurve(
            to: CGPoint(x: 26, y: 170),
            control1: CGPoint(x: 50, y: 202),
            control2: CGPoint(x: 30, y: 190)
        )
        // Left grip outer curve
        p.addCurve(
            to: CGPoint(x: 46, y: 74),
            control1: CGPoint(x: 22, y: 146),
            control2: CGPoint(x: 32, y: 112)
        )
        // Left shoulder arc back to top
        p.addCurve(
            to: CGPoint(x: 106, y: 42),
            control1: CGPoint(x: 54, y: 50),
            control2: CGPoint(x: 74, y: 42)
        )
        p.closeSubpath()
        return p
    }

    private func drawTrigger(
        in context: inout GraphicsContext,
        rect: CGRect,
        value: Float,
        label: String,
        accent: Color
    ) {
        let clamped = CGFloat(min(max(value, 0), 1))
        let rounded = Path(roundedRect: rect, cornerRadius: 5)
        context.fill(rounded, with: .color(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.08)))

        if clamped > 0.01 {
            let fillRect = CGRect(
                x: rect.minX,
                y: rect.minY,
                width: rect.width * clamped,
                height: rect.height
            )
            var clipped = context
            clipped.clip(to: rounded)
            clipped.fill(Path(fillRect), with: .color(accent))
        }

        context.stroke(
            rounded,
            with: .color(clamped > 0.5 ? accent : Color.primary.opacity(0.22)),
            lineWidth: 1.0
        )

        context.draw(
            Text(label)
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(clamped > 0.45 ? Color.white : Color.primary.opacity(0.8)),
            at: CGPoint(x: rect.midX, y: rect.midY)
        )
    }

    private func drawBumper(
        in context: inout GraphicsContext,
        rect: CGRect,
        pressed: Bool,
        label: String,
        accent: Color
    ) {
        let path = Path(roundedRect: rect, cornerRadius: 7)
        context.fill(
            path,
            with: .color(pressed ? accent : (colorScheme == .dark ? Color(white: 0.28) : Color(white: 0.78)))
        )
        context.stroke(
            path,
            with: .color(pressed ? accent : Color.primary.opacity(0.18)),
            lineWidth: 1.0
        )
        context.draw(
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(pressed ? Color.white : Color.primary.opacity(0.85)),
            at: CGPoint(x: rect.midX, y: rect.midY)
        )
    }

    private func drawStick(
        in context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        x: Float,
        y: Float,
        clicked: Bool,
        deadzone: Float,
        label: String,
        accent: Color
    ) {
        let wellRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        let wellPath = Path(ellipseIn: wellRect)
        context.fill(
            wellPath,
            with: .color(colorScheme == .dark ? Color.black.opacity(0.45) : Color.black.opacity(0.10))
        )
        context.stroke(
            wellPath,
            with: .color(clicked ? accent : Color.primary.opacity(0.22)),
            lineWidth: clicked ? 2.5 : 1.1
        )

        // Crosshair axes
        var crosshair = Path()
        crosshair.move(to: CGPoint(x: center.x - radius + 3, y: center.y))
        crosshair.addLine(to: CGPoint(x: center.x + radius - 3, y: center.y))
        crosshair.move(to: CGPoint(x: center.x, y: center.y - radius + 3))
        crosshair.addLine(to: CGPoint(x: center.x, y: center.y + radius - 3))
        context.stroke(crosshair, with: .color(Color.primary.opacity(0.14)), lineWidth: 0.75)

        // Deadzone ring
        let clampedDZ = CGFloat(min(max(deadzone, 0), 0.9))
        if clampedDZ > 0.01 {
            let dzRadius = radius * 0.65 * clampedDZ + 2
            let dzPath = Path(
                ellipseIn: CGRect(
                    x: center.x - dzRadius,
                    y: center.y - dzRadius,
                    width: dzRadius * 2,
                    height: dzRadius * 2
                )
            )
            context.stroke(
                dzPath,
                with: .color(accent.opacity(0.55)),
                style: StrokeStyle(lineWidth: 1.0, dash: [2.5, 2.5])
            )
        }

        // Thumbstick cap
        let maxOffset = radius * 0.62
        let knobCenter = CGPoint(
            x: center.x + CGFloat(x) * maxOffset,
            y: center.y + CGFloat(y) * maxOffset
        )
        let knobRadius: CGFloat = clicked ? 11.5 : 12.5
        let knobPath = Path(
            ellipseIn: CGRect(
                x: knobCenter.x - knobRadius,
                y: knobCenter.y - knobRadius,
                width: knobRadius * 2,
                height: knobRadius * 2
            )
        )
        context.fill(
            knobPath,
            with: .color(clicked ? accent : (colorScheme == .dark ? Color(white: 0.36) : Color(white: 0.30)))
        )
        context.stroke(
            knobPath,
            with: .color(clicked ? Color.white.opacity(0.9) : Color.white.opacity(0.28)),
            lineWidth: clicked ? 1.8 : 1.0
        )

        context.draw(
            Text(clicked ? "\(label)3" : label)
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white),
            at: knobCenter
        )
    }

    private func drawDPad(
        in context: inout GraphicsContext,
        center: CGPoint,
        up: Bool,
        down: Bool,
        left: Bool,
        right: Bool,
        accent: Color
    ) {
        let armLength: CGFloat = 16
        let armWidth: CGFloat = 14
        let halfW = armWidth / 2
        let inactive = colorScheme == .dark ? Color(white: 0.30) : Color(white: 0.38)

        // Base center square
        let centerRect = CGRect(x: center.x - halfW, y: center.y - halfW, width: armWidth, height: armWidth)
        context.fill(Path(centerRect), with: .color(inactive.opacity(0.85)))

        let arms: [(CGRect, Bool)] = [
            (CGRect(x: center.x - halfW, y: center.y - halfW - armLength + 1, width: armWidth, height: armLength), up),
            (CGRect(x: center.x - halfW, y: center.y + halfW - 1, width: armWidth, height: armLength), down),
            (CGRect(x: center.x - halfW - armLength + 1, y: center.y - halfW, width: armLength, height: armWidth), left),
            (CGRect(x: center.x + halfW - 1, y: center.y - halfW, width: armLength, height: armWidth), right),
        ]

        for (rect, active) in arms {
            let path = Path(roundedRect: rect, cornerRadius: 3.5)
            context.fill(path, with: .color(active ? accent : inactive))
            context.stroke(
                path,
                with: .color(active ? Color.white.opacity(0.65) : Color.black.opacity(0.22)),
                lineWidth: 0.8
            )
        }
    }

    private func drawSystemPill(
        in context: inout GraphicsContext,
        center: CGPoint,
        pressed: Bool,
        label: String,
        accent: Color
    ) {
        let rect = CGRect(x: center.x - 13, y: center.y - 6.5, width: 26, height: 13)
        let path = Path(roundedRect: rect, cornerRadius: 6.5)
        context.fill(
            path,
            with: .color(pressed ? accent : (colorScheme == .dark ? Color(white: 0.30) : Color(white: 0.42)))
        )
        context.draw(
            Text(label)
                .font(.system(size: 6.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white),
            at: center
        )
    }

    private func drawHomeButton(
        in context: inout GraphicsContext,
        center: CGPoint,
        pressed: Bool,
        accent: Color
    ) {
        let r: CGFloat = 11
        let path = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        context.fill(
            path,
            with: .color(pressed ? accent : (colorScheme == .dark ? Color(white: 0.28) : Color(white: 0.40)))
        )
        context.stroke(
            path,
            with: .color(pressed ? Color.white.opacity(0.85) : accent.opacity(0.5)),
            lineWidth: pressed ? 1.8 : 1.2
        )
        context.draw(
            Text("H")
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white),
            at: center
        )
    }

    private func drawFaceButton(
        in context: inout GraphicsContext,
        center: CGPoint,
        label: String,
        pressed: Bool,
        color: Color
    ) {
        let r: CGFloat = pressed ? 10.5 : 11.5
        let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        let path = Path(ellipseIn: rect)

        if pressed {
            let glow = Path(ellipseIn: rect.insetBy(dx: -3, dy: -3))
            context.fill(glow, with: .color(color.opacity(0.32)))
        }

        context.fill(
            path,
            with: .color(pressed ? color : (colorScheme == .dark ? Color(white: 0.28) : Color(white: 0.34)))
        )
        context.stroke(
            path,
            with: .color(pressed ? Color.white.opacity(0.85) : color.opacity(0.8)),
            lineWidth: pressed ? 1.8 : 1.4
        )
        context.draw(
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(pressed ? Color.white : color),
            at: center
        )
    }
}

#Preview {
    HStack(spacing: 16) {
        GamepadVisualizerView(
            state: AppState.preview.player1,
            accentColor: .teal,
            deadzone: 0.08,
            playerLabel: "P1"
        )
        GamepadVisualizerView(
            state: .disconnected(interfaceNumber: 1),
            accentColor: .indigo,
            deadzone: 0.08,
            playerLabel: "P2"
        )
    }
    .padding()
    .frame(width: 760, height: 280)
}
