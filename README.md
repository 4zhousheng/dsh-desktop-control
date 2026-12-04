# dsh-desktop-control

为 Windows 系统开发的 DeepSeek Harness Computer Use 插件，基于 Codex 的 Computer Use 开发。

![License: MIT](https://img.shields.io/badge/license-MIT-blue)
![Platform: Windows 10/11](https://img.shields.io/badge/platform-Windows%2010%2F11-0078D4)
![Host: DeepSeek Harness](https://img.shields.io/badge/host-DeepSeek%20Harness-4F46E5)

![DeepSeek Harness 操作 QQ 音乐时的真实画面：顶部状态条、边缘暗角、左下行动日志与碎片光标](docs/assets/wgc-cursor.png)

> 真实截图，非示意图。光标由 Windows 图形捕获（`IsCursorCaptureEnabled`）原生合成，覆盖层处于可捕获模式；点击命中了那行 30×30 像素的专辑封面，播放器随即切到《夜曲 (Live)》。

## 这是什么

`dsh-desktop-control` 是为 Windows 桌面环境开发的 DeepSeek Harness（DSH）插件，基于 OpenAI Codex 的 Computer Use 运行机制与交互模型实现。

它把 Windows 虚拟桌面注册为标准工具集，让 Agent 能够截取全屏画面、按截图坐标执行鼠标点击/移动/拖拽/滚动，以及向当前焦点窗口输入文本或按键组合；同时在操作期间拉起独立的点击穿透覆盖层（顶部状态条、边缘压暗、左下角行动日志、系统箭头与链接手型替换为碎片光标），并在结束或退出时自动恢复原状。

## 环境要求

安装前请确认本机满足以下条件：

- **操作系统**：Windows 10 / 11（x64）
- **宿主程序**：DeepSeek Harness（提供 `tools`、`attachments`、`systemPrompt` 服务）
- **Node.js**：`>= 20`
- **PowerShell**：5.1（Windows 自带）
- **原生运行时**：本机已安装 **OpenAI Codex 桌面版**（插件会自动发现 `%LOCALAPPDATA%\OpenAI\Codex\runtimes\cua_node` 下的最新版本，或通过配置显式指定路径）

> 本仓库不包含也不分发 Codex 的原生二进制程序；若本机未安装 Codex 桌面版，插件会在调用时明确报错并提示缺失的运行时路径。

## 安装与启用

1. 在 DSH 的 profile `package.json` 中以 `link:` 方式引入本仓库目录，并加入 `bundles`：

```json
{
  "dsh": {
    "profile": {
      "bundles": [
        "dsh-desktop-control"
      ]
    }
  },
  "dependencies": {
    "dsh-desktop-control": "link:C:/path/to/computer-use-dsh"
  }
}
```

2. 在 `cordis.patch.yml` 中启用并配置插件：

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

3. 运行语法检查与光标替换验收脚本：

```powershell
npm run check
npm run verify
```

`npm run check` 会输出 4 个 `.ps1` 文件的语法校验结果（`failures: 0`）；`npm run verify` 会校验嵌入 C# 编译、碎片渲染、系统箭头与链接手型替换及自动还原（`all checks passed`）。

## 提供的工具

| 工具名 | 用途 | 说明 |
|---|---|---|
| `computer_use_screenshot` | 截取全屏 | 按 `captureWidth` 缩放并建立截图坐标到真实屏幕的映射 |
| `computer_use_click` | 鼠标点击 | 支持左/右/中键与 1~3 次点击 |
| `computer_use_move` | 移动鼠标 | 悬停或拖拽前定位 |
| `computer_use_drag` | 鼠标拖拽 | 沿至少两个坐标点按住左键拖动 |
| `computer_use_scroll` | 滚轮滚动 | 指定坐标处垂直或水平滚动 |
| `computer_use_type_text` | 逐字输入 | 向当前焦点输入文本（支持中文） |
| `computer_use_paste` | 剪贴板粘贴 | 写入剪贴板并粘贴长文本 |
| `computer_use_press_key` | 按键与组合键 | X keysym 名称，禁止 Windows/Meta 键 |

## 配置

| 字段 | 默认值 | 说明 |
|---|---|---|
| `runtimeRoot` | 空 | Codex `cua_node` 目录；留空自动发现最新版本 |
| `helperPath` | 空 | `codex-computer-use-swift.exe` 路径；留空使用运行时内置路径 |
| `timeoutMs` | `0` | 单次原生请求超时（毫秒）；`0` 使用运行时默认值 |
| `foregroundGuard` | `true` | 输入前探测目标/前台窗口，拒绝高风险进程 |
| `overlay` | `true` | 操作时显示屏幕状态覆盖层 |
| `dimMode` | `edge` | 压暗策略：`edge`（仅边缘）/ `full`（全屏轻压）/ `none`（关闭） |
| `cursorFx` | `true` | 操作期间替换系统箭头与链接手型为碎片光标，结束自动还原 |
| `overlayFont` | `华文行楷` | 状态条字体，缺失时自动回退楷体 / 微软雅黑 / Segoe UI |
| `overlayFontSize` | `15` | 状态条字号（pt） |
| `overlayLabel` | `DSH 正在操作您的电脑` | 顶部状态条显示文本 |
| `captureWidth` | `1280` | 截图输出宽度（px）；`0` 表示不缩放 |
| `grid` | `false` | 调试用：在截图边缘叠加坐标标尺 |
| `blockedProcesses` | 空 | 追加拒绝自动化的进程名黑名单，逗号分隔 |

## 安全与已知限制

- **无网络请求与持久化**：插件不发起任何网络请求，截图仅落本机系统临时目录并及时清理；不写注册表光标方案，不注册后台服务或自启动项。
- **前台守卫与键位限制**：输入前强制拦截密码管理器、杀毒软件与安全中心、登录/锁屏/UAC 界面以及 Agent 自身界面；禁止发送 Windows/Meta 键。完整安全边界与异常还原方式见 [SECURITY.md](SECURITY.md)。
- **已知限制**：仅支持 Windows 10/11 x64；依赖本机 Codex 运行时；光标替换仅作用于箭头（`OCR_NORMAL`）与链接手型（`OCR_HAND`），保留系统文本插入符（I-beam）与忙碌状态图标；极少数模态框可能触发原生辅助程序坐标不可达错误，此时应切换键盘操作。

## 相对 Codex 原生 Computer Use 的改进

### 一、界面：重做整套，并改进了四项表现

Codex 本身已有状态提示与光标，但其实现与素材未公开，因此这套界面由我们重写。重写时针对实际使用做了四项改进：

- **状态条可配置**：文字、字体、字号均可调整；指定字体缺失时按楷体、雅黑、Segoe UI 顺序回退，不会出现缺字方块。
- **新增屏幕压暗**：在屏幕四周叠加一层低强度暗角，明确提示当前处于被操作状态，中央工作区域不受影响。
- **新增行动日志**：左下角持续显示最近三次操作，用户无需猜测 Agent 正在做什么；截图属于观察行为，不计入日志。
- **重绘光标**：设计为蓝色晶体碎片造型并加双层辉光，操作期间同时替换系统箭头与链接手型，结束后自动恢复。

### 二、权限：放开终端，换取实际可用性

原版禁止操作终端类程序。我们放开了 cmd、PowerShell、Windows Terminal 与 SSH 客户端——实际使用中大量操作发生在终端内，限制过严会显著削弱可用性。

放开的同时保留硬性边界：密码管理器、安全软件、登录与锁屏界面、UAC 提权对话框以及 Agent 自身的界面一律拒绝，Windows/Meta 键同样禁用。

### 三、坐标：新增换算层，模型无需关心缩放

模型接收的截图缩放到固定宽度，按该图像素坐标提交操作；插件将其换算为屏幕实际像素后执行。

模型因此只需处理一套坐标系，缩放比例与 DPI 由插件承担，更换显示器或调整分辨率也不会产生偏移。

### 四、精度：把单次失误的代价降到最低

模型目测坐标存在数像素到十余像素的误差，因此我们把重点放在降低失误代价，而不是指望它一次点中。系统提示中规定了五条做法：

- 优先点击控件所在的行或相邻文字，避免直接瞄准图标本身；行内任意位置均可命中。
- 优先使用键盘：Tab 切换焦点、方向键选择、回车确认，该路径不依赖坐标。
- 必须使用鼠标时，先选取位置明确的参照物（窗口标题、列表首行、工具栏左端），再按相对偏移定位。
- 每次点击后立即重新截图，以界面实际变化（选中状态、勾选、标题、进度）判断是否命中。
- 未命中时按偏差修正一次；仍然失败则更换方式或入口，不再重复同一坐标。

## 开发

```text
index.js                  插件主入口：工具注册、运行时发现、坐标映射、前景守卫、覆盖层调度
overlay.ps1               WinForms 状态覆盖层（压暗 / 状态条 / 行动日志 / 碎片光标）
resize.ps1                截图缩放与边缘标尺渲染
cordis.patch.yml          Cordis 插件配置模板
docs/DETAIL.md            实现细节、渲染参数与已解决的问题记录
docs/overlay-preview.svg  覆盖层布局示意图
tools/check-ps.ps1        PowerShell 语法与编码（BOM / ASCII）检查
tools/verify.ps1          光标替换三态人工验收脚本
```

`overlay.ps1` 中的 `GemCursor` 为同步生成的嵌入块（带 `GENERATED BLOCK` 标记）。详细实现与踩坑记录见 [docs/DETAIL.md](docs/DETAIL.md)，版本变更见 [CHANGELOG.md](CHANGELOG.md)。

## 开源许可

本仓库自研代码基于 [MIT License](LICENSE) 开源；外部运行时与完整归属条款见 [NOTICE](NOTICE)。

## 声明（关于未侵权与合规说明）

本项目由大肥鱼开发。

本项目的开发与开源严格遵循互操作性与独立实现原则，不侵犯 OpenAI 或任何第三方的知识产权：

1. **不包含、不分发任何上游源码与专有资产**：本仓库中的所有代码（`index.js`、`overlay.ps1`、`resize.ps1` 及辅助脚本）均由作者独立编写，未复制、反编译、搬运或包含 Codex 客户端或私有仓库中的任何源代码、提示词原文、图标图片或文档资产；事实上，Codex 本地发布的 `computer-use` 插件目录中本身也不包含可复用的 JS 实现源码。
2. **专有运行时零打包，仅作本机合法进程的互操作调用**：桌面截图与键鼠注入所调用的 `codex-computer-use-swift.exe` 及其 `cua_node` 环境属于 OpenAI 的专有软件。本仓库**不捆绑、不分发、不托管、不修改**任何 OpenAI 二进制文件；插件仅在用户本机已自行安装 Codex 桌面版的前提下，通过外部进程方式与其交互，缺失时直接报错停止，不提供破解、绕过或替代二进制。
3. **基于公开可观察行为实现跨宿主兼容**：工具参数面与交互流程系依据公开可观察的功能行为独立适配实现，目的是让用户能在本地 DeepSeek Harness 中复用自己本机已有的运行环境（软件互操作性），并不构成对上游专有代码或商业秘密的侵占。
4. **视觉与光标图形为独立程序化矢量生成**：状态覆盖层与碎片光标（`GemCursor`）全部通过 C# / GDI+ 算法由代码依据几何比例与高斯模糊实时绘制，未截取、提取或转用任何上游位图资源；视觉风格上仅作参考，其数学实现与渲染管线完全原创。
5. **商标隔离与无关联声明**：本项目刻意采用独立包名 `dsh-desktop-control`，不使用 "OpenAI"、"ChatGPT" 或 "Codex" 作为自身产品名称或品牌标识。本项目与 OpenAI 无任何隶属、授权、背书或赞助关系。
