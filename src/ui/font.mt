## Unicode text for the navigator.
##
## The navigator loads one real TTF after `InitWindow` at the exact 20-pixel row
## size, draws names with `draw_text_ex`, and registers the same font with Raygui
## for the status bar.  The top bar, filmstrip labels, and help keep Raylib's
## pixel font.  Raylib silently returns the default font when a file is
## unsupported (a `.ttc` collection, for example), and `is_font_valid` still
## reports true; a candidate is accepted only when the loaded base size matches
## the request.

import std.env as env
import std.raygui as gui
import std.raylib as rl
import std.string as string
import std.str as text

## The atlas is built at the exact 20-pixel row size.  Drawing a 32-pixel
## atlas at 20 pixels scales by 0.625 and does not stay pixel-perfect.
const FONT_ATLAS_SIZE: int = 20
const CODEPOINT_CAPACITY: int = 512

## Prefer the user's Inter install, then the system variable Inter, then DejaVu.
## `Inter.ttc` is deliberately absent: raylib cannot open a font collection and
## silently replaces it with the default font.
const SYSTEM_FONTS: array[str, 3] = array[str, 3](
    "/usr/share/fonts/inter/InterVariable.ttf",
    "/usr/share/fonts/TTF/DejaVuSans.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
)


struct UiFont:
    font: rl.Font
    ready: bool
    valid: bool

var ui_font: UiFont


## Fill ASCII, Latin-1, Latin Extended-A, Vietnamese, and the punctuation the
## UI uses.  Returns the codepoint count.
function fill_codepoints(codepoints: ref[array[int, CODEPOINT_CAPACITY]]) -> int:
    var count: int = 0
    var value: int = 32
    while value <= 126:
        read(codepoints)[count] = value
        count += 1
        value += 1
    value = 160
    while value <= 383:
        read(codepoints)[count] = value
        count += 1
        value += 1
    value = 7840
    while value <= 7929:
        read(codepoints)[count] = value
        count += 1
        value += 1
    value = 0x2013
    while value <= 0x2026:
        read(codepoints)[count] = value
        count += 1
        value += 1
    return count


## Try one path.  The default-font fallback has base size 10, so a matching base
## size is the reliable "the requested file loaded" signal.
function try_load(path: str, codepoints: ptr[int], count: int) -> bool:
    if ui_font.valid:
        return true
    let candidate = rl.load_font_ex(path, FONT_ATLAS_SIZE, codepoints, count)
    if candidate.baseSize != FONT_ATLAS_SIZE or candidate.glyphCount <= 0:
        return false
    rl.set_texture_filter(
        candidate.texture, rl.TextureFilter.TEXTURE_FILTER_POINT
    )
    ui_font.font = candidate
    ui_font.valid = true
    # Let Raygui use the same 20-pixel TTF for the status bar instead of its
    # 10-pixel bitmap font scaled to the 20-pixel TEXT_SIZE.
    gui.set_font(candidate)
    return true


## Load the font once, after the window exists.  An unavailable font is not
## fatal: names still draw through the default font.
public function ensure() -> void:
    if ui_font.ready:
        return
    ui_font.ready = true

    var codepoints: array[int, CODEPOINT_CAPACITY]
    let count = fill_codepoints(ref_of(codepoints))
    let codepoint_ptr = ptr_of(codepoints[0])

    match env.get("PEEKTEA_FONT"):
        Option.some as value:
            if value.value.len > 0:
                if try_load(value.value, codepoint_ptr, count):
                    return
        Option.none:
            pass

    # Keep the pre-rename override working for existing setups.
    match env.get("VEIL_FONT"):
        Option.some as value:
            if value.value.len > 0:
                if try_load(value.value, codepoint_ptr, count):
                    return
        Option.none:
            pass

    match env.home():
        Option.some as value:
            var path = string.String.create()
            defer: path.release()
            path.assign(value.value)
            path.append("/.local/share/fonts/Inter/Inter-Regular.ttf")
            if try_load(path.as_str(), codepoint_ptr, count):
                return
        Option.none:
            pass

    for font_path in SYSTEM_FONTS:
        if try_load(font_path, codepoint_ptr, count):
            return


## Unload at shutdown, after the window has no more frames to draw.
public function release() -> void:
    if ui_font.valid:
        gui.set_font(rl.get_font_default())
        rl.unload_font(ui_font.font)
    ui_font = UiFont()


## Draw UTF-8 text at 20-ish pixels.  The default-font fallback is safe for the
## ASCII labels and misrenders accents, which is the best a missing TTF allows.
public function draw(
    value: str,
    x: float,
    y: float,
    size: float,
    color: rl.Color,
) -> void:
    if ui_font.valid:
        rl.draw_text_ex(
            ui_font.font, value, rl.Vector2(x = x, y = y), size, 1.0, color
        )
    else:
        # The default font is ASCII.  Keep one `?` per non-ASCII codepoint so a
        # missing TTF degrades to readable placeholder text, not a broken row.
        var fallback: str_buffer[256]
        var index: ptr_uint = 0
        while index < value.len and fallback.len() < 248:
            let value_byte = value.byte_at(index)
            if value_byte < 128:
                fallback.append(value.slice(index, 1))
                index += 1
            else:
                fallback.append("?")
                index += 1
                while index < value.len and text.utf8_continuation_byte(
                    value.byte_at(index)
                ):
                    index += 1
        rl.draw_text(fallback.as_str(), int<-x, int<-y, int<-size, color)


public function measure(value: str, size: float) -> float:
    if ui_font.valid:
        return rl.measure_text_ex(ui_font.font, value, size, 1.0).x
    return rl.measure_text(value, int<-size)
