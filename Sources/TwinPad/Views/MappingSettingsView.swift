import SwiftUI
import TwinPadCore

struct MappingSettingsView: View {
    @Environment(AppState.self) private var appState

    private let rawBitChoices = Array(0..<15)

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerBar
                    stickSettingsCard
                    buttonAndKeyMapCard
                }
                .padding(20)
                .padding(.bottom, appState.saveStatusMessage == nil ? 0 : 48)
            }

            if let message = appState.saveStatusMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(message)
                        .font(.callout.weight(.medium))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.28), value: appState.saveStatusMessage)
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Mapping & Stick Tuning")
                    .font(.title2.weight(.semibold))
                Text("Configure raw HID button assignments, deadzones, and per-player keyboard bindings.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Reset Defaults") {
                appState.resetProfileToDefaults()
            }
            .buttonStyle(.bordered)

            Button {
                appState.saveProfile()
            } label: {
                Label("Save Profile", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.borderedProminent)
            .tint(.teal)
        }
    }

    private var stickSettingsCard: some View {
        @Bindable var bindableAppState = appState

        return VStack(alignment: .leading, spacing: 14) {
            Label("Sticks, Triggers & D-Pad", systemImage: "dot.circle.and.hand.point.up.left.fill")
                .font(.headline)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Stick Deadzone")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text(String(format: "%.2f (%d%%)", appState.profile.stickSettings.deadzone, Int((appState.profile.stickSettings.deadzone * 100).rounded())))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: $bindableAppState.profile.stickSettings.deadzone,
                    in: Float(0)...Float(0.45),
                    step: Float(0.01)
                )
                .tint(.teal)
            }

            Divider()

            HStack(spacing: 24) {
                Toggle("Invert LX", isOn: $bindableAppState.profile.stickSettings.invertLX)
                Toggle("Invert LY", isOn: $bindableAppState.profile.stickSettings.invertLY)
                Toggle("Invert RX", isOn: $bindableAppState.profile.stickSettings.invertRX)
                Toggle("Invert RY", isOn: $bindableAppState.profile.stickSettings.invertRY)
                Spacer()
            }
            .toggleStyle(.checkbox)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle(
                    "Mirror D-pad to Left Stick when stick is centered",
                    isOn: $bindableAppState.profile.stickSettings.mirrorDpadToLeftStick
                )
                Toggle(
                    "Use analog triggers (LT/RT bytes 7–8) when active",
                    isOn: $bindableAppState.profile.stickSettings.useAnalogTriggersIfActive
                )
                HStack(spacing: 24) {
                    Toggle("P1 Stick → D-Pad Keys", isOn: $bindableAppState.profile.stickToDpadKeysP1)
                    Toggle("P2 Stick → D-Pad Keys", isOn: $bindableAppState.profile.stickToDpadKeysP2)
                    Spacer()
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        )
    }

    private var buttonAndKeyMapCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Button & Keyboard Map (17 Standard Buttons)", systemImage: "keyboard")
                    .font(.headline)
                Spacer()
                Menu("Calibrate") {
                    Button("Calibrate Player 1") { appState.startCalibration(forPlayer: 0) }
                    Button("Calibrate Player 2") { appState.startCalibration(forPlayer: 1) }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow {
                    Text("Standard Button")
                        .frame(minWidth: 130, alignment: .leading)
                    Text("Raw HID Input")
                        .frame(minWidth: 130, alignment: .leading)
                    Text("P1 Keyboard Key")
                        .frame(minWidth: 135, alignment: .leading)
                    Text("P2 Keyboard Key")
                        .frame(minWidth: 135, alignment: .leading)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)

                Divider()

                ForEach(StandardButton.allCases) { button in
                    GridRow {
                        HStack(spacing: 8) {
                            Text(button.shortLabel)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.teal)
                                .frame(width: 34)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.teal.opacity(0.12)))
                            Text(button.displayName)
                                .font(.subheadline)
                                .lineLimit(1)
                        }

                        rawInputCell(for: button)

                        keyPicker(player: 0, button: button)

                        keyPicker(player: 1, button: button)
                    }
                    .padding(.vertical, 2)

                    if button != StandardButton.allCases.last {
                        Divider()
                            .opacity(0.45)
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func rawInputCell(for button: StandardButton) -> some View {
        if isDpad(button) {
            HStack(spacing: 5) {
                Image(systemName: "dpad.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("Hat Switch")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.secondary.opacity(0.1)))
        } else {
            let currentBit = assignedRawBit(for: button)
            Picker(
                "Raw input for \(button.displayName)",
                selection: Binding<Int>(
                    get: { currentBit ?? -1 },
                    set: { newValue in
                        if rawBitChoices.contains(newValue) {
                            appState.captureRawButton(for: button, rawBit: newValue)
                        }
                    }
                )
            ) {
                if currentBit == nil {
                    Text("Unmapped").tag(-1)
                }
                ForEach(rawBitChoices, id: \.self) { bit in
                    Text("B\(bit + 1) (bit \(bit))").tag(bit)
                }
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(maxWidth: 140)
        }
    }

    private func keyPicker(player: Int, button: StandardButton) -> some View {
        let bindingsMap = player == 0 ? appState.profile.player1Keys : appState.profile.player2Keys
        let currentBinding = bindingsMap[button]
        let selectedKeyCode = currentBinding?.keyCode ?? MacKeyCodes.allChoices.first?.keyCode ?? 0

        return Picker(
            "Player \(player + 1) key for \(button.displayName)",
            selection: Binding<UInt16>(
                get: { selectedKeyCode },
                set: { newCode in
                    let binding = MacKeyCodes.allChoices.first(where: { $0.keyCode == newCode })
                        ?? KeyBinding(keyCode: newCode, label: MacKeyCodes.label(for: newCode))
                    appState.setKeyBinding(player: player, button: button, binding: binding)
                }
            )
        ) {
            if !MacKeyCodes.allChoices.contains(where: { $0.keyCode == selectedKeyCode }),
               let currentBinding {
                Text(currentBinding.label).tag(currentBinding.keyCode)
            }
            ForEach(MacKeyCodes.allChoices, id: \.keyCode) { choice in
                Text(choice.label).tag(choice.keyCode)
            }
        }
        .labelsHidden()
        .controlSize(.small)
        .frame(maxWidth: 145)
    }

    private func assignedRawBit(for button: StandardButton) -> Int? {
        appState.profile.buttonMap
            .first(where: { $0.value == button })?
            .key
    }

    private func isDpad(_ button: StandardButton) -> Bool {
        switch button {
        case .dpadUp, .dpadDown, .dpadLeft, .dpadRight:
            return true
        default:
            return false
        }
    }
}

#Preview {
    MappingSettingsView()
        .environment(AppState.preview)
        .frame(width: 900, height: 760)
}
