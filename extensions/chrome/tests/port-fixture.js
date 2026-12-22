// 只复制进临时扩展。保留真实的 worker、定时、标签页和拦截页，隔离本机端口。
globalThis.testRequests = [];
chrome.runtime.connectNative = (host) => {
  const expected = { win: "local.ytiv.windows", mac: "local.ytiv.mac" };
  let message;
  let disconnect;
  let closed = false;
  return {
    onMessage: { addListener: (fn) => (message = fn) },
    onDisconnect: { addListener: (fn) => (disconnect = fn) },
    disconnect: () => { closed = true; },
    async postMessage(request) {
      const { os } = await chrome.runtime.getPlatformInfo();
      if (expected[os] + (request.browser === "edge" ? ".edge" : "") !== host) return disconnect();
      globalThis.testRequests.push(request);
      try {
        const response = await fetch(chrome.runtime.getURL("reply"), { cache: "no-store" });
        const snapshot = await response.json();
        if (closed) return;
        message(request.type === "unlock"
          ? { type: "unlockResult", v: 1, accepted: true }
          : snapshot);
      } catch {
        if (!closed) disconnect();
      }
    },
  };
};
