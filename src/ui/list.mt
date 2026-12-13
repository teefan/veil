## Shared full-width list chrome for the folder navigator and the shelf.
##
## Both lists use the same row frame, folder glyph, right-aligned counts, UTF-8
## display label, scrollbar, and hit testing.  Keeping that grammar here means a
## row looks identical in either source and the two views cannot drift.

import core.mosaic as mosaic
import std.raylib as rl
import std.str as text
import ui.font as font
import ui.layout as layout
import ui.theme as theme

## Display budget for a row's folder name, in UTF-8 bytes.
public const ROW_NAME_BYTES: ptr_uint = 48


## A UTF-8 prefix that never cuts a codepoint.  `str.slice` traps on a
## mid-codepoint bound, so walk back to a lead byte before slicing.
public function utf8_prefix(value: str, max_bytes: ptr_uint) -> str:
    if value.len <= max_bytes:
        return value
    var end = max_bytes
    while end > 0 and text.utf8_continuation_byte(value.byte_at(end)):
        end -= 1
    return value.slice(0, end)


## Linux allows control bytes in folder names.  A raw newline would break the row
## layout, so replace every byte below 0x20 with a space in the display copy.
## `str_buffer` exposes its writable bytes through `as_cstr`; the pointer is
## borrowed from the local buffer and lives for this call.
public function sanitize_buffer(data: ptr[char], length: ptr_uint) -> void:
    unsafe:
        var index: ptr_uint = 0
        while index < length:
            let value_byte = ubyte<-read(data + index)
            if value_byte < 32:
                read(data + index) = 32
            index += 1


## Selected or unselected row background and separator.
public function draw_row_frame(rect: rl.Rectangle, selected: bool) -> void:
    if selected:
        rl.draw_rectangle_rounded(rect, 0.15, 4, theme.PANEL_RAISED)
        rl.draw_rectangle_rounded_lines_ex(rect, 0.15, 4, 1.0, theme.ACCENT)
    else:
        rl.draw_line(
            int<-rect.x,
            int<-rect.y + int<-rect.height - 1,
            int<-rect.x + int<-rect.width,
            int<-rect.y + int<-rect.height - 1,
            theme.LINE,
        )


## A folder outline, small enough to match the navigator's row glyphs.
public function draw_folder_glyph(rect: rl.Rectangle, color: rl.Color) -> void:
    let x = int<-rect.x + 12
    let y = int<-rect.y + 8
    rl.draw_rectangle(x + 1, y + 4, 7, 3, color)
    rl.draw_rectangle_rounded_lines_ex(
        rl.Rectangle(
            x = x + 1.0,
            y = y + 7.0,
            width = 17.0,
            height = 10.0,
        ),
        0.15,
        3,
        2.0,
        color,
    )


## A row's primary label at the shared 44-pixel text column.
public function draw_row_text(
    value: str,
    rect: rl.Rectangle,
    selected: bool,
) -> void:
    font.draw(
        value,
        rect.x + 44.0,
        rect.y + 7.0,
        20.0,
        if selected: theme.ACCENT else: theme.TEXT,
    )


## A row's folder name, clipped at a UTF-8 boundary and sanitized.
public function draw_name_label(
    name: str,
    max_bytes: ptr_uint,
    rect: rl.Rectangle,
    selected: bool,
) -> void:
    var label: str_buffer[192]
    let prefix = utf8_prefix(name, max_bytes)
    label.assign(prefix)
    if prefix.len < name.len:
        label.append("...")
    sanitize_buffer(unsafe: ptr[char]<-label.as_cstr(), label.len())
    draw_row_text(label.as_str(), rect, selected)


## A right-aligned 10-pixel badge such as `DIR`, `IMG`, or `MISSING`.
public function draw_row_badge(
    rect: rl.Rectangle,
    text: str,
    color: rl.Color,
) -> void:
    let badge_width = rl.measure_text(text, 10)
    rl.draw_text(
        text,
        int<-rect.x + int<-rect.width - 14 - badge_width,
        int<-rect.y + 12,
        10,
        color,
    )


## The right-aligned 10-pixel count line under a list header.
public function draw_header_counts(screen: layout.Layout, counts: str) -> void:
    let counts_width = rl.measure_text(counts, 10)
    rl.draw_text(
        counts,
        int<-screen.browse.x + int<-screen.browse.width - 14 - counts_width,
        int<-screen.browse.y + 38,
        10,
        theme.MUTED,
    )


## The navigator/shelf scrollbar sits just inside the list panel.
function list_track(screen: layout.Layout) -> rl.Rectangle:
    let track_top = screen.browse_row_rect(0).y + 4.0
    return rl.Rectangle(
        x = screen.browse.x + screen.browse.width - 7.0,
        y = track_top,
        width = 3.0,
        height = screen.browse.y + screen.browse.height - track_top - 8.0,
    )


## Draw a scrollbar in an arbitrary track.  The filmstrip passes its rail track;
## the lists use `list_track`.  `visible_rows` is how many rows fit.
public function draw_track_scrollbar(
    track: rl.Rectangle,
    first: int,
    visible_rows: int,
    count: int,
) -> void:
    if count <= 0 or visible_rows <= 0:
        return
    rl.draw_rectangle_rec(track, theme.PANEL_RAISED)
    var fraction = float<-visible_rows / float<-count
    if fraction > 1.0:
        fraction = 1.0
    var thumb_height = track.height * fraction
    if thumb_height < 24.0:
        thumb_height = 24.0
    let max_first = count - visible_rows
    var progress = 0.0
    if max_first > 0:
        progress = float<-first / float<-max_first
    let thumb = track.with(
        y = track.y + (track.height - thumb_height) * progress,
        height = thumb_height,
    )
    rl.draw_rectangle_rec(thumb, theme.ACCENT)


## The navigator/shelf scrollbar.
public function draw_scrollbar(screen: layout.Layout, first: int, count: int) -> void:
    draw_track_scrollbar(list_track(screen), first, screen.browse_rows, count)


## The list row under `pointer`, or -1.  `scroll` is the first visible row;
## `count` is the total row count.
public function row_at_pointer(
    screen: layout.Layout,
    scroll: int,
    count: int,
    pointer: vec2,
) -> int:
    var row: int = 0
    while row < screen.browse_rows:
        let index = scroll + row
        if index >= count:
            break
        let rect = screen.browse_row_rect(row)
        if mosaic.rect_contains(
            mosaic.Rect(
                x = rect.x,
                y = rect.y,
                width = rect.width,
                height = rect.height,
            ),
            pointer.x,
            pointer.y,
        ):
            return index
        row += 1
    return -1
