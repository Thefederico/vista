# Changelog

All notable changes to Vista will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-13

### Added
- Native macOS menu bar gauge with configurable display modes (`Both`, `Quota`, `Tokens`, `Icon`) and low-quota warning badge.
- Modular usage providers: `ALL`, `AGY` (Antigravity), `OPENCODE` (read-only SQLite), and `CLAUDE α` (Claude Code Alpha).
- Persistent SQLite history store (`~/Library/Application Support/Vista/vista-history.db`) for quota snapshots, daily token rollups, per-model breakdowns, and recent sessions.
- 7-day burn chart, `Instrument` (dark) and `Translucent` (macOS vibrancy) themes, JSON history export, and configurable refresh intervals.
- SemVer tagging and `.zip` release packaging (`scripts/release.sh` and `.github/workflows/release.yml`).

### Fixed
- Reload button horizontal layout animation leak in `PopoverView`.
