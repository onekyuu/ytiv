# Google 日历的数据获取与格式

核对日期为 2026-12-19。下文依据Google 公开文档。请求参数、字段和限制来自官方资料，窗口、筛选和错误处置是 Ytiv 的设计选择。JSON 为裁剪后的合成示例，未访问真实账号。

## Google Calendar

1. 在 Google Cloud 启用 Calendar API，注册桌面 OAuth 客户端，配置同意屏幕及测试用户。按[桌面授权指南](https://developers.google.com/identity/protocols/oauth2/native-app)在系统浏览器完成授权码流程。只申请 `https://www.googleapis.com/auth/calendar.calendarlist.readonly` 与 `https://www.googleapis.com/auth/calendar.events.readonly`。
2. [日历列表](https://developers.google.com/workspace/calendar/api/v3/reference/calendarList/list)用 `GET https://www.googleapis.com/calendar/v3/users/me/calendarList?minAccessRole=reader`。保存 `items[].id`，名称优先用 [summaryOverride](https://developers.google.com/workspace/calendar/api/v3/reference/calendarList)，否则用 `summary`。仅有忙闲权限的日历不提供内容匹配。
3. 对每个选中日历调用 [events.list](https://developers.google.com/workspace/calendar/api/v3/reference/events/list)，路径为 `GET /calendar/v3/calendars/{calendarId}/events`。设置 `singleEvents=true&showDeleted=false&timeZone=UTC`，`timeMin` 限制结束时间下界，`timeMax` 限制开始时间上界，均排除边界，使用带偏移的 RFC 3339。两种列表均循环传递 `nextPageToken → pageToken`，空页也检查令牌。窗口滚动查询不混用 `syncToken`。
4. 按[事件字段](https://developers.google.com/workspace/calendar/api/v3/reference/events)先排除 `status=cancelled`、`start.date` 全天项及 `endTimeUnspecified=true`。重复项用 `recurringEventId + originalStartTime` 定位原实例，用实际起止时间调度，单次用 `id`。描述可能包含 HTML。

```json
{"items":[{"id":"g1","status":"confirmed","summary":"口语","description":"<b>#jp</b>","start":{"dateTime":"2026-12-20T09:00:00+09:00"},"end":{"dateTime":"2026-12-20T10:00:00+09:00"}}]}
```

## 统一验收

两端使用同一合成样例，在名为「学习」的资源下读取。转换后标题为「口语」、备注为 `#jp`，区间为 `[2026-12-20T00:00:00Z, 2026-12-20T01:00:00Z)`。示例 ID 已简写，联调时使用真实服务返回的标识。缺少可见标题或备注时按空文本处理，仍可按日历名匹配。

[Google 错误说明](https://developers.google.com/workspace/calendar/api/guides/errors)指出部分 403 属于限流。应区分可重试错误、授权失效和资源不可用。具体调度策略见[技术设计](design.md)。
