/**
 * 坐标换算与坐标域比对。
 *
 * 这里只放纯函数：不碰 Win32、不读文件、不依赖 DSH 的任何内部对象。
 * 单独成模块的理由很实在——坐标数学是全链路最容易出错的地方，一旦它和系统调用
 * 搅在一起，就只能靠真机反复试；抽出来之后，七种显示器布局都能在纯 Node 里断言。
 *
 * 关键约定：截图覆盖的屏幕矩形由 `origin` 与 `native` 共同定义，`origin` 可以为负
 * （副屏摆在主屏左侧或上方时，虚拟桌面原点就是负的，这是 Win32 明确规定的情形）。
 * 因此任何钳制都必须以截图矩形为准，绝不能假设原点为 (0, 0)。
 */

/** 把模型可见的坐标域记成一句话，用于错误信息。 */
export function describeShot(shot) {
	const rect = shotRect(shot);
	return `${shot.id}：屏幕矩形 (${rect.minX},${rect.minY})-(${rect.maxX},${rect.maxY})，显示 ${shot.display.width}×${shot.display.height}`;
}

/** 截图覆盖的屏幕矩形（含端点）。 */
export function shotRect(shot) {
	const originX = shot.origin?.x ?? 0;
	const originY = shot.origin?.y ?? 0;
	return {
		minX: originX,
		minY: originY,
		maxX: originX + shot.native.width - 1,
		maxY: originY + shot.native.height - 1
	};
}

/** 显示像素 → 原生像素的缩放比。 */
export function scaleFor(shot) {
	return {
		x: shot.native.width / shot.display.width,
		y: shot.native.height / shot.display.height
	};
}

function clamp(value, low, high) {
	return Math.min(Math.max(value, low), high);
}

/**
 * 把模型可见坐标换算成屏幕坐标，并钳制到截图覆盖的矩形内。
 *
 * 换算模型是仿射变换而不是单纯的等比缩放：`屏幕坐标 = origin + 图像坐标 × scale`。
 * 单屏时 origin 为 (0,0)，与旧的线性换算完全等价；多屏合成时 origin 可能为负，
 * 结果依然正确。
 */
export function mapPoint(shot, x, y) {
	const scale = scaleFor(shot);
	const rect = shotRect(shot);
	const rawX = (shot.origin?.x ?? 0) + Math.round(x * scale.x);
	const rawY = (shot.origin?.y ?? 0) + Math.round(y * scale.y);
	return {
		x: clamp(rawX, rect.minX, rect.maxX),
		y: clamp(rawY, rect.minY, rect.maxY)
	};
}

/**
 * 反向换算：屏幕坐标 → 模型可见坐标。仅用于测试与诊断，不参与生产路径。
 */
export function unmapPoint(shot, screenX, screenY) {
	const scale = scaleFor(shot);
	return {
		x: Math.round((screenX - (shot.origin?.x ?? 0)) / scale.x),
		y: Math.round((screenY - (shot.origin?.y ?? 0)) / scale.y)
	};
}

function round(value, fallback) {
	const parsed = Number(value);
	return Number.isFinite(parsed) ? Math.round(parsed) : fallback;
}

/**
 * 把拓扑数据规范化为可比较形状。
 *
 * 显示器枚举顺序并不保证稳定，所以按位置排序后再比较——否则每次枚举顺序变化
 * 都会被误判成「坐标系变了」，功能直接变成误报机器。
 */
export function normalizeTopology(raw) {
	if (raw === null || typeof raw !== "object") return null;
	const virtual = raw.virtual;
	const monitors = raw.monitors;
	if (virtual === null || typeof virtual !== "object" || !Array.isArray(monitors)) return null;
	if (monitors.length === 0) return null;
	const normalizedVirtual = {
		x: round(virtual.x, Number.NaN),
		y: round(virtual.y, Number.NaN),
		w: round(virtual.w, Number.NaN),
		h: round(virtual.h, Number.NaN)
	};
	if (!Number.isFinite(normalizedVirtual.x) || !Number.isFinite(normalizedVirtual.y)) return null;
	if (!Number.isFinite(normalizedVirtual.w) || !Number.isFinite(normalizedVirtual.h)) return null;
	if (normalizedVirtual.w <= 0 || normalizedVirtual.h <= 0) return null;

	const normalizedMonitors = [];
	for (const monitor of monitors) {
		if (monitor === null || typeof monitor !== "object") return null;
		const entry = {
			x: round(monitor.x, Number.NaN),
			y: round(monitor.y, Number.NaN),
			w: round(monitor.w, Number.NaN),
			h: round(monitor.h, Number.NaN),
			dpi: round(monitor.dpi, 0)
		};
		if (!Number.isFinite(entry.x) || !Number.isFinite(entry.y)) return null;
		if (!Number.isFinite(entry.w) || !Number.isFinite(entry.h)) return null;
		normalizedMonitors.push(entry);
	}
	normalizedMonitors.sort((a, b) => a.x - b.x || a.y - b.y || a.w - b.w || a.h - b.h);

	return {
		virtual: normalizedVirtual,
		monitors: normalizedMonitors,
		dpiAwareness: typeof raw.dpiAwareness === "string" && raw.dpiAwareness !== "" ? raw.dpiAwareness : "unknown"
	};
}

