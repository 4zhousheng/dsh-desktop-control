import assert from "node:assert/strict";
import test from "node:test";
import {
	diffTopology,
	inferOrigin,
	makeShotId,
	mapPoint,
	normalizeTopology,
	shotRect,
	unmapPoint,
	validateShotId
} from "../lib/coords.js";

/**
 * 七种显示器布局。第一组四种覆盖单轴负原点，后三种覆盖跨零点、混合 DPI 与双轴负值。
 * 这些布局不是凭空造的：副屏置于主屏左侧或上方时虚拟桌面原点为负，是 Win32 明确
 * 规定、所有程序都必须支持的情形。
 */
const LAYOUTS = [
	{ label: "副屏在左", virtual: { x: -1920, y: 0, w: 3840, h: 1080 }, dpi: [96, 120] },
	{ label: "副屏在右", virtual: { x: 0, y: 0, w: 3840, h: 1080 }, dpi: [96, 96] },
	{ label: "副屏在上", virtual: { x: 0, y: -1080, w: 1920, h: 2160 }, dpi: [96, 144] },
	{ label: "副屏在下", virtual: { x: 0, y: 0, w: 1920, h: 2160 }, dpi: [96, 96] },
	{ label: "三屏横排含负", virtual: { x: -1920, y: 0, w: 5760, h: 1080 }, dpi: [96, 96, 120] },
	{ label: "高分屏副屏在左", virtual: { x: -2560, y: 0, w: 4480, h: 1440 }, dpi: [96, 192] },
	{ label: "纵横混合", virtual: { x: -1920, y: -1080, w: 3840, h: 2160 }, dpi: [120, 96] }
];

function monitorsFor(layout) {
	// 按布局把虚拟矩形切成若干块屏，位置只要求互不重叠、覆盖整体。
	const count = layout.dpi.length;
	const width = Math.floor(layout.virtual.w / count);
	return layout.dpi.map((dpi, index) => ({
		x: layout.virtual.x + index * width,
		y: layout.virtual.y,
		w: index === count - 1 ? layout.virtual.w - width * (count - 1) : width,
		h: layout.virtual.h,
		dpi
	}));
}

/** 构造一个「整块虚拟桌面」的截图凭证：显示尺寸等于原生尺寸，换算就是恒等映射。 */
function fullShot(layout) {
	return {
		id: "s1",
		seq: 1,
		display: { width: layout.virtual.w, height: layout.virtual.h },
		native: { width: layout.virtual.w, height: layout.virtual.h },
		origin: { x: layout.virtual.x, y: layout.virtual.y },
		topology: { virtual: layout.virtual, monitors: monitorsFor(layout), dpiAwareness: "per-monitor-v2" },
		actionsSince: 0
	};
}

for (const layout of LAYOUTS) {
	test(`坐标换算：${layout.label}`, () => {
		const shot = fullShot(layout);
		const rect = shotRect(shot);

		assert.deepEqual(mapPoint(shot, 0, 0), { x: rect.minX, y: rect.minY }, "左上角必须落在截图矩形左上角");
		assert.deepEqual(
			mapPoint(shot, shot.display.width - 1, shot.display.height - 1),
			{ x: rect.maxX, y: rect.maxY },
			"右下角必须落在截图矩形右下角"
		);

		// 越界坐标钳制到截图矩形，而不是被折叠到 0
		assert.deepEqual(mapPoint(shot, -5000, -5000), { x: rect.minX, y: rect.minY }, "负数越界必须钳到左上角");
		assert.deepEqual(
			mapPoint(shot, shot.display.width + 5000, shot.display.height + 5000),
			{ x: rect.maxX, y: rect.maxY },
			"正数越界必须钳到右下角"
		);

		// 单调性：任取相邻两点，结果不得回退
		for (let x = 0; x < shot.display.width - 1; x += 97) {
			assert.ok(mapPoint(shot, x, 0).x <= mapPoint(shot, x + 1, 0).x, `x=${x} 处单调性被破坏`);
		}
		for (let y = 0; y < shot.display.height - 1; y += 61) {
			assert.ok(mapPoint(shot, 0, y).y <= mapPoint(shot, 0, y + 1).y, `y=${y} 处单调性被破坏`);
		}
	});

	test(`坐标往返：${layout.label}`, () => {
		const shot = fullShot(layout);
		for (const [screenX, screenY] of [
			[layout.virtual.x, layout.virtual.y],
			[layout.virtual.x + layout.virtual.w - 1, layout.virtual.y + layout.virtual.h - 1],
			[layout.virtual.x + Math.floor(layout.virtual.w / 2), layout.virtual.y + Math.floor(layout.virtual.h / 2)]
		]) {
			const mapped = mapPoint(shot, ...Object.values(unmapPoint(shot, screenX, screenY)));
			assert.ok(Math.abs(mapped.x - screenX) <= 1, `屏幕 x=${screenX} 往返后变成 ${mapped.x}`);
			assert.ok(Math.abs(mapped.y - screenY) <= 1, `屏幕 y=${screenY} 往返后变成 ${mapped.y}`);
		}
	});
}

