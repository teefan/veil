# PeekTea architecture

PeekTea is a small, synchronous Milk Tea application. The design goal is to make the
privacy guarantee obvious in the type and module boundaries, not to build a
general image framework.

## Stack

- **Milk Tea 0.34.6** (`mtc`), emitting C.
- the local app shell (`src/app_shell.mt` + `src/input_state.mt`, formerly `std.app` / `std.input`) for the window, fixed timestep, input latch, and smoke harness.
- `std.raylib` for window, textures, drawing, and screenshots.
- `std.raygui` for the status bar and reveal-lease progress bar; the plain panel
  frames are drawn from the shared palette.
- `std.fs` / `std.path` for the immediate and recursive folder scans.
- No Python at runtime. The design and demo-image scripts are dev tools only.

The compiler pin lives in `toolchain.env`. PeekTea is a first-party dogfooding
project: the upstream defects it found were fixed in `mt-lang` and released as
0.29.5 through 0.30.2; 0.30.3 tightened the diagnostics, 0.31.0 added
`const_span[T]` as the canonical read-only view. 0.34.3 is the local-shell
baseline, and 0.34.6 is the current pin. Nothing is forked or vendored.

## Layers

| Layer | Files | Responsibility |
|---|---|---|
| Core | `src/core/reveal.mt`, `mosaic.mt`, `exif.mt`, `scroll.mt`, `library.mt`, `shelf.mt`, `shelf_store.mt`, `window_state.mt` | Pure reveal rules and dissolve progress, mosaic geometry and tone mapping, JPEG EXIF orientation, scroll math, folder listing (images, directories, canonical root, opt-in recursive scan), the saved-folder index and its atomic store, window-state parser |
| Model | `src/model.mt` | Selection, filmstrip position, viewer/navigator mode, source (folder/shelf), navigator and shelf rows, session settings, panic flag |
| Media | `src/media/image_source.mt`, `mosaics.mt`, `reveal_image.mt` | The one decode path (EXIF-aware, no texture) and the only texture owners; one transient full texture |
| UI | `src/ui/layout.mt`, `list.mt`, `draw.mt`, `browse.mt`, `shelf.mt`, `font.mt`, `theme.mt`, `decoy.mt`, `script.mt` | Layout, shared list chrome, frame composition, navigator list/breadcrumb, shelf list, Unicode names, shared palette and plain panel frame, decoy screen, hidden-window input and screenshots |
| App | `src/app.mt` | Input latch, reveal/decoy transitions, folder/shelf source switches, folder changes, shelf load/save/undo, lazy decode, panic, finish, window placement and persistence |
| Entry | `src/main.mt`, `src/version.mt` | CLI, folder open, window flags, state path, the shared app version, local app shell run |

The dependency direction is one-way: `main -> app -> ui/media -> model -> core`.
`ui/draw.mt` imports the model and media types but not `app`, so the app can call
the frame renderer without a module cycle. `ui/browse.mt` reads the model and
layout only; the app owns selection, folder changes, and double-click timing.

## Data flow

```
argv folder / image / --root
   │
   ▼
core.library.Library            canonical folder + root, sorted full paths,
   │                             subdirectories and images, no thumbnails
   ▼
model.Viewer                    viewer or browse mode, image index,
   │                             navigator row, Reveal state, source
   ├── source = shelf ────── ui/shelf draws folder names only (no decode)
   │                              │
   │                              └── Enter -> core.library.Library.open(path)
   │                                            -> folder source
   │
   ├── browse mode ─────── ui/browse draws names only (no decode)
   │
   ├── viewer + every fixed step ── media.MosaicCache.ensure(visible)
   │                                   image_source.load -> image_resize
   │                                   -> tone map -> tiny texture
   │                                   -> unload_image
   │
   └── reveal held ──────────────── media.RevealImage.load(path)
                                       image_source.load -> full texture
                                       unload_image immediately
        first 1.5 s ──────────────  ui/draw dissolve: mosaic tiles fade in
                                    place, full texture refines to sharp
        reveal up /
        lease / panic / folder change / source switch ── media.RevealImage.veil()
                                                             unload_texture
```

A folder change first unloads the full image, then scans metadata; on success it
drops every mosaic and adopts the new `Library`, and on failure it keeps the old
folder and shows an inline navigator error. No texture index survives a folder
change.

