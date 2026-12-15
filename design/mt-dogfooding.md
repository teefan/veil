# Milk Tea dogfooding - PeekTea

**Date:** 2026-12-15 · **Toolchain:** `mtc 0.34.6` (`mt-lang` commit `b90718ec`)
**Context:** a privacy-first image viewer using the local app shell
(`src/app_shell.mt`, `src/input_state.mt`; formerly `std.app`, `std.input`),
`std.raylib`, `std.raygui`, `std.fs`, `std.path`, and `std.string`.

PeekTea found eight upstream defects; the other findings are library/API behavior
the app handles directly. The defects were fixed in `mt-lang` with regressions
and released as 0.29.5 through 0.30.2. Finding 14, the missing read-only view,
was resolved in 0.31.0 with `const_span[T]`. Since 0.33.0 removed `std.app` and
reduced `std.input` to digital state only, the app also carries its own local
shell and rich input snapshot. Nothing is forked or vendored into the app. The
current pin is 0.34.6; 0.34.4 through 0.34.6 are tea-suite fixes and need no
PeekTea changes.

## Findings

| # | Finding | Impact | Upstream? |
|---|---|---|---|
| 1 | `std.fs` pull in `std.c.fs`, which links libuv. On an installed compiler the build failed with `vendored libuv source not found` because `prepare_vendored_libraries` fetched raylib/glfw/pcre2/etc. on demand but not libuv. | **Blocking.** The folder scan is the viewer's only input; a release install could not build it. | **Fixed in 0.29.5.** `ensure_vendored_source(roots, "libuv-upstream", "libuv")` now precedes `prepare_vendored_libuv`, matching every other vendored dependency. |
| 2 | `str_buffer[N]()` parsed as an index access on a value named `str_buffer`, typed as `error`, and emitted `void status;` plus calls to undeclared `*_mt_assign_format` / `*_mt_as_cstr`. `mtc check` passed; only the C compiler failed. | **Silent miscompile.** A plausible constructor form produced invalid C with no source diagnostic. | **Fixed in 0.29.5.** The parser treats a builtin type constructor with an integer argument as a specialization, and the analyzer reports `builtin type str_buffer cannot be called` for `str_buffer`, `ptr`, `own`, `ref`, `atomic`, `Option`, `Result`, and `SoA`. `Task`, `array`, `span`, and `simd` remain callable. Regression: `test/mt/diagnostics/str_buffer_call.mt`, parser and semantic tests. |
| 3 | `String.append_format` / `String.assign_format` with a format string lower directly into `std_fmt_append_*` helper calls. If no module in the closure imported `std.fmt`, the C backend emitted calls to undeclared helpers. | **Blocking for the test runner and small programs.** Reproduced in a single-file program and in `mtc test`: `implicit declaration of function 'std_fmt_append_int'`. | **Fixed in 0.29.5.** The loader seeds `std.fmt` when any loaded source calls a sink method. Reachability still prunes unused helpers. Regression: `test/mt/format_sink_import_test.mt`. |
| 4 | `GuiSetStyle` before `InitWindow` lazily loads the default style with `GetFontDefault()`, which is empty before the GL context. The first `GuiStatusBar` then dereferences a null glyph table and segfaults. | **Crash.** The viewer configured its dark theme before `std.app.run`. | **Raygui lifecycle quirk, not an mtc defect.** Workaround: configure styles on the first draw, after the window exists. Documented in `ui/draw.mt`. |
| 5 | Raygui's default font is ASCII. A non-ASCII byte in `GuiStatusBar` (`·`, `—`) indexes past the glyph table and segfaults. | **Crash.** The first status line used typographic punctuation. | **Raygui/raylib font limitation, mitigated in 0.2.0.** The navigator loads a 20-pixel Inter/DejaVu atlas with Vietnamese coverage and registers it with `GuiSetFont`; the status bar no longer uses the 10-pixel ASCII bitmap. The remaining labels stay ASCII. |
| 6 | `std.app.latch_input` latches a fixed movement set; the viewer also needs Home/End/Page, F1, F12, and M. | Low. The module documents the latch as game-specific. | **By design.** The viewer's `latch` calls `std.app.latch_input` and adds its keys. |
| 7 | `std.path.extension` returns the leading dot (`".png"`), while the function name and the module summary do not say so. The first extension filter compared `"png"` and silently found no images. | Low; a one-line discoverability trap. | **Docs gap, fixed in 0.29.8.** `std.path.extension` now documents the leading dot; the viewer strips the dot before matching. |
| 8 | The vendored raylib build defined only `PLATFORM_DESKTOP_GLFW` and `GRAPHICS_API_OPENGL_43`, so raylib's `config.h` kept JPEG, TGA, PSD, HDR, KTX, ASTC, PKM, and PVR disabled by default. `std.raylib.load_image` returned a 0x0 image for every JPEG. | **Blocking for real photo folders.** PeekTea advertised JPEG support and showed NO PREVIEW for every ordinary photo. | **Fixed in 0.29.6.** `prepare_vendored_raylib` defines `SUPPORT_FILEFORMAT_{TGA,JPG,PSD,HDR,KTX,ASTC,PKM,PVR}=1`. Regression: `test/mt/raylib_image_test.mt` loads an embedded JPEG. |
| 9 | `fs.list_entries` validated every name and failed the whole directory on the first non-UTF-8 name. A single `0xFF` byte in a filename made a folder unreadable. | **Blocking for free folder navigation.** A system browser would refuse a folder because of one file it cannot represent as text. | **Fixed in 0.29.7.** `list_entries_lossy` skips such names and counts them in `Entries.skipped_non_utf8`; strict `list_entries` keeps its contract. Regression: `test/mt/fs_test.mt` creates a raw `0xFF` name through C stdio and checks both modes. |
| 10 | `values[i]` on a `ref[array[T, N]]` typed as the whole array, emitted only a strict-types warning in `mtc check`, and failed in C with `memcpy(values[0], ...)`. | **Silent miscompile trap.** The natural spelling passed the front-end gate and produced invalid C. | **Fixed in 0.29.7.** The semantic analyzer reports `ref cannot be indexed directly; use read(ref)[index]`. Regression: `test/mt/diagnostics/ref_array_index.mt` plus the positive `test/mt/ref_array_test.mt`. |
| 11 | Builtin methods on a `ref[T]` receiver matched only the concrete type. `buffer.assign(...)` inside a `ref[str_buffer[N]]` helper, `value.add(...)` on `ref[atomic[T]]`, `values.as_span()` on `ref[array]`, `values.with(...)` on `simd`, and `point.with(...)` on a struct all passed `mtc check` and emitted undeclared `*_ref_*` calls in C. | **Silent miscompile trap.** The manual promises method calls auto-dereference `ref[T]`, so the natural helper form failed only in the generated C. | **Fixed in 0.29.8.** The builtin dispatch predicates unwrap `ref`/`own`, and each lowering dereferences the receiver before using its value or address. Regressions cover str_buffer, atomic, ref-array span, simd, and struct `.with`; `path.extension` and `str.slice` documentation traps are also fixed. |
| 12 | Raygui's `GuiPanel` draws a 24-pixel header bar whenever its text pointer is non-NULL. `gui.panel(rect, "")` passes an empty string, so the panel's separator line cut through the navigator breadcrumb; the rail and pane carried the same hidden header. | Cosmetic, but it crosses text and shifts the panel body by 23 px. | **Raygui control behavior, not an mtc defect.** The app draws plain frames from `theme.PANEL`/`theme.LINE`; a `panel_plain` binding would be a future convenience. |
| 13 | A return annotation used `Option[string.String]` without importing `std.string`. `mtc check -Werror` accepted the unresolved `string.String` and lowered it to `error`; the C backend emitted `Option_error`, and `cc` failed with incompatible types. | **Diagnostic gap / silent type substitution.** The front-end gate passed a type error that only the C compiler caught; the app had to add the missing import. | **Fixed in 0.30.2.** `resolve_named` reports `unknown module <alias> in type <name>` when a dotted type's qualifier names no import alias. Nested `Parent.Nested` types resolve before that arm; reflection meta-variables (`field.type` inside `inline for field in fields_of(T)`) stay exempt for the loop binding. Regression: `test/mt/diagnostics/unresolved_annotation_type.mt` plus a reflection fixture. |
| 14 | A `const` array cannot form a span: `const X.as_span()` and passing `const X` to a `span[T]` parameter are rejected. PeekTea read its extension, font, and decoy tables through `as_span()`; 0.30.0's const-storage enforcement turned that into a borrow error. | **Compile break on the 0.30 line.** The natural "constant lookup table read through a span" pattern has no read-only span spelling; `const_ptr_of` gives a pointer, not a `data`/`len` view. | **By design; resolved in 0.31.0.** A mutable span over read-only storage is the hole the const rule closes. `const_span[T]` is now the canonical read-only many-element view: a `const` array's `as_span()` and range slices yield it, a writable `span[T]` widens to it, and the reverse conversion, writes, editable methods, `ref_of`/`ptr_of`, and `ref`/`span` parameters are rejected. PeekTea's EXIF reader takes `const_span[ubyte]`; its const lookup tables still iterate with `for`, and the decoy renderer keeps runtime content tables in `var` because `draw_lines` takes `span[str]`. See *Workarounds kept in the app*. |

