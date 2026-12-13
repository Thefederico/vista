#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

ALLOW_DIRTY=false
RAW_VERSION=""

for arg in "$@"; do
    case "$arg" in
        --allow-dirty)
            ALLOW_DIRTY=true
            ;;
        -h|--help)
            echo "Usage: $0 [version] [--allow-dirty]"
            echo "Example: $0 0.1.0"
            exit 0
            ;;
        *)
            if [[ -z "$RAW_VERSION" ]]; then
                RAW_VERSION="$arg"
            else
                echo "Unexpected argument: $arg" >&2
                exit 1
            fi
            ;;
    esac
done

if [[ -z "$RAW_VERSION" ]]; then
    RAW_VERSION="$(git describe --tags --match 'v[0-9]*' --abbrev=0 2>/dev/null || echo "0.1.0")"
fi
VERSION="${RAW_VERSION#v}"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "Invalid SemVer version: '$VERSION' (expected MAJOR.MINOR.PATCH[-prerelease])" >&2
    exit 1
fi

if [[ "$ALLOW_DIRTY" == false ]] && [[ -n "$(git status --porcelain)" ]]; then
    echo "Working tree is not clean. Commit or stash changes, or pass --allow-dirty." >&2
    exit 1
fi

ARCH="$(uname -m)"
ZIP_NAME="Vista-${VERSION}-macOS-${ARCH}.zip"
ZIP_PATH="$ROOT_DIR/dist/${ZIP_NAME}"
SHA_PATH="${ZIP_PATH}.sha256"

echo "1/4 Running VistaTests..."
# shellcheck disable=SC2086
swift run ${SWIFT_BUILD_FLAGS:-} VistaTests

echo "2/4 Building Vista.app (${VERSION})..."
VERSION="$VERSION" "$ROOT_DIR/scripts/build-app.sh"

echo "3/4 Probing VistaApp..."
"$ROOT_DIR/dist/Vista.app/Contents/MacOS/VistaApp" --probe

echo "4/4 Packaging ${ZIP_NAME}..."
rm -f "$ZIP_PATH" "$SHA_PATH"
ditto -c -k --sequesterRsrc --keepParent "$ROOT_DIR/dist/Vista.app" "$ZIP_PATH"
(
    cd "$ROOT_DIR/dist"
    shasum -a 256 "$ZIP_NAME" > "$(basename "$SHA_PATH")"
)

echo "Release artifact ready:"
echo "  $ZIP_PATH"
echo "  $SHA_PATH"
