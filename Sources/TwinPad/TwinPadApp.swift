import AppKit
import SwiftUI
import TwinPadCore

private extension Notification.Name {
    static let twinPadOpenWindow = Notification.Name("com.local.twinpad.openWindow")
}

@MainActor
final class TwinPadAppDelegate: NSObject, NSApplicationDelegate {
    let appState = AppState()
    let launchedInBackground = CommandLine.arguments.contains("--background")

    private var hasStarted = false
    private var isDuplicateInstance = false
    private var suppressInitialWindow = CommandLine.arguments.contains("--background")
    private weak var mainWindow: NSWindow?
    private var openWindowHandler: (() -> Void)?
    private var observers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []

    func startOnce() {
        guard !hasStarted, !isDuplicateInstance else { return }
        hasStarted = true
        appState.start()
        appState.refreshLaunchAtLoginStatus()
    }

    func registerOpenWindowAction(_ action: @escaping () -> Void) {
        openWindowHandler = action
    }

    func attachMainWindow(_ window: NSWindow) {
        mainWindow = window
        if suppressInitialWindow {
            window.alphaValue = 0
            window.orderOut(nil)
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func showMainWindow() {
        suppressInitialWindow = false
        NSApp.setActivationPolicy(.regular)
        openWindowHandler?()
        if let window = mainWindow {
            window.alphaValue = 1
            window.makeKeyAndOrderFront(nil)
        } else {
            for window in NSApp.windows where window.title == "TwinPad" {
                window.alphaValue = 1
                window.makeKeyAndOrderFront(nil)
            }
        }
        NSApp.activate()
        appState.refreshLaunchAtLoginStatus()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        if launchedInBackground {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard enforceSingleInstance() else { return }

        if launchedInBackground {
            NSApp.setActivationPolicy(.accessory)
        }

        installObservers()
        startOnce()

        if suppressInitialWindow {
            Task { @MainActor [weak self] in
                guard let self, self.suppressInitialWindow else { return }
                for window in NSApp.windows where window.title == "TwinPad" {
                    self.mainWindow = window
                    window.alphaValue = 0
                    window.orderOut(nil)
                }
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !appState.profile.keepRunningInBackground
    }

    func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self)
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        for observer in distributedObservers {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
        distributedObservers.removeAll()

        if hasStarted {
            appState.shutdown()
        }
    }

    private func enforceSingleInstance() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return true }
        let currentPID = NSRunningApplication.current.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != currentPID }

        guard !others.isEmpty else { return true }

        isDuplicateInstance = true
        if !launchedInBackground {
            DistributedNotificationCenter.default().postNotificationName(
                .twinPadOpenWindow,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            others.first?.activate()
        }
        NSApp.terminate(nil)
        return false
    }

    private func installObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: nil
        )

        let activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.appState.refreshLaunchAtLoginStatus()
            }
        }
        observers.append(activeObserver)

        let reopenObserver = DistributedNotificationCenter.default().addObserver(
            forName: .twinPadOpenWindow,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.showMainWindow()
            }
        }
        distributedObservers.append(reopenObserver)
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        let closedWindowID = window.windowNumber
        Task { @MainActor [weak self] in
            self?.handleWindowClosed(windowNumber: closedWindowID)
        }
    }

    private func handleWindowClosed(windowNumber: Int) {
        guard let mainWindow, mainWindow.windowNumber == windowNumber else { return }
        guard !suppressInitialWindow else { return }

        if appState.profile.keepRunningInBackground {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.terminate(nil)
        }
    }
}

private struct MainWindowBridge: NSViewRepresentable {
    let onWindowAvailable: @MainActor (NSWindow) -> Void

    func makeNSView(context: Context) -> BridgeView {
        let view = BridgeView()
        view.onWindowAvailable = onWindowAvailable
        return view
    }

    func updateNSView(_ nsView: BridgeView, context: Context) {
        nsView.onWindowAvailable = onWindowAvailable
        if let window = nsView.window {
            onWindowAvailable(window)
        }
    }

    final class BridgeView: NSView {
        var onWindowAvailable: (@MainActor (NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                onWindowAvailable?(window)
            }
        }
    }
}

