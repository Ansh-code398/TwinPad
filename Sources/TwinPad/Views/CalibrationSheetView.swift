import SwiftUI
import TwinPadCore

struct CalibrationSheetView: View {
    let initialSession: CalibrationSession
    @Environment(AppState.self) private var appState

    private var session: CalibrationSession {
        appState.calibrationSession ?? initialSession
    }

    private var progressValue: Double {
        let total = max(session.steps.count, 1)
        if session.isComplete {
            return Double(total)
        }
        return Double(min(session.currentStepIndex, total))
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 98), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Calibrate Player \(session.playerIndex + 1)")
                        .font(.title2.weight(.semibold))
                    Text("Press each requested button on Interface IF\(session.interfaceNumber) to learn its raw HID bit.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text(
                    session.isComplete
                        ? "Complete"
                        : "Step \(min(session.currentStepIndex + 1, session.steps.count)) of \(session.steps.count)"
                )
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(session.isComplete ? .green : .teal)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill((session.isComplete ? Color.green : Color.teal).opacity(0.14))
                )
            }

            ProgressView(
                value: progressValue,
                total: Double(max(session.steps.count, 1))
            )
            .tint(session.isComplete ? .green : .teal)

            // Active prompt card
            promptCard

            // Step status grid
            VStack(alignment: .leading, spacing: 8) {
                Text("Recorded Assignments (\(session.recordedMap.count)/\(session.steps.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: gridColumns, spacing: 8) {
                    ForEach(Array(session.steps.enumerated()), id: \.element.id) { idx, step in
                        stepChip(index: idx, button: step)
                    }
                }
            }

            Spacer(minLength: 4)

            Divider()

            // Footer controls
            HStack(spacing: 10) {
                Button("Cancel", role: .cancel) {
                    appState.cancelCalibration()
                }
                .keyboardShortcut(.cancelAction)

                Button("Reset") {
                    appState.resetCalibration()
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    appState.previousCalibrationStep()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .buttonStyle(.bordered)
                .disabled(session.currentStepIndex == 0)

                Button("Skip") {
                    appState.skipCalibrationStep()
                }
                .buttonStyle(.bordered)
                .disabled(session.isComplete)

                Button {
                    appState.applyCalibrationAndSave()
                } label: {
                    Label("Apply & Save", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .tint(session.isComplete ? .green : .teal)
                .disabled(session.recordedMap.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 560, height: 470)
    }

    @ViewBuilder
    private var promptCard: some View {
        VStack(spacing: 10) {
            if session.isComplete {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(.green)
                Text("All Steps Finished")
                    .font(.headline)
                Text("Review the recorded raw bit assignments below, then click Apply & Save.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else if let prompt = session.currentPrompt {
                Text(prompt.shortLabel)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.teal))

                Text("Press \(prompt.displayName)")
                    .font(.title.weight(.semibold))

                Text("Waiting for a button press on IF\(session.interfaceNumber)…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Ready to Calibrate")
                    .font(.headline)
            }

            HStack(spacing: 6) {
                Text("Last Captured Raw Bit:")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let bit = session.lastCapturedRawBit {
                    Text("B\(bit + 1) (bit \(bit))")
                        .font(.system(.caption, design: .monospaced).weight(.bold))
                        .foregroundStyle(.teal)
                } else {
                    Text("None yet")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.primary.opacity(0.05)))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    session.isComplete ? Color.green.opacity(0.35) : Color.teal.opacity(0.35),
                    lineWidth: 1
                )
        )
    }

    private func stepChip(index: Int, button: StandardButton) -> some View {
        let isCurrent = !session.isComplete && index == session.currentStepIndex
        let mappedBit = session.recordedMap.first(where: { $0.value == button })?.key

        return HStack(spacing: 4) {
            Text(button.shortLabel)
                .font(.system(size: 11, weight: .bold, design: .rounded))
            Spacer(minLength: 2)
            if let mappedBit {
                Text("B\(mappedBit + 1)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.teal)
            } else {
                Text("—")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isCurrent
                        ? Color.teal.opacity(0.18)
                        : (mappedBit != nil ? Color.primary.opacity(0.06) : Color.primary.opacity(0.025))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isCurrent ? Color.teal : Color.clear, lineWidth: 1.5)
        )
    }
}

private struct CalibrationSheetPreviewHost: View {
    private let state: AppState = {
        let previewState = AppState.preview
        previewState.startCalibration(forPlayer: 0)
        return previewState
    }()

    var body: some View {
        if let session = state.calibrationSession {
            CalibrationSheetView(initialSession: session)
                .environment(state)
        } else {
            Text("Preview unavailable")
                .padding()
        }
    }
}

#Preview {
    CalibrationSheetPreviewHost()
}
