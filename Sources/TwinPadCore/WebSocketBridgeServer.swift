import Foundation
import Network

public struct WebSocketGamepadButtonPayload: Codable, Sendable, Equatable {
    public let pressed: Bool
    public let value: Float

    public init(pressed: Bool, value: Float) {
        self.pressed = pressed
        self.value = value
    }
}

public struct WebSocketGamepadPayload: Codable, Sendable, Equatable {
    public let index: Int
    public let id: String
    public let mapping: String
    public let connected: Bool
    public let interfaceNumber: Int
    public let axes: [Float]
    public let buttons: [WebSocketGamepadButtonPayload]

    public init(
        index: Int,
        id: String,
        mapping: String,
        connected: Bool,
        interfaceNumber: Int,
        axes: [Float],
        buttons: [WebSocketGamepadButtonPayload]
    ) {
        self.index = index
        self.id = id
        self.mapping = mapping
        self.connected = connected
        self.interfaceNumber = interfaceNumber
        self.axes = axes
        self.buttons = buttons
    }
}

public struct WebSocketStatePayload: Codable, Sendable, Equatable {
    public let type: String
    public let seq: Int
    public let timestamp: Double
    public let gamepads: [WebSocketGamepadPayload]

    public init(
        type: String = "state",
        seq: Int,
        timestamp: Double,
        gamepads: [WebSocketGamepadPayload]
    ) {
        self.type = type
        self.seq = seq
        self.timestamp = timestamp
        self.gamepads = gamepads
    }
}

public enum WebSocketPayloadEncoder {
    public static func playerID(for index: Int) -> String {
        "TwinPad Player \(index + 1) (STANDARD GAMEPAD Vendor: 20bc Product: 5500)"
    }

    public static func isAllowedOrigin(_ origin: String?) -> Bool {
        guard let trimmed = origin?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return true
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("chrome-extension://") {
            return true
        }
        if lower == "http://localhost"
            || lower.hasPrefix("http://localhost:")
            || lower.hasPrefix("http://localhost/") {
            return true
        }
        if lower == "http://127.0.0.1"
            || lower.hasPrefix("http://127.0.0.1:")
            || lower.hasPrefix("http://127.0.0.1/") {
            return true
        }
        return false
    }

    public static func makePayload(
        seq: Int,
        timestamp: Double,
        player1: StandardGamepadState,
        player2: StandardGamepadState
    ) -> WebSocketStatePayload {
        WebSocketStatePayload(
            type: "state",
            seq: seq,
            timestamp: timestamp,
            gamepads: [
                makeGamepadPayload(index: 0, state: player1),
                makeGamepadPayload(index: 1, state: player2)
            ]
        )
    }

    public static func makeGamepadPayload(index: Int, state: StandardGamepadState) -> WebSocketGamepadPayload {
        var axes = Array(repeating: Float(0), count: HIDReportDecoder.axisCount)
        for i in 0..<min(HIDReportDecoder.axisCount, state.axes.count) {
            axes[i] = sanitizeFinite(state.axes[i])
        }

        var buttons: [WebSocketGamepadButtonPayload] = []
        buttons.reserveCapacity(HIDReportDecoder.buttonCount)
        for i in 0..<HIDReportDecoder.buttonCount {
            let rawValue = i < state.buttons.count ? sanitizeFinite(state.buttons[i]) : 0
            let clamped = min(max(rawValue, 0.0), 1.0)
            buttons.append(WebSocketGamepadButtonPayload(pressed: clamped >= 0.5, value: clamped))
        }

        return WebSocketGamepadPayload(
            index: index,
            id: playerID(for: index),
            mapping: "standard",
            connected: state.connected,
            interfaceNumber: state.interfaceNumber,
            axes: axes,
            buttons: buttons
        )
    }

    public static func encodeJSON(
        seq: Int,
        timestamp: Double,
        player1: StandardGamepadState,
        player2: StandardGamepadState
    ) throws -> Data {
        let encoder = JSONEncoder()
        let payload = makePayload(seq: seq, timestamp: timestamp, player1: player1, player2: player2)
        return try encoder.encode(payload)
    }

    private static func sanitizeFinite(_ value: Float) -> Float {
        value.isFinite ? (abs(value) < 1e-6 ? 0.0 : value) : 0.0
    }
}

