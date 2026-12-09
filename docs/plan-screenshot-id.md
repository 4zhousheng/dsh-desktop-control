# 功能计划稿：截图坐标绑定（screenshot_id）

> 状态：**已实现，随 0.4.0 发布**（本机真机验收受引擎采集故障阻塞，详见 §8 R1）
> 目标版本：`computer-use` 0.4.0
> 影响文件：`index.js`、`lib/coords.js`、`lib/probe.js`、`test/`

---

## 1. 背景与问题

### 1.1 现状

插件的坐标链路只有两个环节：

```
模型看图（1280×800） → toNativePoint() 线性缩放 → 原生坐标（2560×1600） → 引擎注入
```

`toNativePoint()` 依赖一个全局可变变量 `view`：

```js
view = { width, height, nativeWidth, nativeHeight };
```

它**只记录尺寸，不记录身份**。因此存在三类无法被拦截的错误：

| 类型 | 触发场景 | 后果 |
|---|---|---|
| **混图** | 连续截两张图，模型用第一张上的坐标配第二张的尺寸 | 点击落到偏移位置 |
| **缺图** | 从未截图就调用指针工具 | 抛错，但错误信息与坐标无关 |
| **拓扑变化** | 截图后改了分辨率、插拔了显示器、改了缩放 | 坐标系整体位移，clamp 还会把坐标钳到边界上 |

### 1.2 本机实测结论（2026-12-06）

| 项 | 实测值 |
|---|---|
| 显示器 | 1 块，2560×1600，DPI 144（150% 缩放） |
| 虚拟屏幕 | `(0,0) 2560×1600`，原点为 0 |
| 原生截图 | 2560×1600（物理像素） |
| 模型可见 | 1280×800 |

**结论一**：在本机上，现有 `clamp(0, nativeWidth-1)` 恰好正确，因为原点为 0 且单屏。
**结论二**：只要副屏摆在主屏左侧或上方，虚拟屏幕原点即为负数（Win32 官方明确要求所有程序支持负坐标），该 clamp 立即出错。

### 1.3 已发现的当前阻塞

实测发现：`codex-computer-use-swift.exe` 在本机调用 `IGraphicsCaptureItemInterop.CreateForMonitor` 返回 `E_ACCESSDENIED`，连续两次可复现；而同一台机器上我们自己的 `WgcShotLib.dll`（pwsh 直调、node 子进程间接调用）均正常返回 2560×1600。

**该阻塞不影响本计划的开发与离线测试，只影响最终的真机验收。** 处置见 §8。

---

## 2. 目标与非目标

### 2.1 目标

1. 为每一次截图生成一个**不可变的坐标域凭证**，包含编号、仿射变换参数与显示器拓扑快照。
2. 所有指针类操作（`click` / `move` / `drag` / `scroll`）**必须**携带该编号，编号不匹配即拒绝。
3. 在真正换算坐标之前，校验显示器拓扑未变；变了即拒绝，并给出可一步恢复的错误信息。
4. 把坐标换算数学抽成**不依赖 Win32 的纯函数**，可用 `node:test` 覆盖多显示器布局。
5. 顺带修复守卫探针的 DPI 感知等级（安全缺陷）。

### 2.2 非目标（明确不做）

- 不实现 UI Automation、元素寻址、窗口级截图。
- 不替换、不修改 Codex 引擎。
- 不改变 `captureWidth`、网格叠加、覆盖层外观。
- 不做自研 WGC 桥（独立项目，另行规划）。
- 不改键盘类工具（`type_text` / `press_key` / `paste`）的调用方式。

---

## 3. 核心概念：坐标域凭证

### 3.1 定义

> **坐标域凭证（Shot Record）**：一次截图所确立的一整套坐标系，包括画布尺寸、仿射变换、显示器拓扑与感知上下文。它是不可变的，只被新的截图替换。

### 3.2 数据结构

