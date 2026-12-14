<p align="left">
  <img src="docs/brand/vista-lockup-horizontal.svg" alt="Vista" height="36" />
</p>

Native macOS menu bar visualizer for Antigravity, OpenCode, and Claude Code (Alpha) usage with persistent SQLite history.

![Vista Instrument Panel](docs/screenshot.png)

> Brand identity, optical mark, and menu bar states follow [DESIGN.md](DESIGN.md) ([brand assets](docs/brand/)).

## Prerequisites

- macOS 14+
- Swift 6 (Xcode or Xcode Command Line Tools)
- Authenticated `agy` CLI (`agy usage --json`)

## One-Command Run

```bash
./scripts/run.sh
```

Builds `dist/Vista.app` in release mode and launches it in the macOS menu bar (`LSUIElement = true`, no Dock icon).

## Features

- **Menu Bar Gauge**: Custom vector arc icon + configurable label (`Both`, `Quota`, `Tokens`, `Icon`), plus optional red warning badge when any bucket drops below 20%.
- **Modular Providers**: Switch between `ALL`, `AGY` (Antigravity), `OPENCODE` (`~/.local/share/opencode/opencode.db`), and `CLAUDE α` (Claude Code in **Alpha** mode).
- **SQLite History**: Persists quota snapshots, daily token totals, per-model breakdowns, and recent sessions in `~/Library/Application Support/Vista/vista-history.db` so history survives transcript deletion or rotation.
- **Tailscale Multi-Mac Sync**: Share usage history and latest quota snapshots over your Tailscale private network (`SyncServer` on port `48215` with optional bearer token) and pull from remote Macs (`SyncClient` + `tailscale status --json` discovery) with `This Mac` / `All Macs` aggregation.
- **Quota Dashboard & History**: `Gemini Models` and `Claude and GPT models` 5-hour and weekly remaining bars with exact percentages, reset countdowns, and SQLite quota history strip.
- **Local Token Counter**: Sums `input`, `cache_read`, `output`, and `thinking` tokens across `TODAY`, `7 DAYS`, and `ALL TIME`, with per-model breakdown and recent session titles.
- **7-Day Burn Chart**: Daily bar chart with hover inspection.
- **Options**: Switch between `Instrument` (dark) and `Translucent` (macOS vibrancy) themes, refresh intervals (`1m`, `5m`, `15m`, `Manual`), and toggle cache-read tokens, SQLite quota history, daily chart, recent sessions, or low-quota badge.

## Tests & Verification

```bash
swift run VistaTests
./dist/Vista.app/Contents/MacOS/VistaApp --probe
```

## Releases

Vista uses Semantic Versioning tags (`vMAJOR.MINOR.PATCH`, separate from internal `100x/*` checkpoints):

```bash
# Build, test, probe, and package dist/Vista-<version>-macOS-<arch>.zip (+ .sha256)
./scripts/release.sh 0.1.0
```

Pushing a `v*` tag triggers [release.yml](.github/workflows/release.yml) to build and attach the `.zip` archive to a GitHub Release.

## Honest Limits

- Antigravity quota data comes exclusively from `agy usage --json`.
- Antigravity token counts come from local Antigravity CLI transcripts (`~/.gemini/antigravity-cli/brain/*/.system_generated/logs/transcript.jsonl`).
- OpenCode token counts are read strictly read-only from `~/.local/share/opencode/opencode.db` (`?mode=ro&immutable=1` to avoid creating or touching `-shm`/`-wal`, so uncheckpointed WAL writes appear after OpenCode checkpoints or exits); OpenCode has no quota plan configured.
- **Claude Code is in Alpha mode**: there is no quota plan API for Claude Code, so it only reads local `~/.claude/projects/*/*.jsonl` transcripts when present and displays an explicit `ALPHA` badge.
- All external tool databases and files are opened read-only; Vista only writes to its own `~/Library/Application Support/Vista/vista-history.db`.
- **Tailscale Sync**: Transfers only Vista's normalized `SyncPayload` JSON over HTTP between configured peers (`NWListener` + `URLSession` with 5s timeout); it never transfers raw `opencode.db`, `~/.claude/`, or `~/.gemini/` files, and requires both Macs to be reachable over Tailscale (or LAN) with sharing enabled on the host Mac.
