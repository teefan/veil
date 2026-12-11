#!/usr/bin/env bash
# Hidden-window UI tour for Veil.
#
# Runs the real app through `MT_VEIL_UI_SCRIPT` with a hidden window, writes the
# screenshots, and checks the texture-lifetime counters from the smoke line.
# It never maps a window, moves the pointer, or takes focus.
#
# Usage: ./scripts/ui-tour.sh [output-dir]
#        VEIL_DOCS=1 ./scripts/ui-tour.sh   # also refresh docs/ screenshots
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../toolchain.env
source "$ROOT/toolchain.env"

TARGET="${1:-/tmp/opencode/veil-ui-tour}"
FIXTURES="$TARGET/fixtures"
BIN="$TARGET/veil"
mkdir -p "$TARGET" "$FIXTURES"

[ -x "$MTC_BIN" ] || {
    echo "ui-tour: compiler not executable: $MTC_BIN" >&2
    exit 1
}

echo "building $BIN"
"$MTC_BIN" build "$ROOT/src/main.mt" -o "$BIN" >/dev/null

echo "generating demo images"
python3 "$ROOT/scripts/make-demo-images.py" "$FIXTURES" >/dev/null

run_case() {
    local name="$1"
    local frames="$2"
    local script="$3"
    shift 3
    local log="$TARGET/$name.log"
    echo "tour: $name ($frames frames)"
    MT_VEIL_UI_SCRIPT="$script" MT_VEIL_SMOKE_FRAMES="$frames" \
        timeout 180 "$BIN" "$@" >"$log" 2>&1
    grep -q "veil smoke:" "$log" || {
        echo "ui-tour: $name produced no smoke line" >&2
        cat "$log" >&2
        exit 1
    }
    tail -n 1 "$log"
}

expect_line() {
    local name="$1"
    local needle="$2"
    if ! grep -q "$needle" "$TARGET/$name.log"; then
        echo "ui-tour: $name did not report '$needle'" >&2
        cat "$TARGET/$name.log" >&2
        exit 1
    fi
}

# 1. The main tour: veiled, revealed, re-veiled, next, help.
TOUR="2 move 640 400;2 shot $TARGET/veiled.png"
TOUR="$TOUR;4 key space 1;10 shot $TARGET/revealed.png"
TOUR="$TOUR;12 key space 0;14 shot $TARGET/reveiled.png"
TOUR="$TOUR;16 key right 1;17 key right 0;18 shot $TARGET/next.png"
TOUR="$TOUR;20 key f1 1;21 key f1 0;22 shot $TARGET/help.png"
TOUR="$TOUR;24 key f1 1;25 key f1 0"
run_case tour 28 "$TOUR" "$FIXTURES"
expect_line tour "full_loads=1 full_unloads=1 failures=0"
expect_line tour "full_before_release=0"
expect_line tour "blur_before_release=0"

# 2. The right mouse button is an alternate reveal hold.
RIGHT_HOLD="2 key space 1;10 shot $TARGET/right-revealed.png;12 key space 0"
run_case right_hold 16 "$RIGHT_HOLD" "$FIXTURES"
expect_line right_hold "full_loads=1 full_unloads=1 failures=0"

# 3. The focus lens: wheel up zooms to 1.5x, wheel down resets; release unloads.
ZOOM="2 key space 1;4 move 640 400;6 wheel 0 2;8 shot $TARGET/zoom.png"
ZOOM="$ZOOM;10 wheel 0 -2;12 shot $TARGET/zoom-reset.png;14 key space 0"
run_case zoom 18 "$ZOOM" "$FIXTURES"
expect_line zoom "full_loads=1 full_unloads=1 failures=0"
expect_line zoom "blur_before_release=0"

# 4. A pane left-click enters the decoy screen; double right-click returns.
DECOY="2 move 640 400;2 left 1;3 left 0;8 shot $TARGET/decoy.png"
DECOY="$DECOY;12 right 1;13 right 0;16 right 1;17 right 0"
DECOY="$DECOY;20 shot $TARGET/decoy-return.png"
run_case decoy 24 "$DECOY" "$FIXTURES"
expect_line decoy "full_loads=0 full_unloads=0 failures=0"
expect_line decoy "mosaics_before_release=5"

