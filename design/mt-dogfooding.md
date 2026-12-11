# Milk Tea dogfooding - Veil

**Date:** 2026-12-11 · **Toolchain:** `mtc 0.29.7` (`mt-lang` commit `d5ae87a6`)
**Context:** a privacy-first image viewer using `std.app`, `std.raylib`,
`std.raygui`, `std.fs`, `std.path`, `std.string`, and `std.input`.

Veil found six upstream defects and two library lifecycle quirks. The defects
were fixed in `mt-lang` with regressions, released as 0.29.5, 0.29.6, and
0.29.7, and pinned here. Nothing is forked or vendored into the app.

## Findings

| # | Finding | Impact | Upstream? |
|---|---|---|---|
| 1 | `std.fs` pull in `std.c.fs`, which links libuv. On an installed compiler the build failed with `vendored libuv source not found` because `prepare_vendored_libraries` fetched raylib/glfw/pcre2/etc. on demand but not libuv. | **Blocking.** The folder scan is the viewer's only input; a release install could not build it. | **Fixed in 0.29.5.** `ensure_vendored_source(roots, "libuv-upstream", "libuv")` now precedes `prepare_vendored_libuv`, matching every other vendored dependency. |
| 2 | `str_buffer[N]()` parsed as an index access on a value named `str_buffer`, typed as `error`, and emitted `void status;` plus calls to undeclared `*_mt_assign_format` / `*_mt_as_cstr`. `mtc check` passed; only the C compiler failed. | **Silent miscompile.** A plausible constructor form produced invalid C with no source diagnostic. | **Fixed in 0.29.5.** The parser treats a builtin type constructor with an integer argument as a specialization, and the analyzer reports `builtin type str_buffer cannot be called` for `str_buffer`, `ptr`, `own`, `ref`, `atomic`, `Option`, `Result`, and `SoA`. `Task`, `array`, `span`, and `simd` remain callable. Regression: `test/mt/diagnostics/str_buffer_call.mt`, parser and semantic tests. |
| 3 | `String.append_format` / `String.assign_format` with a format string lower directly into `std_fmt_append_*` helper calls. If no module in the closure imported `std.fmt`, the C backend emitted calls to undeclared helpers. | **Blocking for the test runner and small programs.** Reproduced in a single-file program and in `mtc test`: `implicit declaration of function 'std_fmt_append_int'`. | **Fixed in 0.29.5.** The loader seeds `std.fmt` when any loaded source calls a sink method. Reachability still prunes unused helpers. Regression: `test/mt/format_sink_import_test.mt`. |
| 4 | `GuiSetStyle` before `InitWindow` lazily loads the default style with `GetFontDefault()`, which is empty before the GL context. The first `GuiStatusBar` then dereferences a null glyph table and segfaults. | **Crash.** The viewer configured its dark theme before `std.app.run`. | **Raygui lifecycle quirk, not an mtc defect.** Workaround: configure styles on the first draw, after the window exists. Documented in `ui/draw.mt`. |
| 5 | Raygui's default font is ASCII. A non-ASCII byte in `GuiStatusBar` (`·`, `—`) indexes past the glyph table and segfaults. | **Crash.** The first status line used typographic punctuation. | **Raygui/raylib font limitation, mitigated in 0.2.0.** The navigator loads a 20-pixel Inter/DejaVu atlas with Vietnamese coverage and registers it with `GuiSetFont`; the status bar no longer uses the 10-pixel ASCII bitmap. The remaining labels stay ASCII. |
| 6 | `std.app.latch_input` latches a fixed movement set; the viewer also needs Home/End/Page, F1, F12, and M. | Low. The module documents the latch as game-specific. | **By design.** The viewer's `latch` calls `std.app.latch_input` and adds its keys. |
| 7 | `std.path.extension` returns the leading dot (`".png"`), while the function name and the module summary do not say so. The first extension filter compared `"png"` and silently found no images. | Low; a one-line discoverability trap. | **Docs gap, no code change.** The viewer strips the dot before matching. |
| 8 | The vendored raylib build defined only `PLATFORM_DESKTOP_GLFW` and `GRAPHICS_API_OPENGL_43`, so raylib's `config.h` kept JPEG, TGA, PSD, HDR, KTX, ASTC, PKM, and PVR disabled by default. `std.raylib.load_image` returned a 0x0 image for every JPEG. | **Blocking for real photo folders.** Veil advertised JPEG support and showed NO PREVIEW for every ordinary photo. | **Fixed in 0.29.6.** `prepare_vendored_raylib` defines `SUPPORT_FILEFORMAT_{TGA,JPG,PSD,HDR,KTX,ASTC,PKM,PVR}=1`. Regression: `test/mt/raylib_image_test.mt` loads an embedded JPEG. |
| 9 | `fs.list_entries` validated every name and failed the whole directory on the first non-UTF-8 name. A single `0xFF` byte in a filename made a folder unreadable. | **Blocking for free folder navigation.** A system browser would refuse a folder because of one file it cannot represent as text. | **Fixed in 0.29.7.** `list_entries_lossy` skips such names and counts them in `Entries.skipped_non_utf8`; strict `list_entries` keeps its contract. Regression: `test/mt/fs_test.mt` creates a raw `0xFF` name through C stdio and checks both modes. |
| 10 | `values[i]` on a `ref[array[T, N]]` typed as the whole array, emitted only a strict-types warning in `mtc check`, and failed in C with `memcpy(values[0], ...)`. | **Silent miscompile trap.** The natural spelling passed the front-end gate and produced invalid C. | **Fixed in 0.29.7.** The semantic analyzer reports `ref cannot be indexed directly; use read(ref)[index]`. Regression: `test/mt/diagnostics/ref_array_index.mt` plus the positive `test/mt/ref_array_test.mt`. |

