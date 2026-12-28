// TwinPadBridge.cs
// Standalone drop-in Unity MonoBehaviour that connects to TwinPad.app over
// ws://127.0.0.1:47200 and exposes thread-safe Player 1 and Player 2 snapshots.
//
// Zero external dependencies (no Newtonsoft.Json required).
//
// Optional Unity Input System integration:
//   1. Install Unity's Input System package ("com.unity.inputsystem").
//   2. Add TWINPAD_INPUT_SYSTEM to Project Settings -> Player -> Scripting Define Symbols.
//   3. Two virtual UnityEngine.InputSystem.Gamepad devices ("TwinPadPlayer1" and
//      "TwinPadPlayer2") will be registered automatically while connected and
//      removed cleanly when disconnected or destroyed.

using System;
using System.IO;
using System.Net.WebSockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using UnityEngine;

#if TWINPAD_INPUT_SYSTEM
using UnityEngine.InputSystem;
using UnityEngine.InputSystem.LowLevel;
#endif

namespace TwinPad
{
    /// <summary>
    /// W3C Standard Gamepad button indices matching TwinPad.app WebSocket payloads.
    /// </summary>
    public enum TwinPadButton
    {
        A = 0,
        B = 1,
        X = 2,
        Y = 3,
        LB = 4,
        RB = 5,
        LT = 6,
        RT = 7,
        Select = 8,
        Start = 9,
        L3 = 10,
        R3 = 11,
        DpadUp = 12,
        DpadDown = 13,
        DpadLeft = 14,
        DpadRight = 15,
        Home = 16
    }

    [Serializable]
    public struct TwinPadButtonState
    {
        public bool pressed;
        public float value;
    }

    /// <summary>
    /// Main-thread snapshot for a single TwinPad controller.
    /// </summary>
    public sealed class TwinPadControllerSnapshot
    {
        public const int AxisCount = 4;
        public const int ButtonCount = 17;

        public int Index { get; internal set; }
        public string Id { get; internal set; }
        public string Mapping { get; internal set; }
        public bool Connected { get; internal set; }
        public int InterfaceNumber { get; internal set; }
        public long Seq { get; internal set; }
        public double Timestamp { get; internal set; }

        /// <summary>Standard axes: [0]=LX, [1]=LY, [2]=RX, [3]=RY (Y+ is down, per W3C).</summary>
        public float[] Axes { get; private set; }

        /// <summary>Standard buttons [0..16] matching <see cref="TwinPadButton"/>.</summary>
        public TwinPadButtonState[] Buttons { get; private set; }

        internal TwinPadButtonState[] PreviousButtons { get; private set; }

        /// <summary>Left stick vector using Unity convention (X+ right, Y+ up).</summary>
        public Vector2 LeftStick
        {
            get { return new Vector2(Axes[0], -Axes[1]); }
        }

        /// <summary>Right stick vector using Unity convention (X+ right, Y+ up).</summary>
        public Vector2 RightStick
        {
            get { return new Vector2(Axes[2], -Axes[3]); }
        }

        public float LeftTrigger { get { return GetButtonValue(TwinPadButton.LT); } }
        public float RightTrigger { get { return GetButtonValue(TwinPadButton.RT); } }

        public bool A { get { return GetButton(TwinPadButton.A); } }
        public bool B { get { return GetButton(TwinPadButton.B); } }
        public bool X { get { return GetButton(TwinPadButton.X); } }
        public bool Y { get { return GetButton(TwinPadButton.Y); } }
        public bool LB { get { return GetButton(TwinPadButton.LB); } }
        public bool RB { get { return GetButton(TwinPadButton.RB); } }
        public bool LT { get { return GetButton(TwinPadButton.LT); } }
        public bool RT { get { return GetButton(TwinPadButton.RT); } }
        public bool Select { get { return GetButton(TwinPadButton.Select); } }
        public bool Start { get { return GetButton(TwinPadButton.Start); } }
        public bool L3 { get { return GetButton(TwinPadButton.L3); } }
        public bool R3 { get { return GetButton(TwinPadButton.R3); } }
        public bool DpadUp { get { return GetButton(TwinPadButton.DpadUp); } }
        public bool DpadDown { get { return GetButton(TwinPadButton.DpadDown); } }
        public bool DpadLeft { get { return GetButton(TwinPadButton.DpadLeft); } }
        public bool DpadRight { get { return GetButton(TwinPadButton.DpadRight); } }
        public bool Home { get { return GetButton(TwinPadButton.Home); } }