test("坐标换算：半尺寸显示（真实链路 2560→1280）", () => {
	const layout = { virtual: { x: 0, y: 0, w: 2560, h: 1600 }, dpi: [144] };
	const shot = {
		id: "s2",
		seq: 2,
		display: { width: 1280, height: 800 },
		native: { width: 2560, height: 1600 },
		origin: { x: 0, y: 0 },
		topology: { virtual: layout.virtual, monitors: monitorsFor(layout), dpiAwareness: "per-monitor-v2" },
		actionsSince: 0
	};
	assert.deepEqual(mapPoint(shot, 0, 0), { x: 0, y: 0 });
	assert.deepEqual(mapPoint(shot, 1279, 799), { x: 2558, y: 1598 });
	assert.deepEqual(mapPoint(shot, 640, 400), { x: 1280, y: 800 }, "1 个显示像素等于 2 个原生像素");
});

test("拓扑比对：完全一致时无差异", () => {
	const layout = LAYOUTS[0];
	const topology = { virtual: layout.virtual, monitors: monitorsFor(layout), dpiAwareness: "per-monitor-v2" };
	assert.deepEqual(diffTopology(topology, structuredClone(topology)), []);
});

test("拓扑比对：枚举顺序变化不算坐标系变化", () => {
	const layout = LAYOUTS[4];
	const topology = { virtual: layout.virtual, monitors: monitorsFor(layout), dpiAwareness: "per-monitor-v2" };
	const shuffled = structuredClone(topology);
	shuffled.monitors = [...shuffled.monitors].reverse();
	assert.deepEqual(diffTopology(topology, shuffled), [], "EnumDisplayMonitors 顺序不稳定，不能据此误判");
});

test("拓扑比对：原点变化要被识别", () => {
	const layout = LAYOUTS[1];
	const before = { virtual: layout.virtual, monitors: monitorsFor(layout), dpiAwareness: "per-monitor-v2" };
	const after = structuredClone(before);
	after.virtual.x = -1920;
	after.virtual.w = 5760;
	const diffs = diffTopology(before, after);
	assert.ok(diffs.length > 0, "插上左侧副屏后必须报差异");
	assert.ok(diffs.some((line) => line.includes("原点")), "差异描述里应当点明原点变化");
});

test("拓扑比对：显示器数量变化要被识别", () => {
	const layout = LAYOUTS[3];
	const before = { virtual: layout.virtual, monitors: monitorsFor(layout), dpiAwareness: "per-monitor-v2" };
	const after = structuredClone(before);
	after.monitors.push({ x: 1920, y: 0, w: 1900, h: 1080, dpi: 96 });
	after.virtual.w = 3840;
	const diffs = diffTopology(before, after);
	assert.ok(diffs.some((line) => line.includes("显示器数量")), "数量变化必须被识别");
});

test("拓扑比对：缩放变化要被识别", () => {
	const layout = LAYOUTS[5];
	const before = { virtual: layout.virtual, monitors: monitorsFor(layout), dpiAwareness: "per-monitor-v2" };
	const after = structuredClone(before);
	after.monitors[1].dpi = 144;
	const diffs = diffTopology(before, after);
	assert.ok(diffs.some((line) => line.includes("缩放")), "改显示缩放后坐标全废，必须被识别");
});

test("拓扑比对：数据缺失时按不可信处理", () => {
	assert.ok(diffTopology(null, { virtual: { x: 0, y: 0, w: 1, h: 1 }, monitors: [] }).length > 0);
	assert.ok(diffTopology({ virtual: { x: 0, y: 0, w: 1920, h: 1080 }, monitors: [] }, null).length > 0);
	assert.ok(diffTopology(null, null).length > 0);
});

