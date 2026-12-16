# Changelog

All notable changes to PeekTea are recorded here. The version in `package.toml`
and `src/version.mt` is the single source of truth.

## 1.1.2 - 2026-12-16

- Reversing the wheel now eases the active zoom smoothly back down to 1x
  instead of snapping; after the zoom parks at the fitted view for about
  0.25 seconds, another step in the opposite direction switches to the other
  zoom mode from 1x. Release still resets both immediately.

## 1.1.1 - 2026-12-16

- Reveal zoom steps now ease into the requested magnification over roughly
  0.15 seconds instead of popping by a full quarter-step; direction switches,
  resets, and releasing the reveal remain immediate.
- Reversing the wheel first resets both zoom modes to the fitted view; the next
  step in the new direction starts that mode from 1x.

## 1.1.0 - 2026-12-15

- Renamed from Veil to PeekTea; the state directory (`$XDG_STATE_HOME/veil`)
  and `veil-shelf` format keep their historical names so saved shelves and
  window state survive.
- Reveal zoom now has two wheel directions: wheel up keeps the 1x-3x focus-lens
  magnifier, while wheel down zooms the whole image without the lens, capped at
  its native 1:1 pixel size and doing nothing if the fitted image is already
  larger than native. Moving the pointer pans the whole-image zoom relative to
  the cursor, and a small central wheel deadzone keeps scroll noise from
  flipping modes; switching wheel direction switches zoom mode and releasing
  the reveal resets both.
- Pin Milk Tea 0.34.6 (`mt-lang` `b90718ec`). Includes the 0.34.4-0.34.6
  tea-suite fixes (streaming SHA-256 and sequential file reads, bundled-GLFW
  raylib builds, named-constant `match` lowering, mutable `str_buffer`
  foreign arguments, literal-brace f-strings). The build no longer needs a
  system GLFW package.
- Carry the local app shell and rich input snapshot in `src/app_shell.mt` and
  `src/input_state.mt`, replacing the removed `std.app` and reduced `std.input`
  (0.34.3 also fixes `std.crypto`, `stdio`, and test isolation).
- Pin Milk Tea 0.31.0 (`mt-lang` `7428189c`) and migrate the EXIF reader to
  `const_span[ubyte]`. The compiler now links OpenSSL 3, so CI installs the
  `openssl-3` compat package on Arch.
- 11 test files / 92 in-language tests; the hidden-window tour adds wheel-up
  lens zoom, wheel-down whole-image zoom with pointer pan, and the
  `image_zoom` smoke field.

## 1.0.0 - 2026-12-13

First public release.

- Privacy-first folder viewer: every image is a tone-mapped mosaic until a
  deliberate double-press-and-hold reveal; release, focus loss, minimizing, the
  lease, a folder/source switch, the decoy, or panic unloads the full texture.
- Folder navigator, opt-in recursive filmstrips, a saved-folder shelf, the decoy
  screen, and unconditional panic quit.
- One EXIF-aware decode path: JPEG orientation is applied before mosaic
  resizing or the full texture upload.
- Mixed-format decode coverage (JPEG, BMP, TGA, GIF, PNG) in the hidden-window
  tour, plus an EXIF orientation case that pins the decoded 800x1200 portrait.
- Shelf index rejects files over 4 MiB before reading them.
- Minimum 640x480 window so the layout cannot be resized into a clipped state.
- Newcomer manual, contribution guide, security policy, MIT license, and GitHub
  Actions checks and hidden-window tour.
- 11 test files / 89 in-language tests; the tour adds the mixed-format, EXIF,
  and `--no-shelf` help cases.

## 0.6.2 - 2026-12-12

- Saved-folder shelf: folder bookmarks only, atomic `0600` index, missing and
  damaged states, `--shelf`, `--shelf-file`, and `--no-shelf`.
- Top-bar UNSAVE/UNDO buttons and a visible SAVE action.
- Version shown in the top bar and help.
