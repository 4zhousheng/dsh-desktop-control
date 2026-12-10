import assert from "node:assert/strict";
import test from "node:test";
import { describeError, isTerminalClientError, RECOVERY_NOTE } from "../lib/errors.js";

/**
 * 这些用例锁死的是「按 Esc 之后插件变哑」那个故障：桌面会话一旦结束，
 * 客户端就不可能恢复，必须被识别为终态并丢弃。
 */

test("终态：会话已结束必须被识别", () => {
	// 引擎原文，按 Esc 之后每一次调用都会返回它
	assert.equal(isTerminalClientError(new Error("Windows desktop session ended")), true);
});

test("终态：Esc 中止信号必须被识别", () => {
	assert.equal(
		isTerminalClientError(
			new Error("Computer Use was stopped by the user with the physical Escape key. Stop your work, do not call further Computer Use tools in this turn, and send a final message noting that the user stopped Computer Use.")
		),
		true
	);
});

test("终态：helper 退出与连接关闭必须被识别", () => {
	assert.equal(isTerminalClientError(new Error("computer-use helper exited with exit code 130")), true);
	assert.equal(isTerminalClientError(new Error("Computer Use native pipe closed before response")), true);
	assert.equal(isTerminalClientError(new Error("session is closed")), true);
});

test("非终态：单次请求失败不应丢弃客户端", () => {
	// 采集失败是请求级错误，helper 还活着，重建客户端只会白等一轮
	assert.equal(
		isTerminalClientError(new Error("IGraphicsCaptureItemInterop.CreateForMonitor failed: E_ACCESSDENIED (HRESULT 0x80070005)")),
		false
	);
	assert.equal(isTerminalClientError(new Error("computer-use request timed out: desktop_get_screenshot")), false);
	assert.equal(isTerminalClientError(new Error("click_count 必须是 1 到 3 的整数")), false);
	assert.equal(isTerminalClientError("不是 Error 实例但也不该是终态"), false);
});

test("报错文案必须给出去向，而不只是复述英文", () => {
	const escaped = describeError(new Error("Windows desktop session ended"));
	assert.match(escaped, /Esc/, "要说明是什么触发的");
	assert.match(escaped, /重新截图/, "要告诉调用方下一步做什么");

	const timedOut = describeError(new Error("computer-use request timed out: desktop_click"));
	assert.match(timedOut, /超时/);

	const unknown = describeError(new Error("something else entirely"));
	assert.equal(unknown, "something else entirely", "不认识的错误原样透传，不要编造解释");
});

test("恢复说明不是空话", () => {
	assert.ok(RECOVERY_NOTE.length > 10);
	assert.match(RECOVERY_NOTE, /重建连接/);
});