/**
 * 比对两次拓扑，返回人类可读的差异列表；完全一致时返回空数组。
 *
 * 判定标准只有一条：屏幕坐标系是否仍然成立。分辨率、缩放、显示器数量与相对位置
 * 任何一项变化，都会让旧截图上量出的坐标失效。
 */
export function diffTopology(before, after) {
	const a = normalizeTopology(before);
	const b = normalizeTopology(after);
	if (a === null) return ["截图时的显示器拓扑不可用，无法确认坐标系是否仍然成立"];
	if (b === null) return ["无法读取当前显示器拓扑，坐标系无法确认"];
	const diffs = [];
	if (a.virtual.x !== b.virtual.x || a.virtual.y !== b.virtual.y) {
		diffs.push(`虚拟桌面原点 (${a.virtual.x}, ${a.virtual.y}) → (${b.virtual.x}, ${b.virtual.y})`);
	}
	if (a.virtual.w !== b.virtual.w || a.virtual.h !== b.virtual.h) {
		diffs.push(`虚拟桌面尺寸 ${a.virtual.w}×${a.virtual.h} → ${b.virtual.w}×${b.virtual.h}`);
	}
	if (a.monitors.length !== b.monitors.length) {
		diffs.push(`显示器数量 ${a.monitors.length} → ${b.monitors.length}`);
	} else {
		a.monitors.forEach((monitor, index) => {
			const other = b.monitors[index];
			if (monitor.x !== other.x || monitor.y !== other.y || monitor.w !== other.w || monitor.h !== other.h) {
				diffs.push(
					`第 ${index + 1} 块屏 (${monitor.x},${monitor.y}) ${monitor.w}×${monitor.h} → (${other.x},${other.y}) ${other.w}×${other.h}`
				);
			}
			if (monitor.dpi !== other.dpi) {
				diffs.push(`第 ${index + 1} 块屏缩放 ${monitor.dpi} dpi → ${other.dpi} dpi`);
			}
		});
	}
	return diffs;
}

/**
 * 校验坐标域身份。
 *
 * 返回判决对象而不是抛错，是为了让调用方决定怎么处理，同时让这段最容易出错的
 * 判定逻辑可以脱离插件框架单独测试。
 *
 * 三种拒绝各有明确的恢复路径：没有截图、没给编号、编号过期。文案必须让模型
 * 一步就能改对——报错说不到点子上，比不报错更浪费时间。
 */
export function validateShotId(current, provided) {
	if (current === null || current === undefined) {
		return {
			ok: false,
			code: "E_SHOT_NONE",
			message: "当前会话还没有可用的桌面截图。请先调用 computer_use_screenshot，再把它返回的 screenshot_id 原样传给指针工具。"
		};
	}
	const id = String(provided ?? "").trim();
	if (id === "") {
		return {
			ok: false,
			code: "E_SHOT_MISSING",
			message: `缺少 screenshot_id。请先调用 computer_use_screenshot，它会返回形如 ${current.id} 的编号，再把编号原样传给指针工具。`
		};
	}
	if (id === current.id) return { ok: true, shot: current };
	const matched = /^s(\d+)$/.exec(id);
	if (matched !== null && Number(matched[1]) < current.seq) {
		return {
			ok: false,
			code: "E_SHOT_STALE",
			message: `screenshot_id = ${id} 已经过期，当前最新是 ${current.id}。如果这些坐标是在旧截图 ${id} 上量出来的，请重新截图并重新定位；旧图上的坐标不能直接搬运到新图上。`
		};
	}
	return {
		ok: false,
		code: "E_SHOT_UNKNOWN",
		message: `screenshot_id = ${id} 无法识别，当前最新是 ${current.id}。请使用最近一次 computer_use_screenshot 返回的编号。`
	};
}

/** 生成给模型看的短编号。序号单调递增，旧编号永远不会被复用。 */
export function makeShotId(seq) {
	return `s${seq}`;
}

/**
 * 推断截图左上角对应的屏幕坐标。
 *
 * 引擎可能只拍一块屏，也可能把整个虚拟桌面合成成一张图，两者的原点不同：
 * 前者的原点就是那块屏的 `rcMonitor` 左上角，后者是虚拟桌面左上角。判据只有尺寸——
 * 先做单块屏的精确匹配，再匹配虚拟桌面，最后退回虚拟桌面原点。
 *
 * 这条推断让 `origin` 不再是一个拍脑袋的假设：只要尺寸对得上，原点就能算出来；
 * 尺寸对不上时退回虚拟桌面原点，配合拓扑校验兜底。
 */
export function inferOrigin(native, topology) {
	const normalized = normalizeTopology(topology);
	if (normalized === null || native === null || typeof native !== "object") return { x: 0, y: 0 };
	const width = round(native.width, Number.NaN);
	const height = round(native.height, Number.NaN);
	if (!Number.isFinite(width) || !Number.isFinite(height)) return { x: 0, y: 0 };
	if (normalized.virtual.w === width && normalized.virtual.h === height) {
		return { x: normalized.virtual.x, y: normalized.virtual.y };
	}
	const match = normalized.monitors.find((monitor) => monitor.w === width && monitor.h === height);
	if (match !== undefined) return { x: match.x, y: match.y };
	return { x: normalized.virtual.x, y: normalized.virtual.y };
}
