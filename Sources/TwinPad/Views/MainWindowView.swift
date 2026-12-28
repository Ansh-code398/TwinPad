import SwiftUI
import TwinPadCore

enum TwinPadTab: String, CaseIterable, Identifiable, Hashable {
    case controllers
    case mapping
    case bridges
    case diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .controllers: return "Controllers"
        case .mapping: return "Mapping"
        case .bridges: return "Bridges"
        case .diagnostics: return "Diagnostics"
        }
    }

    var systemImage: String {
        switch self {
        case .controllers: return "gamecontroller.fill"
        case .mapping: return "slider.horizontal.3"
        case .bridges: return "network"
        case .diagnostics: return "stethoscope"
        }
    }
}

struct MainWindowView: View {
    @Environment(AppState.self) private var appState
    @State private var selectedTab: TwinPadTab = .controllers

    var body: some View {
        @Bindable var bindableAppState = appState

        NavigationSplitView {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [.teal, .indigo],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 28, height: 28)
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text("TwinPad")
                            .font(.headline)
                        Text("Dual USB Receiver")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)

                List(TwinPadTab.allCases, selection: $selectedTab) { tab in
                    Label(tab.title, systemImage: tab.systemImage)
                        .tag(tab)
                }
                .listStyle(.sidebar)

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    SidebarStatusRow(
                        label: "P1",
                        color: .teal,
                        connected: appState.player1.connected,
                        interfaceNumber: appState.player1.interfaceNumber
                    )
                    SidebarStatusRow(
                        label: "P2",
                        color: .indigo,
                        connected: appState.player2.connected,
                        interfaceNumber: appState.player2.interfaceNumber
                    )
                }
                .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 245)
        } detail: {
            Group {
                switch selectedTab {
                case .controllers:
                    ControllersView()
                case .mapping:
                    MappingSettingsView()
                case .bridges:
                    BridgesView()
                case .diagnostics:
                    DiagnosticsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .navigationTitle(selectedTab.title)
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(item: $bindableAppState.calibrationSession) { session in
            CalibrationSheetView(initialSession: session)
                .environment(appState)
        }
    }
}

private struct SidebarStatusRow: View {
    let label: String
    let color: Color
    let connected: Bool
    let interfaceNumber: Int

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(connected ? color : Color.secondary.opacity(0.4))
                .frame(width: 8, height: 8)
            Text(label)
                .font(.caption.weight(.semibold))
            Text("IF\(interfaceNumber)")
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
            Spacer()
            Text(connected ? "Live" : "Offline")
                .font(.caption2)
                .foregroundStyle(connected ? .primary : .secondary)
        }
    }
}

#Preview {
    MainWindowView()
        .environment(AppState.preview)
        .frame(width: 1020, height: 700)
}