test("拓扑规范化：拒绝无效数据", () => {
	assert.equal(normalizeTopology(undefined), null);
	assert.equal(normalizeTopology({ virtual: { x: 0, y: 0, w: 0, h: 1080 }, monitors: [{ x: 0, y: 0, w: 1, h: 1 }] }), null);
	assert.equal(normalizeTopology({ virtual: { x: 0, y: 0, w: 1920, h: 1080 }, monitors: [] }), null);
});

test("编号永不重复", () => {
	assert.equal(makeShotId(1), "s1");
	assert.equal(makeShotId(42), "s42");
});

const CURRENT = { id: "s5", seq: 5, display: { width: 1280, height: 800 }, native: { width: 2560, height: 1600 }, origin: { x: 0, y: 0 } };

test("身份校验：没有截图时拒绝", () => {
	const verdict = validateShotId(undefined, "s1");
	assert.equal(verdict.ok, false);
	assert.equal(verdict.code, "E_SHOT_NONE");
	assert.match(verdict.message, /computer_use_screenshot/, "报错必须指出下一步该做什么");
});

test("身份校验：缺少编号时拒绝", () => {
	for (const provided of [undefined, null, "", "   "]) {
		const verdict = validateShotId(CURRENT, provided);
		assert.equal(verdict.ok, false, `输入 ${JSON.stringify(provided)} 应当被拒绝`);
		assert.equal(verdict.code, "E_SHOT_MISSING");
		assert.match(verdict.message, /s5/, "报错必须告诉模型当前可用的编号");
	}
});

test("身份校验：过期编号时拒绝，并提醒坐标要重新量", () => {
	const verdict = validateShotId(CURRENT, "s3");
	assert.equal(verdict.ok, false);
	assert.equal(verdict.code, "E_SHOT_STALE");
	assert.match(verdict.message, /s5/, "报错必须给出当前最新编号");
	assert.match(verdict.message, /不能直接搬运/, "报错必须点明旧坐标不能搬到新图上");
});

test("身份校验：无法识别的编号时拒绝", () => {
	for (const provided of ["s9", "s99", "shot-3", "abc", "s5x"]) {
		const verdict = validateShotId(CURRENT, provided);
		assert.equal(verdict.ok, false, `输入 ${provided} 应当被拒绝`);
		assert.equal(verdict.code, "E_SHOT_UNKNOWN");
	}
});

test("身份校验：编号匹配时放行，并返回凭证", () => {
	const verdict = validateShotId(CURRENT, "s5");
	assert.equal(verdict.ok, true);
	assert.equal(verdict.shot, CURRENT);
	assert.equal(validateShotId(CURRENT, " s5 ").ok, true, "首尾空白应当被容忍");
});

test("原点推断：整块虚拟桌面合成", () => {
	const layout = LAYOUTS[0];
	const topology = { virtual: layout.virtual, monitors: monitorsFor(layout), dpiAwareness: "per-monitor-v2" };
	assert.deepEqual(inferOrigin({ width: 3840, height: 1080 }, topology), { x: -1920, y: 0 }, "合成图的原点就是虚拟桌面原点");
});

test("原点推断：只拍某一块屏", () => {
	const layout = LAYOUTS[0];
	const topology = { virtual: layout.virtual, monitors: monitorsFor(layout), dpiAwareness: "per-monitor-v2" };
	assert.deepEqual(inferOrigin({ width: 1920, height: 1080 }, topology), { x: -1920, y: 0 }, "尺寸匹配到左侧副屏，原点应为副屏左上角");
});

test("原点推断：尺寸对不上时退回虚拟桌面原点", () => {
	const layout = LAYOUTS[1];
	const topology = { virtual: layout.virtual, monitors: monitorsFor(layout), dpiAwareness: "per-monitor-v2" };
	assert.deepEqual(inferOrigin({ width: 1000, height: 700 }, topology), { x: 0, y: 0 });
	assert.deepEqual(inferOrigin({ width: 1000, height: 700 }, null), { x: 0, y: 0 });
});

test("原点推断：本机实测情形（单屏 2560×1600）", () => {
	const topology = {
		virtual: { x: 0, y: 0, w: 2560, h: 1600 },
		monitors: [{ x: 0, y: 0, w: 2560, h: 1600, dpi: 144 }],
		dpiAwareness: "per-monitor-v2"
	};
	assert.deepEqual(inferOrigin({ width: 2560, height: 1600 }, topology), { x: 0, y: 0 });
});