        public TwinPadControllerSnapshot(int index)
        {
            Index = index;
            Id = string.Empty;
            Mapping = "standard";
            Connected = false;
            InterfaceNumber = index;
            Axes = new float[AxisCount];
            Buttons = new TwinPadButtonState[ButtonCount];
            PreviousButtons = new TwinPadButtonState[ButtonCount];
        }

        public bool GetButton(TwinPadButton button)
        {
            int idx = (int)button;
            return Connected && idx >= 0 && idx < Buttons.Length && Buttons[idx].pressed;
        }

        public bool GetButtonDown(TwinPadButton button)
        {
            int idx = (int)button;
            if (!Connected || idx < 0 || idx >= Buttons.Length)
            {
                return false;
            }
            return Buttons[idx].pressed && !PreviousButtons[idx].pressed;
        }

        public bool GetButtonUp(TwinPadButton button)
        {
            int idx = (int)button;
            if (idx < 0 || idx >= Buttons.Length)
            {
                return false;
            }
            return !Buttons[idx].pressed && PreviousButtons[idx].pressed;
        }

        public float GetButtonValue(TwinPadButton button)
        {
            int idx = (int)button;
            return Connected && idx >= 0 && idx < Buttons.Length ? Buttons[idx].value : 0f;
        }

        internal void AdvanceFrame()
        {
            Array.Copy(Buttons, PreviousButtons, ButtonCount);
        }

        internal void ResetDisconnected()
        {
            Connected = false;
            for (int i = 0; i < AxisCount; i++)
            {
                Axes[i] = 0f;
            }
            for (int i = 0; i < ButtonCount; i++)
            {
                Buttons[i].pressed = false;
                Buttons[i].value = 0f;
            }
        }
    }

    [DefaultExecutionOrder(-100)]
    public class TwinPadBridge : MonoBehaviour
    {
        [Header("TwinPad WebSocket")]
        [SerializeField] private string endpointUrl = "ws://127.0.0.1:47200";
        [SerializeField] private float reconnectInitialSeconds = 0.5f;
        [SerializeField] private float reconnectMaxSeconds = 5.0f;
        [SerializeField] private bool logConnectionChanges = true;

#if TWINPAD_INPUT_SYSTEM
        [Header("Unity Input System (Optional)")]
        [SerializeField] private bool feedVirtualGamepads = true;
        private Gamepad _virtualPad1;
        private Gamepad _virtualPad2;
#endif

        /// <summary>Live Player 1 snapshot, updated every frame on Unity's main thread.</summary>
        public TwinPadControllerSnapshot Player1 { get; private set; }

        /// <summary>Live Player 2 snapshot, updated every frame on Unity's main thread.</summary>
        public TwinPadControllerSnapshot Player2 { get; private set; }

        /// <summary>True when connected to the TwinPad.app WebSocket bridge.</summary>
        public bool IsWebSocketConnected { get; private set; }

        public long LastSeq { get; private set; }
        public double LastTimestamp { get; private set; }

        // Exact JsonUtility schema matching TwinPad.app WebSocketBridgeServer payloads:
        // {"type":"state","seq":<Int>,"timestamp":<Double>,"gamepads":[
        //   {"index":0,"id":"...","mapping":"standard","connected":<Bool>,"interfaceNumber":<Int>,
        //    "axes":[lx,ly,rx,ry],"buttons":[{"pressed":<Bool>,"value":<Float>},...17]}
        // ]}
        [Serializable]
        private class StateMessage
        {
            public string type;
            public long seq;
            public double timestamp;
            public GamepadPayload[] gamepads;
        }

        [Serializable]
        private class GamepadPayload
        {
            public int index;
            public string id;
            public string mapping;
            public bool connected;
            public int interfaceNumber;
            public float[] axes;
            public ButtonPayload[] buttons;
        }

