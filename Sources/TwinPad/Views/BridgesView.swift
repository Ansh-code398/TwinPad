import AppKit
import SwiftUI
import TwinPadCore

struct BridgesView: View {
    @Environment(AppState.self) private var appState
    @State private var copiedEndpoint = false

    private var wsEndpoint: String {
        "ws://127.0.0.1:\(appState.profile.webSocketPort)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Output Bridges")
                        .font(.title2.weight(.semibold))
                    Text("Route dual controller inputs to macOS keyboard events, Chrome Web Gamepad API, and Unity.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                startupAndBackgroundSection
                keyboardMapperSection
                webSocketBridgeSection
            }
            .padding(20)
        }
        .onAppear {
            appState.refreshLaunchAtLoginStatus()
        }
    }

    private var startupAndBackgroundSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Label("Startup & Background Activity", systemImage: "power.circle.fill")
                    .font(.headline)

                Spacer()

                launchAtLoginBadge
            }

            HStack(spacing: 12) {
                Toggle(
                    "Launch at Login (Background)",
                    isOn: Binding(
                        get: { appState.launchAtLoginEnabled },
                        set: { appState.setLaunchAtLogin($0) }
                    )
                )
                .toggleStyle(.switch)

                Spacer()

                StatusPill(
                    icon: appState.isInstalledInApplications ? "app.badge.checkmark" : "hammer.fill",
                    text: appState.isInstalledInApplications
                        ? "Installed in /Applications"
                        : "Running from Scratch Build",
                    tint: appState.isInstalledInApplications ? .teal : .orange
                )
            }

            Toggle(
                "Keep Running in Background When Window Closes",
                isOn: Binding(
                    get: { appState.profile.keepRunningInBackground },
                    set: { appState.setKeepRunningInBackground($0) }
                )
            )
            .toggleStyle(.switch)

            Text("When enabled, closing the TwinPad window hides the Dock icon while keeping the menu bar utility and localhost WebSocket bridge active. Background login launches pass --background via ~/Library/LaunchAgents/com.local.twinpad.plist.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            HStack(spacing: 10) {
                Button {
                    appState.refreshLaunchAtLoginStatus()
                } label: {
                    Label("Refresh Status", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    appState.openLoginItemsSettings()
                } label: {
                    Label("Open Login Items Settings…", systemImage: "gearshape")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()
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
    private var launchAtLoginBadge: some View {
        switch appState.launchAtLoginStatus {
        case .enabledViaSMAppService, .enabledViaLaunchAgent:
            StatusPill(
                icon: "checkmark.circle.fill",
                text: appState.launchAtLoginStatus.displayText,
                tint: .green
            )
        case .requiresApproval:
            StatusPill(
                icon: "exclamationmark.triangle.fill",
                text: appState.launchAtLoginStatus.displayText,
                tint: .orange
            )
        case .disabled:
            StatusPill(
                icon: "moon.zzz",
                text: appState.launchAtLoginStatus.displayText,
                tint: .secondary
            )
        case .error:
            StatusPill(
                icon: "xmark.octagon.fill",
                text: appState.launchAtLoginStatus.displayText,
                tint: .red
            )
        }
    }

    private var keyboardMapperSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Label("Keyboard Mapper", systemImage: "keyboard.fill")
                    .font(.headline)

                Spacer()

                Toggle(
                    "Enable Keyboard Mapper",
                    isOn: Binding(
                        get: { appState.keyboardMapperEnabled },
                        set: { appState.setKeyboardMapperEnabled($0) }
                    )
                )
                .toggleStyle(.switch)
                .labelsHidden()
            }

            Text("Emits keyDown / keyUp CGEvents for Player 1 and Player 2 without key-repeat spam. Held keys are released automatically on disable, disconnect, swap, or quit.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            HStack(spacing: 12) {
                StatusPill(
                    icon: appState.accessibilityTrusted ? "checkmark.shield.fill" : "exclamationmark.triangle.fill",
                    text: appState.accessibilityTrusted ? "Accessibility Trusted" : "Accessibility Not Trusted",
                    tint: appState.accessibilityTrusted ? .green : .orange
                )

                Button {
                    appState.refreshAccessibilityStatus()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    appState.openAccessibilitySettings()
                } label: {
                    Label("Open Accessibility Settings", systemImage: "gearshape")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button(role: .destructive) {
                    appState.releaseAllKeys()
                } label: {
                    Label("Release All Keys", systemImage: "eject")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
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

    private var webSocketBridgeSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Label("Chrome & Unity Bridge", systemImage: "network")
                    .font(.headline)

                Spacer()

                Toggle(
                    "Enable WebSocket Bridge",
                    isOn: Binding(
                        get: { appState.webSocketEnabled },
                        set: { appState.setWebSocketEnabled($0) }
                    )
                )
                .toggleStyle(.switch)
                .labelsHidden()
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("LOCALHOST ENDPOINT")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text(wsEndpoint)
                        .font(.system(.callout, design: .monospaced).weight(.semibold))
                        .textSelection(.enabled)
                }

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(wsEndpoint, forType: .string)
                    copiedEndpoint = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.2))
                        copiedEndpoint = false
                    }
                } label: {
                    Image(systemName: copiedEndpoint ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Copy WebSocket endpoint")

                Spacer()

                StatusPill(
                    icon: appState.webSocketEnabled ? "dot.radiowaves.left.and.right" : "slash.circle",
                    text: appState.wsStatusText,
                    tint: appState.webSocketEnabled ? .blue : .secondary
                )

                StatusPill(
                    icon: "person.2.fill",
                    text: "\(appState.wsClientCount) client\(appState.wsClientCount == 1 ? "" : "s")",
                    tint: appState.wsClientCount > 0 ? .green : .secondary
                )
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.65))
            )

            HStack(spacing: 10) {
                Button {
                    appState.revealChromeExtensionInFinder()
                } label: {
                    Label("Reveal Chrome Extension Folder", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .disabled(appState.chromeExtensionPath == nil)

                Button {
                    appState.openGamepadTestPage()
                } label: {
                    Label("Open Gamepad Test Page", systemImage: "safari")
                }
                .buttonStyle(.bordered)
                .disabled(appState.gamepadTestPagePath == nil)

                Button {
                    appState.revealUnityScriptInFinder()
                } label: {
                    Label("Reveal Unity Script (TwinPadBridge.cs)", systemImage: "curlybraces")
                }
                .buttonStyle(.bordered)
                .disabled(appState.unityScriptPath == nil)

                Spacer()
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Unpacked Chrome Extension Setup")
                    .font(.subheadline.weight(.semibold))

                setupStep(number: 1, text: "Click \"Reveal Chrome Extension Folder\" above to locate ChromeExtension.")
                setupStep(number: 2, text: "In Chrome, open chrome://extensions and turn on Developer mode.")
                setupStep(number: 3, text: "Click \"Load unpacked\" and select the ChromeExtension folder.")
                setupStep(number: 4, text: "Open the Gamepad Test Page or enable your target site from the extension popup.")
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                pathRow(label: "Chrome Extension", path: appState.chromeExtensionPath)
                pathRow(label: "Gamepad Test Page", path: appState.gamepadTestPagePath)
                pathRow(label: "Unity Script", path: appState.unityScriptPath)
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

    private func setupStep(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(number)")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(.teal)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.teal.opacity(0.14)))
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func pathRow(label: String, path: String?) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 112, alignment: .leading)
            Text(path ?? "Not found in bundle or working directory")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(path == nil ? .tertiary : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
    }
}

#Preview {
    BridgesView()
        .environment(AppState.preview)
        .frame(width: 900, height: 820)
}