# 5. Double Space also returns from the decoy.
DECOY_SPACE="2 move 640 400;2 left 1;3 left 0;6 key space 1;7 key space 0"
DECOY_SPACE="$DECOY_SPACE;10 key space 1;11 key space 0"
DECOY_SPACE="$DECOY_SPACE;14 shot $TARGET/decoy-space-return.png"
run_case decoy_space 18 "$DECOY_SPACE" "$FIXTURES"
expect_line decoy_space "full_loads=0 full_unloads=0 failures=0"

# 6. The reveal lease expires while Space is still held.
LEASE="2 move 640 400;2 key space 1;70 shot $TARGET/lease.png;74 key space 0"
run_case lease 78 "$LEASE" --reveal-seconds 1 "$FIXTURES"
expect_line lease "full_loads=1 full_unloads=1 failures=0"
expect_line lease "blur_before_release=0"

# 7. Closing while revealed still unloads the full texture and blur in finish.
EXIT_REVEAL="2 key space 1"
run_case exit_reveal 6 "$EXIT_REVEAL" "$FIXTURES"
expect_line exit_reveal "full_loads=1 full_unloads=1"
expect_line exit_reveal "full_before_release=1"
expect_line exit_reveal "blur_before_release=1"

# 8. Panic hides the window and wipes every texture.
PANIC="2 move 640 400;2 key space 1;8 shot $TARGET/panic-before.png;10 key escape 1"
run_case panic 16 "$PANIC" "$FIXTURES"
expect_line panic "mosaics_before_release=0"
expect_line panic "full_before_release=0"
expect_line panic "blur_before_release=0"

# 9. A broken image stays veiled and reports a decode failure.
BROKEN="$TARGET/broken"
mkdir -p "$BROKEN"
printf 'not a png' >"$BROKEN/a_broken.png"
cp "$FIXTURES/01_calm.png" "$BROKEN/b_good.png"
BROKEN_SCRIPT="2 key space 1;4 shot $TARGET/no-preview.png"
BROKEN_SCRIPT="$BROKEN_SCRIPT;6 key space 0;8 key right 1;9 key right 0"
BROKEN_SCRIPT="$BROKEN_SCRIPT;10 key space 1;12 shot $TARGET/broken-good.png"
BROKEN_SCRIPT="$BROKEN_SCRIPT;14 key space 0"
run_case broken 18 "$BROKEN_SCRIPT" "$BROKEN"
expect_line broken "full_loads=1 full_unloads=1 failures=1"

# 10. A 1,800-frame soak: repeated reveal/release and navigation.  This is the
#     scratch-buffer and texture-leak gate.
SOAK="$(python3 - <<'PY'
parts = []
for base in range(0, 1740, 120):
    parts.append(f"{base + 5} key space 1")
    parts.append(f"{base + 35} key space 0")
    parts.append(f"{base + 45} key right 1")
    parts.append(f"{base + 46} key right 0")
    parts.append(f"{base + 60} key left 1")
    parts.append(f"{base + 61} key left 0")
    parts.append(f"{base + 70} key f1 1")
    parts.append(f"{base + 71} key f1 0")
print(";".join(parts))
PY
)"
run_case soak 1800 "$SOAK" "$FIXTURES"
python3 - "$TARGET/soak.log" <<'PY'
import re
import sys
line = open(sys.argv[1], encoding="utf-8").read().strip().splitlines()[-1]
loads = int(re.search(r"full_loads=(\d+)", line).group(1))
unloads = int(re.search(r"full_unloads=(\d+)", line).group(1))
before = int(re.search(r"full_before_release=(\d+)", line).group(1))
blur = int(re.search(r"blur_before_release=(\d+)", line).group(1))
if loads != unloads or before != 0 or blur != 0:
    raise SystemExit(
        f"soak texture leak: loads={loads} unloads={unloads} "
        f"full_before={before} blur_before={blur}"
    )
print(f"soak ok: {loads} reveal(s), all unloaded")
PY

if [ "${VEIL_DOCS:-0}" = "1" ]; then
    for shot in veiled revealed zoom decoy help lease no-preview; do
        install -m 644 "$TARGET/$shot.png" "$ROOT/docs/$shot.png"
    done
    echo "docs screenshots refreshed in $ROOT/docs"
fi

echo "UI tour complete: $TARGET"