```js
/**
 * @typedef {Object} ShotRecord
 * @property {string} id            // 给模型的编号，形如 "s3"
 * @property {number} seq           // 单调递增序号
 * @property {number} at            // 捕获时间戳（ms）
 * @property {{width:number,height:number}} display  // 模型可见尺寸
 * @property {{width:number,height:number}} native   // 原图像素尺寸
 * @property {{x:number,y:number}} origin            // 截图左上角对应的屏幕坐标（可为负）
 * @property {{x:number,y:number,w:number,h:number}} virtual  // 虚拟屏幕矩形
 * @property {Array<{x:number,y:number,w:number,h:number,dpi:number}>} monitors
 * @property {string} dpiAwareness  // "per-monitor-v2" | "system" | "unaware" | "unknown"
 * @property {number} actionsSince  // 捕获后已执行的指针动作数
 */
```

### 3.3 换算模型

把「尺寸映射」升级为「仿射变换」：

```
屏幕坐标 = origin + 图像坐标 × scale
scale.x  = native.width  / display.width
scale.y  = native.height / display.height
```

单屏时 `origin = (0,0)`，与原实现等价；多屏合成时 `origin` 可能为负，此时结果仍然正确。

clamp 的区间随之改变：

```js
// 旧：错误地假设原点为 (0,0)
clamp(px, 0, native.width - 1)

// 新：钳制到截图实际覆盖的屏幕矩形
clamp(px, origin.x, origin.x + native.width - 1)
```

---

## 4. 校验设计

### 4.1 分层校验

| 层 | 校验内容 | 失败行为 | 依据 |
|---|---|---|---|
| **L1 身份** | `screenshot_id` 存在且等于当前凭证 id | 硬失败 | 上游 API 同款语义 |
| **L2 几何不变量** | 虚拟屏幕矩形 + 每块屏的 `rcMonitor`/`DPI` + 显示器数量 | 硬失败 | Win32 官方负坐标要求 |
| **L3 新鲜度** | `actionsSince > 0` | 软提示，不阻断 | 上游「批量执行」纪律 |

### 4.2 为什么 L1 是必填而非可选

上游把 `screenshotId` 设为可选（`null != l ? {screenshotId: l} : {}`），并在 helper 侧按窗口缓存校验。

**我们不采用可选语义**，理由是：编号是模型对「这些坐标量自哪张图」的**断言**。若允许缺省并自动采用「最近一张」，那么「用 A 图的坐标配 B 图的尺寸」这个最隐蔽的错误将完全无法拦截——因为无法区分模型手里拿的是哪张图。

代价是模型必须每次多传一个字段。通过 systemPrompt 与一次性可恢复错误即可消化。

### 4.3 L2 校验字段清单

```
virtual.x, virtual.y, virtual.w, virtual.h     // SM_X/Y/CX/CYVIRTUALSCREEN，有符号
monitors.length                                // 枚举数量
每个 monitor 的 x, y, w, h, dpi                // rcMonitor + GetDpiForMonitor
```

任何一项与凭证不符即判定坐标系变更。

### 4.4 L2 校验的实现方式：复用守卫探针，不新增进程

现有 `guardTarget()` 每次指针操作都会 `spawn` 一次 PowerShell 执行 `probeScript(point)`，读取落点窗口的进程名与标题。

**设计决策：扩展 `probeScript` 一并输出拓扑快照，一次调用同时服务守卫与 L2 校验，不新增进程开销。**

若 `foregroundGuard: false`（守卫关闭），则改为调用轻量版 `topologyScript()`，只读拓扑。

### 4.5 L2.5 DPI 感知一致性（安全修复）

现状：`probeScript` 内部调用 `SetProcessDPIAware()`，这是**系统级 v1** 感知。在混合 DPI 多显示器环境下，系统级感知进程对非系统 DPI 的屏幕仍会被虚拟化，`WindowFromPoint` 可能返回错误窗口。

由于该探针承载的是**黑名单安全守卫**，看错窗口意味着保护可能被绕过。必须改为：

```csharp
[DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
// PER_MONITOR_AWARE_V2 = -4
SetProcessDpiAwarenessContext(new IntPtr(-4));
```

若调用失败（旧系统），回退 `SetProcessDPIAware()`，并在凭证的 `dpiAwareness` 字段记为 `"system"`，供后续判定。

---

## 5. 改动清单

