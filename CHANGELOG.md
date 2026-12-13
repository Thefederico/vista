# Changelog

All notable changes to Vista will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