### Browsing pass

The navigator implementation found one more compiler diagnostic gap, two
library traps, and one app bug:

- **Open candidate: `ref[str_buffer[N]]` methods.** Calling `label.assign` or
  `label.append` through a `ref[str_buffer[N]]` parameter emits undeclared
  `*_ref_assign` / `*_ref_append` helpers and fails in C. The app fills the
  buffer in the caller instead. A later compiler release should either project
  the builtin methods or reject the receiver with a clear diagnostic.
- **Raylib `.ttc` fallback.** `load_font_ex` returns the default font for a font
  collection and `is_font_valid` still reports true. `ui/font.mt` accepts a
  candidate only when `baseSize` matches the request.
- **`str.slice` boundaries.** `str.slice` traps on a mid-codepoint bound; the
  navigator walks `utf8_continuation_byte` before slicing a name for display.
- **Decoy PRNG.** The navigation sequence exposed `int<-next_random() % N` going
  negative, which indexed the access log out of bounds. `ui/decoy.mt` now uses a
  non-negative `random_below` and normalizes the scroll offsets. This was an app
  bug, not an mtc defect.

## Repros

### 1. `std.fs` on an installed compiler

```milk-tea
import std.fs as fs

function main() -> int:
    match fs.list_entries("."):
        Result.success as payload:
            var entries = payload.value
            entries.release()
        Result.failure:
            pass
    return 0
```

`mtc run` reported:

```
error: vendored libuv source not found: the libuv binding needs third_party/libuv-upstream to build libuv
```

The compiler data root already had `third_party/libuv-upstream`; the prepare
step simply never asked `ensure_vendored_source` for it.

### 2. `str_buffer[N]()` miscompile

```milk-tea
function main() -> int:
    var status = str_buffer[64]()
    status.assign_format("ok")
    return 0
```

`mtc check` printed only a `prefer-let` hint. `mtc emit-c` produced:

```c
void status = { 0 };
strbuf_call_mt_assign_format(status, mt_str_lit_0);
```

### 3. String sink without `std.fmt`

```milk-tea
import std.string as string

function main() -> int:
    var text = string.String.create()
    defer: text.release()
    text.assign_format(f"x=#{42}")
    return 0
```

The build failed in the C compiler with
`implicit declaration of function 'std_fmt_append_int'`.
`mtc test` failed the same way on any test that used the sink.

### 4. JPEG on the vendored raylib build