public final class WebSocketBridgeServer: @unchecked Sendable {
    public struct StatusUpdate: Sendable, Equatable {
        public let isListening: Bool
        public let port: UInt16
        public let clientCount: Int
        public let statusText: String

        public init(isListening: Bool, port: UInt16, clientCount: Int, statusText: String) {
            self.isListening = isListening
            self.port = port
            self.clientCount = clientCount
            self.statusText = statusText
        }
    }

    private static let minBroadcastInterval: TimeInterval = 1.0 / 125.0
    private static let heartbeatInterval: TimeInterval = 0.5

    private let queue = DispatchQueue(label: "com.local.twinpad.websocket", qos: .userInteractive)
    private let onStatusChange: @Sendable (StatusUpdate) -> Void

    // Strictly confined to `queue`.
    private var listener: NWListener?
    private var activePort: UInt16 = DefaultProfiles.defaultWebSocketPort
    private var clients: [ObjectIdentifier: NWConnection] = [:]
    private var heartbeatTimer: DispatchSourceTimer?
    private var pendingBroadcastWorkItem: DispatchWorkItem?
    private var lastBroadcastTime: CFAbsoluteTime = 0
    private var sequenceNumber: Int = 0
    private var isListening = false
    private var latestPlayer1 = StandardGamepadState.disconnected(interfaceNumber: 0)
    private var latestPlayer2 = StandardGamepadState.disconnected(interfaceNumber: 1)

    public init(onStatusChange: @escaping @Sendable (StatusUpdate) -> Void) {
        self.onStatusChange = onStatusChange
    }

    public func start(port: UInt16) {
        queue.async { [weak self] in
            self?.startOnQueue(port: port)
        }
    }

    public func stop() {
        let group = DispatchGroup()
        group.enter()
        queue.async { [weak self] in
            self?.stopOnQueue(notify: true)
            group.leave()
        }
        _ = group.wait(timeout: .now() + 1.0)
    }

    public func updateState(player1: StandardGamepadState, player2: StandardGamepadState) {
        queue.async { [weak self] in
            guard let self else { return }
            self.latestPlayer1 = player1
            self.latestPlayer2 = player2
            self.scheduleBroadcastOnQueue()
        }
    }

    deinit {
        pendingBroadcastWorkItem?.cancel()
        heartbeatTimer?.cancel()
        listener?.cancel()
        for (_, conn) in clients {
            conn.cancel()
        }
    }

    private func startOnQueue(port: UInt16) {
        if listener != nil && activePort == port {
            return
        }
        stopOnQueue(notify: false)

        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            onStatusChange(StatusUpdate(
                isListening: false,
                port: port,
                clientCount: 0,
                statusText: "Invalid port \(port)"
            ))
            return
        }

