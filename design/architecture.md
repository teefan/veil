# Veil architecture

Veil is a small, synchronous Milk Tea application. The design goal is to make the
privacy guarantee obvious in the type and module boundaries, not to build a
general image framework.

## Stack

- **Milk Tea 0.29.7** (`mtc`), emitting C.
- `std.app` for the window, fixed timestep, input latch, and smoke harness.
- `std.raylib` for window, textures, drawing, and screenshots.
- `std.raygui` for the panel, status bar, and reveal-lease progress bar.
- `std.fs` / `std.path` for the top-level folder scan.
- No Python at runtime. The design and demo-image scripts are dev tools only.

The compiler pin lives in `toolchain.env`. Veil is a first-party dogfooding
project: the upstream defects it found were fixed in `mt-lang` and released as
0.29.5, 0.29.6, and 0.29.7, not worked around in the app.

## Layers

| Layer | Files | Responsibility |
|---|---|---|
| Core | `src/core/reveal.mt`, `mosaic.mt`, `scroll.mt`, `library.mt`, `window_state.mt` | Pure reveal rules, mosaic geometry and tone mapping, scroll math, folder scan, window-state parser |
| Model | `src/model.mt` | Selection, filmstrip position, session settings, panic flag |
| Media | `src/media/mosaics.mt`, `reveal_image.mt` | The only texture owners and the only `load_image` callers; the reveal also derives the 1/8 lens blur |
| UI | `src/ui/layout.mt`, `draw.mt`, `decoy.mt`, `script.mt` | Layout, all drawing (including the decoy screen), hidden-window input and screenshots |
| App | `src/app.mt` | Input latch, reveal/decoy transitions, lazy decode, panic, finish, window placement and persistence |
| Entry | `src/main.mt` | CLI, folder open, window flags, state path, `std.app` run |

The dependency direction is one-way: `main -> app -> ui/media -> model -> core`.
`ui/draw.mt` imports the model and media types but not `app`, so the app can call
the frame renderer without a module cycle.

## Data flow

```
argv folder
   │
   ▼
core.library.Library            sorted full paths, no thumbnails
   │
   ▼
model.Viewer                    selected index + Reveal state
   │
   ├── every fixed step ── media.MosaicCache.ensure(visible)
   │                         load_image -> image_resize -> tone map
   │                         -> tiny texture -> unload_image
   │
   └── reveal held ─────── media.RevealImage.load(path)
                             load_image -> full texture
                             load_image -> 1/8 blurred texture
                             unload_image immediately
        reveal up / blur /
        lease / panic ──── media.RevealImage.veil()
                             unload_texture
```

`ui/draw.mt` never opens a file. The app fills the caches in `step`, then `draw`
only reads texture handles. That separation is what makes the hidden-window tour
deterministic: the same scripted steps produce the same cache state before each
screenshot.

## Why CPU-downscaled mosaics, not a shader

A fragment shader can pixelate a full-resolution texture cheaply, but it still
requires the full texture in VRAM for as long as the image is displayed. That
violates the core guarantee. Veil instead:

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

The reveal lens is the one shader in the app. It is allowed by the same rule: the
full texture is already resident during a deliberate hold, and the shader only
samples that texture and the 1/8 blurred copy. It creates no additional
full-resolution data. It is used only above 1x; at 1x the pane draws the sharp
full image directly. The shader compares the source density to the lens
magnification: while the source still has at least one pixel per screen pixel it
samples the full texture directly, and past that it switches to a 7×7 Lanczos3
sample by default (a 4-tap bicubic alternative remains in the shader). That is
interpolation, not invented detail. An embossed metallic rim at the 50% feather
boundary marks the lens: a dark outer edge, a light face, and an offset highlight
and shadow. It is cosmetic and carries no pixels. A shader compile failure falls
back to the sharp full image, so the lens is never on the privacy path.

While veiled, there is no full-resolution copy anywhere in the process. The cost
is a decode per new filmstrip item; the benefit is the guarantee.

## Why synchronous decode

An asynchronous decoder would have to hold the full image in memory before the
user holds the reveal input, or decode during the first frames of a reveal while
showing a stale texture. Both weaken the model. Veil stays synchronous:

- a new filmstrip item decodes once, then its tiny texture is cached;
- a reveal decodes on the reveal-down step, so the first revealed frame is correct;
- a slow decode stalls one frame rather than showing the wrong pixels.

The trade-off is a visible hitch on very large images. v0.1 accepts it; a future
version could use a worker that returns only the **mosaic** and never exposes the
full image to the UI process.

## Why no disk cache