```milk-tea
import std.raylib as rl
import std.stdio as io

function main() -> int:
    let image = rl.load_image("photo.jpg")
    io.print_format("w=%d h=%d\n", image.width, image.height)
    rl.unload_image(image)
    return 0
```

Raylib loaded the file but rejected the image data:

```
INFO: FILEIO: [photo.jpg] File loaded successfully
WARNING: IMAGE: Data format not supported
WARNING: IMAGE: Failed to load image data
w=0 h=0
```

The compiled archive had `SUPPORT_FILEFORMAT_JPG` at raylib's default of `0`.
The same was true for TGA, PSD, HDR, KTX, ASTC, PKM, and PVR.

### 9. Non-UTF-8 directory entry

A folder containing one filename with a raw `0xFF` byte:

```text
bad\xff.png
good.txt
```

failed the whole listing:

```text
list failed: fs.list_entries requires UTF-8 entry names
```

`std.fs` validated each name and returned the first failure after releasing the
buffered entries. A caller that wanted to browse the folder had no way to
continue.

### 10. `ref[array]` direct indexing

```milk-tea
function fill(values: ref[array[int, 4]]) -> void:
    values[0] = 7
    values[1] = 9

function main() -> int:
    var values: array[int, 4]
    fill(ref_of(values))
    return 0
```

`mtc check` reported only a strict-types warning and exited 0:

```text
warning[strict-types]: strict assignability: implicit int -> array[int, 4]
```

`mtc build` then emitted:

```c
memcpy(values[0], 7, sizeof(values[0]));
memcpy(values[1], 9, sizeof(values[1]));
```

and the C compiler rejected the integer-to-pointer argument. The documented
spelling `read(values)[0] = 7` works.

## Resolutions

### 0.29.7

- **Finding 9.** `std.fs` now exposes `list_entries_lossy`, which shares the
  listing implementation with `list_entries` but skips names that are not valid
  UTF-8 and reports the count in the new `Entries.skipped_non_utf8` field. The
  strict `list_entries` keeps failing, so callers that require validated names
  are unchanged. The regression `test/mt/fs_test.mt` creates
  `bad_<0xFF>.png` through the C stdio binding, asserts that the lossy listing
  succeeds with one skip and the valid file present, and that the strict
  listing still fails. The Windows module mirrors the Linux implementation.
- **Finding 10.** `infer_index_access_type` now rejects a `ref` receiver before
  `pointer_element` can type the index as the whole pointee array. The
  diagnostic is `ref cannot be indexed directly; use read(ref)[index]`.
  `test/mt/diagnostics/ref_array_index.mt` pins the error, and
  `test/mt/ref_array_test.mt` pins the valid `read(values)[index]` spelling
  through a helper and a mutation of the caller's array.

Validation:

- `build/stage2/mtc test test/mt -I .`: 174/174 files.
- `build/stage2/mtc test projects/mtc -I .`: 23/23 files.
- `tools/bootstrap.sh --fast`: `stage2.c == stage3.c`.
- `golden_cli` 231/231 (re-recorded for the version strings), `golden_diag`
  548 files / differ=0, `golden_lint` 735 files / differ=0, `golden_format`
  969 files x 3 modes / differ=0 (5 new files unrecorded).
- examples 318/0, conformance 83/83, strict-types census 0, and the refactor
  guard strict ratchet clean (baseline refreshed for the three added
  diagnostic lines).
- `tools/release.sh --version 0.29.7 --refresh-seed`: artifact
  `dist/mtc-0.29.7-linux-x86_64.tar.gz` (4,033,353 B, sha256
  `9d51873a...f08ec60`), seed `vendor/bootstrap/linux-x86_64/mtc`
  (6,325,456 B, sha256 `a3119c09...0bc31e`), and `release_smoke` passed.

### 0.29.6

- **Finding 8.** `prepare_vendored_raylib` now compiles the vendored archive
  with `SUPPORT_FILEFORMAT_{TGA,JPG,PSD,HDR,KTX,ASTC,PKM,PVR}=1`, matching the
  image formats the `std.raylib` binding exposes. The regression
  `test/mt/raylib_image_test.mt` writes an embedded 16x16 JPEG to a temporary
  file and asserts that `load_image` returns 16x16; it fails on the old archive
  and passes on the new one.

