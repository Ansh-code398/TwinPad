import AppKit
import SwiftUI
import TwinPadCore

struct ControllersView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerBar

                HStack(alignment: .top, spacing: 16) {
                    ControllerCardView(
                        playerIndex: 0,
                        title: "Player 1",
                        badgeText: "P1",
                        accentColor: .teal,
                        state: appState.player1,
                        deadzone: appState.profile.stickSettings.deadzone,
                        onCalibrate: { appState.startCalibration(forPlayer: 0) }
                    )

                    ControllerCardView(
                        playerIndex: 1,
                        title: "Player 2",
                        badgeText: "P2",
                        accentColor: .indigo,
                        state: appState.player2,
                        deadzone: appState.profile.stickSettings.deadzone,
                        onCalibrate: { appState.startCalibration(forPlayer: 1) }
                    )
                }

                outputBridgeFooter
            }
            .padding(20)
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Live Controllers")
                    .font(.title2.weight(.semibold))
                Text(
                    appState.profile.swapPlayers
                        ? "Swapped order active: IF1 → Player 1, IF0 → Player 2"
                        : "Default order: IF0 → Player 1, IF1 → Player 2"
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

            Spacer()

            if appState.profile.swapPlayers {
                StatusPill(
                    icon: "arrow.left.arrow.right",
                    text: "Swapped",
                    tint: .orange
                )
            }

            Button {
                appState.toggleSwapPlayers()
            } label: {
                Label("Swap P1 ↔ P2", systemImage: "arrow.left.arrow.right")
            }
            .buttonStyle(.borderedProminent)
            .tint(.teal)
        }
    }

    private var outputBridgeFooter: some View {
        HStack(spacing: 10) {
            Text("Output Bridges")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            StatusPill(
                icon: "keyboard",
                text: appState.keyboardMapperEnabled
                    ? (appState.accessibilityTrusted ? "Keyboard ON" : "Keyboard Needs Trust")
                    : "Keyboard OFF",
                tint: appState.keyboardMapperEnabled
                    ? (appState.accessibilityTrusted ? .green : .orange)
                    : .secondary
            )

            StatusPill(
                icon: "network",
                text: appState.webSocketEnabled
                    ? "WS :\(appState.profile.webSocketPort) • \(appState.wsClientCount) client\(appState.wsClientCount == 1 ? "" : "s")"
                    : "WS Bridge OFF",
                tint: appState.webSocketEnabled ? .blue : .secondary
            )

            StatusPill(
                icon: "circle.dotted",
                text: "Deadzone \(Int((appState.profile.stickSettings.deadzone * 100).rounded()))%",
                tint: .secondary
            )

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        )
    }
}

private struct ControllerCardView: View {
    let playerIndex: Int
    let title: String
    let badgeText: String
    let accentColor: Color
    let state: StandardGamepadState
    let deadzone: Float
    let onCalibrate: () -> Void

    @State private var copiedHex = false

    private var pressedButtons: [StandardButton] {
        StandardButton.allCases.filter { button in
            guard button.rawValue < state.buttons.count else { return false }
            return state.buttons[button.rawValue] > 0.5
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text(badgeText)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(state.connected ? accentColor : .secondary))

                Text(title)
                    .font(.headline)

                Spacer()

                HStack(spacing: 5) {
                    Circle()
                        .fill(state.connected ? Color.green : Color.secondary.opacity(0.5))
                        .frame(width: 7, height: 7)
                    Text(state.connected ? "Connected" : "Disconnected")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(state.connected ? .primary : .secondary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(state.connected ? Color.green.opacity(0.14) : Color.secondary.opacity(0.12))
                )
            }

            GamepadVisualizerView(
                state: state,
                accentColor: accentColor,
                deadzone: deadzone,
                playerLabel: badgeText
            )
            .frame(maxWidth: .infinity)
            .aspectRatio(1.55, contentMode: .fit)

            HStack(spacing: 8) {
                TelemetryChip(label: "IF", value: "IF\(state.interfaceNumber)")
                TelemetryChip(
                    label: "RATE",
                    value: state.connected ? String(format: "%.0f Hz", state.reportRateHz) : "— Hz"
                )
                TelemetryChip(
                    label: "MASK",
                    value: String(format: "0x%04X", state.rawButtonsMask)
                )
                TelemetryChip(
                    label: "HAT",
                    value: String(format: "0x%02X", state.rawHat)
                )
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("RAW 9-BYTE REPORT")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(state.rawHex.isEmpty ? "—" : state.rawHex)
                        .font(.system(.caption, design: .monospaced).weight(.medium))
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 4)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(state.rawHex, forType: .string)
                    copiedHex = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.2))
                        copiedHex = false
                    }
                } label: {
                    Image(systemName: copiedHex ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Copy raw hex report")
                .disabled(state.rawHex.isEmpty)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.65))
            )

            HStack(spacing: 6) {
                Text("Active:")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                if pressedButtons.isEmpty {
                    Text("Neutral")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(pressedButtons) { button in
                                Text(button.shortLabel)
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(accentColor.opacity(0.15)))
                            }
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .frame(height: 20)

            Divider()

            HStack {
                Text("Slot \(playerIndex + 1)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: onCalibrate) {
                    Label("Calibrate \(badgeText)", systemImage: "scope")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    state.connected ? accentColor.opacity(0.35) : Color(nsColor: .separatorColor).opacity(0.6),
                    lineWidth: 1
                )
        )
    }
}

private struct TelemetryChip: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.caption, design: .monospaced).weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}

struct StatusPill: View {
    let icon: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
            Text(text)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(tint.opacity(0.12)))
    }
}

#Preview {
    ControllersView()
        .environment(AppState.preview)
        .frame(width: 900, height: 680)
}
