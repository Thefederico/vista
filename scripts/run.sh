#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
"$ROOT_DIR/scripts/build-app.sh"

pkill -x VistaApp >/dev/null 2>&1 || true
open "$ROOT_DIR/dist/Vista.app"
echo "Launched Vista.app in the macOS menu bar."
