(() => {
  "use strict";

  const INSTALL_KEY = Symbol.for("__twinpad_bridge_main_installed_v1__");
  if (window[INSTALL_KEY]) {
    return;
  }
  Object.defineProperty(window, INSTALL_KEY, {
    value: true,
    enumerable: false,
    configurable: false,
    writable: false,
  });

  const CHANNEL = "__twinpad_bridge_v1__";
  const BUTTON_COUNT = 17;
  const AXIS_COUNT = 4;
  const SLOT_COUNT = 4;
  const RAW_COLLISION_RE = /20bc[^0-9a-f]?5500|vendor:\s*20bc.*product:\s*5500|twin\s*usb\s*joystick/i;

  const navigatorProto =
    typeof Navigator === "function" && Navigator.prototype
      ? Navigator.prototype
      : Object.getPrototypeOf(navigator);

  const protoGetGamepadsDesc = navigatorProto
    ? Object.getOwnPropertyDescriptor(navigatorProto, "getGamepads")
    : null;
  const ownGetGamepadsDesc = Object.getOwnPropertyDescriptor(navigator, "getGamepads");
  const originalGetGamepadsFn =
    (ownGetGamepadsDesc && typeof ownGetGamepadsDesc.value === "function"
      ? ownGetGamepadsDesc.value
      : null) ||
    (protoGetGamepadsDesc && typeof protoGetGamepadsDesc.value === "function"
      ? protoGetGamepadsDesc.value
      : null) ||
    (typeof navigator.getGamepads === "function" ? navigator.getGamepads : null);

  function callOriginalGetGamepads(target) {
    if (!originalGetGamepadsFn) {
      return [null, null, null, null];
    }
    try {
      return originalGetGamepadsFn.call(target || navigator);
    } catch (_) {
      return [null, null, null, null];
    }
  }

  let siteEnabled = false;
  let wsConnected = false;
  let hasState = false;
  let lastSlots = [null, null, null, null];
  let lastConnectedSnapshots = [null, null];
  let lastConnectedFlags = [false, false];
  let lastSeq = null;
  let slotTimestamps = [0, 0];

  const gamepadProto =
    typeof Gamepad === "function" && Gamepad.prototype ? Gamepad.prototype : Object.prototype;
  const buttonProto =
    typeof GamepadButton === "function" && GamepadButton.prototype
      ? GamepadButton.prototype
      : Object.prototype;

  function isInjectionActive() {
    return siteEnabled && wsConnected && hasState;
  }

  function clamp(num, min, max) {
    if (typeof num !== "number" || !Number.isFinite(num)) {
      return 0;
    }
    if (num < min) return min;
    if (num > max) return max;
    return num;
  }

  function buildButton(raw) {
    const value = raw && typeof raw.value === "number" ? clamp(raw.value, 0, 1) : 0;
    const pressed = raw ? Boolean(raw.pressed) || value > 0.5 : false;
    const touched = pressed || value > 0;
    const btn = Object.create(buttonProto);
    Object.defineProperties(btn, {
      pressed: { value: pressed, enumerable: true, configurable: true, writable: false },
      touched: { value: touched, enumerable: true, configurable: true, writable: false },
      value: { value: value, enumerable: true, configurable: true, writable: false },
    });
    return Object.freeze(btn);
  }

  function buildGamepadObject(slotIndex, raw, connectedOverride, timestamp) {
    const isConnected =
      typeof connectedOverride === "boolean" ? connectedOverride : Boolean(raw && raw.connected);

    const axes = new Array(AXIS_COUNT);
    const rawAxes = raw && Array.isArray(raw.axes) ? raw.axes : null;
    for (let i = 0; i < AXIS_COUNT; i += 1) {
      axes[i] = isConnected && rawAxes ? clamp(rawAxes[i], -1, 1) : 0;
    }
    Object.freeze(axes);

    const buttons = new Array(BUTTON_COUNT);
    const rawButtons = raw && Array.isArray(raw.buttons) ? raw.buttons : null;
    for (let i = 0; i < BUTTON_COUNT; i += 1) {
      buttons[i] = buildButton(isConnected && rawButtons ? rawButtons[i] : null);
    }
    Object.freeze(buttons);

    const hapticActuators = Object.freeze([]);
    const defaultId = `TwinPad Player ${slotIndex + 1} (STANDARD GAMEPAD Vendor: 20bc Product: 5500)`;
    const id = raw && typeof raw.id === "string" && raw.id.length > 0 ? raw.id : defaultId;
    const mapping =
      raw && typeof raw.mapping === "string" && raw.mapping.length > 0 ? raw.mapping : "standard";

    const gp = Object.create(gamepadProto);
    Object.defineProperties(gp, {
      index: { value: slotIndex, enumerable: true, configurable: true, writable: false },
      id: { value: id, enumerable: true, configurable: true, writable: false },
      mapping: { value: mapping, enumerable: true, configurable: true, writable: false },
      connected: { value: isConnected, enumerable: true, configurable: true, writable: false },
      timestamp: { value: timestamp, enumerable: true, configurable: true, writable: false },
      axes: { value: axes, enumerable: true, configurable: true, writable: false },
      buttons: { value: buttons, enumerable: true, configurable: true, writable: false },
      hapticActuators: {
        value: hapticActuators,
        enumerable: true,
        configurable: true,
        writable: false,
      },
      vibrationActuator: { value: null, enumerable: true, configurable: true, writable: false },
    });
    return Object.freeze(gp);
  }

  function dispatchGamepadEvent(type, gamepad) {
    let evt = null;
    try {
      if (typeof GamepadEvent === "function") {
        evt = new GamepadEvent(type, { gamepad });
      }
    } catch (_) {
      // Chromium rejects JS-created Gamepad objects in WebIDL GamepadEventInit.
    }
    if (!evt) {
      evt = new Event(type, { bubbles: false, cancelable: false });
      try {
        Object.defineProperty(evt, "gamepad", {
          value: gamepad,
          enumerable: true,
          configurable: true,
          writable: false,
        });
      } catch (_) {
        // Ignore if non-configurable.
      }
    }
    try {
      window.dispatchEvent(evt);
    } catch (_) {
      // Ignore page listener errors.
    }
  }

  function disconnectAllVirtual() {
    const now = performance.now();
    for (let i = 0; i < 2; i += 1) {
      if (lastConnectedFlags[i]) {
        const prev = lastConnectedSnapshots[i];
        const disconnectedSnap = buildGamepadObject(i, prev, false, now);
        lastConnectedFlags[i] = false;
        lastConnectedSnapshots[i] = null;
        lastSlots[i] = null;
        dispatchGamepadEvent("gamepaddisconnected", disconnectedSnap);
      } else {
        lastSlots[i] = null;
      }
    }
    lastSlots[2] = null;
    lastSlots[3] = null;
    lastSeq = null;
  }

  function applyState(state) {
    if (!state || !Array.isArray(state.gamepads)) {
      return;
    }

    const byIndex = [null, null];
    for (const gp of state.gamepads) {
      if (gp && (gp.index === 0 || gp.index === 1)) {
        byIndex[gp.index] = gp;
      }
    }

    const now = performance.now();
    const seqChanged = typeof state.seq !== "number" || state.seq !== lastSeq;
    lastSeq = typeof state.seq === "number" ? state.seq : lastSeq;
    hasState = true;

    const eventsToFire = [];
    for (let i = 0; i < 2; i += 1) {
      const raw = byIndex[i];
      const nextConnected = Boolean(raw && raw.connected);
      const prevConnected = lastConnectedFlags[i];

      if (nextConnected) {
        if (!prevConnected || seqChanged || !lastSlots[i]) {
          slotTimestamps[i] = now;
        }
        const snap = buildGamepadObject(i, raw, true, slotTimestamps[i]);
        lastSlots[i] = snap;
        lastConnectedSnapshots[i] = snap;
        lastConnectedFlags[i] = true;
        if (!prevConnected) {
          eventsToFire.push(["gamepadconnected", snap]);
        }
      } else {
        lastSlots[i] = null;
        if (prevConnected) {
          const disconnectedSnap = buildGamepadObject(i, lastConnectedSnapshots[i], false, now);
          lastConnectedFlags[i] = false;
          lastConnectedSnapshots[i] = null;
          eventsToFire.push(["gamepaddisconnected", disconnectedSnap]);
        }
      }
    }
    lastSlots[2] = null;
    lastSlots[3] = null;

    if (siteEnabled && wsConnected) {
      for (const [type, snap] of eventsToFire) {
        dispatchGamepadEvent(type, snap);
      }
    }
  }

  function handleMessagePayload(payload) {
    if (!payload || typeof payload !== "object") {
      return;
    }

    if (payload.type === "config") {
      const nextSiteEnabled = Boolean(payload.enabled);
      const nextWsConnected = Boolean(payload.wsConnected);
      const wasActive = isInjectionActive();

      siteEnabled = nextSiteEnabled;
      wsConnected = nextWsConnected;

      if (!siteEnabled || !wsConnected) {
        if (wasActive || lastConnectedFlags[0] || lastConnectedFlags[1]) {
          disconnectAllVirtual();
        }
        hasState = false;
        return;
      }

      if (payload.state) {
        applyState(payload.state);
      }
      return;
    }

    if (payload.type === "ws_status") {
      const nextWsConnected = Boolean(payload.wsConnected);
      wsConnected = nextWsConnected;
      if (!nextWsConnected) {
        disconnectAllVirtual();
        hasState = false;
      }
      return;
    }

    if (payload.type === "state") {
      if (!siteEnabled || !wsConnected) {
        return;
      }
      applyState(payload.state);
    }
  }

  window.addEventListener("message", (event) => {
    if (event.source !== window || !event.data || event.data.__channel !== CHANNEL) {
      return;
    }
    if (event.data.source !== "isolated") {
      return;
    }
    handleMessagePayload(event.data.payload);
  });

  // Hide colliding raw 20bc:5500 browser events while TwinPad virtual injection is active.
  function suppressCollidingRawEvent(event) {
    if (!event.isTrusted || !isInjectionActive()) {
      return;
    }
    const id = event.gamepad && typeof event.gamepad.id === "string" ? event.gamepad.id : "";
    if (RAW_COLLISION_RE.test(id)) {
      event.stopImmediatePropagation();
    }
  }
  window.addEventListener("gamepadconnected", suppressCollidingRawEvent, true);
  window.addEventListener("gamepaddisconnected", suppressCollidingRawEvent, true);

  function twinPadGetGamepads() {
    if (this !== navigator && this != null) {
      return callOriginalGetGamepads(this);
    }
    if (isInjectionActive()) {
      // Return a fresh shallow 4-slot array so callers cannot mutate our cached slots.
      const out = new Array(SLOT_COUNT);
      out[0] = lastSlots[0];
      out[1] = lastSlots[1];
      out[2] = null;
      out[3] = null;
      return out;
    }
    return callOriginalGetGamepads(navigator);
  }

  try {
    Object.defineProperty(twinPadGetGamepads, "name", {
      value: "getGamepads",
      configurable: true,
    });
  } catch (_) {
    // Ignore.
  }

  let installed = false;
  if (
    navigatorProto &&
    (!protoGetGamepadsDesc || protoGetGamepadsDesc.configurable) &&
    !ownGetGamepadsDesc
  ) {
    try {
      Object.defineProperty(navigatorProto, "getGamepads", {
        value: twinPadGetGamepads,
        writable: true,
        enumerable: true,
        configurable: true,
      });
      installed = true;
    } catch (_) {
      installed = false;
    }
  }

  if (!installed && (!ownGetGamepadsDesc || ownGetGamepadsDesc.configurable)) {
    try {
      Object.defineProperty(navigator, "getGamepads", {
        value: twinPadGetGamepads,
        writable: true,
        enumerable: true,
        configurable: true,
      });
      installed = true;
    } catch (_) {
      installed = false;
    }
  }

  // Tell isolated.js we are ready so any early config/state gets replayed immediately.
  try {
    window.postMessage(
      {
        __channel: CHANNEL,
        source: "main",
        payload: { type: "ready" },
      },
      "*"
    );
  } catch (_) {
    // Ignore.
  }
})();