### Browsing pass

The navigator implementation sharpened finding 11 and exposed two more library
traps and one app bug:

- **Resolved in 0.29.8: `ref[str_buffer[N]]` methods.** Calling `label.assign`
  or `label.append` through a `ref[str_buffer[N]]` parameter used to emit
  undeclared `*_ref_assign` / `*_ref_append` helpers. The builtin method
  dispatch now unwraps `ref`/`own` and dereferences the receiver; the same pass
  fixed `atomic[T]`, `array.as_span()`, `simd.with()`, and struct `.with()`.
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

The eight fixed defects have reproductions below; the remaining workarounds are
listed at the end.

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

### 8. JPEG on the vendored raylib build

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

### 11. Builtin method through a `ref` receiver

```milk-tea
function fill(buffer: ref[str_buffer[32]]) -> void:
    buffer.assign("hello")
    buffer.append_format(f" #{42}")

function main() -> int:
    var buffer: str_buffer[32]
    fill(ref_of(buffer))
    return 0
```

`mtc check -Werror` printed `checked ...` and exited 0. `mtc build` emitted:

```c
strbuf_ref_ref_assign(buffer, mt_str_lit_1);
strbuf_ref_ref_append_format(buffer, __mt_fmt_str_1);
```

and the C compiler reported implicit declarations. The same shape failed for
`atomic[T].add/load`, `ref[array].as_span()`, `simd.with()`, and struct
`.with()`. The manual says method calls auto-dereference `ref[T]`; the builtin
dispatch was checking the literal receiver type only.

