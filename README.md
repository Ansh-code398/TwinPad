# TwinPad

Native macOS companion app and Chrome/Unity bridges that separate dual wireless gamepads behind a single **Twin USB Joystick** (`0x20bc:0x5500`, such as Game Stick 4K 2.4 GHz receivers) into two independent, W3C standard-mapped players.

## What Problem This Solves

Dual wireless controllers paired to a `0x20bc:0x5500` USB receiver hit two macOS quirks out of the box:

1. **Shared `locationID` collision:** Both gamepads enumerate as separate HID interfaces (`bInterfaceNumber` `0` and `1`) on the same USB receiver with the same `locationID`, so browsers and games often merge or collide them into one slot.
2. **Unsupported by `gamecontrollerd`:** macOS marks both interfaces `GameControllerSupportedHIDDevice = No`, so native `GCController` consumers do not recognize them as standard gamepads.

TwinPad opens both HID interfaces non-exclusively (`kIOHIDOptionsTypeNone`), keys them by parent `IOUSBHostInterface` `bInterfaceNumber` (`0` vs `1`), decodes their 9-byte reports (125 Hz) into W3C standard layout, and exposes them through three outputs:

- **Chrome MV3 Extension** (`Bridges/ChromeExtension`) — overrides `navigator.getGamepads()` with two clean standard-mapped gamepads (`TwinPad Player 1` and `TwinPad Player 2`) and hides the colliding raw `20bc:5500` device while connected.
- **Unity Drop-in Bridge** (`Bridges/Unity/TwinPadBridge.cs`) — standalone `MonoBehaviour` with zero external packages (plus optional Unity Input System virtual `Gamepad` support).
- **Keyboard Mapper** — optional `CGEvent` keyboard emitter for desktop apps/emulators without Gamepad/WebSocket support (disabled by default until you turn it on and grant Accessibility permission).

## macOS Platform Boundary (Ad-Hoc Builds)

With System Integrity Protection (SIP) enabled, macOS only allows system-wide virtual `GCController` devices from apps signed with Apple's restricted `com.apple.developer.hid.virtual.device` / DriverKit entitlements. An ad-hoc signed local build **cannot** register native virtual gamepads in System Settings -> Game Controllers.

