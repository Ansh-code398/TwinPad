import AppKit
import ApplicationServices
import Foundation
import Observation

@MainActor
@Observable
public final class AppState {
    public var player1: StandardGamepadState
    public var player2: StandardGamepadState
    public var profile: ControllerProfile
    public var diagnostics: [InterfaceDiagnostic]
    public var keyboardMapperEnabled: Bool
    public var webSocketEnabled: Bool
    public var wsClientCount: Int
    public var wsStatusText: String
    public var accessibilityTrusted: Bool
    public var calibrationSession: CalibrationSession?
    public var saveStatusMessage: String?
    public var launchAtLoginStatus: LaunchAtLoginStatus
    public var launchAtLoginEnabled: Bool {
        launchAtLoginStatus.isEnabled
    }
    public var isInstalledInApplications: Bool {
        FileManager.default.fileExists(atPath: LoginItemManager.installedAppPath)
    }
    public var chromeExtensionPath: String?
    public var unityScriptPath: String?
    public var gamepadTestPagePath: String?

    @ObservationIgnored private let isPreview: Bool
    @ObservationIgnored private let profileStore: ProfileStore
    @ObservationIgnored private let loginItemManager: LoginItemManager
    @ObservationIgnored private let hidManager: HIDDeviceManager
    @ObservationIgnored private let keyboardMapper: KeyboardMapper
    @ObservationIgnored private var wsServer: WebSocketBridgeServer?
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var accessibilityTimer: Timer?
    @ObservationIgnored private var toastClearTask: Task<Void, Never>?

    @ObservationIgnored private var lastRawReports: [Int: [UInt8]] = [:]
    @ObservationIgnored private var lastRawMasks: [Int: UInt16] = [:]
    @ObservationIgnored private var rawRates: [Int: Double] = [0: 0, 1: 0]
    @ObservationIgnored private var connectedInterfaces: Set<Int> = []

    public convenience init() {
        self.init(isPreview: false)
    }

    private init(isPreview: Bool) {
        self.isPreview = isPreview
        self.profileStore = ProfileStore()
        self.loginItemManager = LoginItemManager()
        self.hidManager = HIDDeviceManager()
        self.keyboardMapper = KeyboardMapper()

        if isPreview {
            let previewProfile = DefaultProfiles.standard()
            self.profile = previewProfile
            self.player1 = StandardGamepadState(
                connected: true,
                interfaceNumber: 0,
                buttons: {
                    var b = Array(repeating: Float(0), count: 17)
                    b[StandardButton.a.rawValue] = 1.0
                    b[StandardButton.rb.rawValue] = 1.0
                    b[StandardButton.lt.rawValue] = 0.65
                    b[StandardButton.dpadUp.rawValue] = 1.0
                    return b
                }(),
                axes: [0.35, -0.45, -0.15, 0.2],
                rawHex: "81 00 00 a4 48 6e 96 a6 00",
                rawButtonsMask: 0x0081,
                rawHat: 0x00,
                reportRateHz: 125
            )
            self.player2 = StandardGamepadState(
                connected: true,
                interfaceNumber: 1,
                buttons: Array(repeating: 0, count: 17),
                axes: [0, 0, 0, 0],
                rawHex: "00 00 0f 80 80 80 80 00 00",
                rawButtonsMask: 0,
                rawHat: 0x0f,
                reportRateHz: 125
            )
            self.diagnostics = [
                InterfaceDiagnostic(
                    id: 0,
                    interfaceNumber: 0,
                    registryID: 0x100001234,
                    locationID: 0x00140000,
                    connected: true,
                    reportRateHz: 125,
                    gameControllerSupported: false,
                    productName: "Twin USB Joystick",
                    vendorID: DefaultProfiles.vendorID,
                    productID: DefaultProfiles.productID,
                    rawHex: "81 00 00 a4 48 6e 96 a6 00"
                ),
                InterfaceDiagnostic(
                    id: 1,
                    interfaceNumber: 1,
                    registryID: 0x100001235,
                    locationID: 0x00140000,
                    connected: true,
                    reportRateHz: 125,
                    gameControllerSupported: false,
                    productName: "Twin USB Joystick",
                    vendorID: DefaultProfiles.vendorID,
                    productID: DefaultProfiles.productID,
                    rawHex: "00 00 0f 80 80 80 80 00 00"
                )
            ]
            self.keyboardMapperEnabled = false
            self.webSocketEnabled = true
            self.wsClientCount = 1
            self.wsStatusText = "Listening on 127.0.0.1:47200 (Preview)"
            self.accessibilityTrusted = false
            self.calibrationSession = nil
            self.saveStatusMessage = nil
            self.launchAtLoginStatus = .enabledViaLaunchAgent
        } else {
            let loaded = profileStore.load()
            self.profile = loaded.profile
            self.player1 = StandardGamepadState.disconnected(interfaceNumber: loaded.profile.swapPlayers ? 1 : 0)
            self.player2 = StandardGamepadState.disconnected(interfaceNumber: loaded.profile.swapPlayers ? 0 : 1)
            self.diagnostics = [
                InterfaceDiagnostic(id: 0, interfaceNumber: 0),
                InterfaceDiagnostic(id: 1, interfaceNumber: 1)
            ]
            self.keyboardMapperEnabled = false
            self.webSocketEnabled = true
            self.wsClientCount = 0
            self.wsStatusText = "Stopped"
            self.accessibilityTrusted = AXIsProcessTrusted()
            self.calibrationSession = nil
            self.saveStatusMessage = loaded.warning
            self.launchAtLoginStatus = loginItemManager.currentStatus()
        }

        self.chromeExtensionPath = Self.resolveBridgePath("ChromeExtension")
        self.unityScriptPath = Self.resolveBridgePath("Unity/TwinPadBridge.cs")
        self.gamepadTestPagePath = Self.resolveBridgePath("gamepad_test.html")
    }

