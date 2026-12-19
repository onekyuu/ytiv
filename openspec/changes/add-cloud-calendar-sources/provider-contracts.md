# 三类日历的数据获取与格式

核对日期为 2026-12-19。下文依据各平台公开文档。请求参数、字段和限制来自官方资料，窗口、筛选和错误处置是 Ytiv 的设计选择。JSON 为裁剪后的合成示例，未访问真实账号。

## Google Calendar

1. 在 Google Cloud 启用 Calendar API，注册桌面 OAuth 客户端，配置同意屏幕及测试用户。按[桌面授权指南](https://developers.google.com/identity/protocols/oauth2/native-app)在系统浏览器完成授权码流程。只申请 `https://www.googleapis.com/auth/calendar.calendarlist.readonly` 与 `https://www.googleapis.com/auth/calendar.events.readonly`。
2. [日历列表](https://developers.google.com/workspace/calendar/api/v3/reference/calendarList/list)用 `GET https://www.googleapis.com/calendar/v3/users/me/calendarList?minAccessRole=reader`。保存 `items[].id`，名称优先用 [summaryOverride](https://developers.google.com/workspace/calendar/api/v3/reference/calendarList)，否则用 `summary`。仅有忙闲权限的日历不提供内容匹配。
3. 对每个选中日历调用 [events.list](https://developers.google.com/workspace/calendar/api/v3/reference/events/list)，路径为 `GET /calendar/v3/calendars/{calendarId}/events`。设置 `singleEvents=true&showDeleted=false&timeZone=UTC`，`timeMin` 限制结束时间下界，`timeMax` 限制开始时间上界，均排除边界，使用带偏移的 RFC 3339。两种列表均循环传递 `nextPageToken → pageToken`，空页也检查令牌。窗口滚动查询不混用 `syncToken`。
4. 按[事件字段](https://developers.google.com/workspace/calendar/api/v3/reference/events)先排除 `status=cancelled`、`start.date` 全天项及 `endTimeUnspecified=true`。重复项用 `recurringEventId + originalStartTime` 定位原实例，用实际起止时间调度，单次用 `id`。描述可能包含 HTML。

```json
{"items":[{"id":"g1","status":"confirmed","summary":"口语","description":"<b>#jp</b>","start":{"dateTime":"2026-12-20T09:00:00+09:00"},"end":{"dateTime":"2026-12-20T10:00:00+09:00"}}]}
```

## Outlook 日历

1. 在 Microsoft Entra 注册支持个人及工作或学校账号的桌面公共客户端。使用[授权码与 PKCE](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow)及[已注册的重定向 URI](https://learn.microsoft.com/en-us/entra/identity-platform/reply-url)，申请委托权限 `Calendars.Read` 和 [offline_access](https://learn.microsoft.com/en-us/entra/identity-platform/scopes-oidc)。[Calendars.ReadBasic 不含正文](https://learn.microsoft.com/en-us/graph/permissions-reference#calendarsreadbasic)，无法满足备注标签匹配。
2. [列举日历](https://learn.microsoft.com/en-us/graph/api/user-list-calendars?view=graph-rest-1.0)用 `GET https://graph.microsoft.com/v1.0/me/calendars`，读取 `value[].id/name`。对所选日历请求 [calendarView](https://learn.microsoft.com/en-us/graph/api/calendar-list-calendarview?view=graph-rest-1.0) 的 `GET /v1.0/me/calendars/{id}/calendarView?startDateTime={from}&endDateTime={to}`，时间显式带 `Z`。它展开重复和例外，普通事件列表不满足此需求。
3. 每页发送 `Prefer: outlook.timezone="UTC", IdType="ImmutableId"`。校验后原样跟随 `@odata.nextLink`，不重建参数。按[事件字段](https://learn.microsoft.com/en-us/graph/api/resources/event?view=graph-rest-1.0)解析 `dateTime` 和 `timeZone`，支持七位小数和无后缀的 UTC 时间。排除 `isAllDay`、`isCancelled` 和 `type=seriesMaster`。取 `subject`、`body.contentType/content`，不以 `bodyPreview` 代替正文。重复实例用 `seriesMasterId + originalStart`，单次用[不可变 ID](https://learn.microsoft.com/en-us/graph/outlook-immutable-id)。

```json
{"value":[{"id":"m1","type":"singleInstance","subject":"口语","body":{"contentType":"text","content":"#jp"},"isAllDay":false,"isCancelled":false,"start":{"dateTime":"2026-12-20T00:00:00.0000000","timeZone":"UTC"},"end":{"dateTime":"2026-12-20T01:00:00.0000000","timeZone":"UTC"}}]}
```

## Notion Calendar 与 Notion 数据库

[Notion Calendar 本地 API](https://www.notion.com/help/notion-calendar-connections)的 `cron://` 用于打开已知事件，未提供枚举聚合视图的读取接口。[关联的 Apple 和 Google 日历](https://www.notion.com/help/manage-your-calendars-and-events)由原来源提供。[带日期属性的数据库](https://www.notion.com/help/use-notion-calendar-with-notion)可显示在 Notion Calendar 中，Ytiv 直接访问用户选定的数据源。无法自动发现用户在 Calendar 中勾选了哪些视图、复制视图筛选或获取未共享的条目。

1. 使用[内部连接令牌](https://developers.notion.com/guides/authorization/overview)，仅启用读取内容，并在 Notion 中把目标数据库共享给该连接。各请求携带 `Authorization: Bearer …` 和 [Notion-Version: 2026-12-01](https://developers.notion.com/reference/versioning)。本阶段面向可自行创建连接的工作区用户。
2. 以 `https://api.notion.com` 为根。按[数据库与数据源模型](https://developers.notion.com/guides/get-started/upgrade-guide-2025-09-03)调用 `GET /v1/databases/{database_id}`，展示 `data_sources[].id/name`。通过 [GET /v1/data_sources/{data_source_id}](https://developers.notion.com/reference/retrieve-a-data-source) 获取属性类型和 ID，绑定标题、一个 `date` 和可选 `rich_text`。刷新时按属性 ID 识别改名，类型失配需重选。
3. [查询数据源](https://developers.notion.com/reference/query-a-data-source)使用 `POST /v1/data_sources/{data_source_id}/query`，这是只读查询。[此版本默认仅返回标题](https://developers.notion.com/guides/get-started/upgrade-guide-2026-12-01)，URL 中逐项重复 `filter_properties` 指定标题、日期和可选备注 ID。请求体示例如下，发送时用实际列 ID。用[非空日期过滤](https://developers.notion.com/reference/filter-data-source-entries)后在本机判断区间相交，避免仅按开始日期筛掉进行中的跨日项。

```json
{"result_type":"page","filter":{"property":"when","date":{"is_not_empty":true}},"page_size":100}
```

4. 逐页读取 `results`，`has_more=true` 时将 `next_cursor` 传入下次请求体的 `start_cursor`。每页检查 `request_status.type=incomplete`，即使 `has_more=false` 也不能接受截断结果。单次查询最多分页至 10,000 条。提示改用较小的专用数据源。
5. 以[页面 ID](https://developers.notion.com/reference/page)标识实例，忽略 `in_trash=true`。按[页面属性格式](https://developers.notion.com/reference/page-property-values)顺序拼接 `plain_text`，日期两端均须含时间和明确偏移，或使用 `time_zone` 指定的 IANA 时区解释无偏移时间。纯日期、空值、缺结束时间、无效范围均跳过。每个页面只产生一次日程，未生成的重复模板不推算，业务状态列不等同于取消。

```json
{"results":[{"object":"page","id":"p1","in_trash":false,"properties":{"任务":{"id":"title","type":"title","title":[{"plain_text":"口语"}]},"时间":{"id":"when","type":"date","date":{"start":"2026-12-20T09:00:00","end":"2026-12-20T10:00:00","time_zone":"Asia/Tokyo"}},"备注":{"id":"memo","type":"rich_text","rich_text":[{"plain_text":"#j"},{"plain_text":"p"}]}}}],"has_more":false,"next_cursor":null}
```

## 统一验收

三个样例各自在名为「学习」的资源下读取。转换后标题均为「口语」、备注为 `#jp`，区间均为 `[2026-12-20T00:00:00Z, 2026-12-20T01:00:00Z)`，实例标识互异。示例 ID 已简写，联调时使用真实服务返回的标识。缺少可见标题或备注时按空文本处理，仍可按日历名匹配。

[Google 错误说明](https://developers.google.com/workspace/calendar/api/guides/errors)指出部分 403 属于限流。结合 [Graph 限流](https://learn.microsoft.com/en-us/graph/throttling)和 [Notion 请求限制](https://developers.notion.com/reference/request-limits)区分可重试错误、授权失效和资源不可用。具体调度策略见[技术设计](design.md)。
