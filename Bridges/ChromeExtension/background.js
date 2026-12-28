(() => {
  "use strict";

  const WS_URL = "ws://127.0.0.1:47200";
  const STORAGE_KEY = "twinpadConfigV1";
  const CONTENT_PORT_NAME = "twinpad-bridge";
  const POPUP_PORT_NAME = "twinpad-popup";
  const BACKOFF_INITIAL_MS = 500;
  const BACKOFF_MAX_MS = 5000;

  let config = {
    enableAllSites: true,
    enabledHosts: {},
  };
  let configLoaded = false;
  let configLoadPromise = null;

  let ws = null;
  let wsConnected = false;
  let latestState = null;
  let reconnectTimer = null;
  let reconnectDelayMs = BACKOFF_INITIAL_MS;

  // Map<chrome.runtime.Port, { url: string, siteKey: string, enabled: boolean }>
  const contentPorts = new Map();
  // Set<chrome.runtime.Port>
  const popupPorts = new Set();

  function normalizeConfig(raw) {
    const out = {
      enableAllSites: true,
      enabledHosts: {},
    };
    if (raw && typeof raw === "object") {
      if (typeof raw.enableAllSites === "boolean") {
        out.enableAllSites = raw.enableAllSites;
      }
      if (raw.enabledHosts && typeof raw.enabledHosts === "object") {
        for (const [k, v] of Object.entries(raw.enabledHosts)) {
          if (typeof k === "string" && k.length > 0 && typeof v === "boolean") {
            out.enabledHosts[k] = v;
          }
        }
      }
    }
    return out;
  }

  function ensureConfigLoaded() {
    if (configLoaded) {
      return Promise.resolve(config);
    }
    if (!configLoadPromise) {
      configLoadPromise = new Promise((resolve) => {
        try {
          chrome.storage.local.get([STORAGE_KEY], (result) => {
            if (chrome.runtime.lastError) {
              console.warn("[TwinPad] storage.get error:", chrome.runtime.lastError.message);
            } else {
              config = normalizeConfig(result && result[STORAGE_KEY]);
            }
            configLoaded = true;
            resolve(config);
          });
        } catch (err) {
          console.warn("[TwinPad] storage.get exception:", err);
          configLoaded = true;
          resolve(config);
        }
      });
    }
    return configLoadPromise;
  }

  function persistConfig() {
    return new Promise((resolve) => {
      try {
        chrome.storage.local.set({ [STORAGE_KEY]: config }, () => {
          if (chrome.runtime.lastError) {
            console.warn("[TwinPad] storage.set error:", chrome.runtime.lastError.message);
          }
          resolve();
        });
      } catch (err) {
        console.warn("[TwinPad] storage.set exception:", err);
        resolve();
      }
    });
  }

  function parseSiteInfo(urlStr) {
    if (typeof urlStr !== "string" || urlStr.length === 0) {
      return { siteKey: "", displayName: "", injectable: false, isDefault: false, isFile: false };
    }
    let parsed;
    try {
      parsed = new URL(urlStr);
    } catch (_) {
      return { siteKey: "", displayName: "", injectable: false, isDefault: false, isFile: false };
    }

    const proto = parsed.protocol.toLowerCase();
    if (proto === "http:" || proto === "https:") {
      const hostname = parsed.hostname.toLowerCase();
      const isDefault =
        hostname === "localhost" || hostname === "127.0.0.1" || hostname === "[::1]";
      return {
        siteKey: hostname,
        displayName: hostname,
        injectable: hostname.length > 0,
        isDefault,
        isFile: false,
      };
    }

    if (proto === "file:") {
      const pathname = parsed.pathname || "";
      const lowerPath = pathname.toLowerCase();
      const isDefault =
        lowerPath === "/gamepad_test.html" || lowerPath.endsWith("/gamepad_test.html");
      const lastSlash = pathname.lastIndexOf("/");
      const basename = lastSlash >= 0 ? pathname.slice(lastSlash + 1) : pathname;
      return {
        siteKey: "file:" + pathname,
        displayName: basename || "Local file",
        injectable: true,
        isDefault,
        isFile: true,
      };
    }

    return { siteKey: "", displayName: "", injectable: false, isDefault: false, isFile: false };
  }

  function isEnabledForInfo(info, cfg) {
    if (!info || !info.injectable) {
      return false;
    }
    // Explicit per-site override takes precedence over global enableAllSites.
    if (Object.prototype.hasOwnProperty.call(cfg.enabledHosts, info.siteKey)) {
      return Boolean(cfg.enabledHosts[info.siteKey]);
    }
    if (cfg.enableAllSites) {
      return true;
    }
    return info.isDefault;
  }

  function isEnabledForUrl(urlStr, cfg) {
    return isEnabledForInfo(parseSiteInfo(urlStr), cfg);
  }

  function safePost(port, message) {
    try {
      port.postMessage(message);
      return true;
    } catch (_) {
      return false;
    }
  }

  function pushConfigToPort(port, entry) {
    const info = parseSiteInfo(entry.url);
    entry.siteKey = info.siteKey;
    entry.enabled = isEnabledForInfo(info, config);
    const message = {
      type: "config",
      enabled: entry.enabled,
      siteKey: entry.siteKey,
      wsConnected,
      state: entry.enabled && wsConnected ? latestState : null,
    };
    if (!safePost(port, message)) {
      contentPorts.delete(port);
    }
  }

  function pushConfigToAllContentPorts() {
    for (const [port, entry] of contentPorts.entries()) {
      pushConfigToPort(port, entry);
    }
  }

  function broadcastWsStatus() {
    for (const [port] of contentPorts.entries()) {
      if (!safePost(port, { type: "ws_status", wsConnected })) {
        contentPorts.delete(port);
      }
    }
    broadcastPopupUpdate();
  }

  function broadcastState(state) {
    for (const [port, entry] of contentPorts.entries()) {
      if (!entry.enabled) {
        continue;
      }
      if (!safePost(port, { type: "state", state })) {
        contentPorts.delete(port);
      }
    }
    broadcastPopupUpdate();
  }

  function buildStatusPayload(activeTabUrl) {
    const info = parseSiteInfo(activeTabUrl || "");
    const hasExplicitOverride =
      info.siteKey.length > 0 &&
      Object.prototype.hasOwnProperty.call(config.enabledHosts, info.siteKey);
    return {
      type: "status",
      wsConnected,
      endpoint: WS_URL,
      state: wsConnected ? latestState : null,
      config: {
        enableAllSites: config.enableAllSites,
        enabledHosts: config.enabledHosts,
      },
      site: {
        siteKey: info.siteKey,
        displayName: info.displayName,
        injectable: info.injectable,
        isDefault: info.isDefault,
        isFile: info.isFile,
        hasExplicitOverride,
        enabled: isEnabledForInfo(info, config),
      },
    };
  }

  function broadcastPopupUpdate() {
    if (popupPorts.size === 0) {
      return;
    }
    const payload = {
      type: "ws_state",
      wsConnected,
      endpoint: WS_URL,
      state: wsConnected ? latestState : null,
      config: {
        enableAllSites: config.enableAllSites,
        enabledHosts: config.enabledHosts,
      },
    };
    for (const port of popupPorts) {
      if (!safePost(port, payload)) {
        popupPorts.delete(port);
      }
    }
  }

  function scheduleReconnect(immediate) {
    if (reconnectTimer !== null) {
      if (!immediate) {
        return;
      }
      clearTimeout(reconnectTimer);
      reconnectTimer = null;
    }
    const delay = immediate
      ? 0
      : Math.min(reconnectDelayMs + Math.floor(Math.random() * 150), BACKOFF_MAX_MS);
    reconnectDelayMs = immediate
      ? BACKOFF_INITIAL_MS
      : Math.min(reconnectDelayMs * 2, BACKOFF_MAX_MS);

    reconnectTimer = setTimeout(() => {
      reconnectTimer = null;
      connectWebSocket();
    }, delay);
  }

  function connectWebSocket(forceReset) {
    if (forceReset && ws) {
      const oldWs = ws;
      ws = null;
      try {
        oldWs.onopen = null;
        oldWs.onmessage = null;
        oldWs.onerror = null;
        oldWs.onclose = null;
        oldWs.close();
      } catch (_) {
        // Ignore close errors.
      }
    }

    if (ws && (ws.readyState === WebSocket.OPEN || ws.readyState === WebSocket.CONNECTING)) {
      return;
    }

    let socket;
    try {
      socket = new WebSocket(WS_URL);
    } catch (_) {
      wsConnected = false;
      latestState = null;
      broadcastWsStatus();
      scheduleReconnect(false);
      return;
    }

    ws = socket;

    socket.onopen = () => {
      if (ws !== socket) {
        return;
      }
      reconnectDelayMs = BACKOFF_INITIAL_MS;
      wsConnected = true;
      broadcastWsStatus();
    };

    socket.onmessage = (event) => {
      if (ws !== socket || typeof event.data !== "string") {
        return;
      }
      let msg;
      try {
        msg = JSON.parse(event.data);
      } catch (_) {
        return;
      }
      if (!msg || msg.type !== "state" || !Array.isArray(msg.gamepads)) {
        return;
      }
      latestState = msg;
      if (!wsConnected) {
        wsConnected = true;
        broadcastWsStatus();
      }
      broadcastState(msg);
    };

    socket.onerror = () => {
      // onclose handles state transition and backoff scheduling.
    };

    socket.onclose = () => {
      if (ws !== socket) {
        return;
      }
      ws = null;
      const wasConnected = wsConnected;
      wsConnected = false;
      latestState = null;
      if (wasConnected) {
        broadcastWsStatus();
      } else {
        broadcastPopupUpdate();
      }
      scheduleReconnect(false);
    };
  }

  function resolvePortUrl(port, reportedUrl) {
    // Prefer top-level tab URL so embedded iframes inherit the page's site permission.
    const tabUrl = port.sender && port.sender.tab && port.sender.tab.url;
    if (typeof tabUrl === "string" && tabUrl.length > 0) {
      return tabUrl;
    }
    if (typeof reportedUrl === "string" && reportedUrl.length > 0) {
      return reportedUrl;
    }
    const senderUrl = port.sender && port.sender.url;
    return typeof senderUrl === "string" ? senderUrl : "";
  }

  chrome.runtime.onConnect.addListener((port) => {
    if (port.name === CONTENT_PORT_NAME) {
      const entry = {
        url: resolvePortUrl(port, ""),
        siteKey: "",
        enabled: false,
      };
      contentPorts.set(port, entry);

      ensureConfigLoaded().then(() => {
        if (!contentPorts.has(port)) {
          return;
        }
        pushConfigToPort(port, entry);
      });

      port.onMessage.addListener((msg) => {
        if (!msg || typeof msg !== "object") {
          return;
        }
        if (msg.type === "hello") {
          entry.url = resolvePortUrl(port, msg.url);
          ensureConfigLoaded().then(() => {
            if (!contentPorts.has(port)) {
              return;
            }
            pushConfigToPort(port, entry);
          });
          if (!ws && reconnectTimer === null) {
            connectWebSocket(false);
          }
        }
      });

      port.onDisconnect.addListener(() => {
        contentPorts.delete(port);
      });
      return;
    }

    if (port.name === POPUP_PORT_NAME) {
      popupPorts.add(port);
      ensureConfigLoaded().then(() => {
        if (!popupPorts.has(port)) {
          return;
        }
        broadcastPopupUpdate();
      });
      if (!ws && reconnectTimer === null) {
        connectWebSocket(false);
      }
      port.onDisconnect.addListener(() => {
        popupPorts.delete(port);
      });
    }
  });

  chrome.runtime.onMessage.addListener((msg, sender, sendResponse) => {
    if (!msg || typeof msg !== "object") {
      return false;
    }

    if (msg.type === "get_status") {
      ensureConfigLoaded().then(() => {
        sendResponse(buildStatusPayload(msg.tabUrl || ""));
      });
      return true;
    }

    if (msg.type === "set_site_enabled") {
      ensureConfigLoaded().then(async () => {
        const siteKey = typeof msg.siteKey === "string" ? msg.siteKey : "";
        if (siteKey.length > 0) {
          config.enabledHosts[siteKey] = Boolean(msg.enabled);
          await persistConfig();
          pushConfigToAllContentPorts();
          broadcastPopupUpdate();
        }
        sendResponse(buildStatusPayload(msg.tabUrl || ""));
      });
      return true;
    }

    if (msg.type === "set_all_sites") {
      ensureConfigLoaded().then(async () => {
        config.enableAllSites = Boolean(msg.enabled);
        await persistConfig();
        pushConfigToAllContentPorts();
        broadcastPopupUpdate();
        sendResponse(buildStatusPayload(msg.tabUrl || ""));
      });
      return true;
    }

    if (msg.type === "reconnect") {
      reconnectDelayMs = BACKOFF_INITIAL_MS;
      connectWebSocket(true);
      ensureConfigLoaded().then(() => {
        sendResponse(buildStatusPayload(msg.tabUrl || ""));
      });
      return true;
    }

    return false;
  });

  chrome.storage.onChanged.addListener((changes, areaName) => {
    if (areaName !== "local" || !changes || !changes[STORAGE_KEY]) {
      return;
    }
    config = normalizeConfig(changes[STORAGE_KEY].newValue);
    configLoaded = true;
    pushConfigToAllContentPorts();
    broadcastPopupUpdate();
  });

  chrome.runtime.onInstalled.addListener(() => {
    ensureConfigLoaded().then(() => connectWebSocket(false));
  });

  chrome.runtime.onStartup.addListener(() => {
    ensureConfigLoaded().then(() => connectWebSocket(false));
  });

  ensureConfigLoaded().then(() => {
    connectWebSocket(false);
  });

  // Expose helper only for sanity checks in tests if evaluated outside Chrome.
  if (typeof globalThis !== "undefined") {
    globalThis.__twinpadIsEnabledForUrl = isEnabledForUrl;
  }
})();