### 13. Unresolved annotation type accepted

While adding the shelf, `model.mt` declared a wrapper returning
`Option[string.String]` but did not import `std.string`. `mtc check -Werror`
passed. The C backend emitted `std_option_Option_error` for the wrapper and
`cc` failed:

```text
error: incompatible types when returning type
'std_option_Option_std_string_String' but 'std_option_Option_error' was expected
```

The three-file repro is a module with a function returning
`Option[string.String]`, a wrapper module that returns that function's result
without importing `std.string`, and a caller. The wrapper's generated C
prototype is `Option_error`. Adding `import std.string as string` to the wrapper
makes it `Option_std_string_String`.

The checker should report an unresolved named type in a return annotation (and
in a field/parameter annotation) instead of substituting `error`.  The app side
is correct now, and 0.30.2 reports `unknown module <alias> in type <name>`;
reflection meta-variables stay exempt.  The regression is
`test/mt/diagnostics/unresolved_annotation_type.mt`.

## Resolutions

### 0.34.6

Toolchain pin; no new PeekTea defect.

- 0.34.4 adds streaming `Sha256` and sequential `fs.File` reads; 0.34.5
  compiles raylib's bundled GLFW into the vendored build so no system GLFW
  package is needed; 0.34.6 fixes named-constant `match` lowering, mutable
  `str_buffer[N]` foreign arguments behind `ref[T]`, and literal-brace
  f-strings.
