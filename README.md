# dsh-desktop-control

让 DeepSeek Harness 真的会用你的 Windows 电脑。

![MIT](https://img.shields.io/badge/license-MIT-blue)
![Windows](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D4)
![DSH](https://img.shields.io/badge/for-DeepSeek%20Harness-4F46E5)

![覆盖层布局示意](docs/overlay-preview.svg)

---

## 这是什么

一个 DeepSeek Harness 插件。装上之后，Harness 里的 Agent 不再只能读文件、跑命令——它能看到你的整个桌面，并像人一样操作它：截图、点按钮、拖滑块、滚页面、敲键盘。

它不是在模拟浏览器，也不是在调用某个 App 的私有接口。**它就是握着你的鼠标**。所以它同时给了你一层看得见的东西：顶部一条状态条、屏幕四周一层很淡的压暗、左下角一个滚动播报动作的日志，以及一枚只在这段时间里出现的蓝色碎片光标。

## 为什么不用浏览器自动化

浏览器工具只能动网页。可你真正要它干的活经常在网页之外：

- 打开你现在开着的那个 IDE，把这段代码跑起来
- 在文件管理器里把一堆截图按日期归类
- 在只有 Windows 客户端的桌面软件里改一个设置
- 在原生弹窗里点掉那个"确定"

这些没有 DOM，没有选择器，没有 API。有的是像素和鼠标。

## 你能让它做什么

```
帮我把现在这个页面里的表格复制到 Excel 里，第二列按日期排序。
```

```
打开记事本，把刚才我们讨论的那三条待办整理成清单，保存到桌面。
```

```
我不记得那个设置在哪了，你帮我在设置里翻一下，把"自动更新"关掉。
```

Agent 会先截图看清桌面，再按坐标操作，每一步都会重新截图确认结果——和一个人第一次用某台电脑时的做法一样。

## 三个细节

**它看得见，但碰不到你。** 覆盖层窗口是点击穿透的，永远不抢焦点，也不会被它自己截进图里。模型看到的始终是干净桌面，你看到的是"它正在干活"。

**光标只在操作期间变。** 系统箭头和链接手型会换成一颗蓝色碎片晶体，带双层辉光；操作结束六秒后自动还原，不写注册表，不留痕迹。

**危险的地方它不去。** 密码管理器、安全中心、登录与锁屏、UAC 提权框、以及 Agent 自己的界面，输入会被直接拒绝。Windows 键同样禁用。

## 要求

| 项 | 要求 |
|---|---|
| 系统 | Windows 10 / 11（x64） |
| 宿主 | DeepSeek Harness |
| Node | ≥ 20 |
| 运行时 | **已安装 OpenAI Codex 桌面版** |

> **关于那个运行时。** 截图和输入的底层能力来自 Codex 桌面版自带的原生辅助程序，本仓库不分发它、不修改它。所以：没装 Codex，这个插件跑不起来，会明确告诉你缺什么。
>
> 这是现状，不是设计喜好——把这段能力从零写一遍是另一个量级的工程。详见 [NOTICE](NOTICE)。

## 安装

```powershell
# 1. 把本仓库放到任意目录，然后在 profile 里 link 它
#    （在 DSH 的 profile package.json 里）
"dsh-desktop-control": "link:C:/path/to/computer-use-dsh"
```

```yaml
# 2. 在 cordis.patch.yml 里启用
- insert:
    - id: computer-use
      name: 'dsh-desktop-control'
      config:
        overlay: true
        cursorFx: true
```

```powershell
# 3. 自检
npm run check
npm run verify   # 光标替换的三态判据
```

## 配置

| 字段 | 默认 | 说明 |
|---|---|---|
| `runtimeRoot` | 空 | Codex `cua_node` 目录；留空自动发现最新一份 |
| `helperPath` | 空 | 原生辅助程序路径；留空用运行时内置 |
| `timeoutMs` | `0` | 单次原生请求超时 |
| `foregroundGuard` | `true` | 输入前拒绝危险目标 |
| `overlay` | `true` | 显示压暗与状态条 |
| `dimMode` | `edge` | `edge` 只压边缘 / `full` 整体轻压 / `none` 关闭 |
| `cursorFx` | `true` | 操作期间替换箭头与手型光标 |
| `overlayFont` | `华文行楷` | 状态条字体，缺失时自动回退雅黑 / Segoe UI |
| `overlayFontSize` | `15` | 状态条字号（pt） |
| `overlayLabel` | 本地化 | 状态条文案 |
| `captureWidth` | `1280` | 截图输出宽度；`0` 不缩放 |
| `grid` | `false` | 调试：截图边缘叠加坐标标尺 |
| `blockedProcesses` | 空 | 追加进程黑名单，逗号分隔 |

## 安全

- 不联网：插件没有任何网络请求，截图只落本机临时目录并及时清理。
- 不录键：键盘只注入，从不捕捉。
- 不持久化：无服务、无计划任务、无自启动。
- 不可逆动作要先问：提交表单、发送消息、上传文件、删除数据、支付、安装软件。
- 完整说明、终止与光标还原方法：[SECURITY.md](SECURITY.md)。

## 已知限制

- 仅 Windows x64。
- 必须装 Codex（见上）。
- 光标只覆盖箭头与链接手型；文本插入符和忙碌转圈保持系统原样。
- 极少数模态框会让原生辅助程序报 `Cursor could not reach the requested position`，此时改用键盘。
- 终端可以操作，这是刻意的。

## 开发

```
index.js      工具注册、原生调用、坐标映射、覆盖层驱动
overlay.ps1   覆盖层：压暗 / 状态条 / 日志 / 碎片光标（PowerShell 5.1 + WinForms）
resize.ps1    截图缩放与边缘标尺
docs/         实现细节与踩坑记录
tools/        语法检查与人工验收
```

`overlay.ps1` 里的 `GemCursor` 是生成块，源码在单一来源文件，头部有 `GENERATED BLOCK` 标记。

实现细节、踩过的坑和渲染参数都在 [docs/DETAIL.md](docs/DETAIL.md)。

## 许可

代码 MIT，见 [LICENSE](LICENSE)。外部运行时属 OpenAI 专有，本仓库不含，见 [NOTICE](NOTICE)。
本项目与 OpenAI 无关联。

---

## English

**Give DeepSeek Harness hands.** This plugin turns a Windows desktop into a tool
surface: full-screen screenshots, coordinate clicks, drags, scrolling, typing and
key chords — driven by pixels and a mouse, not by selectors.

Use it for the work that lives outside the browser: the IDE you already have
open, the file manager, a desktop-only app, a native dialog.

**What it looks like while running:** a blue status bar, a barely-there edge
vignette, an action log in the corner, and a shard cursor that exists only for
the duration of the session. The overlay is click-through, never steals focus,
and is excluded from the agent's own screenshots — so you see that it is working,
and the model still sees a clean desktop.

**What it refuses to touch:** password managers, security settings, logon and
lock screens, UAC prompts, and the agent's own UI. No Windows/Meta keys. No
network access at all.

**Requirements:** Windows 10/11 x64, Node ≥ 20, DeepSeek Harness, and the OpenAI
Codex desktop runtime. The capture and input primitives come from Codex's
proprietary native helper; this repository neither ships nor modifies it, so the
plugin will not start without Codex installed. See [NOTICE](NOTICE).

**License:** MIT for this code. Not affiliated with OpenAI.
Configuration, limitations and internals mirror the section above — see
[docs/DETAIL.md](docs/DETAIL.md).
