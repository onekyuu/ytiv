const brand = document.querySelector("header")!.textContent!.trim();
const title = document.querySelector("h1")!;
const site = document.querySelector(".site")!;
const mode = document.querySelector(".mode")!;
const end = document.querySelector("time")!;
const details = document.querySelector("dl")!;
const back = document.querySelector<HTMLButtonElement>(".return")!;
const unlock = document.querySelector<HTMLButtonElement>(".unlock")!;
const notice = document.querySelector('[role="status"]')!;

async function refresh(action = "status") {
  const reply = await chrome.runtime.sendMessage(action).catch(() => null);
  if (reply?.returned) return;
  unlock.hidden = !reply?.restricted;
  back.hidden = !reply || reply.restricted;
  details.hidden = !reply?.restricted;
  if (!reply) {
    title.textContent = "无法读取原标签页";
    notice.textContent = "请重新访问目标网址。";
    return;
  }
  site.textContent = reply.host;
  title.textContent = reply.restricted ? "此网站暂时受限" : "可以返回了";
  document.title = `${title.textContent} · ${brand}`;
  notice.textContent = reply.restricted
    ? ""
    : "页面会留在这里，直到你选择返回。";
  if (reply.restricted) {
    if (action === "unlock") {
      notice.textContent = reply.accepted
        ? `请在 ${brand} 中填写理由并连续按住 30 秒。`
        : `请求未送达或规则已变化，请检查 ${brand} 的连接后重试。`;
    }
    mode.textContent = reply.name;
    const deadline = new Date(reply.endMs);
    end.dateTime = deadline.toISOString();
    end.textContent = deadline.toLocaleString([], {
      dateStyle: "short",
      timeStyle: "short",
    });
  }
}

unlock.addEventListener("click", async () => {
  unlock.disabled = true;
  try {
    await refresh("unlock");
  } finally {
    unlock.disabled = false;
  }
});
back.addEventListener("click", () => void refresh("return"));
chrome.storage.session.onChanged.addListener((changes) => {
  if (changes.snapshot) void refresh();
});
await refresh();
export {};
