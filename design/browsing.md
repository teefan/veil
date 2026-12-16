# PeekTea browsing design

**Status:** implemented in PeekTea 0.2.0; recursive mode added in 0.3.0; shelf
added in 0.6.2 · **Current:** 1.1.1 · **Date:** 2026-12-16 · **Verified on:**
Milk Tea 0.34.6

> The saved-folder **shelf** is a separate source with its own design in
> [`shelf.md`](shelf.md). It reuses the folder viewer but not this navigator's
> image list.

Before 0.2.0, `peektea <folder>` exited 3 before creating a window when the folder
had no supported images. This design removed that startup dead end and added a
keyboard-first navigator: a full-window list of folders and images that lets the
user walk the filesystem, open a folder, and switch back to the existing mosaic
viewer.

The viewer, the double-press-and-hold reveal contract, the decoy, panic, and the window-state
file stay as they are.

## Implementation status (navigator 0.2.0, recursive 0.3.0)

- `core.library.Library` now owns `folder`, `root`, sorted `directories` and
  `images`, `recursive`, `skipped_non_utf8`, and `skipped_unreadable`;
  `open(folder, root, recursive)` canonicalizes both paths and refuses a target
  outside the root. `list_entries_lossy` supplies the names.
- `model.Viewer` has `ViewerMode`, `browse_selected`/`browse_scroll`,
  `BrowseError`, and `BrowseAction`; image counts are explicit
  (`image_count`/`directory_count`). `enter_browse`/`enter_viewer` lock reveal
  with `RevealLock.browse`.
- `app.step` owns the navigator keys, double-click timing, folder changes, and
  the texture wipe. `ui/browse.mt` draws the list/breadcrumb and only reads the
  model; `ui/font.mt` loads the Unicode font; `ui/theme.mt` is the shared
  palette. The top/bottom bars and help are mode-aware.
- The breadcrumb root and parent labels are clickable; the current label and
  intermediate `...` marker are display-only. The `..` row, Backspace, and Left
  are the primary navigation.
- Tests: 92 pure/in-language tests across 11 files; the tour adds navigator
  start/open/up, empty folder, `--root` clamp, outside-root symlink,
  double-click, navigator help/decoy, file argument, navigator panic, and the
  recursive subtree cases. Shelf, EXIF, and format coverage live in the same
  suite.
- The new navigation exposed a negative-index bug in the decoy animation's
  `int<-next_random() % N` arithmetic; `random_below` now keeps every offset
  non-negative.

## Decisions

| Decision | Choice | Rationale |
|---|---|---|
| Navigation scope | **Free by default; `--root PATH` bounds it** | Matches a normal file explorer and avoids a dead end in an empty start folder. `--root` restores the old "one tree" scope for a trusted session. |
| Visible names | **Folder names only** | The navigator must name directories to work. Image rows stay `index EXT`; image filenames remain private, as the viewer already promises. |
| Presentation | **`Tab` full-window navigator** | No mixed row heights, no rewrite of the filmstrip, scroll math, or mosaic cache. The list starts open when the start folder has no images. |
| No argument | **Current directory** | Predictable from a shell. Viewer if the cwd has images, navigator otherwise. |

`--root` is a navigation bound, not a security sandbox. It stops accidental
wandering, not an attacker with process access.

## Startup and CLI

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

- No path: start at `fs.current_directory()`.
- A directory: start there; viewer if it has images, navigator otherwise.
- A supported image file: start in its parent and focus that image in the viewer.
- An unsupported file: usage error, exit 2.
- A missing or unreadable start path: the existing "cannot open/read" message,
  exit 3. Empty folders are no longer an error.
- `--root PATH` without a start path starts at the root. The start path must be
  inside the root after canonicalization; otherwise usage error 2.
- `--root` is canonicalized once at startup. Every folder open canonicalizes the
  target and re-checks `path.is_within_root`; a symlink that resolves outside the
  root is refused with `OUTSIDE ROOT`.
- The only automatic persisted value remains the four-integer window geometry.
  Browsing never writes the current folder or a recent list; the shelf index is
  written only by an explicit save/remove and is documented in
  [`shelf.md`](shelf.md).

## Model

`core/library.mt` grows from an image list into a folder listing:

```text
Library
  folder: string.String        canonical current folder
  root: string.String          canonical navigation bound ("/" when free)
  directories: Vec[String]     full paths, sorted
  images: Vec[String]          full paths, sorted
```

- `open` succeeds with zero images and zero directories.
- Hidden entries (leading `.`) are skipped, as today. A hidden folder can still
  be the explicit start path; its hidden children are skipped.
