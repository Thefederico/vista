# Vista

Native macOS menu bar visualizer for Antigravity quota (`agy usage --json`) and local CLI token counts.

![Vista Instrument Panel](.100x/shots/pass-3-instrument.png)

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
- **Quota Dashboard**: `Gemini Models` and `Claude and GPT models` 5-hour and weekly remaining bars with exact percentages and reset countdowns.
- **Local Token Counter**: Sums `input`, `cache_read`, `output`, and `thinking` tokens across `TODAY`, `7 DAYS`, and `ALL TIME`, with per-model breakdown and recent session titles from `conversation_summaries.db`.
- **7-Day Burn Chart**: Daily bar chart with hover inspection.
- **Options**: Switch between `Instrument` (dark) and `Translucent` (macOS vibrancy) themes, refresh intervals (`1m`, `5m`, `15m`, `Manual`), and toggle cache-read tokens, daily chart, recent sessions, or low-quota badge.

## Tests & Verification

```bash
swift run VistaTests
./dist/Vista.app/Contents/MacOS/VistaApp --probe
```

## Honest Limits

- Quota data comes exclusively from `agy usage --json`.
- Token counts come exclusively from local Antigravity CLI transcripts (`~/.gemini/antigravity-cli/brain/*/.system_generated/logs/transcript.jsonl`) and exclude deleted conversations or sessions on other machines.