| # | 文件 | 位置 | 改动 |
|---|---|---|---|
| 1 | `lib/coords.js` | 新增 | 纯函数：`scaleFor` / `mapPoint` / `diffTopology` / `parseTopology` |
| 2 | `index.js` | L206 | `let view` → `let shotSeq = 0; let currentShot;` |
| 3 | `index.js` | L419-428 | `toNativePoint(x, y, screenshotId)` 加三层校验与仿射换算 |
| 4 | `index.js` | L536 | 捕获成功后生成凭证（失败或取消时不生成、不推进序号） |
| 5 | `index.js` | L492-521 | 截图 output schema 加 `screenshotId`；render 文本写入编号 |
| 6 | `index.js` | 四个指针工具 | parameters 加 `screenshot_id` 并设为 required |
| 7 | `index.js` | L340-352 | 统一动作计数：非截图工具执行后 `currentShot.actionsSince++` |
| 8 | `index.js` | L436-464 | `probeScript` 扩展输出拓扑；新增 `topologyScript` |
| 9 | `index.js` | L98 | DPI 感知升级为 PER_MONITOR_V2（含回退） |
| 10 | `index.js` | L761-793 | systemPrompt 增加编号约束条款 |
| 11 | `test/coords.test.mjs` | 新增 | 七种显示器布局的往返测试 |

---

## 6. 分阶段实施

每个阶段结束时都可独立验证，不依赖后续阶段。

### P0｜纯数学模块（约 1.5 小时）

- 新建 `lib/coords.js`，导出四个纯函数，零 Win32 依赖。
- 新建 `test/coords.test.mjs`，覆盖 §7 的七种布局。
- 验收：`node --test test/` 全绿。

### P1｜凭证生命周期（约 2 小时）

- `currentShot` 取代 `view`。
- 截图成功后生成凭证；失败、取消、客户端重置时作废。
- 截图 render 文本追加编号。
- 验收：连续截三次，编号递增为 `s1 s2 s3`；模拟失败不推进。

### P2｜指针工具绑定（约 2 小时）

- 四个工具加 `screenshot_id` 参数，写入 required。
- `toNativePoint` 接入 L1 校验与仿射换算。
- 三类错误文案落地。
- 验收：缺编号、错编号、正确编号三种路径。

### P3｜拓扑校验（约 1.5 小时）

- 扩展 `probeScript`，一次调用返回拓扑。
- `diffTopology` 接入 L2。
- 守卫关闭时走 `topologyScript` 轻量路径。
- 验收：合成一份被篡改的拓扑，确认拒绝。

### P4｜提示词与文档（约 0.5 小时）

- systemPrompt 增加条款。
- README 的「工作原理」补一段坐标绑定说明。

### P5｜安全修复（约 0.5 小时）

- DPI 感知升级 + 回退 + 记录字段。

### P6｜验收（约 1 小时）

- 离线验收：注入合成凭证 + 真实截图。
- 真机验收：待 §8 阻塞解除后执行。

**合计约 9 小时。**

---

## 7. 验收方案

### 7.1 单元测试矩阵（七种布局）

| 布局 | 虚拟屏幕矩形 | 关键校验点 |
|---|---|---|
| 副屏在左 | `(-1920, 0, 3840, 1080)` | 负 x 不被折叠到正区间 |
| 副屏在右 | `(0, 0, 3840, 1080)` | 基线 |
| 副屏在上 | `(0, -1080, 1920, 2160)` | 负 y |
| 副屏在下 | `(0, 0, 1920, 2160)` | 基线 |
| 三屏横排含负 | `(-1920, 0, 5760, 1080)` | 跨零点的单调性 |
| 高分屏副屏在左 | `(-2560, 0, 4480, 1440)` | 混合 DPI 不引入隐含假设 |
| 纵横混合 | `(-1920, -1080, 3840, 2160)` | 双轴负值 |

每种布局断言四条：左上角映射为 0、右下角映射为 65535、往返误差 ≤ 1 像素、单调不减。

### 7.2 集成测试用例

| 用例 | 期望 |
|---|---|
| 截图后带正确编号点击 | 成功，结果含执行摘要 |
| 不带编号 | 拒绝，错误含 `E_SHOT_MISSING`，文案可一步恢复 |
| 连拍两张后用第一张编号 | 拒绝，错误含 `E_SHOT_STALE`，提示需重新定位坐标 |
| 客户端重置后使用旧编号 | 拒绝，错误含 `E_SHOT_UNKNOWN` |
| 同编号连续三次滚动 | 全部成功，结果附「已执行 3 个动作」提示 |
| 拓扑被篡改 | 拒绝，错误含 `E_TOPOLOGY_CHANGED` |
| 键盘类工具 | 不需要编号，行为不变 |