- Non-image files are skipped and not displayed or counted.
- Directories and images are sorted separately, case-insensitively by basename
  (ASCII fold, byte tiebreak), using `Vec.sort_by`. Directories are listed first.
  The sort stays deterministic.
- `library.folder` and `library.root` are metadata only. No pixels.

`model.Viewer` adds:

```text
Viewer
  folder: Library
  selected: int            image index (viewer)
  browse_selected: int     row index (navigator)
  browse_scroll: int
  mode: ViewerMode         viewer | browse
```

Navigator rows are mapped, not stored:

```text
row 0            ".." when folder != root
next N rows      directories
last M rows      images

has_parent  = folder != root
dir_count   N
image_count M
row_count   = has_parent + N + M
image_index = row - has_parent - N     # only valid for image rows
```

Reuse `core/scroll.ensure_visible` for the uniform 34-pixel rows. Reuse
`mosaic.rect_contains` for hit testing.

Mode transitions:

- **Viewer -> navigator (`Tab`):** keep the mosaics; select the row of
  `selected` and scroll it into view.
- **Navigator -> viewer (`Tab`):** if the selected row is an image, focus it;
  otherwise keep the previous image (or the first). Lock the reveal with the new
  `RevealLock.browse` until the input is released, so a held Space cannot reveal
  the moment the viewer appears.
- **Open folder:** stay in the navigator, select the first non-parent row.
- **Go up:** scan the parent and select the folder we came from.
- **Open image:** switch to the viewer with that image selected, with the same
  browse lock.

`RevealLock` gains `browse` (value 5). `ui/draw.mt` shows
`BROWSER CLOSED | RELEASE TO RESET` for it. `reveal_test.mt` covers the lock.

## Navigator UI

Full-width list under the top bar, replacing the rail and pane for the duration
of browse mode:

```text
+--------------------------------------------------------------+
| VEIL   UP/DOWN SELECT | ENTER OPEN | BACKSPACE UP | TAB ...  |
+--------------------------------------------------------------+
| ROOT / Pictures / 2024                                       |
|  [D] albums                                         DIR      |
|  [D] trips                                          DIR      |
|  #1 PNG                                             IMG      |
|  #2 JPG                                             IMG      |
|                                                              |
+--------------------------------------------------------------+
| 12 folders | 340 images | ROOT                               |
+--------------------------------------------------------------+
```

- **Breadcrumb:** folder names only, the boundary label plus the last two
  directory names with a leading `...`. The boundary is labelled `ROOT` (bounded
  by `--root`) or `SYSTEM` (free). The root and parent labels are clickable; the
  current label and the `...` marker are display-only. No absolute path is drawn,
  and the window title never changes from `PeekTea` except on the decoy screen.
  Counts and the skip summary sit on a second header line, so a long breadcrumb
  cannot collide with them; an inline error uses the left side of that line.
- **Rows:** `..` (except at the root), directories, then images. Image rows are
  `#index EXT`; no filenames. The row type is drawn from primitives: an up
  chevron for the parent, a folder for directories, and a small picture frame
  for images. The right edge carries `DIR` or `IMG`. Long folder names are
  clipped at a UTF-8 boundary with an ellipsis.
- **Selection:** a click selects; a second click on the selected row within the
  double-click window opens it. Enter and Right always open. Backspace and Left
  go up. Up/Down and the wheel move one row; a held Up/Down repeats after the
  initial delay. PageUp/PageDown move ten; Home/End jump to the ends. The
  scrollbar matches the filmstrip style.
- **Empty folder:** centered `EMPTY FOLDER` and `BACKSPACE: UP` (unless the
  folder is the root). At the root with no entries: `NO SUBFOLDERS OR IMAGES`.
- **Read failure:** an inline `CANNOT READ FOLDER` row; the app stays on the
  previous folder.
- **No image thumbnails in the navigator v1.** Rows stay text-only so browsing
  decodes no pixels at all. A mosaic column is a later option.
- **Top bar:** the viewer's PREV/NEXT/M buttons are hidden in browse mode. The
  VIEWER and PANIC buttons remain, and the hint changes to the navigator keys.
  VIEWER is hidden when the folder has no images; the viewer side gets an
  EXPLORE button in the same position.
- **Decoy:** `D` enters the decoy from either mode; the pane click remains the
  viewer gesture. Entering drops every texture as today. Returning restores the
  current mode; `ensure_mosaics` runs only in the viewer.