Every thumbnail cache is a copy of the thing the viewer is trying to hide.
Veil's cache is in RAM only. The folder scan stores paths, not pixels. There is no
image cache, recent list, or log. The only file is the four-integer window
geometry (`$XDG_STATE_HOME/veil/window`); it holds no folder, filenames, or image
data, and `--no-window-state` disables even that.

## Window geometry

`main` reads the state file, sets the initial window size, and starts hidden when
a valid position is available. The first fixed step applies the position and
shows the window, so there is no visible jump. A saved rectangle that no longer
intersects a monitor is centred on the primary monitor and clamped to it.
`finish` writes the geometry on interactive exits, including panic; scripted and
headless runs use the default 1280x800 window and never read or write the file.
Wayland clients cannot set their window position, so there Veil restores the size
only; `--x11` forces XWayland when position memory is wanted.

## Decoy mode

A left-click on the photo pane sets `Viewer.decoy`, calls `full_image.veil()` and
`mosaic_cache.drop_all()`, and gives the window a fake terminal title. While the
decoy is active, `step` only handles panic and the double gestures; `draw`
delegates the whole frame to `ui/decoy.mt`, which draws embedded ASCII text and no
image data. The animation uses a small LCG seeded from the entry frame, random
hold intervals, and bounded random-walk bars; real entries vary, while a
fixed-frame tour screenshot is reproducible. Returning sets `Viewer.decoy =
false`, locks the reveal with `RevealLock.decoy` until the final gesture press is
released, restores the `Veil` title, and re-decodes the visible mosaics. The decoy
is a cover, not a security boundary.

## Reveal state machine

`core/reveal.mt` is the privacy contract in testable form:

- `RevealChange.show` means "load the full image now";
- `RevealChange.hide` means "unload it now";
- `locked` requires a fresh press after focus loss, lease expiry, or a decode
  failure;
- `lock_reason` lets the UI say why.

The app maps `show`/`hide` to `media.RevealImage.load`/`veil`. There is no other
path that creates a full texture.

## UI layout

- **Top bar:** wordmark, hold/panic hint, PREV/NEXT, mosaic strength, PANIC.
- **Left rail:** up to five mosaic thumbnails, index labels, scrollbar.
- **Centre:** focused mosaic or the transient full image, through the focus lens
  only above 1x, with a VEILED/REVEALED badge and a decode-failure badge.
- **Bottom:** status bar, the reveal-lease progress bar, and the lens zoom. The
  status line never contains a filename.
- **Help overlay:** F1, ASCII-only, click or F1 to close.

The buttons are custom hit-tested from the latched input snapshot rather than
Raygui's own button widgets. Raygui still owns the panel, status bar, and lease
bar. This keeps the hidden-window tour able to click buttons without moving the
OS pointer.

## Testing

- `tests/reveal_test.mt` — hold, release, focus loss, lease expiry, abort,
  decoy lock, zero-limit, lock reasons.
- `tests/mosaic_test.mt` — target sizes, tone mapping, aspect fit, rect hit test,
  cycle.
- `tests/scroll_test.mt` — filmstrip visibility and selection clamping.
- `tests/library_test.mt` — extension filter, hidden files, directories, sorting,
  empty and missing folders.
- `tests/window_state_test.mt` — window-state parsing, negative positions,
  malformed and out-of-range rejection.
- `tests/model_test.mt` — selection, navigation lock, decoy mode, mosaic cycle,
  lens zoom clamping.
- `tests/script_test.mt` — command parsing, held keys, wheel, pointer, right
  button, quit.
- `scripts/ui-tour.sh` — hidden-window screenshots, focus-lens zoom, decoy screen
  and both return gestures, lease, exit-while-revealed, panic, broken image, and
  a 1,800-frame texture-lifetime soak.

The pure tests never open a window. The tour is the only test that touches the
GPU, and it uses `FLAG_WINDOW_HIDDEN`.

## Failure modes and responses

| Failure | Response |
|---|---|
| Folder unreadable | CLI message, exit 3, no window |
| No supported images | CLI message, exit 3, no window |
| One image will not decode | `NO PREVIEW` placeholder; reveal stays veiled |
| Reveal texture upload fails | veil + lock + `DECODE FAILED` badge |
| Lens shader or blur unavailable | fall back to the sharp full image; zoom still clamped |
| Window loses focus | unload full image and lens blur, lock until release |
| Lease expires | unload full image and lens blur, lock until release |
| Panic | hide window, drop all textures and the lens shader, exit 0 |
| Window closed by the WM | `finish` unloads all textures and the lens shader before close |
