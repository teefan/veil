# PeekTea privacy model

PeekTea is a *shoulder-surfing* control, not an encryption tool. This document
states the guarantee, the threat model, and the places where the guarantee stops.

## The one-sentence guarantee

> While browsing, PeekTea's long-lived state contains only tiny mosaic textures (or
> no image pixels at all in the navigator). A full-resolution image is decoded
> into a texture only while the reveal input (Space or the right mouse button) is
> double-pressed and the second press is held, and that texture is unloaded on
> release, focus loss, lease expiry, folder
> change, or panic. The magnifier lens and whole-image zoom sample that one
> texture and create no derived copy. The reveal resolves from the mosaic over
> 1.5 seconds; the veil is immediate.

The guarantee is architectural, not a setting. There is no "show all" mode and
no thumbnail cache on disk. The only on-disk values are the four-integer window
geometry and, if the user saves folders, a shelf index of folder paths
(with display labels derived at runtime). Neither contains image data, image
filenames, or pixels.

## What PeekTea protects against

1. **Someone glancing at the screen.** Every image is a low-resolution duotone
   mosaic in the filmstrip and the main pane; the navigator lists image rows as
   `index extension` and draws no image pixels. Faces, text, and small details are
   not readable.
2. **A screen share or recording started while browsing.** The share sees the
   mosaic. A reveal is visible only if it happens during the share, and a
   conscious user can avoid holding the reveal input. A focus loss or panic
   re-veils.
3. **A laptop left open on a desk.** The app starts veiled and returns to veiled
   after every reveal.
4. **A momentary key press.** A single Space or right click never loads the full
   image; the gesture needs two presses within 0.4 s, and only the held second
   press reveals. Navigation is ignored while revealed, so a held
   Space or the right mouse button cannot accidentally walk through the folder.
5. **A sudden observer while the viewer is open.** A left-click on the photo pane
   (or `D` in either mode) replaces the screen with fake terminal text and drops
   every image texture. A
   double right-click or double Space returns. It is a screen cover, not
   encryption.

## What PeekTea does not protect against

- **A screenshot or camera pointed at a revealed image.** No user-space app can
  prevent the OS compositor or a phone camera from capturing a visible frame.
- **A screenshot taken before the decoy.** The decoy covers the live window after
  the click; it does not erase earlier frames, OS captures, or the folder in argv.
- **An attacker with root, debugger, or GPU memory access.** A revealed texture
  is plain GPU memory. PeekTea is not a trusted-display system.
- **Disk forensics.** PeekTea reads the original files and writes only the
  four-integer window geometry; it does not encrypt, delete, or sanitize the
  folder. Use disk encryption.
- **A malicious image decoder.** Raylib's image loaders are C code. A malformed
  image could crash or exploit the process; the same risk exists in any viewer.
- **A keylogger.** Space, the right mouse button, and Esc are normal input events.
- **The command line itself.** The folder path is visible in the process argv
  and in shell history. PeekTea does not rewrite either. Pass the folder with a
  shell alias or a wrapper if that matters.
- **Swap, core dumps, and GPU memory.** A crash dump or suspended-to-disk page
  can retain decoded pixels. Disable core dumps and use disk encryption for a
  hostile environment.

The UI says this in the help overlay: *"Mosaic is a glance deterrent, not
encryption."*

## The reveal lifecycle

```
veiled ── reveal down ──▶ load full texture ──▶ revealed
   ▲                                                 │
   │                                                 ├─ reveal up ──────────┐
   │                                                 ├─ focus lost ─────────┤
   │                                                 └─ lease expired ──────┤
   └──────────────── unload + lock until release ◀──────────────────────────┘
```

Rules:

- **Double-press, then hold. Never toggle.** A toggle leaves the image revealed
  after the user walks away. A single press is too easy to trigger by accident,
  so the first press only arms the gesture: the second press within 0.4 s starts
  the reveal, and only while it stays down. Space and the right mouse button are
  equivalent gestures; releasing either one releases the boolean the state
  machine sees. A completed pair is consumed, so the next reveal needs two fresh
  presses.