`ui/draw.mt` never opens a file. The app fills the caches in `step`, then `draw`
only reads texture handles. That separation is what makes the hidden-window tour
deterministic: the same scripted steps produce the same cache state before each
screenshot.

## Why CPU-downscaled mosaics, not a shader

A fragment shader can pixelate a full-resolution texture cheaply, but it still
requires the full texture in VRAM for as long as the image is displayed. That
violates the core guarantee. PeekTea instead:

1. decodes the image,
2. resizes it to 16 pixels on the long edge in CPU memory,
3. tone-maps every pixel to the fixed five-tone ramp,
4. uploads the tiny texture,
5. frees the CPU image,
6. and keeps only the tiny texture.

The tone step matters as much as the resize. A plain downscale preserves
low-frequency structure, which is exactly what face and scene recognition uses.
Quantizing colour away and flattening the gradients means the tiny texture itself
never carries the original palette or shading, not just a blurred copy of it.

`media/image_source.mt` is the single decode path. It applies a JPEG EXIF
orientation to the CPU image before the mosaic resize or the full upload, so a
phone photo is not sideways. That transform is in-place on the decode buffer; it
creates no second texture and retains no file bytes.

Reveal uses two shaders, both allowed by the same rule: the full texture is
already resident during a deliberate hold, and each shader only samples that
texture plus the existing tiny mosaic. Neither creates a derived image.

The dissolve shader draws the full texture on a cell grid whose block size
shrinks linearly from one mosaic cell to one screen pixel over 1.5 seconds. The
exact CPU mosaic is then drawn texel by texel over it: a stable per-cell hash
sets when each tile begins fading, so the mosaic breaks up in place rather than
through one global cross-fade. The mosaic is tiny, so the overlay is at most a
few hundred quads. A shader failure falls back to the sharp image behind the
fading tiles; a missing mosaic still refines from blocky to sharp. The reveal
animation never outlives the hold: releasing still unloads the full texture in
that fixed step.

The focus lens shader is used after the dissolve when the wheel zooms up. It
magnifies around the pointer with a subtle barrel warp, so the glass reads as a
lens rather than a flat zoom; outside the lens it samples the same texture at
the unzoomed position, so the photo stays sharp. The shader compares the source
density to the lens magnification: while the source still has at least one pixel
per screen pixel it samples the full texture directly, and past that it switches
to a 7×7 Lanczos3 sample by default (a 4-tap bicubic alternative remains in the
shader). That is interpolation, not invented detail. An embossed metallic rim
marks the lens: a dark outer edge, a light face, and an offset highlight and
shadow. It is cosmetic and carries no pixels. A shader compile failure falls back
to the sharp full image, so the lens is never on the privacy path.

Wheel down uses no shader for whole-image zoom: it scales the fitted image
rectangle around the pane centre, clips it to the pane, and stops at the native
1:1 factor returned by `core.mosaic.native_zoom_limit`. `core.mosaic.cursor_pan`
maps the pointer across the pane to pan the scaled image inside its bounds,
keeping the source point under the cursor consistent with the fitted view; a
central wheel deadzone (`model.zoom_wheel_direction`) separates the two zoom
directions. Inside the active mode, wheel steps ease the displayed zoom toward
a target; reversing the wheel eases that same zoom back down to 1x. Reaching
1x engages a short mode-switch park (`ZOOM_SWITCH_GUARD_TICKS`), so momentum
cannot flip modes; after the displayed value settles at 1x for the guard
duration, the next deliberate opposite step switches mode from 1x. Release and
other hides reset both zooms immediately. `model.Viewer.advance_zoom` steps the
displayed values toward their targets and counts down the park guard; the
native-size ceiling still clamps both target and display immediately. It
samples the one full texture through the normal textured quad path, so it
creates no derived texture or image data. The two zoom modes are mutually
exclusive and reset when the reveal hides.

While veiled, there is no full-resolution copy anywhere in the process. The cost
is a decode per new filmstrip item; the benefit is the guarantee.

## Why synchronous decode

An asynchronous decoder would have to hold the full image in memory before the
user holds the reveal input, or decode during the first frames of a reveal while
showing a stale texture. Both weaken the model. PeekTea stays synchronous:

