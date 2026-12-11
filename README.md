# Veil

**A privacy-first folder image viewer. Every photo is a mosaic until you hold
Space.**

Veil opens one folder from the command line and shows its images as low-resolution
mosaics. Hold **Space** to reveal the focused image; release and it is unloaded
again. **Esc** (or **F12**) is a panic quit: it hides the window, drops every
texture, and exits.

Written in **Milk Tea 0.29.5**, using `std.raylib`, `std.raygui`, and `std.app`.
The compiler emits C; there is no hand-written C in the app. The upstream fixes
are tagged `v0.29.5` at `814a3bb2`.

![Veil, veiled](docs/veiled.png)

*The default state. The filmstrip and the focused pane are 24-pixel mosaics. The
window title, status line, and badges never show a filename or the folder path.*

![Veil, revealed while Space is held](docs/revealed.png)

*Hold Space: the focused image only is decoded to a full texture. The filmstrip
stays mosaicked. Releasing Space, losing focus, or spending the reveal lease
unloads it.*

![Veil help](docs/help.png)

*F1 shows the whole contract: hold behaviour, panic, mosaic strength, and the
honest limit of a mosaic.*

## Why this design

A normal image viewer keeps thumbnails, recent folders, and quick-look previews.
All of those are copies of the thing you are trying to hide. Veil starts from the
opposite rule:

> While browsing, the process holds only tiny mosaic textures. Full-resolution
> pixels exist only during a deliberate, held reveal.

The consequences shape the whole app:

- **Hold, not toggle.** A toggle stays revealed when you walk away. A hold
  collapses the instant you let go.
- **Only the focused image reveals.** Revealing a whole grid at once defeats the
  browsing model and increases the blast radius of a stray key press.
- **Navigation is ignored while revealed.** A held Space plus an arrow key cannot
  walk the folder revealing images without a fresh press.
- **Focus loss re-veils and locks.** Alt-tabbing drops the full texture in the
  same fixed step and requires a new press.
- **The reveal lease is capped** (default 10 seconds). An interruption cannot
  leave the image up indefinitely. `--reveal-seconds 0` disables the cap for a
  trusted session.
- **No disk cache, history, config, or recent list.** The folder and filenames
  are never displayed. The app writes nothing.
- **Panic is unconditional.** Esc/F12 hides the window, drops every texture, and
  exits without a confirmation dialog.

A mosaic is a **glance deterrent, not encryption**. It protects against a
shoulder-surfer or a screen share while browsing; it cannot defeat a screenshot,
a camera, an OS-level capture, or an attacker with GPU memory access. The full
threat model is in [`design/privacy-model.md`](design/privacy-model.md).

## Quick start

```bash
./scripts/check-toolchain.sh
./scripts/install-local.sh
veil ~/Pictures/some-folder
```

`install-local.sh` builds a release binary at
`~/.local/opt/veil/<version>/veil` and points `~/.local/bin/veil` at it. Bump
the version in `package.toml` to keep multiple builds side by side; the symlink
is repointed on each install. Then any folder works from any directory:

```bash
cd /tmp
veil ~/Pictures/some-folder
```

For development without reinstalling:

```bash
mtc run . -- ~/Pictures/some-folder
mtc build . -o /tmp/veil-dev
/tmp/veil-dev ~/Pictures/some-folder
```

The folder must contain at least one supported image at the top level (PNG, JPG/JPEG,
BMP, TGA, GIF, QOI, HDR, PSD, DDS, KTX, ASTC, PKM, PVR). Hidden files and
subdirectories are skipped in v0.1. A file that fails to decode shows
`NO PREVIEW` and stays veiled.

## Controls

| Input | Action |
|---|---|
| **Hold Space** | Reveal the focused image. Release to veil. |
| **Left / Right** | Previous / next image. Hold to repeat. |
| **Up / Down** | Jump 5 images. |
| **Home / End** | First / last image. |
| **Page Up / Page Down** | Jump 10 images. |
| **Mouse wheel** | Previous / next. |
| **Click a filmstrip item** | Focus it. |
| **M** | Cycle mosaic strength: 16 / 24 / 32 / 48. |
| **F1** | Toggle help. Click anywhere to close. |
| **Esc / F12** | **PANIC**: hide the window, wipe textures, quit. |
| Top bar **PREV / NEXT / M / PANIC** | Same actions with the mouse. |

`M` and mouse navigation are ignored while Space is held. The panic key works in
every state.

## CLI

```text
veil [options] <folder>

  --mosaic N           mosaic long-edge size (default 24)
  --reveal-seconds N   reveal lease per press, 0 disables (default 10)
  --fullscreen         start fullscreen
  -h, --help           show help
  -V, --version        show the version
```

The folder is read only. Veil does not create thumbnails, logs, config, or a
recent list, and it never changes the window title from `Veil`.