- **The reveal is a dissolve; the veil is instant.** The held image resolves from
  the exact veiled mosaic over 1.5 seconds: the mosaic's tiles fade in a stable
  pseudo-random order while the full texture behind them refines from the mosaic
  grid to screen-sharp. The animation only runs while the full texture is already
  resident for a deliberate hold; it never delays an unload. Releasing, losing
  focus, or lease expiry veils the image in the same fixed step.
- **Only the focused image reveals.** The filmstrip stays mosaicked. Revealing
  the whole folder would defeat the browsing model.
- **Navigation is disabled while revealed.** Otherwise a held reveal input plus
  an arrow key reveals a second image without a fresh, deliberate press.
- **Focus loss re-veils and locks.** The next double press must be deliberate,
  not the tail of a key or button that was held while alt-tabbing. Minimizing
  the window is treated as focus loss.
- **The lease caps a single reveal** (default 3 minutes). If the user is
  interrupted while holding the reveal input, the image re-veils on its own and
  requires a release and a fresh double press. The status line counts whole
  seconds as `M:SS`, so it changes once per second rather than every frame.
  `--reveal-seconds 0` disables the cap for a trusted viewing session; the
  default remains capped.
- **A decode failure never shows stale pixels.** The old texture is unloaded
  before the new decode starts. If the decode fails, the pane stays veiled and
  says `NO PREVIEW`.
- **Panic is unconditional.** Esc or F12 hides the window, drops every texture,
  and exits. There is no confirmation dialog; a confirmation is a delay.

## Zoom while revealed

Once the 1.5-second dissolve finishes, holding the reveal shows the whole photo
sharp. Scrolling the wheel up activates one fragment shader: the pointer becomes
the centre of a circular magnifier, the lens magnifies from just above 1x up to
3x (a wheel notch is 0.25x) with a subtle barrel warp, and the photo outside the
lens stays sharp. An embossed metallic rim (dark outer edge, light face, top-left
highlight and bottom-right shadow) marks the lens boundary; it is cosmetic and
adds no data. The lens samples the one full texture and creates no derived blur
copy, so there is no extra image data to unload. A shader failure falls back to
the sharp full image; the privacy guarantee is unchanged.

Scrolling the wheel down switches to whole-image zoom with no shader: the whole
revealed photo scales uniformly from the fitted size up to its native 1:1 pixel
size and no further. If the fitted image is already at or above its native size,
the limit is 1.0 and wheel down does not enlarge it. The zoomed image is clipped
to the pane and the pointer position pans it inside its bounds, keeping the
source point under the cursor consistent with the fitted view. A symmetric
central wheel deadzone separates wheel-up lens zoom from wheel-down whole-image
zoom so touchpad noise cannot flip the modes. Reversing the wheel eases the
active zoom smoothly back down to 1x; once displayed there, a ~0.25-second park
prevents momentum from switching modes, and the next deliberate opposite step
starts the other mode from 1x. Wheel steps ease the displayed scale toward its
target over about 0.15 seconds; that interpolates only the draw scale of the
one full texture and creates no extra copy. This also samples only the one full
texture and creates no derived image, shader, or copy. The two zoom modes are
mutually exclusive, and releasing the reveal, focus loss, lease expiry, the
decoy, or a folder/source switch resets both immediately. The wheel never
navigates while the reveal is held. Where the lens
magnifies past the source's native pixel density it uses Lanczos3 interpolation
by default (bicubic is a compile-time alternative), not a generative upscaler:
it invents no detail.

## What is deliberately absent

- No thumbnail cache. A thumbnail is a full-pixel cache on disk, often synced
  and indexed by other software. PeekTea derives a tiny mosaic in RAM every session.
- **No automatic recent list or viewing history.** The folder comes from argv.
  The shelf is the one explicit, user-curated exception: a list of folder paths
  (with derived short display labels), written only when the user presses `V`. It is never
  populated by viewing, and it stores no image paths, filenames, or pixels.
