(() => {
  "use strict";

  const CHANNEL = "__twinpad_bridge_v1__";
  const PORT_NAME = "twinpad-bridge";
  const RECONNECT_INITIAL_MS = 300;
  const RECONNECT_MAX_MS = 5000;

  let port = null;
  let reconnectTimer = null;
  let reconnectDelayMs = RECONNECT_INITIAL_MS;
  let contextInvalidated = false;

  // Cache last config/state so if main.js finishes attaching its listener
  // after the first background message arrives, it still gets synced cleanly.
  let lastConfig = null;
  let lastWsConnected = false;
  let lastState = null;

  function postToMain(payload) {
    try {
      window.postMessage(
        {
          __channel: CHANNEL,
          source: "isolated",
          payload,
        },
        "*"
      );
    } catch (_) {
      // Ignore pages that block postMessage.
    }
  }

  function handleBackgroundMessage(msg) {
    if (!msg || typeof msg !== "object") {
      return;
    }
    if (msg.type === "config") {
      lastConfig = {
        type: "config",
        enabled: Boolean(msg.enabled),
        siteKey: typeof msg.siteKey === "string" ? msg.siteKey : "",
        wsConnected: Boolean(msg.wsConnected),
        state: msg.state || null,
      };
      lastWsConnected = lastConfig.wsConnected;
      lastState = lastConfig.enabled && lastConfig.wsConnected ? lastConfig.state : null;
      postToMain(lastConfig);
      return;
    }
    if (msg.type === "ws_status") {
      lastWsConnected = Boolean(msg.wsConnected);
      if (!lastWsConnected) {
        lastState = null;
      }
      if (lastConfig) {
        lastConfig.wsConnected = lastWsConnected;
        if (!lastWsConnected) {
          lastConfig.state = null;
        }
      }
      postToMain({ type: "ws_status", wsConnected: lastWsConnected });
      return;
    }
    if (msg.type === "state") {
      lastState = msg.state || null;
      if (lastConfig && lastConfig.enabled) {
        lastConfig.state = lastState;
      }
      postToMain({ type: "state", state: lastState });
    }
  }

  function scheduleReconnect() {
    if (contextInvalidated || reconnectTimer !== null) {
      return;
    }
    const delay = reconnectDelayMs;
    reconnectDelayMs = Math.min(reconnectDelayMs * 2, RECONNECT_MAX_MS);
    reconnectTimer = setTimeout(() => {
      reconnectTimer = null;
      connect();
    }, delay);
  }

  function sendHello(activePort) {
    try {
      activePort.postMessage({
        type: "hello",
        url: window.location.href,
        hostname: window.location.hostname || "",
      });
    } catch (_) {
      // onDisconnect handles retry.
    }
  }

  function markInvalidated() {
    contextInvalidated = true;
    port = null;
    if (reconnectTimer !== null) {
      clearTimeout(reconnectTimer);
      reconnectTimer = null;
    }
    lastWsConnected = false;
    lastState = null;
    postToMain({ type: "ws_status", wsConnected: false });
  }

  function connect() {
    if (contextInvalidated || port) {
      return;
    }
    if (typeof chrome === "undefined" || !chrome.runtime || !chrome.runtime.id) {
      markInvalidated();
      return;
    }

    let nextPort;
    try {
      nextPort = chrome.runtime.connect({ name: PORT_NAME });
    } catch (_) {
      if (!chrome.runtime || !chrome.runtime.id) {
        markInvalidated();
      } else {
        scheduleReconnect();
      }
      return;
    }

    port = nextPort;
    reconnectDelayMs = RECONNECT_INITIAL_MS;

    nextPort.onMessage.addListener(handleBackgroundMessage);

    nextPort.onDisconnect.addListener(() => {
      if (port === nextPort) {
        port = null;
      }
      if (!chrome.runtime || !chrome.runtime.id) {
        markInvalidated();
        return;
      }
      // Keep retrying silently so service worker idle restarts recover smoothly.
      scheduleReconnect();
    });

    sendHello(nextPort);
  }

  window.addEventListener("message", (event) => {
    if (event.source !== window || !event.data || event.data.__channel !== CHANNEL) {
      return;
    }
    if (event.data.source !== "main") {
      return;
    }
    const payload = event.data.payload;
    if (!payload || payload.type !== "ready") {
      return;
    }
    if (lastConfig) {
      postToMain({
        type: "config",
        enabled: lastConfig.enabled,
        siteKey: lastConfig.siteKey,
        wsConnected: lastWsConnected,
        state: lastConfig.enabled && lastWsConnected ? lastState : null,
      });
    }
    if (!port && !contextInvalidated) {
      connect();
    }
  });

  window.addEventListener("pageshow", () => {
    if (contextInvalidated) {
      return;
    }
    if (!port) {
      reconnectDelayMs = RECONNECT_INITIAL_MS;
      connect();
    } else {
      sendHello(port);
    }
  });

  document.addEventListener("visibilitychange", () => {
    if (!document.hidden && !port && !contextInvalidated) {
      reconnectDelayMs = RECONNECT_INITIAL_MS;
      connect();
    }
  });

  connect();
})();
