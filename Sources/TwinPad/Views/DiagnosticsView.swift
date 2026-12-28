import SwiftUI
import TwinPadCore

struct DiagnosticsView: View {
    @Environment(AppState.self) private var appState

    private var primaryDeviceName: String {
        appState.diagnostics.first?.productName ?? "Twin USB Joystick"
    }

    private var connectedCount: Int {
        appState.diagnostics.filter(\.connected).count
    }

    private var vendorHex: String {
        String(format: "0x%04X", appState.diagnostics.first?.vendorID ?? 0x20BC)
    }

    private var productHex: String {
        String(format: "0x%04X", appState.diagnostics.first?.productID ?? 0x5500)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("HID Diagnostics")
                        .font(.title2.weight(.semibold))
                    Text("Low-level IOKit USB receiver details, per-interface telemetry, and macOS entitlement constraints.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                usbSummaryCard
                interfaceTableCard
                reportLayoutCard
                sipExplanationCard
            }
            .padding(20)
        }
    }

    private var usbSummaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "cable.connector.horizontal")
                    .font(.title3)
                    .foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 1) {
                    Text(primaryDeviceName)
                        .font(.headline)
                    Text("USB VID \(vendorHex) • PID \(productHex) • Non-seizing IOHIDManager")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                StatusPill(
                    icon: connectedCount > 0 ? "checkmark.circle.fill" : "circle.dashed",
                    text: "\(connectedCount)/2 Interfaces Live",
                    tint: connectedCount > 0 ? .green : .secondary
                )
            }

            HStack(spacing: 10) {
                SummaryMetric(title: "Vendor ID", value: vendorHex)
                SummaryMetric(title: "Product ID", value: productHex)
                SummaryMetric(title: "Active IFs", value: "\(connectedCount) of 2")
                SummaryMetric(title: "Capture Mode", value: "kIOHIDOptionsTypeNone")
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

    private var interfaceTableCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("USB Interfaces (IF0 & IF1)", systemImage: "cpu")
                .font(.headline)

            if appState.diagnostics.isEmpty {
                Text("No matching 0x20BC:0x5500 gamepad interfaces enumerated yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                    GridRow {
                        Text("IF")
                            .frame(width: 40, alignment: .leading)
                        Text("Status")
                            .frame(width: 90, alignment: .leading)
                        Text("Registry ID")
                            .frame(minWidth: 100, alignment: .leading)
                        Text("Location ID")
                            .frame(minWidth: 92, alignment: .leading)
                        Text("Rate")
                            .frame(width: 68, alignment: .trailing)
                        Text("GC Supported")
                            .frame(minWidth: 110, alignment: .leading)
                        Text("Raw Hex")
                            .frame(minWidth: 170, alignment: .leading)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                    Divider()

                    ForEach(appState.diagnostics) { diag in
                        GridRow {
                            Text("IF\(diag.interfaceNumber)")
                                .font(.system(.subheadline, design: .monospaced).weight(.semibold))

                            HStack(spacing: 5) {
                                Circle()
                                    .fill(diag.connected ? Color.green : Color.secondary.opacity(0.45))
                                    .frame(width: 7, height: 7)
                                Text(diag.connected ? "Live" : "Offline")
                                    .font(.caption)
                            }

                            Text(diag.registryID == 0 ? "—" : String(format: "0x%llX", diag.registryID))
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)

                            Text(String(format: "0x%08X", diag.locationID))
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)

                            Text(diag.connected ? String(format: "%.0f Hz", diag.reportRateHz) : "—")
                                .font(.system(.caption, design: .monospaced).monospacedDigit())
                                .frame(width: 68, alignment: .trailing)

                            gcSupportedBadge(diag.gameControllerSupported)

                            Text(diag.rawHex.isEmpty ? "—" : diag.rawHex)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }

                        if diag.id != appState.diagnostics.last?.id {
                            Divider()
                                .opacity(0.45)
                        }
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
    private func gcSupportedBadge(_ value: Bool?) -> some View {
        switch value {
        case .some(true):
            StatusPill(icon: "checkmark.circle.fill", text: "Yes", tint: .green)
        case .some(false):
            StatusPill(icon: "xmark.circle.fill", text: "No", tint: .orange)
        case .none:
            StatusPill(icon: "questionmark.circle", text: "Unset", tint: .secondary)
        }
    }

    private var reportLayoutCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("9-Byte Input Report Layout", systemImage: "rectangle.split.3x1")
                .font(.headline)

            HStack(spacing: 8) {
                ByteFieldBox(bytes: "0–1", title: "Buttons", detail: "LE 15-bit (B1–B15)")
                ByteFieldBox(bytes: "2", title: "Hat", detail: "0–7 dir, 0x0F neutral")
                ByteFieldBox(bytes: "3–6", title: "Axes", detail: "LX, LY, RX, RY (128 ctr)")
                ByteFieldBox(bytes: "7–8", title: "Triggers", detail: "LT, RT (0–255 analog)")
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

    private var sipExplanationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(.blue)
                Text("Why Native System Settings GCController Isn't Created")
                    .font(.headline)
            }

            Text(
                "Creating a system-wide virtual HID gamepad visible in macOS System Settings → Game Controllers requires the restricted Apple entitlement com.apple.developer.hid.virtual.device backed by an Apple-issued provisioning profile. With System Integrity Protection (SIP) enabled, ad-hoc signed builds carrying restricted entitlements are rejected by AMFI at launch."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            Text(
                "TwinPad intentionally stays zero-entitlement and non-seizing: it reads IF0 and IF1 directly through IOHIDManager, then exposes two clean Standard Gamepads through the localhost WebSocket bridge (Chrome extension + Unity script) and an optional Accessibility-gated keyboard mapper."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.blue.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.blue.opacity(0.25), lineWidth: 1)
        )
    }
}

private struct SummaryMetric: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.caption, design: .monospaced).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}

private struct ByteFieldBox: View {
    let bytes: String
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("BYTES \(bytes)")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.teal)
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}

#Preview {
    DiagnosticsView()
        .environment(AppState.preview)
        .frame(width: 900, height: 700)
}
