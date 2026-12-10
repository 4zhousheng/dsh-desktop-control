# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.4.2] - 2026-12-10

### Fixed

- **按 Esc 之后再也截不了图。** 用户按物理 Esc 会终止原生辅助进程，客户端随即进入
  单向终态：内部把「会话已启动」标记永远留在 true 上，此后每次调用都在派生子进程
  之前直接抛 `Windows desktop session ended`。旧版的重置判断没有覆盖这条文案，
  于是一个报废的客户端一直挂在缓存里，**直到插件重新加载为止都无法恢复**。
  现在终态错误一律丢弃客户端；截图这类只读操作会自动重建连接并重拍一次，
  结果里注明「已自动重建连接」。输入操作绝不自动重试——重试一次点击就是点两次。

### Changed

- 引擎错误分类抽到 `lib/errors.js`，纯字符串逻辑，可脱离桌面环境断言。

## [0.4.1] - 2026-12-10

### Fixed

- 落点探测不再退回前台窗口。此前当 `WindowFromPoint` 没有返回窗口时会改用
  `GetForegroundWindow`，于是「点在桌面空白处」被误判成「点在当前前台的那个程序」；
  前台恰好是 Agent 自身界面时，一次完全无害的桌面点击也会被拒绝。误判比不做判断更有害。

### Changed

- 纯悬停放行：`computer_use_move` 只移动指针、不产生点击与输入，因此允许经过
  DeepSeek Harness / Codex / ChatGPT 的窗口。点击、拖拽、滚动与文本输入仍然一律拒绝——
  Agent 不得操作自己的审批界面与输入框。
- 拒绝文案改为指明具体原因：目标坐标落在哪个窗口内、命中了哪条规则、以及
  `computer_use_move` 不受此限制。

## [0.4.0] - 2026-12-09

### Added

- **坐标域凭证（`screenshot_id`）**：每次截图生成一张不可变凭证并随图返回编号；
  `click` / `move` / `drag` / `scroll` 必须原样携带，编号不匹配即拒绝，
  杜绝「用旧图的坐标配新图的尺寸」这类难以察觉的错位。
- **显示器拓扑校验**：输入前比对虚拟桌面原点与尺寸、每块屏的位置与缩放。
  分辨率、缩放或显示器布局在截图之后发生变化时直接拒绝，而不是让点击落到偏移位置。
- **坐标域新鲜度提示**：同一张截图内批量执行后，结果附带「已执行 N 个动作」的提示；
  这是提示而非阻断，批量执行仍然允许。
- `lib/coords.js`：坐标换算与拓扑比对抽为纯函数，附带七种显示器布局的单测。
- `lib/probe.js`：落点窗口探测与拓扑采集合并为一次 PowerShell 调用，不新增进程开销。

### Changed

- 坐标换算由等比缩放升级为仿射变换 `屏幕坐标 = 原点 + 图像坐标 × 缩放`；钳制区间改为
  截图实际覆盖的屏幕矩形，不再假设原点为 `(0, 0)`。副屏位于主屏左侧或上方
  （虚拟桌面原点为负）时不再产生偏移。
- 指针工具新增必填参数 `screenshot_id`，属于行为不兼容变更，版本号升至 `0.4.0`。

### Fixed

- 守卫探针的 DPI 感知由系统级升级为 `PER_MONITOR_AWARE_V2`。此前在混合缩放的多屏
  环境下，`WindowFromPoint` 可能被系统按缩放比虚拟化而落到错误的窗口上，
  进而使黑名单守卫失效——这是安全缺陷，不只是坐标问题。

## [Unreleased]

### Added

- First public release preparation.
- Desktop tools: `screenshot`, `click`, `move`, `drag`, `scroll`, `type_text`,
  `paste`, `press_key`.
- Activity overlay: blue top status bar, edge-only vignette, action log card,
  hairline frame. Click-through, never activates, excluded from captures.
- Shard pointer: concave four-facet gem rendered procedurally, applied to the
  arrow and link-hand system cursors while active, restored on exit.
- Two-layer blue halo around the pointer (tight rim glow + wide bloom).
- Foreground guard that refuses password managers, security surfaces, logon and
  UAC prompts, and the agent's own UI.
- Configuration: `dimMode`, `cursorFx`, `overlayFont`, `overlayFontSize`,
  `overlayLabel`, `captureWidth`, `grid`, `blockedProcesses`.

### Fixed

- Overlay text was rendered through a path fill, which broke thin CJK strokes;
  text is now rasterised with `DrawString` and only measured with `AddString`.
- The shard silhouette lost its concave notch at icon size and read as a plain
  triangle; the notch was deepened from `0.14h` to `0.25h` and the rear facet
  lifted from near-black to saturated blue so the bite survives at 34 px.
- A duplicate `using` block inside the generated cursor type aborted the whole
  `Add-Type` compile and silently killed the overlay process.
- Killing the overlay with `TerminateProcess` skipped its exit hook and left the
  system cursor swapped; the plugin now restores cursors independently.