        [Serializable]
        private class ButtonPayload
        {
            public bool pressed;
            public float value;
        }

        private readonly object _syncLock = new object();
        private string _pendingJson;
        private bool _wsConnectedShared;
        private bool _lastLoggedWsConnected;
        private CancellationTokenSource _cts;
        private Task _receiveTask;

        private void Awake()
        {
            Player1 = new TwinPadControllerSnapshot(0);
            Player2 = new TwinPadControllerSnapshot(1);
        }

        private void OnEnable()
        {
            StartClient();
        }

        private void OnDisable()
        {
            StopClient();
            ResetAllSnapshots();
#if TWINPAD_INPUT_SYSTEM
            RemoveVirtualGamepads();
#endif
        }

        private void OnDestroy()
        {
            StopClient();
#if TWINPAD_INPUT_SYSTEM
            RemoveVirtualGamepads();
#endif
        }

        private void OnApplicationQuit()
        {
            StopClient();
#if TWINPAD_INPUT_SYSTEM
            RemoveVirtualGamepads();
#endif
        }

        private void StartClient()
        {
            if (_cts != null)
            {
                return;
            }
            _cts = new CancellationTokenSource();
            string url = endpointUrl;
            CancellationToken token = _cts.Token;
            _receiveTask = Task.Run(() => ReceiveLoopAsync(url, token), token);
        }

        private void StopClient()
        {
            CancellationTokenSource cts = _cts;
            Task receiveTask = _receiveTask;
            _cts = null;
            _receiveTask = null;

            if (cts != null)
            {
                try
                {
                    cts.Cancel();
                }
                catch (ObjectDisposedException)
                {
                }

                if (receiveTask != null)
                {
                    receiveTask.ContinueWith(
                        _ => cts.Dispose(),
                        CancellationToken.None,
                        TaskContinuationOptions.ExecuteSynchronously,
                        TaskScheduler.Default);
                }
                else
                {
                    cts.Dispose();
                }
            }

            lock (_syncLock)
            {
                _wsConnectedShared = false;
                _pendingJson = null;
            }
        }

        private void Update()
        {
            // Snapshot previous frame button states for GetButtonDown / GetButtonUp.
            Player1.AdvanceFrame();
            Player2.AdvanceFrame();

            bool connected;
            string jsonToParse = null;
            lock (_syncLock)
            {
                connected = _wsConnectedShared;
                if (_pendingJson != null)
                {
                    jsonToParse = _pendingJson;
                    _pendingJson = null;
                }
            }

            IsWebSocketConnected = connected;

            if (logConnectionChanges && connected != _lastLoggedWsConnected)
            {
                _lastLoggedWsConnected = connected;
                Debug.Log(connected
                    ? "[TwinPadBridge] Connected to " + endpointUrl
                    : "[TwinPadBridge] Disconnected from " + endpointUrl);
            }

            if (!connected)
            {
                ResetAllSnapshots();
            }
            else if (jsonToParse != null)
            {
                ApplyJsonOnMainThread(jsonToParse);
            }

#if TWINPAD_INPUT_SYSTEM
            if (feedVirtualGamepads)
            {
                SyncVirtualGamepad(ref _virtualPad1, "TwinPadPlayer1", Player1);
                SyncVirtualGamepad(ref _virtualPad2, "TwinPadPlayer2", Player2);
            }
#endif
        }

        private void ApplyJsonOnMainThread(string json)
        {
            StateMessage msg;
            try
            {
                // JsonUtility is always invoked on Unity's main thread for full compatibility.
                msg = JsonUtility.FromJson<StateMessage>(json);
            }
            catch (Exception ex)
            {
                Debug.LogWarning("[TwinPadBridge] Failed to parse state JSON: " + ex.Message);
                return;
            }

            if (msg == null || msg.type != "state" || msg.gamepads == null)
            {
                return;
            }

            LastSeq = msg.seq;
            LastTimestamp = msg.timestamp;

            bool sawP1 = false;
            bool sawP2 = false;
            for (int i = 0; i < msg.gamepads.Length; i++)
            {
                GamepadPayload payload = msg.gamepads[i];
                if (payload == null)
                {
                    continue;
                }
                if (payload.index == 0)
                {
                    ApplyPayload(Player1, payload, msg.seq, msg.timestamp);
                    sawP1 = true;
                }
                else if (payload.index == 1)
                {
                    ApplyPayload(Player2, payload, msg.seq, msg.timestamp);
                    sawP2 = true;
                }
            }

            if (!sawP1)
            {
                Player1.ResetDisconnected();
            }
            if (!sawP2)
            {
                Player2.ResetDisconnected();
            }
        }

