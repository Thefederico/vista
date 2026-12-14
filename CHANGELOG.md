# Changelog

All notable changes to Vista will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.4.1] - 2026-12-14

### Added
- **Copy resume command button in `RecentSessionsView`**: Added a quick-copy action to copy the session resume command (with `cd` into the session's working directory when available) via `SessionLauncher`, covered by `VistaCoreTests`.

### Fixed
- **App Transport Security for Tailscale sync**: Added `NSAppTransportSecurity` (`NSAllowsArbitraryLoads`) to the generated `Info.plist` in `scripts/build-app.sh`.
- **Git ignore**: Added `.codegraph/` to `.gitignore`.

## [0.4.0] - 2026-12-13

### Added
- **Click-to-open sessions in default OS terminal**: Clicking a local session in **RECENT SESSIONS** launches a temporary `.command` script via `NSWorkspace` in the OS default terminal, `cd`s into the session's working directory (when available), and resumes the session (`claude --resume` for Claude Code, `opencode -s` for OpenCode, `agy --resume` for Antigravity).
- **Provider & working directory metadata on `SessionTokenUsage`**: Extracted from `ClaudeCodeProvider`, `OpenCodeProvider`, and `TranscriptScanner`, and persisted in `HistoryStore` (`session_usage.working_directory`).
- **Tailscale Multi-Device Sync**: Added `SyncServer`, `SyncClient`, `SyncCoordinator`, `TailscaleDiscovery`, `TailscaleSyncView`, and `HistoryStore+Sync` for peer-to-peer usage aggregation across devices over Tailscale.

### Tests
- Added `testSessionLauncherAndProviderMetadata` and Tailscale sync test suites in `VistaTests`.

## [0.3.1] - 2026-12-13

### Fixed
- **Notch-aware menu bar display mode fallback**: `StatusBarFormatter.effectiveDisplayMode` and `AppDelegate` now step down from `quotaAndTokens` to `quotaOnly`/`tokensOnly` or `iconOnly` when horizontal menu bar space is constrained, and re-evaluate on screen parameter changes.
- **Dynamic popover scroll height**: Added `PopoverLayoutState` and `StatusBarFormatter.popoverScrollHeight(forScreenVisibleHeight:)` (`280pt`–`560pt`) so the popover stays within the target screen's visible frame on compact displays.

### Tests
- Added unit test coverage in `VistaCoreTests` for `effectiveDisplayMode` notch-space fallbacks and `popoverScrollHeight` bounds.

## [0.3.0] - 2026-12-13

### Added
- **Vista macOS Design System** (`DESIGN.md` & `.stitch.json` linked to Stitch project `17676544436984451341`).
- **"El Mirador Óptico" brand mark & menu bar icon** (`VistaMarkView` in popover header and 5-state `MenuBarIconState` in `LowQuotaBadge`: normal, medium, critical with alert dot, offline, and syncing).
- **macOS App Icon (`AppIcon.icns`)** generated via `scripts/generate-icon.swift` and bundled into `Vista.app` by `scripts/build-app.sh`.
- **Interactive hover states & spatial stability**: `VistaIconButton`, `VistaGhostDangerButton`, `VistaSegmentedPillModifier` (`80ms` hover-snap), fixed-height `QuotaHistoryView` (`64pt`) and `DailyChartView` (`84pt`) with zero layout shift, and hover feedback on recent sessions.

### Changed
- Updated `ProviderScope` and `TokenWindow` labels in `VistaSettings` to Title Case (`All`, `Antigravity`, `OpenCode`, `Claude`, `Today`, `7 Days`, `All Time`).
- Unified typography across `UpdateBannerView`, `ProviderBreakdownView`, and token pills using `VistaTypography`.
- Updated `docs/screenshot.png` to reflect the Stitch-aligned Instrument theme.

## [0.2.2] - 2026-12-13

### Fixed
- `VistaUpdater` bundle identifier validation now expects `bundle.bundleIdentifier ?? "dev.vista.antigravity"` instead of `"com.vista.app"`, matching `Vista.app`'s `CFBundleIdentifier` in `scripts/build-app.sh`.

## [0.2.1] - 2026-12-13

### Changed
- UI, theme, and popover layout refinements across chart, breakdown, history, sessions, and update banner views.
- `OpenCodeProvider` and `VistaSettings` updates with corresponding test coverage in `VistaCoreTests`.

## [0.2.0] - 2026-12-13

### Added
- `VistaUpdater` module (`SemanticVersion`, `GitHubReleaseClient`, `ReleaseInstaller`, `UpdateManager`) to check GitHub Releases for `v*` tags, verify `.sha256` checksums, extract `Vista.app`, replace the running bundle, and relaunch automatically.
- Auto-update banner in `PopoverView` and an **UPDATES** section in Settings (`autoCheckUpdates` preference, manual check, progress indicator, and release notes link).

## [0.1.0] - 2026-12-13

### Added
- Native macOS menu bar gauge with configurable display modes (`Both`, `Quota`, `Tokens`, `Icon`) and low-quota warning badge.
- Modular usage providers: `ALL`, `AGY` (Antigravity), `OPENCODE` (read-only SQLite), and `CLAUDE α` (Claude Code Alpha).
- Persistent SQLite history store (`~/Library/Application Support/Vista/vista-history.db`) for quota snapshots, daily token rollups, per-model breakdowns, and recent sessions.
- 7-day burn chart, `Instrument` (dark) and `Translucent` (macOS vibrancy) themes, JSON history export, and configurable refresh intervals.
- SemVer tagging and `.zip` release packaging (`scripts/release.sh` and `.github/workflows/release.yml`).

### Fixed
- Reload button horizontal layout animation leak in `PopoverView`.