        activePort = port

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.acceptLocalOnly = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)

        let wsOptions = NWProtocolWebSocket.Options()
        wsOptions.autoReplyPing = true
        wsOptions.setClientRequestHandler(queue) { _, headers in
            let origin = headers.first(where: { $0.name.caseInsensitiveCompare("Origin") == .orderedSame })?.value
            if WebSocketPayloadEncoder.isAllowedOrigin(origin) {
                return NWProtocolWebSocket.Response(status: .accept, subprotocol: nil, additionalHeaders: nil)
            }
            return NWProtocolWebSocket.Response(status: .reject, subprotocol: nil, additionalHeaders: nil)
        }
        params.defaultProtocolStack.applicationProtocols.insert(wsOptions, at: 0)

        do {
            let newListener = try NWListener(using: params)
            newListener.stateUpdateHandler = { [weak self] state in
                self?.handleListenerState(state, port: port)
            }
            newListener.newConnectionHandler = { [weak self] connection in
                self?.handleNewConnection(connection)
            }
            self.listener = newListener
            newListener.start(queue: queue)
            startHeartbeatOnQueue()
        } catch {
            onStatusChange(StatusUpdate(
                isListening: false,
                port: port,
                clientCount: 0,
                statusText: "Failed to start: \(error.localizedDescription)"
            ))
        }
    }

    private func stopOnQueue(notify: Bool) {
        pendingBroadcastWorkItem?.cancel()
        pendingBroadcastWorkItem = nil

        heartbeatTimer?.cancel()
        heartbeatTimer = nil

        let currentClients = clients.values
        clients.removeAll()
        for connection in currentClients {
            connection.cancel()
        }

        listener?.cancel()
        listener = nil
        isListening = false

        if notify {
            onStatusChange(StatusUpdate(
                isListening: false,
                port: activePort,
                clientCount: 0,
                statusText: "Stopped"
            ))
        }
    }

    private func handleListenerState(_ state: NWListener.State, port: UInt16) {
        switch state {
        case .ready:
            isListening = true
            emitStatus()
        case .waiting(let error):
            isListening = false
            onStatusChange(StatusUpdate(
                isListening: false,
                port: port,
                clientCount: clients.count,
                statusText: "Waiting (\(error.localizedDescription))"
            ))
        case .failed(let error):
            isListening = false
            stopOnQueue(notify: false)
            onStatusChange(StatusUpdate(
                isListening: false,
                port: port,
                clientCount: 0,
                statusText: "Error: \(error.localizedDescription)"
            ))
        case .cancelled:
            isListening = false
        default:
            break
        }
    }

    private func handleNewConnection(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.clients[key] = connection
                self.emitStatus()
                self.sendCurrentState(to: connection)
                self.receiveNextMessage(from: connection, key: key)
            case .failed, .cancelled:
                if self.clients.removeValue(forKey: key) != nil {
                    self.emitStatus()
                }
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    private func receiveNextMessage(from connection: NWConnection, key: ObjectIdentifier) {
        connection.receiveMessage { [weak self] _, _, isComplete, error in
            guard let self else { return }
            if error != nil {
                connection.cancel()
                if self.clients.removeValue(forKey: key) != nil {
                    self.emitStatus()
                }
                return
            }
            if isComplete && connection.state == .cancelled {
                if self.clients.removeValue(forKey: key) != nil {
                    self.emitStatus()
                }
                return
            }
            if self.clients[key] != nil {
                self.receiveNextMessage(from: connection, key: key)
            }
        }
    }

    private func startHeartbeatOnQueue() {
        heartbeatTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + Self.heartbeatInterval, repeating: Self.heartbeatInterval)
        timer.setEventHandler { [weak self] in
            guard let self, !self.clients.isEmpty else { return }
            self.broadcastNowOnQueue()
        }
        timer.resume()
        heartbeatTimer = timer
    }

    private func scheduleBroadcastOnQueue() {
        guard !clients.isEmpty else { return }
        let now = CFAbsoluteTimeGetCurrent()
        let elapsed = now - lastBroadcastTime
        if elapsed >= Self.minBroadcastInterval {
            pendingBroadcastWorkItem?.cancel()
            pendingBroadcastWorkItem = nil
            broadcastNowOnQueue()
            return
        }

        guard pendingBroadcastWorkItem == nil else { return }
        let delay = Self.minBroadcastInterval - elapsed
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingBroadcastWorkItem = nil
            guard !self.clients.isEmpty else { return }
            self.broadcastNowOnQueue()
        }
        pendingBroadcastWorkItem = item
        queue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func broadcastNowOnQueue() {
        guard let data = encodeNextFrame() else { return }
        lastBroadcastTime = CFAbsoluteTimeGetCurrent()

        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "state", metadata: [metadata])
        for (_, connection) in clients {
            connection.send(content: data, contentContext: context, isComplete: true, completion: .idempotent)
        }
    }

    private func sendCurrentState(to connection: NWConnection) {
        guard let data = encodeNextFrame() else { return }
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "state", metadata: [metadata])
        connection.send(content: data, contentContext: context, isComplete: true, completion: .idempotent)
    }

    private func encodeNextFrame() -> Data? {
        sequenceNumber += 1
        let timestampMs = Date().timeIntervalSince1970 * 1000.0
        return try? WebSocketPayloadEncoder.encodeJSON(
            seq: sequenceNumber,
            timestamp: timestampMs,
            player1: latestPlayer1,
            player2: latestPlayer2
        )
    }

    private func emitStatus() {
        let count = clients.count
        let text: String
        if isListening {
            text = "Listening on 127.0.0.1:\(activePort)"
        } else {
            text = "Stopped"
        }
        onStatusChange(StatusUpdate(
            isListening: isListening,
            port: activePort,
            clientCount: count,
            statusText: text
        ))
    }
}