        private static void ApplyPayload(
            TwinPadControllerSnapshot target,
            GamepadPayload payload,
            long seq,
            double timestamp)
        {
            target.Id = payload.id ?? string.Empty;
            target.Mapping = string.IsNullOrEmpty(payload.mapping) ? "standard" : payload.mapping;
            target.InterfaceNumber = payload.interfaceNumber;
            target.Seq = seq;
            target.Timestamp = timestamp;

            if (!payload.connected)
            {
                target.ResetDisconnected();
                return;
            }

            target.Connected = true;

            for (int i = 0; i < TwinPadControllerSnapshot.AxisCount; i++)
            {
                float v = (payload.axes != null && i < payload.axes.Length) ? payload.axes[i] : 0f;
                target.Axes[i] = Mathf.Clamp(v, -1f, 1f);
            }

            for (int i = 0; i < TwinPadControllerSnapshot.ButtonCount; i++)
            {
                if (payload.buttons != null && i < payload.buttons.Length && payload.buttons[i] != null)
                {
                    target.Buttons[i].pressed = payload.buttons[i].pressed;
                    target.Buttons[i].value = Mathf.Clamp01(payload.buttons[i].value);
                }
                else
                {
                    target.Buttons[i].pressed = false;
                    target.Buttons[i].value = 0f;
                }
            }
        }

        private void ResetAllSnapshots()
        {
            if (Player1 != null) Player1.ResetDisconnected();
            if (Player2 != null) Player2.ResetDisconnected();
        }

