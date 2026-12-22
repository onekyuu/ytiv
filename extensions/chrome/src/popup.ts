import { isEdge, nativeHost } from "./platform.js";
import { checkConnection } from "./handshake.js";

const status = document.querySelector('[role="status"]');
const retry = document.querySelector("button");

if (status && retry) {
  const refresh = async () => {
    retry.disabled = true;
    status.textContent = "正在连接本机客户端…";
    try {
      if (!(await nativeHost())) {
        status.textContent = "仅支持 Windows 与 macOS 客户端。";
        return;
      }
      const synced = await chrome.runtime.sendMessage("connection");
      const connected =
        synced === true ||
        (await checkConnection((host, message) =>
          chrome.runtime.sendNativeMessage(host, message),
        ));
      if (synced === true) {
        status.textContent = "已连接到 Ytiv · 当前配置正在同步";
      } else {
        status.textContent = connected
          ? "本机通信正常，等待规则同步…"
          : "客户端响应无法识别";
      }
    } catch {
      status.textContent = "请启动 Ytiv 并检查本机宿主注册。";
    } finally {
      retry.disabled = false;
    }
  };

  chrome.extension.isAllowedIncognitoAccess((allowed) => {
    const coverage = document.querySelector(".coverage");
    if (!coverage) return;
    const mode = isEdge() ? "InPrivate" : "无痕";
    coverage.textContent = allowed
      ? `此配置的${mode}窗口已授权。`
      : `${mode}窗口未授权。请在扩展管理 → Ytiv → 详情中允许${mode}访问。`;
  });
  retry.addEventListener("click", refresh);
  await refresh();
}