- PeekTea compiles, passes 11 test files / 89 tests, and passes the
  hidden-window UI tour on the pin.

### 0.34.3

Local app shell and rich input snapshot; no new PeekTea defect.

- Milk Tea 0.33.0 removed `std.app` and reduced `std.input` to digital state
  only. PeekTea now carries the fixed-timestep shell and rich input snapshot in
  `src/app_shell.mt` and `src/input_state.mt`.
- 0.34.3 also fixes `std.crypto`, `std.io`, and the `mtc test` isolation
  defects. PeekTea's checks, 11 test files / 89 tests, and hidden-window UI tour
  pass on the pin.

### 0.31.0

Read-only views; resolves finding 14's open design question.

- **`const_span[T]`.** A `const` array's `as_span()` and range slices now yield
  the read-only view; a writable `span[T]` widens to it. Storing a
  `const_span` in a `span`, writing through it, editable methods,
  `ref_of`/`ptr_of`, `ref`/`span` parameters, and `get(const_ptr)` are
  rejected with specific diagnostics. `str.as_byte_span` returns
  `const_span[ubyte]`.
- **Finding 14 (app side).** `src/core/exif.mt` takes `const_span[ubyte]`; the
  mutable span built over a decoded JPEG widens at the call. The const lookup
  tables still iterate with `for`, and the decoy content tables remain in
  module `var` for `draw_lines`' `span[str]` parameter.
- **Release contract.** The 0.31.0 compiler links OpenSSL 3
  (`libssl.so.3`/`libcrypto.so.3`) and needs glibc 2.38, replacing the
  OpenSSL 4 link in 0.30.3. Arch/Manjaro need the `openssl-3` compat package.

### 0.30.3

Diagnostic precision; no new PeekTea defect.

- **Finding 14, diagnostics.** `const X.as_span()` and a range slice over a
  `const` array now say to iterate with `for` or keep a runtime view in `var`
  storage.  The language-design document records a read-only span
  (`span[const T]` / `ro_span[T]`) as an open design question rather than an
  implied capability.
- **Checker precision.** The reflection exemption in the 0.30.2 annotation
  diagnostic is now per loop binding, so an ordinary typo inside an
  `inline for` body reports again.
- **Check output.** `mtc check <dir>` reports a module error once across the
  operands, and `--format json` no longer crashes on a multi-file package that
  produces a diagnostic.

### 0.30.2

- **Finding 13.** `resolve_named` now reports `unknown module <alias> in type
  <name>` when a dotted type name's first component is not an import alias.
  The alias map is collected from the module's imports before analysis, so an
  absent alias is a typo rather than a load-order artefact.  Nested
  `Parent.Nested` types are registered under their dotted name and resolve
  before that arm.  Reflection meta-variables (`field.type` inside an
  `inline for field in fields_of(T)`) are the one legitimate dotted name with
  no import alias: loops over `fields_of`/`members_of`/`attributes_of` or a
  handle-typed collection raise `reflection_depth` for the body, so the
  per-element compile-time pass still owns that resolution.
- **Finding 14 (app side).** The const-array span rejections are the intended
  rule.  `is_supported_image` and the font fallback iterate their `const`
  tables with `for`; the decoy content tables are module `var` because the
  renderer reads them through `span[str]`.  No read-only span type exists yet.

The fixed-array `.len` diagnostic also now recommends `N` directly, or
`as_span().len` on mutable storage, instead of suggesting a span over `const`
storage.

### 0.29.9

Compiler-repository format/lint hygiene release; no PeekTea defect. The compiler
tree now has a 917-file formatter baseline, a checked-in `.mt-lint.yml` default,
safe lint fixes, config-isolated linter tests, and the `format_lint` gate. The
toolchain pin moved to exercise the release; PeekTea's checks and UI tour pass
unchanged.