        private async Task ReceiveLoopAsync(string url, CancellationToken token)
        {
            Uri uri;
            if (!Uri.TryCreate(url, UriKind.Absolute, out uri))
            {
                Debug.LogError("[TwinPadBridge] Invalid WebSocket URL: " + url);
                return;
            }

            float initialDelay = Mathf.Max(0.1f, reconnectInitialSeconds);
            float maxDelay = Mathf.Max(initialDelay, reconnectMaxSeconds);
            float delaySeconds = initialDelay;
            byte[] buffer = new byte[4096];

            while (!token.IsCancellationRequested)
            {
                ClientWebSocket socket = null;
                CancellationTokenRegistration abortReg = default(CancellationTokenRegistration);
                try
                {
                    socket = new ClientWebSocket();
                    socket.Options.KeepAliveInterval = TimeSpan.FromSeconds(10);
                    ClientWebSocket socketRef = socket;
                    abortReg = token.Register(() =>
                    {
                        try
                        {
                            socketRef.Abort();
                        }
                        catch (Exception)
                        {
                        }
                    });

                    await socket.ConnectAsync(uri, token).ConfigureAwait(false);
                    delaySeconds = initialDelay;

                    lock (_syncLock)
                    {
                        _wsConnectedShared = true;
                    }

                    using (var ms = new MemoryStream(2048))
                    {
                        while (socket.State == WebSocketState.Open && !token.IsCancellationRequested)
                        {
                            ms.SetLength(0);
                            WebSocketReceiveResult result;
                            do
                            {
                                result = await socket
                                    .ReceiveAsync(new ArraySegment<byte>(buffer), token)
                                    .ConfigureAwait(false);

                                if (result.MessageType == WebSocketMessageType.Close)
                                {
                                    break;
                                }

                                if (result.Count > 0)
                                {
                                    ms.Write(buffer, 0, result.Count);
                                }
                            }
                            while (!result.EndOfMessage && !token.IsCancellationRequested);

                            if (result.MessageType == WebSocketMessageType.Close)
                            {
                                break;
                            }

                            if (result.MessageType == WebSocketMessageType.Text && ms.Length > 0)
                            {
                                string json = Encoding.UTF8.GetString(ms.GetBuffer(), 0, (int)ms.Length);
                                lock (_syncLock)
                                {
                                    // Keep only the latest state frame if WS outpaces Unity FPS.
                                    _pendingJson = json;
                                }
                            }
                        }
                    }
                }
                catch (OperationCanceledException)
                {
                    break;
                }
                catch (ObjectDisposedException)
                {
                    if (token.IsCancellationRequested)
                    {
                        break;
                    }
                }
                catch (Exception)
                {
                    // TwinPad.app may not be running yet; retry with exponential backoff.
                }
                finally
                {
                    abortReg.Dispose();
                    lock (_syncLock)
                    {
                        _wsConnectedShared = false;
                        _pendingJson = null;
                    }

                    if (socket != null)
                    {
                        try
                        {
                            if (socket.State == WebSocketState.Open || socket.State == WebSocketState.CloseReceived)
                            {
                                await socket
                                    .CloseAsync(WebSocketCloseStatus.NormalClosure, "shutdown", CancellationToken.None)
                                    .ConfigureAwait(false);
                            }
                        }
                        catch (Exception)
                        {
                        }
                        socket.Dispose();
                    }
                }

                if (token.IsCancellationRequested)
                {
                    break;
                }

                try
                {
                    int delayMs = Mathf.RoundToInt(delaySeconds * 1000f);
                    await Task.Delay(delayMs, token).ConfigureAwait(false);
                }
                catch (OperationCanceledException)
                {
                    break;
                }

                delaySeconds = Mathf.Min(delaySeconds * 2f, maxDelay);
            }
        }

#if TWINPAD_INPUT_SYSTEM
        private static void SyncVirtualGamepad(
            ref Gamepad device,
            string deviceName,
            TwinPadControllerSnapshot snap)
        {
            if (snap == null || !snap.Connected)
            {
                if (device != null && device.added)
                {
                    InputSystem.RemoveDevice(device);
                }
                device = null;
                return;
            }

            if (device == null || !device.added)
            {
                device = InputSystem.AddDevice<Gamepad>(deviceName);
            }

            var state = new GamepadState
            {
                // Unity Input System expects Y+ up, whereas W3C Standard Gamepad emits Y+ down.
                leftStick = snap.LeftStick,
                rightStick = snap.RightStick,
                leftTrigger = snap.LeftTrigger,
                rightTrigger = snap.RightTrigger
            };

            state = state.WithButton(GamepadButton.South, snap.A);
            state = state.WithButton(GamepadButton.East, snap.B);
            state = state.WithButton(GamepadButton.West, snap.X);
            state = state.WithButton(GamepadButton.North, snap.Y);
            state = state.WithButton(GamepadButton.LeftShoulder, snap.LB);
            state = state.WithButton(GamepadButton.RightShoulder, snap.RB);
            state = state.WithButton(GamepadButton.LeftTrigger, snap.LT || snap.LeftTrigger > 0.5f);
            state = state.WithButton(GamepadButton.RightTrigger, snap.RT || snap.RightTrigger > 0.5f);
            state = state.WithButton(GamepadButton.Select, snap.Select);
            state = state.WithButton(GamepadButton.Start, snap.Start);
            state = state.WithButton(GamepadButton.LeftStick, snap.L3);
            state = state.WithButton(GamepadButton.RightStick, snap.R3);
            state = state.WithButton(GamepadButton.DpadUp, snap.DpadUp);
            state = state.WithButton(GamepadButton.DpadDown, snap.DpadDown);
            state = state.WithButton(GamepadButton.DpadLeft, snap.DpadLeft);
            state = state.WithButton(GamepadButton.DpadRight, snap.DpadRight);
            // Note: StandardButton.Home (index 16) has no standard GamepadButton enum entry in InputSystem.

            InputState.Change(device, state);
        }

        private void RemoveVirtualGamepads()
        {
            if (_virtualPad1 != null && _virtualPad1.added)
            {
                InputSystem.RemoveDevice(_virtualPad1);
            }
            _virtualPad1 = null;

            if (_virtualPad2 != null && _virtualPad2.added)
            {
                InputSystem.RemoveDevice(_virtualPad2);
            }
            _virtualPad2 = null;
        }
#endif
    }
}
