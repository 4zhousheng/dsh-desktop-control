/**
 * 桌面探测脚本的生成与执行。
 *
 * 一次 PowerShell 调用同时完成两件事：
 * 1. 找出落点窗口的进程与标题（安全守卫用）；
 * 2. 采集显示器拓扑快照（坐标域校验用）。
 *
 * 合并成一个进程的理由很实在——这两件事都只在"即将执行输入"的瞬间有意义，
 * 拆开就要付两倍进程启动开销，而守卫本身就是每次输入都要付出的固定成本。
 *
 * DPI 感知必须先声明再取坐标：不声明的话 `WindowFromPoint` 拿到的是被系统按缩放比
 * 虚拟化过的逻辑坐标，会落到别的窗口上。这里优先请求 PER_MONITOR_AWARE_V2，
 * 只有它能在混合缩放的多屏环境下保证物理像素；旧系统回退到系统级感知。
 */

import { execFile } from "node:child_process";
import { promisify } from "node:util";

const runFile = promisify(execFile);

const PROBE_TYPES = String.raw`using System;
using System.Runtime.InteropServices;
using System.Text;
public struct DshPoint{public int X;public int Y;}
[StructLayout(LayoutKind.Sequential)] public struct DshRect{public int L;public int T;public int R;public int B;}
[StructLayout(LayoutKind.Sequential)] public struct DshMonitorInfo{public int cbSize;public DshRect rcMonitor;public DshRect rcWork;public uint dwFlags;}
public static class DshFg{
[DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")]public static extern IntPtr WindowFromPoint(DshPoint p);
[DllImport("user32.dll")]public static extern uint GetWindowThreadProcessId(IntPtr hWnd,out uint lpdwProcessId);
[DllImport("user32.dll",CharSet=CharSet.Unicode)]public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
[DllImport("user32.dll")]public static extern int GetSystemMetrics(int i);
[DllImport("user32.dll")]public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")]public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
[DllImport("user32.dll")]public static extern bool EnumDisplayMonitors(IntPtr hdc,IntPtr clip,MonitorProc proc,IntPtr data);
[DllImport("user32.dll")]public static extern bool GetMonitorInfo(IntPtr hMonitor,ref DshMonitorInfo mi);
[DllImport("shcore.dll")]public static extern int GetDpiForMonitor(IntPtr hmon,int dpiType,out uint dpiX,out uint dpiY);
public delegate bool MonitorProc(IntPtr hMonitor,IntPtr hdc,ref DshRect rect,IntPtr data);
public static int DpiState=-1;
public static void InitDpi(){
if(DpiState>=0){return;}
try{if(SetProcessDpiAwarenessContext(new IntPtr(-4))){DpiState=1;return;}}catch(Exception){}
try{if(SetProcessDPIAware()){DpiState=0;return;}}catch(Exception){}
DpiState=2;
}
public static string DpiName(){
if(DpiState==1){return "per-monitor-v2";}
if(DpiState==0){return "system";}
return "unknown";
}
public static string Topology(){
var sb=new StringBuilder();
sb.Append("{\"virtual\":{\"x\":").Append(GetSystemMetrics(76)).Append(",\"y\":").Append(GetSystemMetrics(77)).Append(",\"w\":").Append(GetSystemMetrics(78)).Append(",\"h\":").Append(GetSystemMetrics(79)).Append("},\"monitors\":[");
bool first=true;
MonitorProc proc=delegate(IntPtr hMonitor,IntPtr hdc,ref DshRect r,IntPtr data){
var mi=new DshMonitorInfo();
mi.cbSize=Marshal.SizeOf(typeof(DshMonitorInfo));
GetMonitorInfo(hMonitor,ref mi);
uint dx=96;uint dy=96;bool ok=false;
try{ok=GetDpiForMonitor(hMonitor,0,out dx,out dy)==0;}catch(Exception){}
if(!first){sb.Append((char)44);}
first=false;
sb.Append("{\"x\":").Append(mi.rcMonitor.L).Append(",\"y\":").Append(mi.rcMonitor.T).Append(",\"w\":").Append(mi.rcMonitor.R-mi.rcMonitor.L).Append(",\"h\":").Append(mi.rcMonitor.B-mi.rcMonitor.T).Append(",\"dpi\":").Append(ok?(int)dx:96).Append("}");
return true;
};
EnumDisplayMonitors(IntPtr.Zero,IntPtr.Zero,proc,IntPtr.Zero);
sb.Append("],\"dpiAwareness\":\"").Append(DpiName()).Append("\"}");
return sb.ToString();
}
}`;

/** 脚本前缀：编码、类型编译、DPI 感知声明。 */
function prelude() {
	return [
		"$ErrorActionPreference='Stop'",
		"[Console]::OutputEncoding=[System.Text.UTF8Encoding]::new($false)",
		`Add-Type -TypeDefinition '${PROBE_TYPES}'`,
		"[void][DshFg]::InitDpi()"
	];
}

/** 只读显示器拓扑，不做窗口探测；用于截图时建立坐标域。 */
export function topologyScript() {
	return [...prelude(), "[DshFg]::Topology()"].join("\n");
}

/** 完整探测：给定坐标时检查落点窗口，否则检查前台窗口，并附带拓扑快照。 */
export function probeScript(point) {
	// 落点探测严格按目标坐标来：目标是哪个窗口就报哪个窗口。
	// 这里刻意不退回前台窗口——退回会把「点在桌面空白处」误判成「点在当前前台的那个程序」，
	// 于是前台恰好是 Agent 自身界面时，一次完全无害的桌面点击也会被拒。误判比不做判断更有害。
	const target =
		point === undefined
			? "$h=[DshFg]::GetForegroundWindow()"
			: `$pt=New-Object DshPoint; $pt.X=${Math.round(point.x)}; $pt.Y=${Math.round(point.y)}; $h=[DshFg]::WindowFromPoint($pt)`;
	return [
		...prelude(),
		target,
		"$targetPid=0",
		"[void][DshFg]::GetWindowThreadProcessId($h,[ref]$targetPid)",
		"$sb=New-Object System.Text.StringBuilder 512",
		"[void][DshFg]::GetWindowText($h,$sb,512)",
		"$windowTitle=$sb.ToString()",
		"$p=Get-Process -Id $targetPid -ErrorAction SilentlyContinue",
		"$title=$windowTitle",
		"$name=''",
		"if($null -ne $p){$name=$p.ProcessName; if([string]::IsNullOrEmpty($title)){$title=$p.MainWindowTitle}}",
		"$topo=[DshFg]::Topology()",
		"@{process=$name;title=$title;id=$targetPid;topology=($topo|ConvertFrom-Json)}|ConvertTo-Json -Depth 6 -Compress"
	].join("\n");
}

/** 执行任意探测脚本并解析 JSON。 */
async function runJson(script, signal) {
	const { stdout } = await runFile("powershell.exe", ["-NoProfile", "-NonInteractive", "-Command", script], {
		timeout: 8000,
		windowsHide: true,
		...(signal === undefined ? {} : { signal })
	});
	return JSON.parse(String(stdout).trim());
}

/** 读取当前显示器拓扑。 */
export async function readTopology(signal) {
	return runJson(topologyScript(), signal);
}

/**
 * 探测落点窗口并返回拓扑快照。
 * @returns {Promise<{process?: string, title?: string, id?: number, topology?: object}>}
 */
export async function probeDesktop(point, signal) {
	return runJson(probeScript(point), signal);
}