### 0.29.8

- **Finding 11.** The builtin receiver predicates now unwrap `ref` and `own`
  (`is_str_buffer_type`, `is_atomic_type`, `is_array_receiver_type`,
  `is_simd_receiver_type`), and the lowerings dereference the receiver before
  using its value or address (`lower_atomic_method` uses the ref itself as the
  atomic address; `lower_array_as_span`, `lower_simd_with_call`, and
  `lower_with_call` copy the referent). The member-access dispatch now uses the
  receiver predicates, so the builtin methods follow the same auto-deref rule
  as ordinary methods.
- **Docs.** `std.path.extension` now states that it includes the leading dot;
  `std.str.slice` now states that both the start and the resulting end must be
  UTF-8 boundaries. Both were discoverability traps recorded in this file.
- **Tests.** `fmt_test.mt` exercises every `str_buffer` method through a
  `ref[str_buffer[64]]`; `atomic_test.mt` covers store/add/sub/exchange/
  compare_exchange/load through a ref; `ref_array_test.mt` covers
  `ref[array].as_span()`; a new `simd_test.mt` covers `simd.with` through a
  ref; `with_alias_test.mt` covers struct `.with()` through a ref.

Validation:

- `test/mt`: 175/175 files, 0 failed.
- `projects/mtc`: 23/23 files, 0 failed.
- `tools/bootstrap.sh`: stage2.c == stage3.c, self-test passed.
- `tools/gates.sh --diff HEAD --run`: dev build, dev tests, refactor guard
  (baseline refreshed for the added dispatch/deref lines), tools check, guard
  tests, bootstrap, `test_mt` 175/0, split build, watch smoke, examples 318/0,
  strict-types census 0, conformance 83/83, `golden_cli` 231/231,
  `golden_diag` 546 files differ=0, `golden_lint` 730 files differ=0,
  `golden_format` 961 files × 3 modes differ=0 (6 new files unrecorded).
- `tools/release.sh --version 0.29.8 --refresh-seed`: artifact
  `dist/mtc-0.29.8-linux-x86_64.tar.gz` (**4,035,238 B**, sha256
  `8f678609...ea94d1b`), refreshed seed, `release_smoke` passed.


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
  built PeekTea from a root with no `third_party/`; it fetched raylib and libuv
  into the install root and the app ran the full UI tour.

### Workarounds kept in the app

- Finding 4: `ui/draw.mt` sets `styles_ready` and calls `configure_styles()` on
  the first drawn frame.
- Finding 5: Raygui labels and the help text stay ASCII (`|`, `-`). The
  navigator loads a 20-pixel Inter/DejaVu atlas and registers it with
  `GuiSetFont` for folder names and the status bar.
- Finding 6: `app.latch` extends the conventional latch with Home/End/Page,
  F1/F12, and M; Enter/Backspace/Tab/D are already in
  `app_shell.latch_input` (formerly `std.app.latch_input`).
- Finding 12: `ui/theme.mt` draws the plain panel frame itself; the app never
  calls `GuiPanel` with an empty string.
- Finding 14: `is_supported_image` and `ui/font.try_default_paths` use `for`
  over their `const` tables; `ui/decoy.mt` keeps its content tables in module
  `var` storage (read-only by convention) because `draw_lines` takes a
  `span[str]`.  `exif.orientation` takes the 0.31.0 `const_span[ubyte]` view;
  the other tables are iterated in place or need a mutable span parameter.
- Raylib EXIF orientation: the vendored `ImageRotate(180)` corrupted a 2x2
  fixture in the orientation test (three pixels became black). `media/image_source.mt`
  applies orientation 3 as two `rotate_cw()` quarter turns; the other seven
  values use the direct flip/quarter-turn path. This is a third-party behavior,
  not an `mtc` defect.

## What went well

- `app_shell.run` (formerly `std.app.run`) supplied the window, fixed step,
  headless budget, and finish verdict exactly as documented. The hidden-window
  mode needed only `FLAG_WINDOW_HIDDEN` before `run`.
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