- **Window geometry and the shelf index are the only persisted values.** PeekTea
  writes `$XDG_STATE_HOME/veil/window` (or `$HOME/.local/state/veil/window`) with
  four integers: width, height, x, y. When the user saves folders it also writes
  `$XDG_STATE_HOME/veil/shelf` (or `$HOME/.local/state/veil/shelf`) with a
  versioned list of canonical folder paths. `--no-window-state` and `--no-shelf`
  disable each file. There is no other config file. On Wayland only the window
  size is meaningful; the compositor owns the position, and `--x11` can force
  XWayland when position memory matters.
- **No image filename or absolute path** in the window title, filmstrip, status
  line, or image rows. The UI shows an index and, while revealed, the extension.
  The navigator and shelf necessarily show directory names and a short
  breadcrumb/parent label; filenames can be as sensitive as pixels, folder names
  are metadata that a shoulder-surfer or screen share can read.
- No network code and no telemetry.
- No drag-and-drop import; the folder is an explicit command-line argument.
- **No recursive scan by default.** `--recursive` is an explicit opt-in that
  reads names and metadata from the subtree to build one filmstrip. It decodes
  no pixels, canonicalizes each directory before descending, stops at `--root`,
  skips a target it has already visited (a symlink cycle), and skips an
  unreadable subdirectory after counting it. The navigator still lists only
  immediate subdirectories, so a folder change narrows the filmstrip again.

## The navigator

The navigator is the one place PeekTea shows names. It exists because a folder with
no images used to be an error, and because walking a folder tree should not
require retyping a path. Its rules:

- **Folder names, not image filenames.** Rows are `..`, subdirectories, then
  images as `index extension`. The breadcrumb shows the root label and at most
  the parent/current directory names, never the absolute path.
- **No pixels while browsing.** Listing reads names and metadata only. The
  navigator draws text and the folder/image badges; it does not decode, resize,
  tone-map, or upload any image.
- **A folder change is a texture wipe.** The app unloads the full texture, scans
  the target, drops every mosaic on success, and adopts the new listing. If the
  target cannot be opened, the old folder stays and the header shows an inline
  error.
- **Tab requires a fresh double press.** Returning from the navigator locks the
  reveal with `RevealLock.browse`; a Space or right button held through the
  switch cannot reveal the first frame.
- **`--root` is a navigation bound.** The folder and root are canonicalized
  before `path.is_within_root`, so a symlink that resolves outside the root is
  refused. It is not a security sandbox; the process still has the user's file
  access and the start path is in argv.
- **Recursive images are still index-only.** With `--recursive`, the filmstrip
  and image count cover every supported image under the current folder, but
  rows stay `index extension`, no filename or relative path is drawn, and a
  folder change still unloads the full texture and drops every mosaic.
- **The decoy remains available.** `D` enters the decoy from the navigator or
  viewer; returning restores the mode and drops every image texture.

The new exposure is directory names (and the breadcrumb). A screen share or
shoulder-surfer can read them. `--root` limits the tree; image filenames and the
absolute path stay hidden. `--recursive` does not widen the visible names: it
adds images to the filmstrip and to the counts, not folder rows.

## The shelf

The shelf is a user-curated list of **folders**, not photos. It exists so a
favorite folder is reachable without retyping a path, without creating a list of
exactly which images matter. Its rules:

- **Folder paths only.** The index stores canonical folder paths;
  display labels are derived. It stores no image paths, image filenames,
  thumbnails, pixels, copies, or viewing history.
- **Explicit writes only.** `V` saves the current/selected folder; `X` removes
  it; `U` restores the last removal for the session. Browsing the shelf, opening
  a saved folder, the decoy, and panic write nothing.
- **A source switch is a texture wipe.** Entering or leaving the shelf unloads
  the full texture, drops every mosaic, resets both zooms, and locks the reveal
  with `RevealLock.shelf` until the input is released. The shelf list itself
  contains no image pixels.