- **Help:** F1 is mode-aware so the overlay fits the window. At small sizes the
  whole body drops to the 10-pixel font and a 200-pixel description column, so
  the full contract still fits 640x480 instead of clipping. Panic and decoy
  lines stay on every page; the Tab line appears only when the folder has
  images, and the shelf lines disappear under `--no-shelf`.

Viewer controls are unchanged. Folder navigation is ignored while a reveal is
held, exactly like image navigation today. Space and right-click are inert in
the navigator.

## Folder-change sequence

The privacy-critical part, in this order:

1. Refuse the change if `reveal.revealed` (or panic/decoy).
2. `full_image.veil()` defensively; reset both zoom modes.
3. Scan the target. This reads names and metadata only.
4. On success: `mosaic_cache.drop_all()`, swap the folder, reset
   `selected`/`browse_selected`/both scroll positions, keep `mosaic_dim`. On
   failure: keep the old folder and show the inline error.
5. The viewer rebuilds mosaics lazily when it is shown.

No old index can hit a new texture, and no full-resolution pixel survives the
folder change.

## Unicode folder names

This is the one non-obvious requirement. The viewer labels keep ASCII because
Raygui's default bitmap font is ASCII; the navigator is the one place that
renders names in a real TTF and also registers it with Raygui.

- After `InitWindow`, load a TTF with `rl.load_font_ex` at the **exact 20-pixel
  row size** and set `TEXTURE_FILTER_POINT`; loading a 32-pixel atlas and drawing
  it at 20 scales by 0.625 and does not stay pixel-perfect. Verified candidates
  on this machine: `/usr/share/fonts/inter/InterVariable.ttf`,
  `~/.local/share/fonts/Inter/Inter-Regular.ttf`, then
  `/usr/share/fonts/TTF/DejaVuSans.ttf` (Debian path as a second DejaVu
  fallback). `PEEKTEA_FONT` overrides the path for tests.
- **Do not use `Inter.ttc`.** Raylib cannot open a font collection; it logs a
  warning and silently returns the *default* font, and `is_font_valid` still
  reports true. Accept a candidate only when its `baseSize` equals the requested
  size and its `glyphCount` is nonzero; otherwise try the next path. This was
  verified with a hidden-window probe.
- The codepoint set covers ASCII, Latin-1, Latin Extended-A, Vietnamese
  (`U+1EA0..U+1EF9`), and common typographic punctuation. The full set at 20
  pixels is a small atlas.
- Folder names, the breadcrumb, and the inline errors use `draw_text_ex` with
  this font. Register it with Raygui (`GuiSetFont`) as well; Raygui's default
  `TEXT_SIZE` is 10, and PeekTea's `configure_styles` raises it to 20, so the same
  20-pixel TTF draws the status bar at 1:1. The top bar, filmstrip labels, and
  help keep the pixel font.
- If no font can be loaded, non-ASCII bytes become `?` in the default-font
  fallback. With the loaded Latin/Vietnamese font, scripts outside the codepoint
  set render as missing glyphs. The row stays selectable either way.
- Display-sanitize control bytes (newline, tab, and the rest of `0x00..0x1F`)
  to a space or `?` before drawing. Linux allows them in folder names, and a raw
  newline would break row layout. The path itself keeps the original name.
- `ui.release` unloads the font. `configure_styles` stays first-draw only.
- Add a pure UTF-8 truncation helper (using `std.str` boundaries) and tests.
  `str.slice` requires both bounds on codepoint boundaries and **traps
  otherwise**: `"Ảnh".slice(0, 4)` returns `"Ản"`, but `slice(0, 1)` aborts with
  `str slice end must be a UTF-8 boundary`. The ellipsize helper must walk byte
  offsets with `std.str.utf8_continuation_byte` (or decode codepoints) and never
  slice at an arbitrary byte.
- When filling the codepoint array through a `ref[array[int, N]]` helper, write
  `read(values)[index] = codepoint`. Direct `values[index]` has been a hard
  error since 0.29.7 (`ref cannot be indexed directly; use read(ref)[index]`),
  so the old warning-then-C-failure path cannot recur.


## Upstream verification (current pin 0.34.6; original probes on 0.29.9)

Every API this design needs was exercised with a compiled probe against the
installed compiler, not just read from the signatures.