TwinPad intentionally ships with zero restricted entitlements and uses user-space bridges (WebSocket + Chrome MV3 + Unity C# + optional Accessibility keyboard events) so it runs cleanly on standard macOS with SIP enabled.

## Requirements

- macOS 14.0 (Sonoma) or later
- Apple Silicon (`arm64`)
- Xcode or Swift 6.2+ toolchain (Command Line Tools or Xcode)

## Build, Install & Background Startup

Clone the repository:

```bash
git clone https://github.com/Ansh-code398/TwinPad.git
cd TwinPad
```

### Recommended: Install to `/Applications` with LaunchAgent Background Startup

```bash
./Scripts/install_app.sh
```

This script:

1. Builds and ad-hoc signs a release `TwinPad.app` (via `Scripts/package_app.sh release`).
2. Installs it to `/Applications/TwinPad.app` and verifies its code signature.
3. Writes `~/Library/LaunchAgents/com.local.twinpad.plist` (passing `--background` so TwinPad launches silently in the menu bar with no Dock icon).
4. Bootstraps the LaunchAgent and starts TwinPad immediately in the background.

If macOS prompts for permission, approve TwinPad under **System Settings -> General -> Login Items & Extensions -> Allow in the Background**.

Use `--skip-build` to reinstall an already-built `TwinPad.app` without rebuilding:

```bash
./Scripts/install_app.sh --skip-build
```

### Uninstall

```bash
./Scripts/install_app.sh --uninstall
```

Stops TwinPad, unloads and removes `~/Library/LaunchAgents/com.local.twinpad.plist`, and deletes `/Applications/TwinPad.app` (saved profiles in `~/Library/Application Support/TwinPad/` and logs in `~/Library/Logs/TwinPad/` are preserved).

### Developer Workflows

```bash
# Package TwinPad.app locally without installing to /Applications
./Scripts/package_app.sh release

# Kill running instance, rebuild/package, and open TwinPad.app
./Scripts/compile_and_run.sh

# Run unit tests (21 tests across TwinPadCoreTests)
swift test

# Open in Xcode (if you prefer building/debugging inside Xcode)
open Package.swift
```

Closing the main window keeps TwinPad running quietly in the menu bar when **Keep Running in Background When Window Closes** is enabled. You can reopen the window from the menu bar icon or by opening `/Applications/TwinPad.app` again.

## Button Calibration & Remapping

TwinPad stores settings atomically at:

```text
~/Library/Application Support/TwinPad/profiles.json
```

(If the file becomes corrupted, TwinPad recovers gracefully to defaults.)

Default 9-byte report layout (`[00 00 0f 80 80 80 80 00 00]` at neutral):

- `bytes[0..1]`: 15-bit little-endian button mask (`B1`..`B15`, stored 0-based as raw bits `0`..`14`)
- `bytes[2] & 0x0f`: D-pad hat switch (`0`=N, `1`=NE, `2`=E, `3`=SE, `4`=S, `5`=SW, `6`=W, `7`=NW, `0x0f`=neutral)
- `bytes[3..6]`: `LX`, `LY`, `RX`, `RY` unsigned `0..255` (`128`=center)
- `bytes[7..8]`: `LT`, `RT` unsigned `0..255` (optional analog triggers when non-zero)

Default raw button map:

| Raw Button | Raw Bit | Standard Button |
| --- | --- | --- |
| `B1` | `0` | A |
| `B2` | `1` | B |
| `B4` | `3` | X |
| `B5` | `4` | Y |
| `B7` | `6` | LB |
| `B8` | `7` | RB |
| `B9` | `8` | LT |
| `B10` | `9` | RT |
| `B11` | `10` | Select |
| `B12` | `11` | Start |
| `B13` | `12` | Home |
| `B14` | `13` | L3 |
| `B15` | `14` | R3 |

In the app:

- **Controllers tab:** Live dual-gamepad visualizer, interface number (`IF0`/`IF1`), report rate (`Hz`), raw hex readout, **Swap P1↔P2**, and **Calibrate** buttons for each player.
- **Calibration wizard:** Guided sheet prompting each button in order with live `lastCapturedRawBit`, progress bar, Back/Skip/Reset/Cancel, and Apply & Save.
- **Mapping tab:** Radial deadzone slider, axis invert toggles (`LX`/`LY`/`RX`/`RY`), Mirror D-pad to Left Stick, analog trigger fallback toggle, Stick-to-D-pad-keys toggles for P1/P2, per-button raw-bit mapping table, and customizable P1/P2 keyboard bindings.

## Chrome MV3 Extension Setup

1. Open `chrome://extensions` in Chrome (or a Chromium-based browser).
2. Enable **Developer mode** (top right).
3. Click **Load unpacked** and select `<repo>/Bridges/ChromeExtension` (or click **Reveal Chrome Extension Folder** inside TwinPad's **Bridges** tab to select the bundled copy).
4. Reload any already-open game tabs so the content scripts attach at `document_start`.

### Behavior & Scoping

- **Active by default when TwinPad is connected:** While `ws://127.0.0.1:47200` is connected, the extension injects `[gp0, gp1, null, null]` in W3C standard format and suppresses the colliding raw `20bc:5500` device.
- **Automatic native passthrough when disconnected:** If TwinPad.app is closed or the WebSocket bridge is off, `navigator.getGamepads()` passes straight through to Chrome's native implementation.
- **Per-site & global overrides:** Use the extension toolbar popup to toggle TwinPad off for a specific hostname (overrides global ON) or disable **Enable on all sites** to allow only `localhost`, `127.0.0.1`, `file://.../gamepad_test.html`, and sites you opt into.

### Local Gamepad Tester

Open `<repo>/Bridges/gamepad_test.html` (or click **Open Gamepad Test Page** in the **Bridges** tab) to inspect all gamepad slots, 17 buttons, 4 axes, and `gamepadconnected`/`gamepaddisconnected` events live. To let the extension inject into local `file://` pages, enable **Allow access to file URLs** on TwinPad's card in `chrome://extensions`.

## Keyboard Mapper Setup

1. Open TwinPad's **Bridges** tab.
2. Click **Open Accessibility Settings** and enable **TwinPad** under **System Settings -> Privacy & Security -> Accessibility**.
3. Click **Refresh** to confirm the trust badge updates, then toggle **Keyboard Mapper** on.
4. Use **Release All Keys** (available in both the **Bridges** tab and the menu bar extra) to immediately send key-up events for any held keys. Quitting TwinPad or disabling the mapper also releases all held keys.

Default keyboard presets:

| Standard Input | Player 1 | Player 2 |
| --- | --- | --- |
| D-pad Up / Down / Left / Right | `W` / `S` / `A` / `D` | Arrow Up / Down / Left / Right |
| A / B / X / Y | `F` / `G` / `R` / `T` | `J` / `K` / `U` / `I` |
| LB / RB | `Q` / `E` | `O` / `P` |
| LT / RT | `Z` / `C` | `N` / `M` |
| Select / Start | `Tab` / `Return` | `B` / `Space` |
| L3 / R3 | `1` / `2` | `3` / `4` |

## Unity Integration

Copy `<repo>/Bridges/Unity/TwinPadBridge.cs` into your Unity project (e.g., `Assets/Scripts/TwinPadBridge.cs`). It uses `System.Net.WebSockets.ClientWebSocket` with **zero external packages** (no Newtonsoft.Json required).

1. Attach `TwinPadBridge` to a persistent `GameObject` in your scene.
2. Read thread-safe snapshots on Unity's main thread via `Player1` and `Player2` (`Connected`, `Axes`, `Buttons`, Unity Y-up `LeftStick`/`RightStick`, `LeftTrigger`/`RightTrigger`, and button helpers like `A`, `B`, `X`, `Y`).
3. *(Optional)* To feed two virtual `UnityEngine.InputSystem.Gamepad` devices (`TwinPadPlayer1` and `TwinPadPlayer2`):
   - Install Unity's **Input System** package (`com.unity.inputsystem`).
   - Add `TWINPAD_INPUT_SYSTEM` to **Project Settings -> Player -> Scripting Define Symbols**.

## WebSocket Protocol

- **Endpoint:** `ws://127.0.0.1:47200` (configurable port in profile; strictly loopback-only via `acceptLocalOnly = true`).
- **Origin validation:** Allows empty `Origin`, `chrome-extension://*`, `http://localhost` (any port/path), and `http://127.0.0.1` (any port/path). Rejects all other origins (including `null` and external hosts).
- **Cadence:** Immediate snapshot on connection, coalesced state-change updates up to 125 Hz, plus a 2 Hz heartbeat.

Example JSON frame:

```json
{
  "type": "state",
  "seq": 42,
  "timestamp": 1735390000123.4,
  "gamepads": [
    {
      "index": 0,
      "id": "TwinPad Player 1 (STANDARD GAMEPAD Vendor: 20bc Product: 5500)",
      "mapping": "standard",
      "connected": true,
      "interfaceNumber": 0,
      "axes": [0.0, 0.0, 0.0, 0.0],
      "buttons": [
        { "pressed": false, "value": 0.0 }
      ]
    },
    {
      "index": 1,
      "id": "TwinPad Player 2 (STANDARD GAMEPAD Vendor: 20bc Product: 5500)",
      "mapping": "standard",
      "connected": true,
      "interfaceNumber": 1,
      "axes": [0.0, 0.0, 0.0, 0.0],
      "buttons": [
        { "pressed": false, "value": 0.0 }
      ]
    }
  ]
}
```

Each `buttons` array contains 17 W3C standard items (`0..16`: A, B, X, Y, LB, RB, LT, RT, Select, Start, L3, R3, D-pad Up, D-pad Down, D-pad Left, D-pad Right, Home).

## Project Structure

```text
TwinPad/
├── Package.swift                  # Swift 6.2 package (macOS 14+, TwinPadCore / TwinPad / TwinPadCoreTests)
├── version.env                    # MARKETING_VERSION and BUILD_NUMBER
├── Sources/
│   ├── TwinPadCore/               # HID decoding, keyboard mapper, WebSocket server, profile & login item managers
│   └── TwinPad/                   # SwiftUI macOS app & MenuBarExtra UI
├── Tests/TwinPadCoreTests/        # Unit tests (HID, keyboard diff, profiles, WebSocket JSON, login item plist)
├── Bridges/
│   ├── ChromeExtension/           # Manifest V3 extension (background, isolated, main, popup)
│   ├── Unity/TwinPadBridge.cs     # Zero-dependency Unity C# bridge
│   └── gamepad_test.html          # Self-contained browser gamepad tester
└── Scripts/
    ├── generate_icon.swift        # Procedural CoreGraphics/AppKit .icns generator
    ├── package_app.sh             # Builds, bundles Bridges & icon, ad-hoc signs & verifies TwinPad.app
    ├── compile_and_run.sh         # Stops running instance, packages, and launches TwinPad.app
    └── install_app.sh             # Installs /Applications/TwinPad.app and manages LaunchAgent
```

## Troubleshooting & Logs

- **Check if the WebSocket bridge is listening:**
  ```bash
  lsof -nP -iTCP:47200 -sTCP:LISTEN
  ```
- **Inspect LaunchAgent status:**
  ```bash
  launchctl print "gui/$(id -u)/com.local.twinpad"
  ```
- **View stdout/stderr logs:**
  ```bash
  cat ~/Library/Logs/TwinPad/twinpad.out.log
  cat ~/Library/Logs/TwinPad/twinpad.err.log
  ```
- **Background startup blocked or awaiting approval:** Open **System Settings -> General -> Login Items & Extensions -> Allow in the Background** and ensure **TwinPad** is enabled.
- **Game still shows colliding controller in Chrome:** Confirm the extension is loaded in `chrome://extensions`, TwinPad shows **Connected** in the extension popup, and reload the tab so `main.js` runs at `document_start`.
- **Keyboard Mapper sends no keys:** Grant Accessibility permission to TwinPad and click **Refresh** in the **Bridges** tab.

## License

This project is licensed under the [MIT License](LICENSE).
