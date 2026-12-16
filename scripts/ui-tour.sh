#!/usr/bin/env bash
# Hidden-window UI tour for PeekTea.
#
# Runs the real app through `MT_PEEKTEA_UI_SCRIPT` with a hidden window, writes the
# screenshots, and checks the texture-lifetime counters from the smoke line.
# It never maps a window, moves the pointer, or takes focus.
#
# Usage: ./scripts/ui-tour.sh [output-dir]
#        PEEKTEA_DOCS=1 ./scripts/ui-tour.sh   # also refresh docs/ screenshots
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../toolchain.env
source "$ROOT/toolchain.env"

TARGET="${1:-/tmp/opencode/peektea-ui-tour}"
mkdir -p "$TARGET"
TARGET="$(cd "$TARGET" && pwd)"
FIXTURES="$TARGET/fixtures"
BIN="$TARGET/peektea"
mkdir -p "$FIXTURES"
# The app's state directory is isolated: the shelf and window geometry must not
# touch the user's real files, and every default shelf path is predictable.
SHELF_STATE="$TARGET/state"
SHELF_FILE="$SHELF_STATE/veil/shelf"
export XDG_STATE_HOME="$SHELF_STATE"
rm -rf "$SHELF_STATE"
mkdir -p "$SHELF_STATE"

[ -x "$MTC_BIN" ] || {
    echo "ui-tour: compiler not executable: $MTC_BIN" >&2
    exit 1
}

echo "building $BIN"
"$MTC_BIN" build "$ROOT/src/main.mt" -o "$BIN" >/dev/null

echo "generating demo images"
python3 "$ROOT/scripts/make-demo-images.py" "$FIXTURES" >/dev/null

NAV="$TARGET/nav"
rm -rf "$NAV"
mkdir -p "$NAV/root/album" "$NAV/root/empty" "$NAV/root/Ảnh Việt" "$NAV/outside"
python3 "$ROOT/scripts/make-demo-images.py" "$NAV/root/album" --count 5 >/dev/null
python3 "$ROOT/scripts/make-demo-images.py" "$NAV/root/Ảnh Việt" --count 2 >/dev/null
python3 "$ROOT/scripts/make-demo-images.py" "$NAV/outside" --count 1 >/dev/null
python3 "$ROOT/scripts/make-demo-images.py" "$NAV/formats" \
    --count 5 --formats jpg,bmp,tga,gif,png >/dev/null
python3 "$ROOT/scripts/make-demo-images.py" "$NAV/exif" \
    --count 1 --formats jpg --orientation 6 >/dev/null

# A small tree for --recursive: one image at each level, a hidden image, a
# symlink to a folder outside --root, and a symlink loop.  Only the three real
# images inside the tree may be listed.
TREE="$NAV/root/tree"
mkdir -p "$TREE/sub/deep"
python3 "$ROOT/scripts/make-demo-images.py" "$TREE" --count 1 >/dev/null
python3 "$ROOT/scripts/make-demo-images.py" "$TREE/sub" --count 1 >/dev/null
python3 "$ROOT/scripts/make-demo-images.py" "$TREE/sub/deep" --count 1 >/dev/null
cp "$TREE/01_calm.png" "$TREE/sub/.hidden.png"
ln -s "$NAV/outside" "$TREE/link_out"
ln -s "$TREE/sub" "$TREE/sub/loop"