| Need | Result |
|---|---|
| `fs.list_entries` | Returns bare names, excludes `.` and `..`, includes symlinks to files/dirs. `list_entries_lossy` (0.29.7) skips non-UTF-8 names and counts them in `Entries.skipped_non_utf8`. |
| Entry kind | `fs.is_directory` / `fs.is_file` follow symlinks (stat). Classifying 10,000 files took ~0.2 s including the probe's printing; acceptable for a folder change. |
| `fs.canonicalize` | Resolves a symlink to its real target, including one that leaves the intended root. |
| `path.is_within_root` | Handles `.` and `..` correctly and rejects prefix siblings (`root2` vs `root`), but does **not** resolve symlinks. Canonicalize the target before checking. |
| Sorting | `Vec.sort_by` with a basename comparator produced the expected case-insensitive directory order. |
| Path ops | `dirname("/") == "/"`, `basename("/") == "/"`, `path.join` preserves `..` (no normalization), and `path.extension` returns the leading dot. |
| Current directory | `fs.current_directory` works and returns a canonical absolute path. |
| Input keys | `app_shell.latch_input` (formerly `std.app.latch_input`) already latches Enter, Backspace, Tab, and D. Only the script driver needs new bindings. |
| Font load/measure/draw | `load_font_ex` with a codepoint array, `measure_text_ex`, and `draw_text_ex` all work. Static Inter, InterVariable, and DejaVu render Vietnamese; `Inter.ttc` silently falls back to the default font. |
| UTF-8 slicing | `str.slice` enforces codepoint boundaries and traps on a mid-codepoint bound; `get_codepoint_count` counts UTF-8 codepoints correctly. Walk with `utf8_continuation_byte` before slicing. |
| `ref[array]` indexing | **Fixed in 0.29.7:** direct `values[0]` on a `ref[array[T, N]]` is now a hard `ref cannot be indexed directly; use read(ref)[index]` error. `read(values)[0]` works and is the idiom to use. |
| `ref[str_buffer]` methods | **Fixed in 0.29.8:** builtin methods on a `ref[T]` receiver now follow the documented auto-dereference. `label.assign(...)`, `atomic.add(...)`, `array.as_span()`, `simd.with()`, and struct `.with()` work through a ref instead of emitting undeclared `*_ref_*` calls. |
| `ref[str_buffer[N]]` methods | **Fixed in 0.29.8:** calling `label.assign`/`append` (and the other builtin methods) through a `ref[str_buffer[N]]` parameter follows the documented auto-dereference instead of emitting undeclared `*_ref_*` helpers. The app's caller-side formatting is now a style choice, not a workaround. |
| Non-UTF-8 names | **Fixed in 0.29.7:** one `0xFF` byte no longer fails the directory. Use `list_entries_lossy`; `Entries.skipped_non_utf8` carries the count. Strict `list_entries` still rejects the batch. |

All three upstream gaps found by this design are fixed: the lossy listing and
the `ref[array]` diagnostic in 0.29.7, and the builtin-receiver projection in
0.29.8. The remaining traps are library behavior the app handles directly:
raylib's silent default-font fallback for an unsupported TTF (including `.ttc`)
and `str.slice`'s hard boundary check (now documented).

## Module changes

| File | Change |
|---|---|
| `src/core/library.mt` | directories + root + empty success; `list_entries_lossy` scan with skipped-name count; case-insensitive sort; parent/containment helpers; tests update. 0.3.0 adds the opt-in recursive image walk, root/visited checks, and `skipped_unreadable`. |
| `src/core/reveal.mt` | `RevealLock.browse`; tests |
| `src/model.mt` | mode, browse selection/scroll, row mapping, open/up/tab transitions; tests |
| `src/app.mt` | folder-change sequence, browse keys, mode-aware reveal/mosaics/decoy; reveal lock on browse exit |
| `src/main.mt` | optional path, current directory, `--root`, `--browse`, image-file argument, help |
| `src/ui/layout.mt` | full-width browse rectangle; browse row height |
| `src/ui/list.mt` | shared row frame, name label, folder glyph, counts, scrollbar, and hit testing for the navigator and shelf |
| `src/ui/browse.mt` (new) | list, breadcrumb, empty/error states, hit testing, scrolling |
| `src/ui/draw.mt` | mode branch, top/bottom hints, font load/unload, help page, browse lock hint |
| `src/ui/script.mt` | `enter`, `backspace`, `tab`, `d` keys; tests |
| `scripts/ui-tour.sh` | folder fixtures and browsing cases |

## Tests and tour

Pure tests:

- `library_test.mt`: empty folder succeeds; directories filtered and sorted
  before images; hidden and non-image entries skipped; parent/root; canonical
  containment rejects an outside symlink; case-insensitive order.
- `model_test.mt`: row mapping with and without a parent; browse selection
  clamping; open/up transitions; Tab round-trip preserves the image; empty folder
  has zero rows and no panics.
- `reveal_test.mt`: the browse lock requires a release and a fresh double press.
- `script_test.mt`: the four new keys.

`scripts/ui-tour.sh` adds:

