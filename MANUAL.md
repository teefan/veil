# PeekTea user manual

PeekTea is a folder image viewer for a screen someone else might see. Every photo is
shown as a small, colourless mosaic until you deliberately ask to see it. A single
key press or click never reveals a photo; you have to double-press and hold.

This manual is for using PeekTea. For building it, see [`README.md`](README.md) and
[`CONTRIBUTING.md`](CONTRIBUTING.md).

## The idea in one paragraph

You point PeekTea at a folder. It lists the folder's images as 16-pixel duotone
mosaics: enough to recognize a composition, not enough to read a face, text, or a
detail. When you want to see the focused photo, tap Space (or right-click) twice
quickly and keep the second press down. The mosaic resolves into the sharp photo
over 1.5 seconds. Let go and it is a mosaic again immediately. The filmstrip, the
navigator, and the shelf never become sharp; only the one focused image does, and
only while you hold it.

![PeekTea showing a folder as mosaics](docs/veiled.png)

## Install and start

PeekTea currently targets Linux and is built with Milk Tea 0.34.6. The full build
steps are in [`README.md`](README.md#quick-start). Once `peektea` is installed:

```bash
peektea ~/Pictures/some-folder
```

You can also run it with no path to open the current directory:

```bash
cd ~/Pictures
peektea
```

Or point it at one image; PeekTea opens that image's folder with the image focused:

```bash
peektea ~/Pictures/some-folder/photo.jpg
```

A folder with at least one supported image opens in the **viewer**. A folder with
no images opens in the **folder navigator**, not an error screen. An empty folder
is a normal place to start.

Supported image files are PNG, JPG/JPEG, BMP, TGA, GIF, QOI, HDR, PSD, DDS, KTX,
ASTC, PKM, and PVR. Other files and hidden entries are skipped. A file that
cannot be decoded shows `NO PREVIEW` and stays veiled.

## The five-minute tour

### 1. Open a folder and look around

![PeekTea showing a folder as mosaics](docs/veiled.png)

The left column is the **filmstrip**: one mosaic per image, in sorted order. The
large area on the right is the **focused image**, also a mosaic. The top bar has
the main actions; the bottom bar shows the current position and the next useful
keys.

You will not see image filenames. The filmstrip labels are `#1`, `#2`, and so on,
and the status line shows `1/7` for the first of seven images. This is deliberate:
a filename can reveal as much as a thumbnail.

### 2. Reveal the focused image

![The focused image resolved while the reveal is held](docs/revealed.png)

With the viewer focused:

1. Tap **Space** once and release. Nothing happens. That is the accidental-reveal
   guard.
2. Within about 0.4 seconds, press **Space** again and **keep holding**.
3. The mosaic resolves into the sharp photo over 1.5 seconds.
4. Release **Space** to veil it instantly.

The **right mouse button** is the same gesture: click once, then press and hold
the second click. A single press or a slow double press never loads a photo.

The filmstrip stays mosaicked while the focused image is revealed. Only one image
is ever sharp, and only while you hold the gesture.

### 3. Move through the folder

| Input | Action |
|---|---|
| **Left / Right** or **Up / Down** | Previous / next image; hold to repeat |
| **Home / End** | First / last image |
| **Page Up / Page Down** | Jump ten images |
| **Mouse wheel** | Previous / next image. While revealed: zoom (see 4). |
| **Click a filmstrip item** | Focus that image |

Navigation is ignored while an image is revealed. That is deliberate: a held
reveal plus an arrow key must not walk through the folder showing one photo after
another. Release the gesture first.

### 4. Zoom while revealed

Once the reveal has finished, scroll the wheel up while still holding. The pointer
becomes a circular magnifier, from 1x to 3x. At 1x the whole photo is sharp;
outside the lens the photo stays sharp.

Scroll down instead to zoom the whole photo without the magnifier. It grows from
the fitted view up to its original 1:1 pixel size and stops there; a photo
already displayed at or larger than its original size does not zoom further.
Move the pointer to pan the zoomed image: the area under the cursor stays
anchored to the same part of the photo as in the fitted view. Zoom steps ease
into place over about 0.15 seconds, and reversing the wheel eases the active
zoom smoothly back to 1x instead of snapping. A small deadzone at the middle of
the wheel keeps tiny scroll jitter from flipping between the two zoom modes.
After the zoom parks at the fitted view for a moment (~0.25 seconds), the next
scroll in the other direction switches to the other zoom mode from 1x.
Releasing the reveal resets both immediately. Both zooms sample the same
full-resolution texture and create no second image.

![Whole-image zoom without the magnifier](docs/whole-zoom.png)

### 5. Find another folder

Press **Tab** (or click **EXPLORE** in the top bar) to open the folder navigator.

![The folder navigator](docs/browse.png)

The navigator is a full-window list. It shows `..`, subdirectories, and image rows
as `#index extension`. Folder names are visible, image filenames are not. Nothing
in the navigator is decoded, resized, or uploaded as an image. The breadcrumb
starts with `SYSTEM` for the whole filesystem, or `ROOT` when `--root PATH` bounds
navigation to a subtree.

| Input | Action |
|---|---|
| **Up / Down** | Move one row; hold to repeat |
| **Page Up / Page Down** | Move ten rows |
| **Home / End** | First / last row |
| **Enter / Right** or double-click | Open the selected folder or image |
| **Backspace / Left** | Go up one folder |
| **Tab** or **VIEWER** | Return to the viewer when the folder has images |
| **Click** | Select a row |

`--root PATH` bounds the navigator to a subtree. A symlink that resolves outside
the root is refused with an inline `OUTSIDE ROOT` message. `--recursive` adds
images from subfolders to the filmstrip while the navigator still walks one folder
at a time.

### 6. Save a folder to the shelf

The **shelf** is a short list of folders you use often. It is a bookmark list, not
a photo list, and it never records which images you opened.

- Press **V** (or click **SAVE**) in the viewer to save the current folder.
- Press **V** in the navigator to save the selected directory row.
- Press **B** (or click **SHELF**) to open the shelf.
- Press **Enter** or double-click to open a saved folder.
- Press **X** to remove the selected folder, and **U** to undo that removal for
  the rest of the session.
- Press **B** or **FOLDER** to return to the last folder.

![The saved-folder shelf](docs/shelf.png)

A saved folder is live, not a snapshot: opening it shows the folder's current
contents. A missing folder stays in the shelf and shows an inline error instead of
being silently removed.

### 7. Hide the screen in a hurry

- Click the **photo pane** (not the filmstrip) or press **D** to cover the screen
  with a fake terminal display. Every image texture is dropped.
- Double right-click or double Space returns to the viewer.
- Press **Esc** or **F12** to **panic quit**: hide the window, drop every texture,
  and exit immediately.

![The decoy terminal screen](docs/decoy.png)

The decoy is a screen cover, not encryption. It cannot erase a screenshot taken
before you triggered it, and it does not change the folder path in the process
command line. It does drop all image textures from the process.

### 8. Get help in the app

Press **F1** in any mode. The help page is mode-aware and includes the full
contract: the double press, the zoom controls, panic, mosaic strength, the
navigator keys, and the honest limit of a mosaic.

![The in-app help page](docs/help.png)

## Everyday recipes

### Open a private folder without leaving a trail in PeekTea

PeekTea writes no recent-folder list, image thumbnails, or viewing history. The
folder comes from the command line. If the folder path itself is sensitive, use a
shell alias or wrapper; PeekTea cannot hide the path from your shell history or the
process argv.

### Show one photo on a shared screen

Open the folder, focus the image, then double-press and hold. Release as soon as
the other person has seen it. If you need to keep it up longer, the reveal lease
(default 3 minutes) counts down in the status line and re-veils on its own.

### Leave the desk with PeekTea open

The viewer is veiled by default, and the shelf and navigator contain no image
pixels. Press **Esc** or **F12** if you want to close it entirely.

### Show a coworker the folder tree, not the photos

Press **Tab** in the viewer. The navigator lists directory names and `#index
extension` rows, and decodes nothing. Use `--root PATH` to keep the visible tree
inside a project or home directory.

### Check what a mosaic can still reveal

Press **M** to cycle the mosaic strength: 8 / 16 / 24 / 32 / 48 pixels on the long
edge. Lower is more private; higher is easier to recognize. The setting is
session-only.

## Privacy: what PeekTea does and does not protect

PeekTea's one guarantee:

> While browsing, the process holds only tiny mosaic textures. A full-resolution
> image exists only during a deliberate, held reveal, and it is unloaded on
> release, focus loss or minimizing, lease expiry, folder change, source
> switch, or panic.

That protects against a glance, a shoulder-surfer, and a screen share started
while browsing. It does **not** protect against:

- A screenshot or camera pointed at a revealed image.
- A screenshot taken before the decoy.
- Root, a debugger, GPU memory inspection, swap, or core dumps.
- Disk forensics: PeekTea reads the original files and does not encrypt them.
- A malicious image decoder.
- The command line and shell history.
- A keylogger.

A mosaic is a glance deterrent, not redaction. If a photo is too sensitive to show
as a 16-pixel duotone mosaic, do not open that folder in PeekTea. The full threat
model is in [`design/privacy-model.md`](design/privacy-model.md).

### What PeekTea writes

PeekTea never modifies photos. It can write two small values:

- `$XDG_STATE_HOME/veil/window` (or `$HOME/.local/state/veil/window`): four
  integers for the window size and position.
- `$XDG_STATE_HOME/veil/shelf` (or `$HOME/.local/state/veil/shelf`): the explicit
  saved-folder list, written only when you save, unsave, or undo.

The shelf file is written with `0600` permissions where the filesystem allows,
stores canonical folder paths only, and is not encrypted. Use full-disk encryption, or point `--shelf-file` at an encrypted
volume, when at-rest folder metadata matters. `--no-window-state` and `--no-shelf`
disable the two files independently. There is no network code and no telemetry.

## Troubleshooting and questions

### A single Space or right-click does nothing

That is the design. The first press only records the gesture. The second press
within 0.4 seconds starts the reveal, and only while it stays down. A completed
double press is consumed, so the next reveal needs two fresh presses.

### The photo is still blurry after I press Space

You likely pressed once, pressed too slowly, or released the second press. Press
Space twice quickly and keep the second press down. The mosaic resolves over 1.5
seconds; releasing at any point veils it immediately.

### Why are all my photos blurry and colourless?

PeekTea shows mosaics by default. That is the privacy model, not a broken image or a
missing thumbnail. Double-press and hold to reveal one focused image.

### Why can't I see filenames?

Image filenames are hidden because a filename can reveal as much as a thumbnail.
The filmstrip uses `#1`, `#2`, and the navigator uses `#index extension`. Folder
names are shown in the navigator and shelf because navigation would be impossible
otherwise.

### A folder shows `NO PREVIEW`

The file has a supported extension but the decoder rejected it. The pane stays
veiled for that image. Move to another image with the arrow keys; the broken file
is not retried every frame.

### A folder says `EMPTY FOLDER`

The folder has no supported images and no subfolders. Press **Backspace** to go
up, or open a different folder from the navigator. An empty folder is not an
error.

### A folder with photos opened in the navigator

The files are probably not one of the supported extensions, or they are hidden
entries. PeekTea opens the viewer only when the folder has at least one supported,
non-hidden image. Check the extension list above, and use **Backspace** or the
navigator to pick another folder.

### A phone photo appears sideways

PeekTea applies the JPEG EXIF orientation before it builds the mosaic or uploads the
full texture. If a file has no orientation tag, or a broken one, PeekTea uses the
neutral orientation (1). Re-export the photo from an editor that writes the EXIF
orientation tag if it still looks wrong.

### The image count is lower than the number of files

PeekTea counts only supported, non-hidden image files. Other files, hidden entries,
and unreadable subfolders are skipped; the navigator header shows the skip counts
when they matter. With `--recursive`, the count also includes supported images in
subfolders.

### I clicked the photo and got a fake terminal

That is the decoy screen. Click the photo pane again only if you mean to; to
return, double right-click or double-press Space. **Esc** or **F12** is the real
panic quit.

### `peektea` is not found after installing

`install-local.sh` links the binary into `~/.local/bin`. Add that directory to
`PATH`, or run the versioned binary directly:

```bash
~/.local/opt/peektea/<version>/peektea ~/Pictures
```

### The window opens on the wrong monitor or position

Wayland compositors own window placement. PeekTea remembers the size but cannot set
the position there. Run `peektea --x11` to go through XWayland when position memory
matters.

### The shelf says `MISSING` or `SHELF FILE DAMAGED`

A missing folder is kept in the shelf and is never auto-pruned; remove it with
**X** when you no longer want it. A damaged, newer, or oversized shelf file
(over 4 MiB) opens read-only and is never overwritten. Fix or move the file, or
use `--shelf-file PATH` to point at another index.

### Vietnamese or other non-ASCII folder names render badly

PeekTea loads Inter or DejaVu for the navigator and status bar. If no usable font is
found, non-ASCII characters fall back to `?`. Set `PEEKTEA_FONT=/path/to/font.ttf` (the historical `VEIL_FONT` still works) to
override the font. The path itself is unchanged.

### A folder with a non-UTF-8 name is refused

Linux allows raw non-UTF-8 bytes in a path, but PeekTea's text UI requires UTF-8.
Rename the folder before opening it.

### Does PeekTea work on macOS or Windows?

The app is built and tested on Linux with Raylib. The core model is portable, but
window placement, the state directory, and the UI tour currently target Linux.

## Command-line options

Run `peektea --help` for the full list. The most useful options:

```text
--root PATH          bound navigation to PATH
--browse             start in the navigator even when images exist
--recursive          include images from subfolders
--shelf              start in the saved-folder shelf
--shelf-file PATH    use a specific shelf index
--no-shelf           disable the shelf for this session
--mosaic N           mosaic long-edge size (default 16)
--reveal-seconds N   reveal lease per hold, 0 disables (default 180)
--fullscreen         start fullscreen
--no-window-state    do not remember window size or position
--x11                force X11/XWayland
```

## Getting help and contributing

Open an issue for a reproducible bug or a documentation gap. For a security or
privacy-boundary report, follow [`SECURITY.md`](SECURITY.md) instead of opening a
public issue. Contributions follow [`CONTRIBUTING.md`](CONTRIBUTING.md).

PeekTea is released under the [MIT License](LICENSE).
