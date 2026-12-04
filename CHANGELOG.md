# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- First public release preparation.
- Desktop tools: `screenshot`, `click`, `move`, `drag`, `scroll`, `type_text`,
  `paste`, `press_key`.
- Activity overlay: blue top status bar, edge-only vignette, action log card,
  hairline frame. Click-through, never activates, excluded from captures.
- Shard pointer: concave four-facet gem rendered procedurally, applied to the
  arrow and link-hand system cursors while active, restored on exit.
- Two-layer blue halo around the pointer (tight rim glow + wide bloom).
- Foreground guard that refuses password managers, security surfaces, logon and
  UAC prompts, and the agent's own UI.
- Configuration: `dimMode`, `cursorFx`, `overlayFont`, `overlayFontSize`,
  `overlayLabel`, `captureWidth`, `grid`, `blockedProcesses`.

### Fixed

- Overlay text was rendered through a path fill, which broke thin CJK strokes;
  text is now rasterised with `DrawString` and only measured with `AddString`.
- The shard silhouette lost its concave notch at icon size and read as a plain
  triangle; the notch was deepened from `0.14h` to `0.25h` and the rear facet
  lifted from near-black to saturated blue so the bite survives at 34 px.
- A duplicate `using` block inside the generated cursor type aborted the whole
  `Add-Type` compile and silently killed the overlay process.
- Killing the overlay with `TerminateProcess` skipped its exit hook and left the
  system cursor swapped; the plugin now restores cursors independently.