- a new filmstrip item decodes once, then its tiny texture is cached;
- a reveal decodes on the reveal-down step, so the first revealed frame is correct;
- a slow decode stalls one frame rather than showing the wrong pixels.

The trade-off is a visible hitch on very large images. PeekTea accepts it; a
future version could use a worker that returns only the **mosaic** and never
exposes the full image to the UI process.

## Why no disk cache

Every thumbnail cache is a copy of the thing the viewer is trying to hide.
PeekTea's cache is in RAM only. The folder scan stores paths, not pixels. There is
no image cache, viewing history, or log. Two small values can persist: the
four-integer window geometry (`$XDG_STATE_HOME/veil/window`) and, when the user
explicitly saves folders, a versioned list of folder paths
(`$XDG_STATE_HOME/veil/shelf`). Neither contains image data or image filenames;
`--no-window-state` and `--no-shelf` disable them independently.

## The navigator

`Library.open(folder, root, recursive)` canonicalizes both paths, refuses a folder
outside the root, and lists entries with `list_entries_lossy` (non-UTF-8 names are
skipped and counted). Directories and images are separate, name-sorted lists.
The navigator row mapping is pure model arithmetic: parent row when the folder is
not the root, then directories, then images. `Tab` switches to the viewer and
locks the reveal with `RevealLock.browse`; the viewer counts and mosaic cache are
unchanged.

Browsing decodes no pixels. The only image work is the viewer's tiny mosaics. The
navigator shows directory names and breadcrumbs (root/parent labels are
clickable), while image rows stay `index extension`; image filenames are never
shown. Folder names are metadata and are visible to a shoulder-surfer or screen
share. `--root` is a navigation bound, not a sandbox: the target is canonicalized
before `path.is_within_root`, so a symlink that resolves outside is refused.

### Recursive listings

`--recursive` changes only the image list: `Library.open(folder, root, true)`
appends supported images from the subtree, then sorts the combined list by
relative path. The directory list stays immediate, so the navigator still walks
one folder at a time and opening a child narrows the recursive list to that
subtree. Each directory is canonicalized before it is scanned; a target outside
`root` is skipped, a canonical target already in the visited set is skipped
(this is the symlink-cycle guard), hidden entries are skipped at every level,
and a subdirectory that cannot be listed is counted in `skipped_unreadable`
instead of failing the whole folder. The scan reads names only; it never decodes
an image. `app.change_folder` reopens the target with the current folder's
`recursive` flag, so the mode survives navigation. The status bar shows
`RECURSIVE` and the navigator header shows unreadable counts next to the
existing non-UTF-8 count.

Folder names use one TTF loaded after `InitWindow` (InterVariable, the user's
static Inter, or DejaVu) at the exact 20-pixel row size, with a point texture
filter. A candidate is accepted only when the loaded `baseSize` matches the
request, because raylib silently substitutes the default font for an unsupported
file (notably `.ttc`) and `is_font_valid` still reports true. The font is also
registered with Raygui (`GuiSetFont`) and `DEFAULT/TEXT_SIZE` is 20, so the
status bar draws the same TTF at 1:1 instead of Raygui's 10-pixel bitmap font
scaled to 20. The remaining chrome (top bar, filmstrip labels, help) keeps the
pixel font.

## The shelf

The shelf is a second source, not a second viewer. `core/shelf.mt` owns the
versioned list model, percent codec, dedupe, and display labels;
`core/shelf_store.mt` owns the optional file read and the temp-file/rename save.
`model.ShelfState` owns the list, its selection/scroll, and the loaded/writable
state. The app decides when to load (first `V`/`B`, or `--shelf`), and switches
`Viewer.source` between `folder` and `shelf`.

Entering the shelf calls `full_image.veil()`, `mosaic_cache.drop_all()`, resets
both zooms, and locks reveal with `RevealLock.shelf` until the held input is
released. The shelf list decodes no pixels. Enter selects a bookmark, opens it
with the session root/recursive, adopts the `Library`, and returns to folder
source; a failure keeps the shelf and shows a generic inline error. The folder
selection and the shelf selection are separate, so `B` round-trips. Saving is
synchronous and atomic; a failed write rolls back the in-memory add/remove and
shows a notice. The session-only undo keeps one removed path in RAM; it is never
written.