@main
struct TwinPadApp: App {
    @NSApplicationDelegateAdaptor(TwinPadAppDelegate.self) private var appDelegate

    var body: some Scene {
        mainWindowScene

        MenuBarExtra {
            TwinPadMenuBarContent(
                onOpenMainWindow: { openWindow in
                    appDelegate.registerOpenWindowAction { openWindow(id: "main") }
                    appDelegate.showMainWindow()
                }
            )
            .environment(appDelegate.appState)
        } label: {
            TwinPadMenuBarLabel(appDelegate: appDelegate)
                .environment(appDelegate.appState)
        }
        .menuBarExtraStyle(.menu)
    }

    private var mainWindowScene: some Scene {
        Window("TwinPad", id: "main") {
            MainWindowHostView(appDelegate: appDelegate)
                .environment(appDelegate.appState)
        }
        .defaultSize(width: 1080, height: 740)
        .windowResizability(.contentMinSize)
    }
}

private struct MainWindowHostView: View {
    let appDelegate: TwinPadAppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        MainWindowView()
            .frame(minWidth: 900, minHeight: 640)
            .background(
                MainWindowBridge { window in
                    appDelegate.attachMainWindow(window)
                }
            )
            .onAppear {
                appDelegate.registerOpenWindowAction { openWindow(id: "main") }
                appDelegate.startOnce()
            }
    }
}

private struct TwinPadMenuBarLabel: View {
    let appDelegate: TwinPadAppDelegate
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow

    private var iconName: String {
        (appState.player1.connected || appState.player2.connected)
            ? "gamecontroller.fill"
            : "gamecontroller"
    }

    private var accessibilityText: String {
        let p1 = appState.player1.connected ? "connected" : "disconnected"
        let p2 = appState.player2.connected ? "connected" : "disconnected"
        return "TwinPad — Player 1 \(p1), Player 2 \(p2)"
    }

    var body: some View {
        Image(systemName: iconName)
            .symbolRenderingMode(.hierarchical)
            .accessibilityLabel(accessibilityText)
            .onAppear {
                appDelegate.registerOpenWindowAction { openWindow(id: "main") }
            }
    }
}

private struct TwinPadMenuBarContent: View {
    let onOpenMainWindow: (OpenWindowAction) -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Section("Controllers") {
            Label {
                Text(statusLine(label: "P1", state: appState.player1))
            } icon: {
                Image(systemName: appState.player1.connected ? "circle.fill" : "circle")
            }

            Label {
                Text(statusLine(label: "P2", state: appState.player2))
            } icon: {
                Image(systemName: appState.player2.connected ? "circle.fill" : "circle")
            }
        }

        Divider()

        Section("Quick Controls") {
            Toggle(
                "Keyboard Mapper",
                isOn: Binding(
                    get: { appState.keyboardMapperEnabled },
                    set: { appState.setKeyboardMapperEnabled($0) }
                )
            )

            Toggle(
                "WebSocket Bridge (127.0.0.1:\(appState.profile.webSocketPort))",
                isOn: Binding(
                    get: { appState.webSocketEnabled },
                    set: { appState.setWebSocketEnabled($0) }
                )
            )

            Toggle(
                "Swap P1 ↔ P2",
                isOn: Binding(
                    get: { appState.profile.swapPlayers },
                    set: { _ in appState.toggleSwapPlayers() }
                )
            )
        }

        Divider()

        Section("Startup & Background") {
            Text(appState.launchAtLoginStatus.displayText)

            Toggle(
                "Launch at Login (Background)",
                isOn: Binding(
                    get: { appState.launchAtLoginEnabled },
                    set: { appState.setLaunchAtLogin($0) }
                )
            )

            Button("Login Items Settings…") {
                appState.openLoginItemsSettings()
            }
        }

        Divider()

        Button("Release All Keys") {
            appState.releaseAllKeys()
        }

        Button("Open TwinPad Window") {
            onOpenMainWindow(openWindow)
        }

        Divider()

        Button("Quit TwinPad") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private func statusLine(label: String, state: StandardGamepadState) -> String {
        if state.connected {
            return "\(label): Connected (IF\(state.interfaceNumber), \(String(format: "%.0f", state.reportRateHz)) Hz)"
        }
        return "\(label): Disconnected"
    }
}
