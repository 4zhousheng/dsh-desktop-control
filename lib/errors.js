/**
 * 引擎错误分类。
 *
 * 单独成模块的理由：这段判断决定「要不要丢掉客户端」，判错一次的代价是整个插件
 * 永久变哑。它又是纯字符串逻辑，完全可以脱离桌面环境断言——那就必须单独测。
 *
 * 背景：桌面会话有一个单向状态。helper 进程一旦退出——用户按物理 Esc 中止走的就是
 * 这条路——客户端内部把「会话已启动」这个标记永远留在 true 上，之后每次调用都在
 * 派生子进程之前直接抛 `Windows desktop session ended`。换句话说：**不换掉客户端，
 * 就再也拍不了屏**。这正是「按了 Esc 之后一直截不了图」的根因。
 */

/** 会让客户端永久报废的错误。命中即必须丢弃并重建。 */
const TERMINAL_CLIENT_ERROR = /helper exited|closed before response|session is closed|no longer active|session ended|physical Escape key/i;

/** 自动恢复之后写进结果里的说明：修复要让人看见，不能悄悄发生。 */
const RECOVERY_NOTE = "刚检测到桌面会话中断（用户按 Esc 会触发它），已自动重建连接并重新截图。";

export function isTerminalClientError(error) {
	return TERMINAL_CLIENT_ERROR.test(error instanceof Error ? error.message : String(error));
}

/** 把引擎的英文错误补上中文的前因后果与下一步，避免模型对着裸错误文案瞎猜。 */
export function describeError(error) {
	const message = error instanceof Error ? error.message : String(error);
	if (/physical Escape key|session ended/i.test(message)) {
		return `${message}（桌面会话已结束：用户按 Esc 会触发这个中止信号。插件已丢弃旧连接，重新截图即可继续）`;
	}
	if (/helper exited|closed before response|session is closed|no longer active/i.test(message)) {
		return `${message}（原生辅助程序已退出，插件已重置连接；请重新截图后再试）`;
	}
	if (/timed out/i.test(message)) {
		return `${message}（桌面操作超时，请先重新截图确认状态）`;
	}
	return message;
}

export { RECOVERY_NOTE };