The shelf stores folder paths, not image paths or filenames. A saved folder is a
live bookmark: opening it reflects the folder's current contents. `--root` still
bounds both saving and opening. `--no-shelf` disables the read, the write, and the
top-bar button. See [`shelf.md`](shelf.md) for the format and rules.

## Window geometry

`main` reads the state file, sets the initial window size, and starts hidden when
a valid position is available. The first fixed step applies the position and
shows the window, so there is no visible jump. A saved rectangle that no longer
intersects a monitor is centred on the primary monitor and clamped to it.
`finish` writes the geometry on interactive exits, including panic; scripted and
headless runs use the default 1280x800 window and never read or write the file.
Wayland clients cannot set their window position, so there PeekTea restores the size
only; `--x11` forces XWayland when position memory is wanted. The shelf file
lives beside the geometry and is independent of `--no-window-state`; it is
written only by a shelf mutation.

## Decoy mode

A left-click on the photo pane in the viewer, or `D` in either mode, sets
`Viewer.decoy`, calls `full_image.veil()` and
`mosaic_cache.drop_all()`, and gives the window a fake terminal title. While the
decoy is active, `step` only handles panic and the double gestures; `draw`
delegates the whole frame to `ui/decoy.mt`, which draws embedded ASCII text and no
image data. The animation uses a small LCG seeded from the entry frame, random
hold intervals, and bounded random-walk bars; real entries vary, while a
fixed-frame tour screenshot is reproducible. Returning sets `Viewer.decoy =
false`, locks the reveal with `RevealLock.decoy` until the final gesture press is
released, restores the `PeekTea` title, and re-decodes the visible mosaics. The decoy
is a cover, not a security boundary.

## Reveal state machine

`core/reveal.mt` is the privacy contract in testable form:

- `RevealChange.show` means "load the full image now";
- `RevealChange.hide` means "unload it now";
- `DoublePress` consumes the two press edges: the first records the tick, the
  second within `DOUBLE_PRESS_TICKS` arms the latch, and `disarm()` ends the hold.
  A completed pair is consumed, so one press can never load a photo and the next
  reveal needs a fresh pair;
- `reveal_progress()` counts the 90 fixed steps of the 1.5-second dissolve, from
  the mosaic (0) to sharp (1), and reports 1 while veiled;
- `remaining_seconds()` rounds the lease up to whole seconds for the `M:SS`
  status countdown;
- `locked` requires a fresh double press after focus loss, lease expiry, a decode
  failure, or a decoy/navigator round-trip;
- `lock_reason` lets the UI say why.

`app.update_reveal_press` turns Space and right-button edges into two independent
`DoublePress` latches, resets them on navigator/decoy/folder transitions, and
feeds `Reveal.update` a true hold only while the matching latch is armed. The app
maps `show`/`hide` to `media.RevealImage.load`/`veil`. There is no other path
that creates a full texture.

## UI layout

- **Top bar:** wordmark, mode-specific hint, EXPLORE/PREV/NEXT/M/PANIC in the
  viewer; VIEWER and PANIC in the navigator, with VIEWER hidden when the folder
  has no images.
- **Navigator:** full-width list under the top bar, breadcrumb, counts/skip
  line, inline error, `..`, directory rows with drawn folder icons, image rows
  with drawn picture icons, scrollbar, and empty state.
- **Left rail (viewer):** as many mosaic thumbnails as fit (five at the default
  800-pixel height), index labels, scrollbar.
- **Centre:** focused mosaic or the transient full image; during the first 1.5
  seconds of a reveal, the mosaic tiles fade while the full texture refines.
  After the dissolve, wheel up enables the focus lens and wheel down enables
  whole-image zoom up to native 1:1 size, with pointer-driven pan while zoomed;
  wheel steps ease into place over about 0.15 seconds. The pane carries a
  VEILED/REVEALING/REVEALED badge and a decode-failure badge.
- **Bottom:** status bar, the reveal-lease progress bar, and the lens or
  whole-image zoom readout. The lease counts whole seconds as `M:SS`, so the
  text updates once per second; the status line never contains a filename.
- **Help overlay:** F1, ASCII-only, click or F1 to close. It is mode-aware and
  feature-aware: the Tab line appears only when the folder has images, and the
  shelf lines and write notice adapt to `--no-shelf`.

