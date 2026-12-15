#!/usr/bin/env bash
# Verify the pinned Milk Tea toolchain and the modules PeekTea depends on.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../toolchain.env
source "$ROOT/toolchain.env"

fail() {
    echo "check-toolchain: $*" >&2
    exit 1
}

[ -x "$MTC_BIN" ] || fail "compiler not executable: $MTC_BIN (install mtc $MT_LANG_VERSION)"

PACKAGE_VERSION="$(sed -n 's/^version = "\(.*\)"/\1/p' "$ROOT/package.toml" | head -n1)"
SOURCE_VERSION="$(sed -n 's/^public const VALUE: str = "\(.*\)"/\1/p' "$ROOT/src/version.mt" | head -n1)"
[ -n "$PACKAGE_VERSION" ] || fail "cannot read the version from package.toml"
[ "$PACKAGE_VERSION" = "$SOURCE_VERSION" ] || fail \
    "package.toml says $PACKAGE_VERSION but src/version.mt says $SOURCE_VERSION"

REPORTED="$("$MTC_BIN" version)"
[ "$REPORTED" = "mtc $MT_LANG_VERSION" ] || fail "expected 'mtc $MT_LANG_VERSION', got '$REPORTED'"

MTC_REAL="$(readlink -f "$MTC_BIN")"
MTC_ROOT="$(cd "$(dirname "$MTC_REAL")/.." && pwd)"
[ -d "$MTC_ROOT/std" ] || fail "std/ not found under $MTC_ROOT"

for module in \
    std/raylib.mt \
    std/raygui.mt \
    std/rlgl.mt \
    std/fs.linux.mt \
    std/path.mt \
    std/string.mt \
    std/env.mt \
    std/stdio.mt; do
    [ -f "$MTC_ROOT/$module" ] || fail "missing $module in $MTC_ROOT"
done

for module in src/app_shell.mt src/input_state.mt; do
    [ -f "$ROOT/$module" ] || fail "missing local module $module"
done

"$MTC_BIN" check "$ROOT/src/main.mt" -Werror
"$MTC_BIN" lint "$ROOT/src" "$ROOT/tests"
"$MTC_BIN" format "$ROOT/src" "$ROOT/tests" --check
"$MTC_BIN" test "$ROOT/tests"

# The link step is what proves the vendored raylib/libuv path, not `check`.
# Build always; run the hidden-window smoke only when a display is available.
WORK="$(mktemp -d "${TMPDIR:-/tmp}/peektea-toolchain-XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
"$MTC_BIN" build "$ROOT/src/main.mt" -o "$WORK/peektea"
python3 "$ROOT/scripts/make-demo-images.py" "$WORK/photos" --count 2 >/dev/null
if [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
    MT_PEEKTEA_SMOKE_FRAMES=3 "$WORK/peektea" "$WORK/photos" >"$WORK/smoke.log" 2>&1
    grep -q "peektea smoke:" "$WORK/smoke.log" || {
        cat "$WORK/smoke.log" >&2
        fail "headless window smoke produced no smoke line"
    }
else
    echo "check-toolchain: no display, skipping the hidden-window smoke"
fi

echo "Milk Tea $MT_LANG_VERSION toolchain OK"
