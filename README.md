# dsh-desktop-control

让 DeepSeek Harness 直接看你的 Windows 桌面并操作它：整屏截图、坐标点击、拖拽、滚动、键入与组合键。

它不模拟"浏览器"，而是真的操作你此刻的屏幕——所以它同时提供一层**你看得见的活动提示**：顶部状态条、边缘压暗、左下角行动日志，以及一枚只在操作期间出现的碎片光标。

> **English** — [jump to the English section](#english).

---

## 先读这一条：它需要 OpenAI Codex 的运行时

本插件**不含**任何截图或输入的原生代码，它调用的是你本机 Codex 桌面版自带的原生辅助程序：

```
%LOCALAPPDATA%\OpenAI\Codex\runtimes\cua_node\...\codex-computer-use-swift.exe
```

那个二进制是 **OpenAI 的专有软件**，本仓库不分发、不打包、不修改它。因此：

- 没装 Codex 桌面版，本插件**跑不起来**，会直接报错并告诉你缺什么。
- 卸载本插件不会影响 Codex；卸载 Codex 会让本插件失效。

详见 [NOTICE](NOTICE)。

## 环境要求

| 项 | 要求 |
|---|---|
| 系统 | Windows 10 / 11（x64） |
| 运行时 | 已安装 OpenAI Codex 桌面版（自动发现最新 `cua_node`） |
| 宿主 | DeepSeek Harness（提供 `tools` / `attachments` / `systemPrompt` 服务） |
| Node | ≥ 20 |
| PowerShell | 5.1（系统自带） |

## 安装

先用 link 方式挂进 profile（开发期推荐，改代码即时生效）：

```powershell
# 在 DSH 里
plugin_manager list_bundles            # 确认 bundle 机制可用
```

把本目录链接为插件入口，并在 `cordis.patch.yml` 里启用：

```yaml
- insert:
    - id: computer-use
      name: 'dsh-desktop-control'
      config:
        overlay: true
        dimMode: edge
        cursorFx: true
        captureWidth: 1280
```

## 配置

| 字段 | 默认 | 说明 |
|---|---|---|
| `runtimeRoot` | 空 | Codex `cua_node` 版本目录；留空自动发现最新一份 |
| `helperPath` | 空 | 原生辅助程序路径；留空用运行时内置路径 |
| `timeoutMs` | `0` | 单次原生请求超时；`0` 用运行时默认 |
| `foregroundGuard` | `true` | 输入前探测前台程序，拒绝危险目标 |
| `overlay` | `true` | 操作时显示压暗与状态条 |
| `dimMode` | `edge` | `edge` 只压边缘 / `full` 整体轻压 / `none` 不压 |
| `cursorFx` | `true` | 操作期间把系统箭头与链接手型换成碎片光标，结束还原 |
| `overlayFont` | `华文行楷` | 状态条字体；缺失时自动回退到雅黑 / Segoe UI |
| `overlayFontSize` | `15` | 状态条字号（pt） |
| `overlayLabel` | 本地化 | 状态条文字 |
| `captureWidth` | `1280` | 截图输出宽度；`0` 不缩放 |
| `grid` | `false` | 调试用：截图边缘叠加坐标标尺 |
| `blockedProcesses` | 空 | 追加的进程黑名单，逗号分隔 |

## 视觉提示

- **顶部状态条**：`DSH 正在操作您的电脑`，蓝底、下方一点阴影，贴在屏幕顶边。
- **边缘压暗**：只在四周做一层极轻的暗角，提示"控制期"，不遮挡内容。
- **行动日志**：左下角，最多三行，记录正在执行的动作（截图属于观察，不入日志）。
- **碎片光标**：一颗蓝色晶体碎片，带双层辉光；同时替换箭头与链接手型，结束即还原。
- **不污染截图**：以上覆盖层使用 `WDA_EXCLUDEFROMCAPTURE`，模型自己的截图里看不到它们，模型看到的永远是干净桌面。

## 安全模型

- 点击穿透、绝不抢焦点（`WS_EX_TRANSPARENT | WS_EX_NOACTIVATE`）。
- 输入前探测前台程序，**拒绝**密码管理器、杀毒/安全中心、登录/锁屏、UAC 提权对话框，以及 Agent 自身界面。
- 禁止 Windows/Meta 键。
- 提交表单、发送消息、上传文件、删除数据、支付与安装软件这类不可逆动作，需要在对话中取得用户确认。
- **不联网**：插件没有任何网络请求，截图只落在本机临时目录并在用完后清理。

完整说明见 [SECURITY.md](SECURITY.md)。

## 已知限制

- 仅 Windows。仅 x64。
- 依赖 Codex 运行时（见上）。
- 光标替换只覆盖箭头与链接手型；文本插入符（I-beam）、忙碌转圈保持系统原样。
- 多显示器坐标按虚拟桌面展开；极少数模态框会让原生辅助程序报 `Cursor could not reach the requested position`，此时改用键盘。
- 终端可操作，这是刻意设计。

## 开发

```
index.js        插件入口：工具注册、原生调用、坐标映射、覆盖层驱动
overlay.ps1     覆盖层（压暗/状态条/日志/碎片光标），PowerShell 5.1 + WinForms
resize.ps1      截图缩放与边缘标尺
docs/DETAIL.md  实现细节与踩过的坑
tools/          语法检查与人工验收脚本
```

```powershell
npm run check    # JS 语法 + PowerShell 语法
npm run verify   # 人工验收：光标替换三态判据
```

`overlay.ps1` 里的 `GemCursor` 是**生成块**，源码在项目的单一来源文件里，头部有 `GENERATED BLOCK` 标记——不要手改副本。

## 许可证

代码：MIT，见 [LICENSE](LICENSE)。
外部运行时：OpenAI 专有，本仓库不含，见 [NOTICE](NOTICE)。
本项目与 OpenAI 无关联，未获其背书。

---

## English

`dsh-desktop-control` lets DeepSeek Harness see and operate your Windows desktop:
full-screen screenshots, coordinate clicks, drags, scrolling, typing and key chords.

**It requires the OpenAI Codex desktop runtime.** The plugin contains no native
capture or input code; it invokes the proprietary helper that ships with Codex
(`...\cua_node\...\codex-computer-use-swift.exe`). That binary is not included,
not bundled, and not modified by this repository. Without Codex installed, the
plugin fails with an explicit error.

- **Platform**: Windows 10/11 x64, Node ≥ 20, PowerShell 5.1, DeepSeek Harness.
- **Safety**: click-through overlay, never steals focus, refuses password
  managers / security settings / logon screens / UAC / the agent's own UI,
  no Windows/Meta keys, no network access at all.
- **Visibility**: a blue top bar, a subtle edge vignette, an action log card and
  a shard cursor replace the arrow and hand pointer — all excluded from the
  model's own screenshots.
- **License**: MIT for this code. The external runtime is OpenAI's proprietary
  software and is not distributed here. Not affiliated with OpenAI.

Configuration, limitations and implementation notes mirror the Chinese section
above; see [docs/DETAIL.md](docs/DETAIL.md) for the deep dive.