The buttons are custom hit-tested from the latched input snapshot rather than
Raygui's own button widgets. Raygui still owns the status bar and lease bar;
the plain panel frames come from `ui/theme.mt`. The navigator and shelf share
their row frame, folder glyph, name label, counts, scrollbar, and hit testing in
`ui/list.mt`, so the two list sources stay visually identical. This keeps the
hidden-window tour able to click buttons without moving the OS pointer.

## Testing

- `tests/reveal_test.mt` — double-press latch and window, hold, release, focus
  loss, lease expiry and whole-second countdown, abort, decoy lock, browse lock,
  zero-limit, lock reasons, and dissolve progress.
- `tests/mosaic_test.mt` — target sizes, tone mapping, aspect fit, native zoom
  limit, cursor pan, rect hit test, cycle.
- `tests/scroll_test.mt` — filmstrip visibility, selection clamping, and the
  visible window used by both the rail and the mosaic prefetch.
- `tests/library_test.mt` — extension filter, hidden files, directories, sorting,
  root containment, empty-folder success, missing/outside folders, recursive
  subtrees, path order, hidden descendants, and an unreadable subfolder.
- `tests/window_state_test.mt` — window-state parsing, negative positions,
  malformed and out-of-range rejection.
- `tests/model_test.mt` — selection, navigation lock, decoy mode, mosaic cycle,
  eased lens and whole-image zoom clamping, smooth zoom-out, wheel deadzone,
  zoom-mode park guard and switching, immediate reset, navigator row mapping,
  mode round-trips, empty-folder start.
- `tests/script_test.mt` — command parsing, held keys, wheel, pointer, right
  button, navigator keys, shelf keys, quit.
- `tests/shelf_test.mt` — the versioned format, percent codec, dedupe, labels,
  and runtime-only missing flags.
- `tests/exif_test.mt` — little/big-endian TIFF orientation tags, all eight
  values, invalid values, and malformed/non-JPEG sources.
- `tests/orientation_test.mt` — the eight EXIF pixel transforms and the
  quarter-turn width/height swap.
- `tests/shelf_store_test.mt` — missing/bad/newer/oversized files, round-trip
  `0600` permissions, and missing-folder marking.
- `scripts/ui-tour.sh` — hidden-window screenshots, single-press and slow-double
  rejection, the 1.5-second dissolve, focus-lens zoom, whole-image zoom to native
  1:1 with pointer-driven pan, decoy screen and both return gestures, lease,
  exit-while-revealed, panic, broken image, navigator start/open/up, empty
  folder, `--root` clamp, outside-root symlink, double-click, held Up/Down
  repeat, top-bar mode toggle, navigator help/decoy, file argument, navigator
  panic, recursive subtree/navigation, the shelf save/open/unsave/undo/missing/
  damaged cases, the mixed-format decode case, the EXIF orientation case, and a
  1,800-frame texture-lifetime soak.

The suite is 11 files / 92 tests. The core tests never open a window. The
orientation test uses Raylib's CPU image functions only; the tour is the only
test that touches the GPU, and it uses `FLAG_WINDOW_HIDDEN`.

## Failure modes and responses

| Failure | Response |
|---|---|
| Folder unreadable | CLI message, exit 3, no window |
| No supported images | Navigator opens on the folder; no error |
| Empty folder | Navigator shows `EMPTY FOLDER`; Backspace goes up |
| Target outside `--root` | Inline `OUTSIDE ROOT`; old folder stays |
| Target unreadable in the navigator | Inline `CANNOT READ FOLDER`; old folder stays |
| Unreadable subfolder in a recursive scan | Skipped and counted; the rest of the tree is listed |
| One image will not decode | `NO PREVIEW` placeholder; reveal stays veiled |
| Reveal texture upload fails | veil + lock + `DECODE FAILED` badge |
| Lens shader unavailable | fall back to the sharp full image; zoom still clamped |
| Dissolve shader unavailable | tiles still fade over the sharp fallback image |
| Window loses focus | unload full image, lock until release |
| Window is minimized | treated as focus loss: unload full image, lock until release |
| Shelf index over 4 MiB | read-only inline error; never read into memory |
| Start or root path is not valid UTF-8 | CLI error; no window |
| Lease expires | unload full image, lock until release |
| Panic | hide window, drop all textures and both reveal shaders, exit 0 |
| Window closed by the WM | `finish` unloads all textures and both shaders before close |