    public static var preview: AppState {
        AppState(isPreview: true)
    }

    public func start() {
        guard !isPreview, !hasStarted else { return }
        hasStarted = true

        refreshAccessibilityStatus()
        startAccessibilityPolling()

        if webSocketEnabled {
            startWebSocketServer()
        }

        hidManager.start { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleHIDEvent(event)
            }
        }
    }

    public func shutdown() {
        guard !isPreview else { return }
        hasStarted = false

        toastClearTask?.cancel()
        toastClearTask = nil

        accessibilityTimer?.invalidate()
        accessibilityTimer = nil

        keyboardMapper.releaseAllKeys()
        hidManager.stop()

        wsServer?.stop()
        wsServer = nil
        wsClientCount = 0
        wsStatusText = "Stopped"
    }

    public func toggleSwapPlayers() {
        keyboardMapper.releaseAllKeys()
        profile.swapPlayers.toggle()
        recomputeAllPlayers()
        pushOutputs()
    }

    public func setKeyboardMapperEnabled(_ enabled: Bool) {
        keyboardMapperEnabled = enabled
        if enabled {
            refreshAccessibilityStatus()
            keyboardMapper.apply(player1: player1, player2: player2, profile: profile, enabled: true)
        } else {
            keyboardMapper.releaseAllKeys()
        }
    }

    public func setWebSocketEnabled(_ enabled: Bool) {
        webSocketEnabled = enabled
        guard !isPreview else {
            wsStatusText = enabled ? "Listening on 127.0.0.1:\(profile.webSocketPort) (Preview)" : "Stopped"
            return
        }

        if enabled {
            startWebSocketServer()
        } else {
            wsServer?.stop()
            wsServer = nil
            wsClientCount = 0
            wsStatusText = "Stopped"
        }
    }

    public func releaseAllKeys() {
        keyboardMapper.releaseAllKeys()
        showToast("Released all mapped keys")
    }

    public func refreshAccessibilityStatus() {
        accessibilityTrusted = keyboardMapper.isAccessibilityTrusted()
        if !accessibilityTrusted && keyboardMapperEnabled {
            keyboardMapper.releaseAllKeys()
        }
    }

    public func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    public func refreshLaunchAtLoginStatus() {
        guard !isPreview else { return }
        launchAtLoginStatus = loginItemManager.currentStatus()
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        profile.launchAtLogin = enabled
        guard !isPreview else {
            launchAtLoginStatus = enabled ? .enabledViaLaunchAgent : .disabled
            return
        }

        if enabled {
            launchAtLoginStatus = loginItemManager.enable()
        } else {
            launchAtLoginStatus = loginItemManager.disable()
        }

        do {
            try profileStore.save(profile)
        } catch {
            showToast("LaunchAgent updated; profile save failed: \(error.localizedDescription)")
            return
        }
        showToast(launchAtLoginStatus.displayText)
    }

    public func setKeepRunningInBackground(_ enabled: Bool) {
        profile.keepRunningInBackground = enabled
        guard !isPreview else { return }
        do {
            try profileStore.save(profile)
            showToast(enabled ? "Will stay running in menu bar" : "Will quit when window closes")
        } catch {
            showToast("Save failed: \(error.localizedDescription)")
        }
    }

    public func openLoginItemsSettings() {
        guard !isPreview else { return }
        loginItemManager.openLoginItemsSettings()
    }

    public func saveProfile() {
        do {
            try profileStore.save(profile)
            showToast("Profile saved")
            if !isPreview && webSocketEnabled {
                startWebSocketServer()
            }
        } catch {
            showToast("Save failed: \(error.localizedDescription)")
        }
    }

    public func resetProfileToDefaults() {
        keyboardMapper.releaseAllKeys()
        profile = DefaultProfiles.standard()
        recomputeAllPlayers()
        pushOutputs()
        if !isPreview && webSocketEnabled {
            startWebSocketServer()
        }
        showToast("Reset to default mapping")
    }

    public func startCalibration(forPlayer index: Int) {
        let clampedPlayer = index == 1 ? 1 : 0
        let ifNum = interfaceNumber(forPlayer: clampedPlayer)
        calibrationSession = CalibrationSession(
            playerIndex: clampedPlayer,
            interfaceNumber: ifNum,
            steps: StandardButton.calibratableButtons,
            currentStepIndex: 0,
            recordedMap: [:],
            lastCapturedRawBit: nil
        )
    }

    public func skipCalibrationStep() {
        guard var session = calibrationSession, !session.isComplete else { return }
        session.currentStepIndex += 1
        calibrationSession = session
    }

    public func previousCalibrationStep() {
        guard var session = calibrationSession, session.currentStepIndex > 0 else { return }
        session.currentStepIndex -= 1
        calibrationSession = session
    }

    public func resetCalibration() {
        guard var session = calibrationSession else { return }
        session.currentStepIndex = 0
        session.recordedMap = [:]
        session.lastCapturedRawBit = nil
        calibrationSession = session
    }

    public func applyCalibrationAndSave() {
        guard let session = calibrationSession else { return }

        var updatedMap = profile.buttonMap
        for (rawBit, button) in session.recordedMap {
            updatedMap = updatedMap.filter { $0.value != button && $0.key != rawBit }
            updatedMap[rawBit] = button
        }
        profile.buttonMap = updatedMap
        calibrationSession = nil

        recomputeAllPlayers()
        pushOutputs()
        saveProfile()
    }

    public func cancelCalibration() {
        calibrationSession = nil
    }

    public func captureRawButton(for button: StandardButton, rawBit: Int) {
        guard (0..<HIDReportDecoder.rawButtonBitCount).contains(rawBit) else { return }

        if var session = calibrationSession, session.currentPrompt == button {
            session.recordedMap = session.recordedMap.filter { $0.value != button && $0.key != rawBit }
            session.recordedMap[rawBit] = button
            session.lastCapturedRawBit = rawBit
            session.currentStepIndex += 1
            calibrationSession = session
            return
        }

        // Direct edit from MappingSettingsView: remove any duplicate button assignment first.
        var updatedMap = profile.buttonMap.filter { $0.value != button && $0.key != rawBit }
        updatedMap[rawBit] = button
        profile.buttonMap = updatedMap

        recomputeAllPlayers()
        pushOutputs()
    }

    public func setKeyBinding(player: Int, button: StandardButton, binding: KeyBinding) {
        if keyboardMapperEnabled {
            keyboardMapper.releaseAllKeys()
        }
        if player == 0 {
            profile.player1Keys[button] = binding
        } else if player == 1 {
            profile.player2Keys[button] = binding
        }
    }

    public func revealChromeExtensionInFinder() {
        guard let path = chromeExtensionPath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    public func revealUnityScriptInFinder() {
        guard let path = unityScriptPath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    public func openGamepadTestPage() {
        guard let path = gamepadTestPagePath else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    // MARK: - Internal Pipeline

    private func startAccessibilityPolling() {
        accessibilityTimer?.invalidate()
        accessibilityTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAccessibilityStatus()
            }
        }
    }

    private func startWebSocketServer() {
        let server: WebSocketBridgeServer
        if let existing = wsServer {
            server = existing
        } else {
            let newServer = WebSocketBridgeServer { [weak self] update in
                Task { @MainActor [weak self] in
                    self?.wsClientCount = update.clientCount
                    self?.wsStatusText = update.statusText
                }
            }
            self.wsServer = newServer
            server = newServer
        }
        server.updateState(player1: player1, player2: player2)
        server.start(port: profile.webSocketPort)
    }

    private func handleHIDEvent(_ event: HIDDeviceEvent) {
        switch event {
        case .connected(let diag):
            connectedInterfaces.insert(diag.interfaceNumber)
            upsertDiagnostic(diag)
            recomputeAllPlayers()
            pushOutputs()

        case .disconnected(let ifNum):
            connectedInterfaces.remove(ifNum)
            lastRawReports.removeValue(forKey: ifNum)
            lastRawMasks.removeValue(forKey: ifNum)
            rawRates[ifNum] = 0
            updateDiagnostic(interfaceNumber: ifNum) { diag in
                diag.connected = false
                diag.reportRateHz = 0
                diag.rawHex = "--"
            }
            recomputeAllPlayers()
            pushOutputs()

        case .report(let ifNum, let bytes, let rateHz, let diag):
            connectedInterfaces.insert(ifNum)
            lastRawReports[ifNum] = bytes
            rawRates[ifNum] = rateHz
            upsertDiagnostic(diag)

            if let decoded = HIDReportDecoder.decode(
                report: bytes,
                interfaceNumber: ifNum,
                profile: profile,
                reportRateHz: rateHz
            ) {
                let prevMask = lastRawMasks[ifNum] ?? 0
                lastRawMasks[ifNum] = decoded.rawButtonsMask

                if var session = calibrationSession,
                   session.interfaceNumber == ifNum,
                   let prompt = session.currentPrompt {
                    let newlyPressed = HIDReportDecoder.newlyPressedRawBits(
                        previousMask: prevMask,
                        currentMask: decoded.rawButtonsMask
                    )
                    if let firstBit = newlyPressed.first {
                        session.recordedMap = session.recordedMap.filter { $0.value != prompt && $0.key != firstBit }
                        session.recordedMap[firstBit] = prompt
                        session.lastCapturedRawBit = firstBit
                        session.currentStepIndex += 1
                        calibrationSession = session
                    }
                }

                assignState(decoded, forInterface: ifNum)
                pushOutputs()
            }

        case .rateSnapshot(let rates):
            for (ifNum, rate) in rates {
                rawRates[ifNum] = rate
                updateDiagnostic(interfaceNumber: ifNum) { diag in
                    diag.reportRateHz = rate
                }
                if player1.interfaceNumber == ifNum {
                    player1.reportRateHz = rate
                }
                if player2.interfaceNumber == ifNum {
                    player2.reportRateHz = rate
                }
            }
        }
    }

    private func interfaceNumber(forPlayer playerIndex: Int) -> Int {
        if profile.swapPlayers {
            return playerIndex == 0 ? 1 : 0
        }
        return playerIndex == 0 ? 0 : 1
    }

    private func assignState(_ state: StandardGamepadState, forInterface ifNum: Int) {
        if interfaceNumber(forPlayer: 0) == ifNum {
            player1 = state
        } else {
            player2 = state
        }
    }

    private func recomputeAllPlayers() {
        let p1If = interfaceNumber(forPlayer: 0)
        let p2If = interfaceNumber(forPlayer: 1)

        player1 = makeState(forInterface: p1If)
        player2 = makeState(forInterface: p2If)
    }

    private func makeState(forInterface ifNum: Int) -> StandardGamepadState {
        guard connectedInterfaces.contains(ifNum) else {
            return StandardGamepadState.disconnected(interfaceNumber: ifNum)
        }
        let rate = rawRates[ifNum] ?? 0
        guard let rawBytes = lastRawReports[ifNum],
              let decoded = HIDReportDecoder.decode(
                report: rawBytes,
                interfaceNumber: ifNum,
                profile: profile,
                reportRateHz: rate
              ) else {
            return StandardGamepadState(
                connected: true,
                interfaceNumber: ifNum,
                rawHex: "--",
                reportRateHz: rate
            )
        }
        return decoded
    }

    private func pushOutputs() {
        keyboardMapper.apply(
            player1: player1,
            player2: player2,
            profile: profile,
            enabled: keyboardMapperEnabled
        )
        if webSocketEnabled {
            wsServer?.updateState(player1: player1, player2: player2)
        }
    }

    private func upsertDiagnostic(_ diag: InterfaceDiagnostic) {
        if let idx = diagnostics.firstIndex(where: { $0.interfaceNumber == diag.interfaceNumber }) {
            diagnostics[idx] = diag
        } else {
            diagnostics.append(diag)
            diagnostics.sort { $0.interfaceNumber < $1.interfaceNumber }
        }
    }

    private func updateDiagnostic(interfaceNumber: Int, mutate: (inout InterfaceDiagnostic) -> Void) {
        if let idx = diagnostics.firstIndex(where: { $0.interfaceNumber == interfaceNumber }) {
            var copy = diagnostics[idx]
            mutate(&copy)
            diagnostics[idx] = copy
        }
    }

    private func showToast(_ message: String) {
        saveStatusMessage = message
        toastClearTask?.cancel()
        toastClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            if self?.saveStatusMessage == message {
                self?.saveStatusMessage = nil
            }
        }
    }

    private static func resolveBridgePath(_ relativePath: String) -> String? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("Bridges/\(relativePath)")
            if fm.fileExists(atPath: bundled.path) {
                return bundled.path
            }
        }
        let cwdURL = URL(fileURLWithPath: fm.currentDirectoryPath)
            .appendingPathComponent("Bridges/\(relativePath)")
        if fm.fileExists(atPath: cwdURL.path) {
            return cwdURL.path
        }
        return nil
    }
}