- **Opening is a normal folder open.** A bookmark is scanned with the session
  `--root`/`--recursive`; a missing, unreadable, or outside-root folder stays in
  the shelf with an inline error. A saved folder is a live folder, not a
  snapshot.
- **The names are metadata.** The shelf shows each folder's final path component
  and a short parent label, never the absolute path or an image filename. The
  decoy covers it; panic exits; neither erases the index.
- **The index is not encrypted.** It is written `0600`, but it is readable by
  the same user (and root). Use full-disk encryption, or point `--shelf-file` at
  an encrypted volume, when at-rest folder metadata matters.
- **`--no-shelf` disables the feature.** No read, no write, no top-bar button.

The shelf is the deliberate exception to "no bookmarks," not an automatic
history. It does not copy, move, encrypt, or delete photos.

## The decoy screen

A left-click on the photo pane in the viewer, or `D` in either mode, hides the
viewer behind a procedurally drawn fake terminal screen. It runs no commands and touches no network: every line is
embedded text in the binary. Entering it unloads the full texture and every mosaic
texture; the library still holds paths, but no pixels. Returning requires a double
right-click or a double Space, locks the reveal until the gesture's final press is
released, and restores the `PeekTea` title. Esc/F12 remains the real panic exit. The
fake terminal title is the only time the window title is not `PeekTea`; it never
shows the folder or a filename.

## Mosaic strength

The default mosaic is **16 pixels on the long edge**, drawn with nearest-neighbour
filtering. It is also **tone-mapped**: each tiny pixel is reduced to luminance,
quantized to five levels, and mapped onto a fixed dark-teal-to-cream ramp. That
removes colour, skin tone, and smooth gradients, which a plain downscale keeps.
Composition (a portrait, a landscape, a dark room) still reads, but it looks like
abstract tile work rather than a tiny photograph. Transparency is discarded, so a
cut-out cannot leak a silhouette through the alpha channel.

`M` cycles **8 / 16 / 24 / 32 / 48**. Lower is more private; higher is easier to
recognize. The setting is session-only and is not written anywhere.

Downscaling alone is weaker than it looks: a face often survives at 16 pixels
because low-frequency structure - where the eyes, mouth, and hair are - is exactly
what recognition uses. The tone mapping removes the colour and shading cues, but
it is still only a reduction. A mosaic is **not redaction**. It reduces
information; it does not remove all of it. If an image is too sensitive to show as
a 16-pixel duotone mosaic, do not open that folder in PeekTea.

## Texture lifetime audit

| State | Mosaic textures | Full-resolution textures |
|---|---|---|
| Browsing (viewer) | up to 48 tiny textures (LRU) | 0 |
| Navigator, same folder | up to 48 tiny textures (kept for Tab) | 0 |
| Navigator, new folder | 0 until the viewer is shown | 0 |
| Shelf list | 0 | 0 |
| Folder -> shelf switch | 0 (dropped) | 0 (dropped) |
| Shelf -> folder switch | 0 | 0 until the viewer reloads |
| Shelf -> open bookmark | 0 | loaded by the normal viewer |
| Reveal held | same | 1 (the focused image) |
| Reveal released | same | 0, unloaded before the frame is drawn |
| Focus lost | same | 0, unloaded in the same fixed step |
| Lease expired | same | 0, unloaded and locked |
| Decoy screen | 0 (dropped) | 0 |
| Panic | 0 (dropped) | 0 |
| Exit | 0 | 0 |

The hidden-window smoke prints `full_loads`, `full_unloads`,
`mosaics_before_release`, `full_before_release`, `full_width`, `full_height`,
`lens`, `dissolve`, `browse_row`, `shelf_folders`, `shelf_writes`, `shelf_error`,
and `image_zoom`; the UI tour fails if the full loads and unloads do not balance,
a full texture survives a panic, a read-only shelf action writes, a mixed-format
folder does not decode every visible mosaic, the EXIF case does not load as
800x1200, or the zoom/dissolve cases could not compile their shaders. It also
pins the whole-image zoom at its native 1:1 limit and resets both zooms on
release.
