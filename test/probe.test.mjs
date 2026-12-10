import assert from "node:assert/strict";
import test from "node:test";
import { normalizeTopology } from "../lib/coords.js";
import { probeDesktop, probeScript, readTopology } from "../lib/probe.js";

/**
 * 这两条是真实系统调用，不是模拟：要验证的正是「Add-Type 能编译、DPI 声明能生效、
 * 枚举到的拓扑能被规范化」这一整条链。跑得慢几十毫秒，但它挡住的是整条坐标链路的地基。
 */

test("落点探测不退回前台窗口", () => {
	// 声明里必然出现一次 GetForegroundWindow；指针脚本里如果出现第二次，说明又退回了
	// 前台窗口，会把「点在桌面空白处」误判成「点在当前前台的程序」。
	const pointerScript = probeScript({ x: 10, y: 10 });
	assert.equal(
		(pointerScript.match(/GetForegroundWindow/g) ?? []).length,
		1,
		"指针探测脚本不得再退回前台窗口"
	);
	const foregroundScript = probeScript(undefined);
	assert.equal(
		(foregroundScript.match(/GetForegroundWindow/g) ?? []).length,
		2,
		"不传坐标时仍应检查前台窗口"
	);
});

test("读取显示器拓扑", { skip: process.platform !== "win32" }, async () => {
	const topology = await readTopology();
	assert.ok(topology !== null && typeof topology === "object", "拓扑必须是对象");
	assert.ok(Number.isInteger(topology.virtual?.w), "虚拟桌面宽度必须是整数");
	assert.ok(Number.isInteger(topology.virtual?.h), "虚拟桌面高度必须是整数");
	assert.ok(topology.virtual.w > 0 && topology.virtual.h > 0, "虚拟桌面尺寸必须为正");
	assert.ok(Array.isArray(topology.monitors) && topology.monitors.length > 0, "至少枚举到一块屏");
	for (const monitor of topology.monitors) {
		assert.ok(Number.isInteger(monitor.x) && Number.isInteger(monitor.y), "屏幕原点必须是整数");
		assert.ok(monitor.w > 0 && monitor.h > 0, "屏幕尺寸必须为正");
		assert.ok(monitor.dpi >= 96, `DPI 应为 96 以上，实际 ${monitor.dpi}`);
	}
	assert.ok(["per-monitor-v2", "system", "unknown"].includes(topology.dpiAwareness), `未知的 DPI 感知等级 ${topology.dpiAwareness}`);
	assert.notEqual(normalizeTopology(topology), null, "真实拓扑必须能通过规范化");
});

test("探测落点窗口并附带拓扑", { skip: process.platform !== "win32" }, async () => {
	const probe = await probeDesktop({ x: 10, y: 10 });
	assert.ok(probe !== null && typeof probe === "object", "探测结果必须是对象");
	assert.equal(typeof probe.process, "string", "进程名必须是字符串");
	assert.equal(typeof probe.title, "string", "窗口标题必须是字符串");
	assert.notEqual(normalizeTopology(probe.topology), null, "探测结果里的拓扑必须能通过规范化");
});
