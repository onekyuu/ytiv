import { checkConnection } from "./handshake.js";

const status = document.querySelector('[role="status"]');
const retry = document.querySelector("button");

if (status && retry) {
  const refresh = async () => {
    retry.disabled = true;
    status.textContent = "正在连接 Mac 客户端…";
    try {
      const connected = await checkConnection((host, message) =>
        chrome.runtime.sendNativeMessage(host, message),
      );
      status.textContent = connected ? "已连接到 Ytiv" : "客户端响应无法识别";
    } catch {
      status.textContent = "请启动 Ytiv 并检查本机宿主注册。";
    } finally {
      retry.disabled = false;
    }
  };

  retry.addEventListener("click", refresh);
  await refresh();
}