## What is in this repo

| Path | Purpose |
|---|---|
| `src/main.mt` | CLI, window flags, `std.app` entry |
| `src/app.mt` | Input latch, reveal transitions, lazy decode, panic, finish |
| `src/model.mt` | Selection, filmstrip position, settings, panic flag |
| `src/core/reveal.mt` | The hold/release/focus/lease state machine |
| `src/core/mosaic.mt` | Mosaic target size and aspect-fit geometry |
| `src/core/scroll.mt` | Filmstrip visibility and selection clamping |
| `src/core/library.mt` | Top-level folder scan, extension filter, sort |
| `src/media/mosaics.mt` | Bounded LRU of tiny mosaic textures |
| `src/media/reveal_image.mt` | The one transient full-resolution texture |
| `src/ui/layout.mt` | Top bar, rail, pane, footer geometry |
| `src/ui/draw.mt` | All drawing, Raygui theme, help overlay, screenshots |
| `src/ui/script.mt` | Hidden-window scripted input and screenshot driver |
| `tests/` | 6 files / 36 pure and in-language tests |
| `design/privacy-model.md` | Threat model, guarantees, non-goals, texture audit |
| `design/architecture.md` | Layers, data flow, why no shader cache, testing |
| `design/mt-dogfooding.md` | The upstream defects Veil found and their fixes |
| `scripts/check-toolchain.sh` | Pin, modules, check, lint, format, tests, build smoke |
| `scripts/install-local.sh` | Release build + versioned `~/.local/bin/veil` link |
| `scripts/make-demo-images.py` | Reproducible abstract demo folder |
| `scripts/ui-tour.sh` | Hidden-window screenshots, lease, panic, broken, soak |
| `toolchain.env` | Pinned Milk Tea 0.29.5 |

## Development

```bash
./scripts/check-toolchain.sh
mtc check src/main.mt -Werror
mtc lint src tests
mtc format src tests --check
mtc test tests
```

Screenshots and the GPU lifetime soak without touching the desktop:

```bash
./scripts/ui-tour.sh /tmp/opencode/veil-ui-tour
VEIL_DOCS=1 ./scripts/ui-tour.sh   # also refresh docs/*.png
```

The tour sets `MT_VEIL_UI_SCRIPT` and `MT_VEIL_SMOKE_FRAMES`; the app sets
`FLAG_WINDOW_HIDDEN` before `std.app.run`, so no window is mapped and the OS
pointer is never read. It covers:

1. veiled, revealed, re-veiled, next, and help screenshots;
2. a lease expiry while Space is still held;
3. leaving the window while Space is held (the final unload in `finish`);
4. panic with a texture wipe;
5. a broken image that stays veiled;
6. a 1,800-frame reveal/navigation soak.

A headless run prints one line and exits 0:

```text
veil smoke: frames=1800 full_loads=... full_unloads=... failures=... mosaics_before_release=... full_before_release=...
```

The tour fails if `full_loads != full_unloads` or a full texture survives a
panic.

## Dogfooding Milk Tea

Veil is a first-party Milk Tea project. The language and `std/` are ours to
change when the app exposes a real gap. The fixes land in `mt-lang` with tests,
then `toolchain.env` moves.

Three compiler defects found here are fixed in **0.29.5**:

1. **`std.fs` on a release install** failed with `vendored libuv source not found`
   because the libuv source was never fetched on demand. The prepare step now
   calls `ensure_vendored_source`, like every other vendored library.
2. **`str_buffer[N]()`** parsed as an index call and emitted `void` plus
   undeclared helper calls. It is now a specialization parse with a clear
   `builtin type str_buffer cannot be called` diagnostic.
3. **`String.append_format` / `assign_format`** emitted undeclared `std_fmt_*`
   helpers when no module in the closure imported `std.fmt`. The loader now
   seeds `std.fmt` when a source calls a sink method; the test runner is fixed
   too.

Two Raygui lifecycle quirks are documented, not patched upstream: style setup
must happen after `InitWindow`, and the default font is ASCII-only. See
[`design/mt-dogfooding.md`](design/mt-dogfooding.md) for repros and regressions.

## Status and next steps

- [x] Privacy model and architecture
- [x] Core reveal state machine + tests
- [x] Folder scan, extension filter, deterministic order + tests
- [x] Mosaic cache and transient full texture
- [x] Raylib/Raygui UI, hold-to-reveal, lease, help, panic
- [x] Hidden-window UI tour, screenshots, leak soak
- [x] Three upstream compiler fixes, released as 0.29.5
- [ ] Manual usability pass on a real photo library
- [ ] Optional recursive folder mode behind an explicit flag
- [ ] Optional per-image "safe" marker that never reveals (e.g. skip on hold)
- [ ] A real font if the UI needs non-ASCII labels