Validation:

- `mtc test test/mt -I . --timeout 120`: 171/171 files.
- `mtc test projects/mtc -I . --timeout 120`: 23/23 files.
- `tools/bootstrap.sh --fast`: stage2 == stage3 fixed point.
- `golden_cli` 231/231 (re-recorded for the version strings), conformance
  83/83, strict-types census 0, refactor guard strict ratchet clean.
- `tools/release.sh --version 0.29.6 --refresh-seed`: artifact
  `dist/mtc-0.29.6-linux-x86_64.tar.gz` (4,033,047 B, sha256
  `c2915537...a720a9`), seed refreshed, release smoke passed.

### 0.29.5

- **Finding 1.** `prepare_vendored_libraries` now calls
  `ensure_vendored_source(roots, "libuv-upstream", "libuv")` before
  `prepare_vendored_libuv`. A release install with no vendored tree fetches the
  pinned source into the compiler data root, the same path already used for
  raylib, glfw, pcre2, and the rest.
- **Finding 2.** `builtin_specialization_target` gained the missing generic
  builtin names, the integer-bracket guard consults it, and
  `check_specialization_call` reports `builtin_type_call_message` for
  non-callable builtin types. The new diagnostic fixture plus parser and semantic
  tests cover the form.
- **Finding 3.** `modules_use_format_sink` scans loaded sources for
  `.append_format` / `.assign_format`; when found, the loader seeds `std.fmt`.
  The regression runs the sink in a single-file test with no explicit
  `import std.fmt`.

Validation:

- `mtc test test/mt -I . --timeout 120`: 170/170 files.
- `mtc test projects/mtc -I . --timeout 120`: 23/23 files.
- `tools/bootstrap.sh --fast`: stage2 == stage3 fixed point.
- `golden_cli` 231/231 (re-recorded for the version strings), `golden_diag`
  550 files changed=2 differ=0, `golden_lint` 740 files changed=12 differ=0,
  `golden_format` 975 files x 3 modes changed=19 unrecorded=1 differ=0.
- examples 318/0, conformance 82/82, strict-types census 0, valgrind LSP
  0 errors, refactor guard and its unit tests green.
- Release artifact `dist/mtc-0.29.5-linux-x86_64.tar.gz` (**4,029,793 B**,
  sha256 `0b1824b6...b5265e5`), seed `a207cae5...b178`. The installed 0.29.5
  built Veil from a root with no `third_party/`; it fetched raylib and libuv
  into the install root and the app ran the full UI tour.

### Workarounds kept in the app

- Finding 4: `ui/draw.mt` sets `styles_ready` and calls `configure_styles()` on
  the first drawn frame.
- Finding 5: Raygui labels and the help text stay ASCII (`|`, `-`). The
  navigator loads a 20-pixel Inter/DejaVu atlas and registers it with
  `GuiSetFont` for folder names and the status bar.
- Finding 6: `app.latch` extends the conventional latch with Home/End/Page,
  F1/F12, and M; Enter/Backspace/Tab/D are already in `std.app.latch_input`.

## What went well

- `std.app.run` supplied the window, fixed step, headless budget, and finish
  verdict exactly as documented. The hidden-window mode needed only
  `FLAG_WINDOW_HIDDEN` before `run`.
- `std.raylib` image decode, `image_resize`, `load_texture_from_image`,
  `set_texture_filter`, `draw_texture_pro`, and `take_screenshot` all worked
  first try.
- `std.fs.list_entries`, `std.path.extension/join/canonicalize`, `Vec.sort`, and
  `str_buffer` formatting behaved as documented once the dot in `extension` was
  accounted for.
- `std.raygui.panel`, `status_bar`, and `progress_bar` worked after the font
  lifecycle fix. The progress-bar fill is `BASE_COLOR_PRESSED`; styling it to the
  accent color is a single `set_style` call.
- The in-language tests cover the reveal contract without a window, and the
  hidden-window tour covers the GPU lifetime counters end to end.