1. Start in a folder with images -> viewer; Tab -> navigator screenshot; open a
   subfolder; open an empty folder -> `EMPTY FOLDER`; Backspace twice; Tab back.
2. Start directly in an empty folder or a folder with only subfolders -> the
   window opens in the navigator (no exit 3).
3. `--browse` forces the navigator in an image folder.
4. Start on an image file -> the viewer focuses it.
5. `--root fixtures` stops Backspace at the root; a symlink to `/tmp` is refused.
6. Space/right-click in the navigator reveals nothing.
7. Reveal held + Tab/Enter/Backspace is ignored.
8. Reveal an image, go to another folder, open the viewer: full loads/unloads
   balance, and no old mosaic survives.
8b. A held Up/Down repeats the navigator selection; the smoke pins
    `browse_row=4` after the hold.
8c. The top-bar EXPLORE/VIEWER button round-trips between the two modes.
9. A `Ảnh Việt` folder renders and produces a screenshot without a crash.
10. Decoy and panic from the navigator.
11. Extend the soak to alternate viewer/navigator/folder changes.

The smoke line and the texture-lifetime checks stay unchanged.

## Privacy model deltas

When this lands, `design/privacy-model.md` gains a "Browsing" section:

- **New exposure:** directory names are visible in the navigator and breadcrumb,
  to a shoulder-surfer, screen share, or recording. Free navigation means the
  visible names can describe unrelated parts of the filesystem. `--root` bounds
  that exposure.
- **Unchanged:** image filenames never appear; the title stays `PeekTea`; no
  thumbnails or pixels are decoded while browsing; the only automatic persisted
  value is window geometry; there is no automatic recent-folder list (the
  explicit shelf index writes folder paths only, see [`shelf.md`](shelf.md)); the
  decoy still drops every texture, and a screenshot taken before it still shows
  what was on screen.
- **Not a sandbox:** `--root` is enforced by canonical path checks, but the
  process still has the user's file access and the start path is in argv.
- **Listing failures:** non-UTF-8 names are skipped by `list_entries_lossy` and
  counted in `Entries.skipped_non_utf8` (fixed upstream in 0.29.7). The
  navigator should show the count rather than hiding the folder. The per-entry
  `stat` cost is acceptable at 10,000 entries (~0.2 s including probe overhead);
  `std.fs` currently discards the dirent type it already receives, which is a
  later optimization rather than a blocker.

## Non-goals for 0.2.0

- No path text box or type-to-filter (needs text input, script support, and IME
  handling).
- No mosaic thumbnails in navigator rows.
- No search, file operations, or multiple selection.
- No "places" sidebar or mounted-drive enumeration.
- No last-folder persistence.
- No non-Latin scripts beyond the loaded codepoint set; the ASCII fallback is
  used only when no font loads.

## Recursive mode (0.3.0)

`--recursive` is the follow-up to the 0.2.0 non-goal. It keeps the navigator
model unchanged and only widens each folder's image list:

- `Library.open(folder, root, recursive)` collects supported images from the
  subtree and sorts them by relative path. The immediate `directories` list is
  unchanged, so `..`, Enter, and Backspace still walk one folder at a time.
- The recursive walk canonicalizes every directory, enforces `--root`, and keeps
  a visited set seeded with the current folder. A symlink that leaves the root
  or points back into the visited tree is skipped. Hidden entries are skipped at
  every level.
- An unreadable subdirectory is counted in `skipped_unreadable` and does not fail
  the parent listing. The navigator header shows both skip counts, and the
  status bar shows `RECURSIVE` so the larger image count is explained.
- `app.change_folder` passes the current folder's flag to the new scan, so
  entering a child or going up keeps the mode. The texture rule is unchanged:
  no pixels are decoded while scanning or browsing, and a folder change drops
  the full texture and every mosaic.
- Tests: the recursive path order and hidden-descendant rules are pure
  `library_test.mt` cases; the tour pins the subtree count (3 images), the
  outside-root symlink and loop exclusions, entering a child (2 images), and
  going back up (3 images). The smoke line now ends with `images=N` so the tour
  can assert the count without reading the screen.

## Implementation order

1. `core/library.mt` + tests (keeps the viewer tests green).
2. `core/reveal.mt` browse lock + tests.
3. `model.mt` mode and row mapping + tests.
4. `app.mt` folder transitions, keys, guards.
5. `main.mt` CLI.
6. `ui/browse.mt`, layout, draw integration.
7. Unicode font + truncation.
8. `ui/script.mt`, tour, screenshots.
9. README, privacy model, architecture, project notes, version 0.2.0.
