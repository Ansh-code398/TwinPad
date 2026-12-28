(() => {
  "use strict";

  const POPUP_PORT_NAME = "twinpad-popup";

  const wsPill = document.getElementById("wsPill");
  const wsDot = document.getElementById("wsDot");
  const wsText = document.getElementById("wsText");
  const offlineHint = document.getElementById("offlineHint");
  const retryBtn = document.getElementById("retryBtn");

  const p1Dot = document.getElementById("p1Dot");
  const p1Meta = document.getElementById("p1Meta");
  const p2Dot = document.getElementById("p2Dot");
  const p2Meta = document.getElementById("p2Meta");

  const siteTitle = document.getElementById("siteTitle");
  const siteSub = document.getElementById("siteSub");
  const siteToggle = document.getElementById("siteToggle");
  const allSitesToggle = document.getElementById("allSitesToggle");
  const fileNote = document.getElementById("fileNote");

  let activeTabUrl = "";
  let currentSite = null;
  let popupPort = null;

  function countPressed(gp) {
    if (!gp || !Array.isArray(gp.buttons)) {
      return 0;
    }
    let count = 0;
    for (const btn of gp.buttons) {
      if (btn && (btn.pressed || btn.value > 0.5)) {
        count += 1;
      }
    }
    return count;
  }

  function renderPlayer(dotEl, metaEl, wsConnected, gp) {
    const connected = wsConnected && Boolean(gp && gp.connected);
    dotEl.classList.toggle("live", connected);
    if (!wsConnected) {
      metaEl.textContent = "Waiting for app";
    } else if (!connected) {
      metaEl.textContent = "Disconnected";
    } else {
      const pressed = countPressed(gp);
      metaEl.textContent = pressed === 0 ? "Ready · 0 / 17" : `${pressed} / 17 pressed`;
    }
  }

  function renderConnectionAndPlayers(wsConnected, state) {
    wsPill.classList.toggle("connected", wsConnected);
    wsDot.classList.toggle("live", wsConnected);
    wsText.textContent = wsConnected ? "Connected" : "Offline";
    offlineHint.classList.toggle("visible", !wsConnected);

    const gamepads = state && Array.isArray(state.gamepads) ? state.gamepads : [];
    const gp0 = gamepads.find((g) => g && g.index === 0) || null;
    const gp1 = gamepads.find((g) => g && g.index === 1) || null;
    renderPlayer(p1Dot, p1Meta, wsConnected, gp0);
    renderPlayer(p2Dot, p2Meta, wsConnected, gp1);
  }

  function renderStatus(status) {
    if (!status) {
      return;
    }
    renderConnectionAndPlayers(Boolean(status.wsConnected), status.state || null);

    const cfg = status.config || {};
    const enableAll = Boolean(cfg.enableAllSites);
    allSitesToggle.checked = enableAll;

    const site = status.site || {};
    currentSite = site;

    fileNote.classList.toggle("visible", Boolean(site.isFile));

    if (!site.injectable) {
      siteTitle.textContent = "Enable on this site";
      siteSub.textContent = "Not available on browser system pages";
      siteToggle.checked = false;
      siteToggle.disabled = true;
      return;
    }

    siteTitle.textContent = `Enable on ${site.displayName}`;
    siteToggle.checked = Boolean(site.enabled);
    siteToggle.disabled = false;

    if (site.hasExplicitOverride) {
      siteSub.textContent = site.enabled ? "Custom rule: enabled" : "Disabled for this site";
    } else if (enableAll) {
      siteSub.textContent = "Active via \"Enable on all sites\"";
    } else if (site.isDefault) {
      siteSub.textContent = "Enabled by default for local testing";
    } else {
      siteSub.textContent = "Opt-in required for this site";
    }
  }

  function sendMessage(payload) {
    return new Promise((resolve) => {
      chrome.runtime.sendMessage(payload, (response) => {
        if (chrome.runtime.lastError) {
          resolve(null);
          return;
        }
        resolve(response);
      });
    });
  }

  function refreshStatus() {
    return sendMessage({ type: "get_status", tabUrl: activeTabUrl }).then((status) => {
      if (status) {
        renderStatus(status);
      }
    });
  }

  function connectPopupPort() {
    try {
      popupPort = chrome.runtime.connect({ name: POPUP_PORT_NAME });
      let pendingFrame = false;
      let latestMsg = null;

      popupPort.onMessage.addListener((msg) => {
        if (!msg || msg.type !== "ws_state") {
          return;
        }
        latestMsg = msg;
        if (!pendingFrame) {
          pendingFrame = true;
          requestAnimationFrame(() => {
            pendingFrame = false;
            if (latestMsg) {
              renderConnectionAndPlayers(Boolean(latestMsg.wsConnected), latestMsg.state || null);
            }
          });
        }
      });

      popupPort.onDisconnect.addListener(() => {
        popupPort = null;
      });
    } catch (_) {
      popupPort = null;
    }
  }

  siteToggle.addEventListener("change", () => {
    if (!currentSite || !currentSite.injectable || !currentSite.siteKey) {
      return;
    }
    sendMessage({
      type: "set_site_enabled",
      siteKey: currentSite.siteKey,
      enabled: siteToggle.checked,
      tabUrl: activeTabUrl,
    }).then(renderStatus);
  });

  allSitesToggle.addEventListener("change", () => {
    sendMessage({
      type: "set_all_sites",
      enabled: allSitesToggle.checked,
      tabUrl: activeTabUrl,
    }).then(renderStatus);
  });

  retryBtn.addEventListener("click", () => {
    retryBtn.disabled = true;
    retryBtn.textContent = "Trying…";
    sendMessage({ type: "reconnect", tabUrl: activeTabUrl }).then((status) => {
      renderStatus(status);
      setTimeout(() => {
        retryBtn.disabled = false;
        retryBtn.textContent = "Retry";
      }, 450);
    });
  });

  chrome.tabs.query({ active: true, currentWindow: true }, (tabs) => {
    if (tabs && tabs[0] && typeof tabs[0].url === "string") {
      activeTabUrl = tabs[0].url;
    }
    refreshStatus();
    connectPopupPort();
  });

  window.addEventListener("unload", () => {
    if (popupPort) {
      try {
        popupPort.disconnect();
      } catch (_) {
        // Ignore.
      }
      popupPort = null;
    }
  });
})();
