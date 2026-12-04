# Security

This plugin can see your entire screen and drive your mouse and keyboard. That
is its purpose, and it is also its entire risk surface. Read this before
enabling it.

## What it touches

| Surface | Detail |
|---|---|
| Screen capture | Full virtual desktop, every monitor. Frames are written to the OS temp directory (`%TEMP%`), consumed, and deleted. |
| Input | Mouse move/click/drag/scroll and keyboard chords, injected into whatever window is focused. |
| System cursors | While active, the arrow and link-hand cursors are replaced with a rendered shard, then restored. Nothing is persisted: no registry cursor scheme is written. |
| Overlay windows | Three layered windows. They never activate, never take focus, and are click-through. |

## What it does NOT do

- **No network access.** There is no `fetch`, no socket, no telemetry, no
  analytics, no update check. Screenshots never leave the machine.
- **No keylogging.** Keyboard input is only ever injected, never captured.
- **No persistence.** No service, no scheduled task, no autorun entry, no
  registry writes. Killing the host process ends everything.
- **No credential handling.** The refusal list below is enforced before any input
  is delivered.

## Refusals enforced at runtime

Input is refused when the foreground window belongs to:

- password managers
- antivirus / Windows Security surfaces
- the logon screen, lock screen, or a UAC elevation prompt
- the agent's own user interface (DeepSeek Harness, Codex, ChatGPT)

Windows/Meta keys are never sent. Destructive or externally-visible actions —
submitting forms, sending messages, uploading files, deleting data, payments,
installing software — require confirmation in the conversation first.

## Data handling

- Screenshots are temporary files under `%TEMP%`, deleted after the model has
  consumed them.
- The overlay communicates with the plugin through a small JSON state file in
  `%TEMP%`; it contains the timestamp, a sequence number, up to three action
  log lines, and an optional cursor coordinate. It contains no screen content.
- Nothing is written outside `%TEMP%` and the plugin directory.

## Excluding the overlay from captures

The overlay uses `SetWindowDisplayAffinity(hwnd, WDA_EXCLUDEFROMCAPTURE)` so the
model's own screenshots stay clean. For documentation captures set
`DSH_CUA_OVERLAY_CAPTURABLE=1` in the environment of the overlay process; do not
ship that setting as a default.

## Terminating

Close the host application, or kill the overlay process:

```powershell
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
  Where-Object { $_.CommandLine -like '*overlay.ps1*' } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
```

If the overlay is killed hard, system cursors may remain swapped. Restore them
without restarting:

```powershell
Add-Type -Namespace W -Name N -MemberDefinition '[DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint a, uint b, System.IntPtr c, uint d);'
[W.N]::SystemParametersInfo(0x0057, 0, [IntPtr]::Zero, 3)
```

## Reporting a vulnerability

Open a private security advisory on the repository, or email the maintainer.
Please do not file public issues for anything that could let a crafted window
title, process name, or screenshot bypass the refusal list.

## Scope disclaimer

The native capture/input helper this plugin invokes is OpenAI's proprietary
software and is outside this project's control. Vulnerabilities in that binary
must be reported to OpenAI, not here.