run_case() {
    local name="$1"
    local frames="$2"
    local script="$3"
    shift 3
    local log="$TARGET/$name.log"
    echo "tour: $name ($frames frames)"
    MT_PEEKTEA_UI_SCRIPT="$script" MT_PEEKTEA_SMOKE_FRAMES="$frames" \
        timeout 180 "$BIN" "$@" >"$log" 2>&1
    grep -q "peektea smoke:" "$log" || {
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

seed_shelf() {
    mkdir -p "$(dirname "$SHELF_FILE")"
    cat >"$SHELF_FILE"
}

expect_shelf_line() {
    local needle="$1"
    if ! grep -qF "$needle" "$SHELF_FILE"; then
        echo "ui-tour: shelf file is missing '$needle'" >&2
        cat "$SHELF_FILE" >&2
        exit 1
    fi
}

# 1. The main tour: veiled, resolved after the 1.5 s dissolve, re-veiled, next,
#    help.  The reveal needs a double press and the second press must be held.
TOUR="2 move 640 400;2 shot $TARGET/veiled.png"
TOUR="$TOUR;2 key space 1;3 key space 0;4 key space 1;100 shot $TARGET/revealed.png"
TOUR="$TOUR;104 key space 0;106 shot $TARGET/reveiled.png"
TOUR="$TOUR;108 key right 1;109 key right 0;110 shot $TARGET/next.png"
TOUR="$TOUR;112 key f1 1;113 key f1 0;114 shot $TARGET/help.png"
TOUR="$TOUR;116 key f1 1;117 key f1 0"
run_case tour 120 "$TOUR" "$FIXTURES"
expect_line tour "full_loads=1 full_unloads=1 failures=0"
expect_line tour "full_before_release=0"
expect_line tour "dissolve=1"

# 1b. The reveal dissolve: early, mid, late, and resolved screenshots.  The
#     late frame documents that the grid is still refining near the 1.5 s mark.
DISSOLVE="2 move 640 400;2 key space 1;3 key space 0;4 key space 1"
DISSOLVE="$DISSOLVE;16 shot $TARGET/reveal-early.png"
DISSOLVE="$DISSOLVE;46 shot $TARGET/reveal-mid.png"
DISSOLVE="$DISSOLVE;76 shot $TARGET/reveal-late.png"
DISSOLVE="$DISSOLVE;100 shot $TARGET/reveal-sharp.png"
DISSOLVE="$DISSOLVE;104 key space 0"
run_case dissolve 110 "$DISSOLVE" "$FIXTURES"
expect_line dissolve "full_loads=1 full_unloads=1 failures=0"
expect_line dissolve "dissolve=1"

# 1c. A single press, and a second press outside the double-press window, never
#     load the full texture.  This is the accidental-reveal guard.
SINGLE="2 move 640 400;2 key space 1;24 key space 0;26 right 1;40 right 0"
run_case single_press 44 "$SINGLE" "$FIXTURES"
expect_line single_press "full_loads=0 full_unloads=0 failures=0"

SLOW="2 key space 1;3 key space 0;40 key space 1;60 key space 0"
run_case slow_double 64 "$SLOW" "$FIXTURES"
expect_line slow_double "full_loads=0 full_unloads=0 failures=0"

# 2. The right mouse button is an alternate reveal hold; it needs the same
#    double press.
RIGHT_HOLD="2 right 1;3 right 0;4 right 1;12 shot $TARGET/right-revealed.png"
RIGHT_HOLD="$RIGHT_HOLD;14 right 0"
run_case right_hold 18 "$RIGHT_HOLD" "$FIXTURES"
expect_line right_hold "full_loads=1 full_unloads=1 failures=0"

# 3. The focus lens: the dissolve resolves, then wheel up eases the lens to
#    1.5x; release unloads.
ZOOM="2 key space 1;3 key space 0;4 key space 1;4 move 640 400"
ZOOM="$ZOOM;96 wheel 0 2;110 shot $TARGET/zoom.png;112 key space 0"
run_case zoom 120 "$ZOOM" "$FIXTURES"
expect_line zoom "full_loads=1 full_unloads=1 failures=0"
expect_line zoom "lens=1"
expect_line zoom "image_zoom=100"

# 3b. Wheel down zooms the whole revealed image up to its native 1:1 size
#     (1.25x fit for the 1200x800 demo in the 1280x800 hidden window) without
#     the lens.  The pointer position pans the scaled image relative to the
#     cursor; the case ends while the reveal is held so the smoke line pins
#     the final image_zoom.
WHOLE_ZOOM="2 key space 1;3 key space 0;4 key space 1;4 move 756 396"
WHOLE_ZOOM="$WHOLE_ZOOM;96 wheel 0 -2;108 shot $TARGET/whole-zoom.png"
WHOLE_ZOOM="$WHOLE_ZOOM;110 move 1000 600;112 shot $TARGET/whole-zoom-pan.png"
run_case whole_zoom 120 "$WHOLE_ZOOM" "$FIXTURES"
expect_line whole_zoom "full_loads=1 full_unloads=1 failures=0"
expect_line whole_zoom "full_before_release=1"
expect_line whole_zoom "image_zoom=125"

# 3c. Reversing the wheel eases the lens back to 1x and parks it there; an
#     immediate opposite step during the park guard stays at 1x instead of
#     switching to whole-image zoom.  The reveal stays held so the smoke line
#     pins image_zoom=100 (not 125).
ZOOM_RESET="2 key space 1;3 key space 0;4 key space 1;4 move 640 400"
ZOOM_RESET="$ZOOM_RESET;96 wheel 0 2;108 wheel 0 -2;110 wheel 0 -2"
ZOOM_RESET="$ZOOM_RESET;126 shot $TARGET/zoom-reset.png"
run_case zoom_reset 132 "$ZOOM_RESET" "$FIXTURES"
expect_line zoom_reset "full_loads=1 full_unloads=1 failures=0"
expect_line zoom_reset "image_zoom=100"

# 3d. After the park guard expires at 1x, a deliberate wheel-down switches to
#     whole-image zoom from 1x and reaches its native 1:1 limit.
ZOOM_SWITCH="2 key space 1;3 key space 0;4 key space 1;4 move 640 400"
ZOOM_SWITCH="$ZOOM_SWITCH;96 wheel 0 2;108 wheel 0 -2;110 wheel 0 -2"
ZOOM_SWITCH="$ZOOM_SWITCH;138 wheel 0 -2;150 shot $TARGET/zoom-switch.png"
run_case zoom_switch 156 "$ZOOM_SWITCH" "$FIXTURES"
expect_line zoom_switch "full_loads=1 full_unloads=1 failures=0"
expect_line zoom_switch "image_zoom=125"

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
LEASE="2 move 640 400;2 key space 1;3 key space 0;4 key space 1"
LEASE="$LEASE;70 shot $TARGET/lease.png;74 key space 0"
run_case lease 78 "$LEASE" --reveal-seconds 1 "$FIXTURES"
expect_line lease "full_loads=1 full_unloads=1 failures=0"

# 7. Closing while revealed still unloads the full texture in finish.
EXIT_REVEAL="2 key space 1;3 key space 0;4 key space 1"
run_case exit_reveal 6 "$EXIT_REVEAL" "$FIXTURES"
expect_line exit_reveal "full_loads=1 full_unloads=1"
expect_line exit_reveal "full_before_release=1"

# 8. Panic hides the window and wipes every texture.
PANIC="2 move 640 400;2 key space 1;3 key space 0;4 key space 1"
PANIC="$PANIC;8 shot $TARGET/panic-before.png;10 key escape 1"
run_case panic 16 "$PANIC" "$FIXTURES"
expect_line panic "mosaics_before_release=0"
expect_line panic "full_before_release=0"

# 9. A broken image stays veiled and reports a decode failure.
BROKEN="$TARGET/broken"
mkdir -p "$BROKEN"
printf 'not a png' >"$BROKEN/a_broken.png"
cp "$FIXTURES/01_calm.png" "$BROKEN/b_good.png"
BROKEN_SCRIPT="2 key space 1;3 key space 0;4 key space 1"
BROKEN_SCRIPT="$BROKEN_SCRIPT;6 shot $TARGET/no-preview.png;8 key space 0"
BROKEN_SCRIPT="$BROKEN_SCRIPT;10 key right 1;11 key right 0"
BROKEN_SCRIPT="$BROKEN_SCRIPT;12 key space 1;13 key space 0;14 key space 1"
BROKEN_SCRIPT="$BROKEN_SCRIPT;16 shot $TARGET/broken-good.png;18 key space 0"
run_case broken 22 "$BROKEN_SCRIPT" "$BROKEN"
expect_line broken "full_loads=1 full_unloads=1 failures=1"

# 10. Start in a folder with no images; the window opens in the navigator.
#     Open a subfolder, Tab to the viewer, reveal, and go back up.
BROWSE="2 shot $TARGET/browse.png;4 key down 1;5 key down 0;6 key enter 1;7 key enter 0"
BROWSE="$BROWSE;10 shot $TARGET/browse-album.png;12 key tab 1;13 key tab 0"
BROWSE="$BROWSE;14 shot $TARGET/browse-viewer.png;14 key space 1;15 key space 0"
BROWSE="$BROWSE;16 key space 1;18 shot $TARGET/browse-revealed.png"
BROWSE="$BROWSE;20 key space 0;22 key tab 1;23 key tab 0;24 key backspace 1;25 key backspace 0"
BROWSE="$BROWSE;28 shot $TARGET/browse-up.png"
run_case browse 30 "$BROWSE" "$NAV/root"
expect_line browse "full_loads=1 full_unloads=1 failures=0"
expect_line browse "full_before_release=0"

# 11. An empty folder opens in the navigator instead of exiting 3; Backspace
#     reaches its parent.
BROWSE_EMPTY="2 shot $TARGET/browse-empty.png;4 key tab 1;5 key tab 0"
BROWSE_EMPTY="$BROWSE_EMPTY;6 shot $TARGET/browse-empty-tab.png"
BROWSE_EMPTY="$BROWSE_EMPTY;8 key backspace 1;9 key backspace 0;11 shot $TARGET/browse-empty-up.png"
run_case browse_empty 12 "$BROWSE_EMPTY" "$NAV/root/empty"
expect_line browse_empty "full_loads=0 full_unloads=0 failures=0"

# 12. --root bounds the navigator: Backspace stops at the root.
BROWSE_ROOT="2 key backspace 1;3 key backspace 0;5 shot $TARGET/browse-root.png"
BROWSE_ROOT="$BROWSE_ROOT;7 key backspace 1;8 key backspace 0;10 shot $TARGET/browse-root2.png"
run_case browse_root 12 "$BROWSE_ROOT" --browse --root "$NAV/root" "$NAV/root/album"
expect_line browse_root "full_loads=0 full_unloads=0 failures=0"

# 13. Double-click opens a folder.
BROWSE_CLICK="2 move 640 185;2 left 1;3 left 0;4 left 1;5 left 0;8 shot $TARGET/browse-click.png"
run_case browse_click 10 "$BROWSE_CLICK" "$NAV/root"
expect_line browse_click "full_loads=0 full_unloads=0 failures=0"

# 13b. A held Down repeats the navigator cursor after the initial delay.
BROWSE_REPEAT="2 key down 1;40 key down 0;42 shot $TARGET/browse-repeat.png"
run_case browse_repeat 44 "$BROWSE_REPEAT" --browse "$NAV/root"
expect_line browse_repeat "browse_row=4"

# 13c. The top-bar mode button toggles viewer -> navigator -> viewer.
MODE_TOGGLE="2 move 423 28;2 left 1;3 left 0;6 shot $TARGET/mode-browse.png"
MODE_TOGGLE="$MODE_TOGGLE;8 move 423 28;8 left 1;9 left 0;12 shot $TARGET/mode-viewer.png"
run_case mode_toggle 14 "$MODE_TOGGLE" "$FIXTURES"
expect_line mode_toggle "browse_row=1"

# 14. The navigator help page and the decoy screen.
BROWSE_HELP="2 key f1 1;3 key f1 0;5 shot $TARGET/browse-help.png"
BROWSE_HELP="$BROWSE_HELP;7 key f1 1;8 key f1 0;10 key d 1;11 key d 0"
BROWSE_HELP="$BROWSE_HELP;14 shot $TARGET/browse-decoy.png"
BROWSE_HELP="$BROWSE_HELP;18 key space 1;19 key space 0;21 key space 1;22 key space 0"
BROWSE_HELP="$BROWSE_HELP;26 shot $TARGET/browse-decoy-return.png"
run_case browse_help 28 "$BROWSE_HELP" "$NAV/root"
expect_line browse_help "full_loads=0 full_unloads=0 failures=0"

# 15. A file argument focuses that image in the viewer.
run_case browse_file 6 "2 shot $TARGET/browse-file.png" "$NAV/root/album/03_market.png"
expect_line browse_file "full_loads=0 full_unloads=0 failures=0"

# 16. Panic from the navigator wipes every texture.
BROWSE_PANIC="2 move 640 165;4 key escape 1"
run_case browse_panic 8 "$BROWSE_PANIC" "$NAV/root"
expect_line browse_panic "mosaics_before_release=0"
expect_line browse_panic "full_before_release=0"

# 17. A symlink that resolves outside --root is refused inline; the old folder
#     stays open and the error is shown in the navigator header.
OUT_ROOT="$NAV/outroot"
mkdir -p "$OUT_ROOT"
ln -s "$NAV/outside" "$OUT_ROOT/link_out"
BROWSE_OUT="2 key enter 1;3 key enter 0;6 shot $TARGET/browse-outside.png"
run_case browse_outside 10 "$BROWSE_OUT" --browse --root "$OUT_ROOT" "$OUT_ROOT"
expect_line browse_outside "full_loads=0 full_unloads=0 failures=0"

# 18. --recursive lists the whole subtree in one filmstrip.  The count excludes
#     the hidden image, the outside-root symlink, and the symlink loop.
RECURSIVE="2 shot $TARGET/recursive.png;4 key right 1;5 key right 0"
RECURSIVE="$RECURSIVE;6 key space 1;7 key space 0;8 key space 1"
RECURSIVE="$RECURSIVE;10 shot $TARGET/recursive-revealed.png"
RECURSIVE="$RECURSIVE;12 key space 0"
run_case recursive 14 "$RECURSIVE" --recursive --root "$TREE" "$TREE"
expect_line recursive "full_loads=1 full_unloads=1 failures=0"
expect_line recursive "images=3"

# 19. A recursive folder change keeps the flag.  Entering `sub` leaves two
#     images (sub and deep); Backspace back to the tree restores three.
RECURSIVE_SUB="2 shot $TARGET/recursive-browse.png;4 key home 1;5 key home 0"
RECURSIVE_SUB="$RECURSIVE_SUB;6 key down 1;7 key down 0"
RECURSIVE_SUB="$RECURSIVE_SUB;8 key enter 1;9 key enter 0"
run_case recursive_sub 12 "$RECURSIVE_SUB" --recursive --browse --root "$TREE" "$TREE"
expect_line recursive_sub "images=2"

RECURSIVE_UP="$RECURSIVE_SUB;11 key backspace 1;12 key backspace 0"
run_case recursive_up 14 "$RECURSIVE_UP" --recursive --browse --root "$TREE" "$TREE"
expect_line recursive_up "images=3"

# 19b. Every advertised decodable format gets a visible mosaic.  A failed
#      decoder leaves a placeholder, so the live-texture count pins all five.
FORMATS_SCRIPT="2 shot $TARGET/formats.png;4 key right 1;5 key right 0"
run_case formats 8 "$FORMATS_SCRIPT" "$NAV/formats"
expect_line formats "images=5"
expect_line formats "mosaics_before_release=5"
expect_line formats "full_loads=0 full_unloads=0 failures=0"

# 19c. EXIF orientation: the generated JPEG is 1200x800 with orientation 6.
#      The decoded full texture must report 800x1200 after the quarter turn.
EXIF_SCRIPT="2 key space 1;3 key space 0;4 key space 1"
EXIF_SCRIPT="$EXIF_SCRIPT;10 shot $TARGET/exif-orientation.png;12 key space 0"
run_case exif 16 "$EXIF_SCRIPT" "$NAV/exif"
expect_line exif "images=1"
expect_line exif "full_loads=1 full_unloads=1 failures=0"
expect_line exif "full_width=800 full_height=1200"

# 20. Shelf: V saves the current folder, B opens the list, and the index is
#     the only new file.  Viewing or opening writes nothing.
rm -f "$SHELF_FILE"
SHELF_SAVE="2 key v 1;3 key v 0;6 shot $TARGET/shelf-saved.png"
SHELF_SAVE="$SHELF_SAVE;8 key b 1;9 key b 0;12 shot $TARGET/shelf-saved-list.png;14 quit"
run_case shelf_save 16 "$SHELF_SAVE" "$NAV/root/album"
expect_line shelf_save "full_loads=0 full_unloads=0 failures=0"
expect_line shelf_save "shelf_folders=1 shelf_writes=1"
expect_shelf_line "f $NAV/root/album"

# 21. Open a saved folder, reveal it, release, and return to the shelf.  The
#     shelf itself writes nothing while it is only being browsed.
SHELF_OPEN="2 key enter 1;3 key enter 0"
SHELF_OPEN="$SHELF_OPEN;8 key space 1;9 key space 0;10 key space 1;20 key space 0"
SHELF_OPEN="$SHELF_OPEN;24 shot $TARGET/shelf-revealed.png"
SHELF_OPEN="$SHELF_OPEN;26 key b 1;27 key b 0;30 shot $TARGET/shelf-back.png;32 quit"
run_case shelf_open 34 "$SHELF_OPEN" --shelf "$NAV/root"
expect_line shelf_open "full_loads=1 full_unloads=1 failures=0"
expect_line shelf_open "images=5"
expect_line shelf_open "shelf_writes=0"

# 22. An empty shelf is a valid, writable state and has no image work.
rm -f "$SHELF_FILE"
run_case shelf_empty 8 "4 shot $TARGET/shelf-empty.png;6 quit" --shelf "$NAV/root"
expect_line shelf_empty "shelf_folders=0 shelf_writes=0"
expect_line shelf_empty "full_loads=0 full_unloads=0 failures=0"

# 22b. The visible top-bar SAVE button saves the current folder without V.
rm -f "$SHELF_FILE"
SHELF_BUTTON="2 move 600 28;2 left 1;3 left 0;6 shot $TARGET/shelf-save-button.png;8 quit"
run_case shelf_button 10 "$SHELF_BUTTON" "$NAV/root/album"
expect_line shelf_button "shelf_folders=1 shelf_writes=1"
expect_shelf_line "f $NAV/root/album"

# 23. The shelf list and the session-only undo.  X removes the selected row and
#     U restores it; both are explicit writes, and the folder itself is untouched.
seed_shelf <<EOF
veil-shelf 1
f $NAV/root/album
f $NAV/root/%E1%BA%A2nh%20Vi%E1%BB%87t
EOF
run_case shelf_docs 7 "3 shot $TARGET/shelf.png;5 quit" --shelf "$NAV/root"
expect_line shelf_docs "shelf_folders=2 shelf_writes=0"

SHELF_UNDO="2 key x 1;3 key x 0;6 shot $TARGET/shelf-removed.png"
SHELF_UNDO="$SHELF_UNDO;8 key u 1;9 key u 0;12 shot $TARGET/shelf-restored.png;14 quit"
run_case shelf_undo 16 "$SHELF_UNDO" --shelf "$NAV/root"
expect_line shelf_undo "shelf_folders=2 shelf_writes=2"
expect_shelf_line "f $NAV/root/album"
expect_shelf_line "f $NAV/root/%E1%BA%A2nh%20Vi%E1%BB%87t"

# 23b. The visible REMOVE and UNDO buttons do the same as X/U.
SHELF_REMOVE_BUTTON="2 move 508 28;2 left 1;3 left 0;6 shot $TARGET/shelf-remove-button.png"
SHELF_REMOVE_BUTTON="$SHELF_REMOVE_BUTTON;8 move 594 28;8 left 1;9 left 0"
SHELF_REMOVE_BUTTON="$SHELF_REMOVE_BUTTON;12 shot $TARGET/shelf-undo-button.png;14 quit"
run_case shelf_remove_button 16 "$SHELF_REMOVE_BUTTON" --shelf "$NAV/root"
expect_line shelf_remove_button "shelf_folders=2 shelf_writes=2"
expect_shelf_line "f $NAV/root/album"
expect_shelf_line "f $NAV/root/%E1%BA%A2nh%20Vi%E1%BB%87t"

# 24. A missing folder stays listed, marked, and openable only as an inline
#     error.  No full texture is loaded and the index is not pruned.
seed_shelf <<EOF
veil-shelf 1
f $TARGET/gone-folder
EOF
SHELF_MISSING="2 shot $TARGET/shelf-missing.png;4 key enter 1;5 key enter 0"
SHELF_MISSING="$SHELF_MISSING;8 shot $TARGET/shelf-missing-error.png;10 quit"
run_case shelf_missing 12 "$SHELF_MISSING" --shelf "$NAV/root"
expect_line shelf_missing "shelf_error=1"
expect_line shelf_missing "full_loads=0 full_unloads=0 failures=0"

# 25. A damaged index is read-only: it is shown inline, X does nothing, and the
#     original bytes are never overwritten.
printf 'not a shelf\n' > "$SHELF_FILE"
SHELF_CORRUPT="2 shot $TARGET/shelf-corrupt.png;4 key x 1;5 key x 0;6 quit"
run_case shelf_corrupt 8 "$SHELF_CORRUPT" --shelf "$NAV/root"
expect_line shelf_corrupt "shelf_error=4"
expect_line shelf_corrupt "shelf_writes=0"
if ! grep -qx 'not a shelf' "$SHELF_FILE"; then
    echo "ui-tour: shelf_corrupt overwrote the damaged index" >&2
    exit 1
fi

# 26. The top-bar SHELF button and a double-click on a row open the folder.
seed_shelf <<EOF
veil-shelf 1
f $NAV/root/album
EOF
SHELF_CLICK="2 move 516 28;2 left 1;3 left 0;6 shot $TARGET/shelf-click.png"
SHELF_CLICK="$SHELF_CLICK;8 move 640 148;8 left 1;9 left 0;10 left 1;11 left 0"
SHELF_CLICK="$SHELF_CLICK;14 shot $TARGET/shelf-click-open.png;16 quit"
run_case shelf_click 18 "$SHELF_CLICK" "$NAV/root"
expect_line shelf_click "images=5"
expect_line shelf_click "shelf_writes=0"

# 27. --no-shelf must neither read nor create the index; V and B are inert.
rm -f "$SHELF_FILE"
run_case shelf_off 14 "2 key v 1;3 key v 0;6 key b 1;7 key b 0;10 shot $TARGET/shelf-off.png;12 quit" --no-shelf "$NAV/root/album"
expect_line shelf_off "shelf_folders=0 shelf_writes=0"
if [ -e "$SHELF_FILE" ]; then
    echo "ui-tour: --no-shelf created $SHELF_FILE" >&2
    exit 1
fi

# 27b. --no-shelf help omits the shelf keys and says only window geometry is
#      written.  The screenshot pins the text; the smoke pins a clean frame.
run_case help_no_shelf 8 "2 key f1 1;3 key f1 0;5 shot $TARGET/help-no-shelf.png;7 quit" --no-shelf "$NAV/root/album"
expect_line help_no_shelf "full_loads=0 full_unloads=0 failures=0"

# 28. The session root still bounds opening a saved folder.
seed_shelf <<EOF
veil-shelf 1
f $NAV/outside
EOF
run_case shelf_root 10 "2 key enter 1;3 key enter 0;6 shot $TARGET/shelf-outside.png;8 quit" --shelf --root "$NAV/root" "$NAV/root"
expect_line shelf_root "shelf_error=3"
expect_line shelf_root "shelf_writes=0"

# 29. The decoy from the shelf drops nothing image-related because the list
#     holds no pixels; returning restores the same list.
seed_shelf <<EOF
veil-shelf 1
f $NAV/root/album
EOF
SHELF_DECOY="2 key d 1;3 key d 0;6 shot $TARGET/shelf-decoy.png"
SHELF_DECOY="$SHELF_DECOY;8 key space 1;9 key space 0;10 key space 1;11 key space 0"
SHELF_DECOY="$SHELF_DECOY;14 shot $TARGET/shelf-decoy-back.png;16 quit"
run_case shelf_decoy 18 "$SHELF_DECOY" --shelf "$NAV/root"
expect_line shelf_decoy "full_loads=0 full_unloads=0 failures=0"

# 30. The shelf help page fits and shows no image pixels.
run_case shelf_help 10 "2 key f1 1;3 key f1 0;6 shot $TARGET/shelf-help.png;8 quit" --shelf "$NAV/root"
expect_line shelf_help "full_loads=0 full_unloads=0 failures=0"

# 31. A 1,800-frame soak: repeated reveal/release and navigation.  This is the
#     scratch-buffer and texture-leak gate.
SOAK="$(python3 - <<'PY'
parts = []
for base in range(0, 1740, 120):
    parts.append(f"{base + 5} key space 1")
    parts.append(f"{base + 6} key space 0")
    parts.append(f"{base + 7} key space 1")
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
if loads != unloads or before != 0:
    raise SystemExit(
        f"soak texture leak: loads={loads} unloads={unloads} "
        f"full_before={before}"
    )
print(f"soak ok: {loads} reveal(s), all unloaded")
PY

if [ "${PEEKTEA_DOCS:-0}" = "1" ]; then
    for shot in veiled revealed reveal-mid zoom whole-zoom decoy help lease no-preview browse browse-empty shelf shelf-empty; do
        install -m 644 "$TARGET/$shot.png" "$ROOT/docs/$shot.png"
    done
    echo "docs screenshots refreshed in $ROOT/docs"
fi

echo "UI tour complete: $TARGET"