### 7.3 回归测试

- `tools/verify.ps1` 十项全绿。
- QQ 音乐单曲封面命中测试复跑（30×30 像素目标）。

---

## 8. 风险与未决问题

| # | 风险 | 影响 | 缓解 |
|---|---|---|---|
| R1 | 引擎 `CreateForMonitor` 返回 `E_ACCESSDENIED` | 真机验收无法进行 | 已完成根因收窄（见下）；离线断言覆盖全部判定分支 |
| R2 | 新增必填参数打断既有调用 | 模型首次调用失败一轮 | systemPrompt 同版本更新；错误文案自愈 |
| R3 | 拓扑探针增加延迟 | 每次指针操作变慢 | 与守卫探针合并，零新增进程 |
| R4 | 本机单屏，多屏路径无法真机验证 | 覆盖不足 | 纯数学单测覆盖七种布局 |
| R5 | `origin` 无法由引擎直接给出 | 可能建错坐标域 | 按尺寸推断：先精确匹配单块屏，再匹配虚拟桌面，最后退回虚拟桌面原点 |

### R1 的排查记录（2026-12-09）

| 实验 | 结果 |
|---|---|
| 我方 `.NET` WGC 库（pwsh 直调） | 成功，2560×1600 |
| 我方 `.NET` WGC 库（node 子进程 → pwsh） | 成功，2560×1600 |
| `CreateForMonitor(IntPtr.Zero)` | **成功**，返回 2560×1600 |
| `CreateForMonitor(首个显示器句柄)` | 成功 |
| 引擎 helper（node 子进程） | 失败，`E_ACCESSDENIED` |
| 引擎 helper（pwsh 直接 spawn，绕过 node） | 失败，`E_ACCESSDENIED` |
| 引擎 `move`（截图失败后） | 失败：`Take a desktop screenshot before moving within its bounds` |

结论：
1. 不是父进程问题——绕过 node 从 pwsh 直接拉起同样失败。
2. 不是句柄问题——`IntPtr.Zero` 与真实句柄在我们的实现里都能成功。
3. **引擎把「必须先截图」写进了输入前置条件**，因此截图修不好，整条输入链路都不可用；不存在"自备截图 + 引擎输入"的混合方案。
4. 故障在引擎自身的 WinRT 调用路径，无法从外部修复。

**由此得出的方向**：让采集与输入都不再依赖该二进制。我方 WGC 采集已经在本机验证可用，SendInput 是纯 P/Invoke，两者合起来就能构成完整的独立链路——这是解除该阻塞的唯一可靠路径。

### 未决问题

1. **引擎截图范围尚未确证。** 判据：`nativeWidth == SM_CXVIRTUALSCREEN` 则为虚拟桌面合成，否则为单屏。这决定 `origin` 在生产环境中是否可能非零。
2. **`E_ACCESSDENIED` 根因未定位。** 候选：残留进程占用捕获会话、WGC borderless 访问权限未授予、引擎自身的 DPI 上下文问题。
3. **动作计数是否应包含非指针动作。** 当前设计仅统计指针动作，因为键盘动作不改变坐标系。若后续发现输入法状态切换会影响界面，再行调整。

---

## 9. 兼容性说明

- 配置项无变化，`captureWidth`、`grid`、`dimMode` 等均不受影响。
- 工具 schema 新增必填字段，属于**行为不兼容变更**，因此版本号升到 `0.4.0`（次版本号变更）。
- 不涉及数据格式迁移，无历史状态需要兼容。

---

## 10. 交付物清单

- [x] `lib/coords.js`
- [x] `lib/probe.js`
- [x] `test/coords.test.mjs`（32 项）
- [x] `test/probe.test.mjs`（2 项，真实系统调用）
- [x] `index.js` 十处改动
- [x] systemPrompt 条款
- [x] README 坐标绑定章节
- [x] `CHANGELOG` 0.4.0 条目
- [ ] 真机验收记录（阻塞于 §8 R1）
