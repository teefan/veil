# PeekTea

[![CI](https://github.com/teefan/peektea/actions/workflows/ci.yml/badge.svg)](https://github.com/teefan/peektea/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**A privacy-first folder image viewer. Every photo is a mosaic until you
double-press and hold Space or the right mouse button.**

PeekTea opens a folder from the command line (or the current directory) and shows its
images as low-resolution duotone mosaics. Double-press **Space** or the **right
mouse button**, then hold the second press: the focused image resolves from its
mosaic to full sharpness over 1.5 seconds, and releasing veils it instantly. A
single press does nothing. A folder with no images, or **Tab** / the
**EXPLORE** button, opens the full-window folder navigator; **Tab** / **VIEWER**
returns. Empty folders are a real screen, not an
error. **`--recursive`** folds supported images from
subfolders into the same filmstrip, while the navigator still walks one folder at
a time. **V** (or the top-bar **SAVE** button) saves the current folder to the
**shelf**, a persistent list of folder bookmarks; **B** opens the shelf and
**Enter** reopens a saved folder.
**Esc** (or **F12**) is a panic quit: it hides the window, drops every texture,
and exits.

**New to PeekTea?** The [user manual](MANUAL.md) walks through the first launch, the
reveal gesture, folder navigation, the shelf, the decoy, and panic without
assuming any prior knowledge.

Written in **[Milk Tea](https://github.com/teefan/mt-lang) 0.34.6**, using
`std.raylib`, `std.raygui`, and the local app shell (`src/app_shell.mt` and
`src/input_state.mt`, formerly `std.app` / `std.input`). The compiler emits C;
there is no hand-written C in the app. The PeekTea-driven upstream fixes landed
in releases `v0.29.5` through `v0.31.0`; the current toolchain pin is `v0.34.6`.

The running version is shown as `v1.1.2` next to the top-bar wordmark, in the
help overlay, and by `peektea --version`.

![PeekTea, veiled](docs/veiled.png)

*The default state. The filmstrip and the focused pane are 16-pixel duotone
mosaics: luminance is quantized onto five flat tones, so colour and smooth
gradients do not survive. The window title and viewer badges never show an image
filename or the folder path.*

![PeekTea navigator](docs/browse.png)

*Tab opens the folder navigator: a full-width list of the parent, subdirectories,
and images. Directory names are visible; image rows stay `index extension`, so
image filenames remain private. `..`, Backspace, and Left go up; `--root PATH`
bounds navigation to a subtree. Nothing is decoded for the list, and no texture is
carried over when the folder changes.*

![PeekTea shelf](docs/shelf.png)

*The shelf is a list of saved folders, not photos. `V` saves the current folder,
`B` opens the shelf, and `Enter` reopens the folder in the normal viewer. Row
labels show the folder name and a short parent label; the absolute path and image
filenames are never drawn. The shelf stores folder paths only, not image paths,
pixels, or copies.*

![PeekTea, revealed while the reveal is held](docs/revealed.png)

*Double-press and hold Space or the right mouse button: the focused image only
is decoded to a full texture. The filmstrip stays mosaicked. At 1x the whole
photo is sharp; scrolling up raises a magnifier lens around the pointer, while
scrolling down scales the whole photo without the lens up to its native pixel
size. Releasing the hold, losing focus, or spending the reveal lease unloads the
full texture immediately.*

![PeekTea, mid-reveal dissolve](docs/reveal-mid.png)

*The reveal is a 1.5-second dissolve, not a pop. The exact duotone mosaic breaks
up tile by tile in a stable pseudo-random order while the full image behind it
refines from the mosaic's block grid to one cell per screen pixel. Tiles fade in
place rather than cross-fading all at once; once they are gone, the block grid
keeps refining to sharp. A shader failure falls back to a plain fade to the
sharp image.*

![PeekTea, focus lens zoomed](docs/zoom.png)

*Once the reveal has resolved, scroll up to magnify the focus lens up to 3x. The
lens is a circle around the pointer with a subtle barrel warp and an embossed
metallic rim; the photo outside it stays sharp, and the wheel never navigates
while the reveal is held. The sharp samples come from the full texture. When the
lens magnifies past the source's native pixel density it uses a Lanczos3
resampler by default (bicubic is a compile-time switch); otherwise it samples the
full texture directly.*

![PeekTea, whole-image zoom](docs/whole-zoom.png)

*Scroll down while revealed to zoom the whole image instead, with no magnifier.
It grows from the fitted size up to its native 1:1 pixel size and stops there; a
photo already fitted at or above native size does not zoom further. Moving the
pointer pans the zoomed image: the area under the cursor stays anchored to the
same part of the photo as in the fitted view. Zoom steps ease into place over
about 0.15 seconds. Reversing the wheel eases the active zoom back down to the
fitted view; after it parks there briefly, the next scroll in that direction
switches to the other zoom mode from 1x. Releasing the reveal resets both
immediately. A central deadzone at the middle of the wheel keeps scroll noise
from flipping between the two zoom modes.*

![PeekTea help](docs/help.png)

*F1 shows the whole contract: double-press behaviour, the zoom controls, panic,
mosaic strength, the navigator keys, and the honest limit of a mosaic. The help
page is mode-aware.*

![PeekTea decoy screen](docs/decoy.png)

*A pane left-click in the viewer, or **D** in either mode, replaces the screen
with a fictional hacked-terminal display and drops every image texture. Double
right-click or double Space returns. It is a screen cover, not encryption: a
screenshot or camera taken before the click still shows what was on screen, and
Esc/F12 still performs the real panic exit.*

## Why this design

A normal image viewer keeps thumbnails, recent folders, and quick-look previews.
All of those are copies of the thing you are trying to hide. PeekTea starts from the
opposite rule:

> While browsing, the process holds only tiny mosaic textures. Full-resolution
> pixels exist only during a deliberate, held reveal.

The consequences shape the whole app:

- **Double-press, then hold.** A single Space or right click does nothing, so a
  stray key press or click cannot reveal a photo. Two presses within 0.4 seconds
  arm the gesture; only the second press, held down, resolves the image. A toggle
  would stay revealed when you walk away, and a single hold is too easy to
  trigger by accident. Releasing the second press collapses the reveal at once.
- **The reveal resolves, the hide snaps.** A deliberate hold fades the mosaic
  into the photo over 1.5 seconds, so the reveal has a readable threshold instead
  of a jarring pop. Releasing or losing focus still unloads the full texture in
  the same fixed step; the animation never delays the veil.
- **Only the focused image reveals.** Revealing a whole grid at once defeats the
  browsing model and increases the blast radius of a stray key press.
- **Navigation is ignored while revealed.** A held Space or right button plus an
  arrow key cannot walk the folder revealing images without a fresh double press.
- **Focus loss re-veils and locks.** Alt-tabbing or minimizing drops the full
  texture in the
  same fixed step and requires a new press.
- **The reveal lease is capped** (default 3 minutes). An interruption cannot
  leave the image up indefinitely; the status line counts down in whole seconds
  as `M:SS`, updating once per second. `--reveal-seconds 0` disables the cap for a
  trusted session.
- **Wheel up is a focus lens; wheel down is whole-image zoom.** After the
  1.5-second dissolve, the whole revealed photo is sharp. Scrolling up magnifies
  a circular lens around the pointer, with a subtle barrel warp inside and an
  embossed metallic rim; the photo outside the lens stays sharp, so the lens
  reads as glass rather than a second image. Scrolling down scales the whole
  photo without the lens, stopping at its native 1:1 pixel size (one screen pixel
  per source pixel). Moving the pointer pans the zoomed image toward the area it
  points at, keeping the source point under the cursor consistent with the
  fitted view. Wheel steps ease into place over about 0.15 seconds, and
  reversing the wheel eases the active zoom smoothly back down to 1x instead of
  snapping. After a brief ~0.25-second park at 1x, another step in the opposite
  direction switches to the other zoom mode from 1x; direction resets on release
  stay immediate. A symmetric central wheel deadzone separates the lens and
  whole-image zoom directions so touchpad noise cannot flip them. Both zooms
  sample the one full texture and create no second texture or image copy. When
  the source still has more pixels than the screen, the lens samples it directly;
  past native density it switches to a Lanczos3 resample by default (bicubic is
  a compile-time alternative), never an AI guess.
- **Tone-mapped, not just downscaled.** Every mosaic pixel is quantized onto a
  fixed five-tone teal/cream ramp. Colour, skin tone, text edges, and smooth
  gradients do not survive; composition still reads.
- **The navigator shows folder names, not image filenames.** It decodes no
  pixels; a folder change drops every image texture before the new list is
  drawn. `--root PATH` bounds navigation to a canonical subtree, and a symlink
  that resolves outside it is refused.
- **Recursive mode is opt-in and still metadata-only.** `--recursive` reads the
  names of supported images under the current folder to build one filmstrip. It
  decodes no pixels, stops at `--root`, skips hidden entries, unreadable
  subfolders, and symlink cycles, and still drops every texture on a folder
  change. The navigator keeps listing immediate subdirectories.
- **The decoy screen is theater, not another view.** A pane click in the viewer
  (or `D` in either mode) switches to fake terminal text and drops every image
  texture; a double right-click or double Space returns. It cannot undo a screenshot taken before the click, and
  it does not hide the folder from the process argv.
- **No image cache, viewing history, or recent list.** PeekTea can write two small
  values: the four-integer window geometry (`$XDG_STATE_HOME/veil/window`) and,
  when the user explicitly saves folders, a versioned shelf index of folder
  paths (`$XDG_STATE_HOME/veil/shelf`). Neither holds image data or image
  filenames, and `--no-window-state` / `--no-shelf` disable them independently.
  Image filenames and the absolute path are never displayed; the navigator and
  shelf show directory names only.
- **The shelf is a folder list, not a photo list.** `V` saves the current
  folder; `Enter` opens it as a normal folder. A saved folder is live, not a
  snapshot, and the shelf row shows a short parent label rather than the
  absolute path. It is explicit curation, never a view history, and it never
  copies or encrypts a photo.
- **Panic is unconditional.** Esc/F12 hides the window, drops every texture, and
  exits without a confirmation dialog.

A mosaic is a **glance deterrent, not encryption**. It protects against a
shoulder-surfer or a screen share while browsing; it cannot defeat a screenshot,
a camera, an OS-level capture, or an attacker with GPU memory access. The full
threat model is in [`design/privacy-model.md`](design/privacy-model.md).

## Requirements

- Linux with a desktop OpenGL driver (the vendored raylib target is OpenGL 4.3).
- The usual X11 runtime libraries (`libX11`), or an XWayland session. The
  0.34.5+ vendored raylib target compiles raylib's bundled GLFW into the build,
  so no system GLFW package is needed.
- [Milk Tea 0.34.6](https://github.com/teefan/mt-lang/releases/tag/v0.34.6)
  (`mtc`), from the pin in [`toolchain.env`](toolchain.env). Put `mtc` on `PATH`
  or set `MTC_BIN` to its absolute path. The compiler needs glibc 2.38+, zlib
  (`libz.so.1`), and OpenSSL 3 (`libssl.so.3`); on Arch/Manjaro, install
  `openssl-3` because the default is now OpenSSL 4.
- Bash, Python 3, and Pillow for the demo-image, screenshot, and tour scripts.
  The app itself is compiled, with no Python at runtime.

On Arch Linux, the build dependencies are:

```bash
sudo pacman -S --needed base-devel cmake ninja mesa libglvnd \
  libx11 libxext libxcursor libxi libxinerama libxrandr libxkbcommon alsa-lib \
  openssl-3 python python-pillow ttf-dejavu
```

For the headless tour, add `xorg-server-xvfb`.

On Debian/Ubuntu the names differ: `libgl1-mesa-dev`, the X11 development
packages, and `python3-pil`.

## Quick start

Install the pinned compiler from its public release:

```bash
curl -LO https://github.com/teefan/mt-lang/releases/download/v0.34.6/mtc-0.34.6-linux-x86_64.tar.gz
tar -xzf mtc-0.34.6-linux-x86_64.tar.gz
./mtc-0.34.6-linux-x86_64/install.sh
export PATH="$HOME/.local/bin:$PATH"   # if install.sh reports it is not on PATH
```

Then build PeekTea:

```bash
./scripts/check-toolchain.sh
./scripts/install-local.sh
peektea ~/Pictures/some-folder
```

`install-local.sh` builds a release binary at
`~/.local/opt/peektea/<version>/peektea` and points `~/.local/bin/peektea` at it. Bump
the version in `package.toml` and `src/version.mt` to keep multiple builds side
by side; the symlink is repointed on each install. Run `peektea --version` to check
the active build; the same number is drawn in the top bar and help.

Then any folder works from any directory:

```bash
cd /tmp
peektea ~/Pictures/some-folder
```

For development without reinstalling:

```bash
mtc run . -- ~/Pictures/some-folder
mtc build . -o /tmp/peektea-dev
/tmp/peektea-dev ~/Pictures/some-folder
```

The folder may be empty: a folder with supported images starts in the viewer, a
folder without images opens in the navigator. Supported images are PNG, JPG/JPEG,
BMP, TGA, GIF, QOI, HDR, PSD, DDS, KTX, ASTC, PKM, and PVR; other files and hidden
entries are skipped. JPEG EXIF orientation is applied before the mosaic resize or
the full texture upload, so phone photos are upright. Subdirectories are listed
and navigable. With `--recursive`,
the filmstrip and image count also include supported images from subfolders; the
navigator still lists the immediate subdirectories. An image argument opens its
parent folder with that image focused. A file that fails to decode shows
`NO PREVIEW` and stays veiled.

## Controls

### Viewer

| Input | Action |
|---|---|
| **Double-press Space / right mouse, then hold** | Resolve the focused image from mosaic to sharp over 1.5 s. Release to veil instantly. A single press does nothing. |
| **Left / Right** | Previous / next image. Hold to repeat. |
| **Up / Down** | Previous / next image. Hold to repeat. |
| **Home / End** | First / last image. |
| **Page Up / Page Down** | Jump 10 images. |
| **Mouse wheel** | Previous / next. While revealed: scroll up zooms the lens; scroll down zooms the whole image (max native 1:1); reversing eases back to the fitted view, parks briefly, then switches mode. A central deadzone separates them. Move the pointer to pan the whole-image zoom. |
| **Click a filmstrip item** | Focus it. |
| **Click the photo pane** | Show the decoy terminal screen. |
| **D** | Show the decoy from any viewer state. |
| **Double right-click / double Space** | Return from the decoy screen. |
| **TAB** | Open the folder navigator. |
| **V** / top-bar **SAVE** | Save the current folder to the shelf. |
| **B** | Open/close the shelf. |
| **M** | Cycle mosaic strength: 8 / 16 / 24 / 32 / 48. |
| **F1** | Toggle help. Click anywhere to close. |
| **Esc / F12** | **PANIC**: hide the window, wipe textures, quit. |
| Top bar **EXPLORE / SHELF / SAVE / PREV / NEXT / M / PANIC** | Same actions with the mouse; EXPLORE opens the navigator, SHELF opens the shelf, SAVE saves the current/selected folder. |

### Navigator

| Input | Action |
|---|---|
| **Up / Down** | Move one row. Hold to repeat. |
| **Page Up / Page Down** | Move ten rows. |
| **Home / End** | First / last row. |
| **Enter / Right** | Open the selected folder or image. |
| **Backspace / Left** | Go up one folder (stops at the root). |
| **Mouse wheel** | Move one row. |
| **Click a row** | Select it. A second click within 0.4 s opens it. |
| **TAB** | Return to the viewer (when the folder has images; the reveal requires a fresh double press). |
| **V** / top-bar **SAVE** | Save the selected directory row; on an image row, save the current folder. |
| **B** | Open/close the shelf. |
| Top bar **VIEWER / SHELF / PANIC** | Return to the viewer / open the shelf / panic quit. |
| **D** | Show the decoy screen. |
| **F1 / Esc / F12** | Help / panic / panic. |

### Shelf

| Input | Action |
|---|---|
| **Up / Down** | Move one saved folder. Hold to repeat. |
| **Page Up / Page Down** | Move ten rows. |
| **Home / End** | First / last saved folder. |
| **Enter / Right** | Open the selected folder; a double-click does the same. |
| **Backspace / Left** | Return to the last folder. |
| **X** / top-bar **UNSAVE** | Remove the selected folder from the shelf. |
| **U** / top-bar **UNDO** | Restore the last removal (session only, in RAM). |
| **V** | In a folder: save the current folder. |
| **B / FOLDER** | Return to the last folder. |
| Top bar **FOLDER / UNSAVE / UNDO** | Return to the folder / unsave / undo. UNSAVE and UNDO appear only when they can act. |
| **D / F1 / Esc / F12** | Decoy / help / panic / panic. |

`M` and mouse navigation are ignored while the reveal is held. The panic key works
in every state. The navigator and shelf never decode an image; a folder change or
a source switch unloads the full texture and every mosaic before the new view is
drawn. The shelf list itself holds no image textures. A missing saved folder
stays listed and shows an inline error when opened; it is never auto-pruned.

## CLI

```text
peektea [options] [folder|image]

  --root PATH          bound navigation to PATH (default: the filesystem)
  --browse             start in the navigator even when images exist
  --recursive          include images from subfolders
  --shelf              start in the saved-folder shelf
  --shelf-file PATH    use a specific shelf index
  --no-shelf           disable the shelf for this session
  --mosaic N           mosaic long-edge size (default 16)
  --reveal-seconds N   reveal lease per hold, 0 disables (default 180)
  --fullscreen         start fullscreen
  --no-window-state    do not remember window size or position
  --x11                force X11/XWayland (position memory on Wayland)
  -h, --help           show help
  -V, --version        show the version
```

With no path, PeekTea starts in the current directory. A folder with images starts
in the viewer; a folder without images starts in the navigator. An image path
opens its parent folder with that image focused. `--shelf` starts in the saved
folder list; a positional folder remains the folder `FOLDER` returns to.
`--shelf-file` points at an alternate index (for example, one on an encrypted
volume), and `--no-shelf` disables the feature for the session. `--root` is a
navigation bound,
not a security sandbox: every target is canonicalized and checked, so a symlink
that resolves outside the root is refused inline. With `--recursive`, the scan
canonicalizes each directory before descending, skips one that leaves the root
or was already visited, and counts an unreadable subfolder instead of failing
the whole tree. The scan is synchronous, so on a very large tree start deeper or
bound it with `--root`.

The folder and its images are read only. PeekTea writes the window-geometry state
(`$XDG_STATE_HOME/veil/window`, disable with `--no-window-state`) and, when you
save folders, a versioned shelf index (`$XDG_STATE_HOME/veil/shelf`, disable with
`--no-shelf`). The index stores canonical folder paths only; display labels are derived. It
contains no image paths, image filenames, thumbnails, pixels, copies, or viewing
history, and it is written `0600`. It is not encrypted: use full-disk
encryption, or point `--shelf-file` at an encrypted volume, if that metadata
matters. Directory names are shown only in the navigator and shelf; image
filenames and the absolute path are never shown. The window title stays `PeekTea`
except while the decoy screen is active.

On Wayland the compositor owns window placement: PeekTea remembers the size, but it
cannot restore the position. Add `--x11` to run through XWayland when position
memory matters.

## What is in this repo

| Path | Purpose |
|---|---|
| `src/main.mt` | CLI, window flags, state path, local app shell entry |
| `src/version.mt` | The single app version used by the CLI, top bar, and help |
| `src/app_shell.mt` | Local fixed-timestep window loop, smoke harness, and input latch (formerly `std.app`) |
| `src/input_state.mt` | Local rich input snapshot for the app shell (formerly `std.input`) |
| `src/app.mt` | Input latch, reveal/decoy/folder transitions, lazy decode, panic, finish, window placement |
| `src/model.mt` | Selection, filmstrip position, viewer/navigator mode, settings, decoy/panic flags |
| `src/core/reveal.mt` | The double-press/hold/release/focus/lease/decoy/browse state machine |
| `src/core/mosaic.mt` | Mosaic target size, duotone tone mapping, aspect-fit geometry |
| `src/core/exif.mt` | JPEG EXIF orientation parser |
| `src/core/window_state.mt` | Window-geometry state parser |
| `src/core/scroll.mt` | Filmstrip/navigator visibility and selection clamping |
| `src/core/library.mt` | Folder listing: images, subdirectories, root bound, lossy UTF-8 scan, opt-in recursive scan, sort |
| `src/core/shelf.mt` | Saved-folder index: parser/renderer, percent codec, dedupe, display labels |
| `src/core/shelf_store.mt` | Lazy shelf read, size cap, missing-folder marking, atomic `0600` save, read-only errors |
| `src/media/image_source.mt` | The one decode path; applies EXIF orientation and owns no texture |
| `src/media/mosaics.mt` | Bounded LRU of tiny mosaic textures |
| `src/media/reveal_image.mt` | The transient full image and its lifetime |
| `src/ui/layout.mt` | Top bar, rail, pane, footer, navigator row geometry |
| `src/ui/list.mt` | Shared navigator/shelf row frame, name label, folder glyph, counts, scrollbar, hit testing |
| `src/ui/draw.mt` | Frame composition, 1.5 s reveal dissolve, focus lens, whole-image zoom, top/bottom bars, help, screenshots |
| `src/ui/browse.mt` | Navigator list, breadcrumb, empty state, inline errors |
| `src/ui/shelf.mt` | Saved-folder list, short parent labels, missing state, inline errors |
| `src/ui/font.mt` | Unicode font loading, measured names, and the Raygui font |
| `src/ui/theme.mt` | Shared palette and plain panel frame |
| `src/ui/decoy.mt` | The fake terminal screen and its animation |
| `src/ui/script.mt` | Hidden-window scripted input and screenshot driver |
| `tests/` | 11 files / 92 pure and in-language tests |
| `design/privacy-model.md` | Threat model, guarantees, non-goals, texture audit |
| `design/architecture.md` | Layers, data flow, why no shader cache, testing |
| `design/browsing.md` | The folder-navigator design and verified upstream notes |
| `design/shelf.md` | The saved-folder model, format, controls, privacy delta, and limits |
| `design/mt-dogfooding.md` | The upstream defects PeekTea found and their fixes |
| `MANUAL.md` | Newcomer-focused user manual with a five-minute tour and FAQ |
| `CHANGELOG.md` | Release notes and user-visible changes |
| `CONTRIBUTING.md` | Build/test instructions and the upstream-first contribution rule |
| `SECURITY.md` | Private vulnerability reporting and the documented limits |
| `LICENSE` | MIT license |
| `scripts/check-toolchain.sh` | Pin, modules, check, lint, format, tests, build smoke |
| `scripts/install-local.sh` | Release build + versioned `~/.local/bin/peektea` link |
| `scripts/package-release.sh` | Release tarball + checksum for a GitHub release |
| `scripts/make-demo-images.py` | Reproducible abstract demo folder |
| `scripts/ui-tour.sh` | Hidden-window screenshots, navigator, shelf, recursive, lease, panic, broken, soak |
| `.github/workflows/ci.yml` | Check/lint/format/test/build and hidden-window tour |
| `toolchain.env` | Pinned Milk Tea 0.34.6 |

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
./scripts/ui-tour.sh /tmp/opencode/peektea-ui-tour
PEEKTEA_DOCS=1 ./scripts/ui-tour.sh   # also refresh docs/*.png
```

The tour sets `MT_PEEKTEA_UI_SCRIPT` and `MT_PEEKTEA_SMOKE_FRAMES`; the app sets
`FLAG_WINDOW_HIDDEN` before the local `app_shell.run`, so no window is mapped and the OS
pointer is never read. It also points `XDG_STATE_HOME` at its own state
directory, so the shelf and window geometry never touch the user's files. It
covers:

1. veiled, resolved, re-veiled, next, and help screenshots, plus a dissolve case
   that captures the mosaic leaving and the block grid refining;
2. a single-press and slow-double case that must load no full texture;
3. a right-mouse-button double-press reveal;
4. a focus-lens wheel-up zoom, wheel-out parking and delayed mode switch, a
   whole-image wheel-down zoom to native 1:1 size with pointer-driven pan, and
   release reset;
5. the decoy screen and both return gestures (double right-click and double Space);
6. a lease expiry while Space is still held;
7. leaving the window while Space is held (the final unload in `finish`);
8. panic with a texture wipe;
9. a broken image that stays veiled;
10. a folder with no images opening in the navigator, opening/going up, Tab to the
    viewer, and revealing from there;
11. an empty folder, `--root` clamping, a symlink outside the root, a
    double-click open, held Up/Down repeat, the top-bar mode toggle, the
    navigator help and decoy, a file argument, and panic from the navigator;
12. a recursive filmstrip that skips a hidden image, an outside-root symlink,
    and a symlink loop, plus a recursive folder change that keeps the flag;
13. a mixed JPEG/BMP/TGA/GIF/PNG folder whose five visible mosaics must decode,
    and a JPEG with EXIF orientation 6 that must load as a portrait 800x1200;
14. shelf save/list/open/reveal/return, the top-bar SAVE button, X/U and
    top-bar UNSAVE/UNDO, a missing folder, a damaged index, `--no-shelf`, the
    top-bar button, a double-click open, the `--root` bound, the decoy, the
    shelf help, and the `--no-shelf` help page;
15. a 1,800-frame reveal/navigation soak.

Scripted and headless runs use the default 1280x800 window and never read or
write the window-state file, so the tour is deterministic.

A headless run prints one line and exits 0:

```text
peektea smoke: frames=1800 full_loads=... full_unloads=... failures=... mosaics_before_release=... full_before_release=... full_width=... full_height=... images=... lens=... dissolve=... browse_row=... shelf_folders=... shelf_writes=... shelf_error=... image_zoom=...
```

The tour fails if `full_loads != full_unloads` or a full texture survives a
panic. The recursive cases also pin the final `images=` count, the zoom case
pins `lens=1` and `image_zoom=100`, the whole-image zoom case pins
`image_zoom=125`, the dissolve case pins `dissolve=1` so a shader compile
failure cannot pass silently, and the held navigator case pins `browse_row=4`. The
mixed-format case pins five live mosaics, and the EXIF case pins
`full_width=800 full_height=1200`. The single-press and slow-double cases require
zero full-texture loads, pinning the accidental-reveal guard. The shelf cases pin
`shelf_folders`, `shelf_writes`, and `shelf_error`; every read-only shelf action
must show zero writes, the damaged index must keep its exact bytes, and
`--no-shelf` must not create the file.

## Dogfooding Milk Tea

PeekTea is a first-party Milk Tea project. The language and `std/` are ours to
change when the app exposes a real gap. The fixes land in `mt-lang` with tests,
then `toolchain.env` moves.

Eight upstream defects found here are fixed in **0.29.5**, **0.29.6**,
**0.29.7**, **0.29.8**, and **0.30.2**:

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
4. **The vendored raylib archive disabled JPEG, TGA, PSD, HDR, KTX, ASTC, PKM,
   and PVR** even though `std.raylib.load_image` exposes them. Every JPEG
   decoded as a 0x0 image and showed `NO PREVIEW`. The vendored build now
   defines the matching `SUPPORT_FILEFORMAT_*` flags; an embedded JPEG is part
   of the compiler test suite.
5. **`fs.list_entries` failed the whole directory on one non-UTF-8 filename.**
   A single `0xFF` byte made a folder unreadable. `list_entries_lossy` now
   skips such names and counts them in `Entries.skipped_non_utf8`; the strict
   listing keeps its contract. The regression creates a raw `0xFF` name through
   the C stdio binding.
6. **`ref[array]` direct indexing** passed `mtc check` with only a strict-types
   warning, then emitted `memcpy(values[0], ...)` and failed in C. It is now a
   hard `ref cannot be indexed directly; use read(ref)[index]` error; the valid
   `read(values)[index]` spelling is pinned by a test.
7. **Builtin methods on a `ref[T]` receiver** matched only the concrete type.
   `str_buffer` methods, `atomic`, `array.as_span`, `simd.with`, and struct
   `.with` passed `mtc check` and emitted undeclared `*_ref_*` calls in C. The
   dispatch predicates now unwrap `ref`/`own` and each lowering dereferences
   the receiver; regressions cover all five families.

8. **An unresolved module qualifier in a type annotation** passed `mtc check`
   and lowered to `error`. `Option[string.String]` without
   `import std.string as string` emitted `Option_error`, and only `cc`
   rejected it. `resolve_named` now reports
   `unknown module <alias> in type <name>`; nested `Parent.Nested` types and
   reflection meta-variables (`field.type` inside an `inline for
   field in fields_of(T)`) stay exempt.

**0.29.9** is the compiler repository's format/lint hygiene release
(917-file formatter baseline, checked-in `.mt-lint.yml`, safe fixes, and the
`format_lint` gate). **0.30.0** added agent-facing docs/search and machine
CLI surfaces, **0.30.1** made tuple identity and the strict-C self-build
honest, **0.30.2** closed the unresolved-annotation gap, **0.30.3** tightened
the reflection and const-span diagnostics, and **0.31.0** introduced
`const_span[T]` as the canonical read-only view. **0.33.0** removed `std.app`
and reduced `std.input`; PeekTea now carries its local app shell and rich input
snapshot (`src/app_shell.mt`, `src/input_state.mt`). **0.34.4-0.34.6** are
tea-suite fixes (streaming SHA-256 and sequential file reads, bundled-GLFW
raylib builds, named-constant `match` lowering, mutable `str_buffer` foreign
arguments, literal-brace f-strings). PeekTea's checks and UI tour pass on the
pinned 0.34.6.

The const-storage rule is deliberate: a `const` array cannot form a mutable
span. `const_span[T]` is the read-only answer: a `const` array's `as_span()`
and range slices yield it, a writable `span[T]` widens to it, and the reverse
conversion plus editable methods are rejected. PeekTea's EXIF reader takes
`const_span[ubyte]`. Its const lookup tables iterate with `for`, and the decoy
renderer's content tables stay in module `var` because `draw_lines` takes a
mutable `span[str]`. The app-side choice is recorded in
[`design/mt-dogfooding.md`](design/mt-dogfooding.md).

One Raygui lifecycle quirk is documented, not patched upstream: style setup must
happen after `InitWindow`. Raygui also treats an empty string as a real
`GuiPanel` header, so PeekTea draws its plain panel frames itself instead of
passing `""`. The navigator loads a 20-pixel Inter/DejaVu atlas
and registers it with Raygui, so the status bar uses a real TTF instead of the
10-pixel ASCII bitmap. See [`design/mt-dogfooding.md`](design/mt-dogfooding.md)
for repros and regressions.

## Contributing

Contributions are welcome. Start with [`CONTRIBUTING.md`](CONTRIBUTING.md) and
run `./scripts/check-toolchain.sh` before sending a change. The privacy contract
in [`design/privacy-model.md`](design/privacy-model.md) is not negotiable in a
pull request; changes to the reveal lifecycle need a design discussion first.
Security reports follow [`SECURITY.md`](SECURITY.md).

## Status and roadmap

- [x] Privacy model and architecture
- [x] Core reveal state machine + tests
- [x] Folder scan, extension filter, deterministic order + tests
- [x] Mosaic cache and transient full texture
- [x] Raylib/Raygui UI, double-press-and-hold reveal, lease, help, panic
- [x] Hidden-window UI tour, screenshots, leak soak
- [x] Eight upstream fixes (0.29.5-0.30.2), diagnostic precision (0.30.3), read-only views (0.31.0)
- [x] Folder navigator: free navigation, `--root`, Tab folder list, Unicode names
- [x] Optional recursive folder mode behind `--recursive`
- [x] Navigator chrome pass: long breadcrumbs, skip/error lines, centered empty
      state, drawn row icons, plain panel frames, held-key repeat, top-bar mode
      toggle, and a 640x480 help layout
- [x] 1.5 s reveal dissolve: per-tile mosaic breakup plus a block grid that
      resolves to sharp; hiding stays immediate
- [x] Saved-folder shelf: `V`/`B`/`Enter`/`X`/`U`, atomic `0600` index,
      missing/read-only states, `--shelf`/`--shelf-file`/`--no-shelf`, tour
- [x] 1.0.0 public release: EXIF orientation, mixed-format tour, shelf size cap,
      minimum window, CI, newcomer manual, MIT license
- [x] 1.1.0 release: PeekTea rename, local app shell on Milk Tea 0.34.6,
      wheel-up lens and wheel-down whole-image zoom with pointer pan
- [x] 1.1.1 release: eased zoom steps and direction-switch resets
- [x] 1.1.2 release: smooth zoom-out and parked mode-switch guard
- [ ] Manual usability pass on a real photo library and shelf of folders
- [ ] Optional per-image "safe" marker that never reveals (e.g. skip on hold)
- [ ] A real Raygui font if non-ASCII labels beyond the navigator are needed

## License

PeekTea is released under the [MIT License](LICENSE).
