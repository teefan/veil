## The folder navigator: breadcrumb, a full-width row list, the empty state, and
## the inline folder error.  It only reads the model; the app owns selection,
## folder changes, and double-click timing.

import model
import std.path as path
import std.raygui as gui
import std.raylib as rl
import std.str as text
import ui.font as font
import ui.layout as layout
import ui.theme as theme

## 48 bytes of a UTF-8 name fit a row at the minimum window width.
const NAME_BYTES: ptr_uint = 48
const BREADCRUMB_BYTES: ptr_uint = 32


## A UTF-8 prefix that never cuts a codepoint.  `str.slice` traps on a
## mid-codepoint bound, so walk back to a lead byte before slicing.
function utf8_prefix(value: str, max_bytes: ptr_uint) -> str:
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
function sanitize_buffer(data: ptr[char], length: ptr_uint) -> void:
    unsafe:
        var index: ptr_uint = 0
        while index < length:
            let value_byte = ubyte<-read(data + index)
            if value_byte < 32:
                read(data + index) = 32
            index += 1


function error_text(error: model.BrowseError) -> str:
    return match error:
        model.BrowseError.cannot_open: "CANNOT OPEN FOLDER"
        model.BrowseError.cannot_read: "CANNOT READ FOLDER"
        model.BrowseError.outside_root: "OUTSIDE ROOT"
        model.BrowseError.none: ""


function row_badge(viewer: ref[model.Viewer], row: int) -> str:
    if viewer.browse_is_parent(row):
        return "UP"
    if viewer.browse_directory_index(row) >= 0:
        return "DIR"
    if viewer.browse_image_index(row) >= 0:
        return "IMG"
    return ""


function row_glyph_color(
    viewer: ref[model.Viewer],
    row: int,
    selected: bool,
) -> rl.Color:
    if (
        selected
        or viewer.browse_is_parent(row)
        or viewer.browse_directory_index(row) >= 0
    ):
        return theme.ACCENT
    return theme.MUTED


## Draw the row type from primitives: an up chevron for the parent, a folder
## for directories, and a small picture frame for images.  Letters ("D", "I")
## read as stray text at this size, especially next to a filename-free row.
function draw_row_glyph(
    viewer: ref[model.Viewer],
    row: int,
    rect: rl.Rectangle,
    selected: bool,
) -> void:
    let color = row_glyph_color(ref_of(viewer), row, selected)
    let x = int<-rect.x + 12
    let y = int<-rect.y + 8
    if viewer.browse_is_parent(row):
        rl.draw_line_ex(
            rl.Vector2(x = x + 3.0, y = y + 15.0),
            rl.Vector2(x = x + 10.0, y = y + 6.0),
            2.0,
            color,
        )
        rl.draw_line_ex(
            rl.Vector2(x = x + 10.0, y = y + 6.0),
            rl.Vector2(x = x + 17.0, y = y + 15.0),
            2.0,
            color,
        )
    else if viewer.browse_directory_index(row) >= 0:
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
    else:
        rl.draw_rectangle_rounded_lines_ex(
            rl.Rectangle(
                x = x + 1.0,
                y = y + 4.0,
                width = 17.0,
                height = 13.0,
            ),
            0.12,
            3,
            2.0,
            color,
        )
        rl.draw_circle(x + 6, y + 9, 1.5, color)
        rl.draw_line_ex(
            rl.Vector2(x = x + 3.0, y = y + 15.0),
            rl.Vector2(x = x + 9.0, y = y + 9.0),
            1.5,
            color,
        )
        rl.draw_line_ex(
            rl.Vector2(x = x + 9.0, y = y + 9.0),
            rl.Vector2(x = x + 15.0, y = y + 15.0),
            1.5,
            color,
        )


## The folder path under a click in the breadcrumb, or "" for a miss or the
## current segment.  The positions mirror `draw_header`.
public function breadcrumb_target(
    viewer: ref[model.Viewer],
    screen: layout.Layout,
    pointer: vec2,
) -> str:
    let x = screen.browse.x + 14.0
    let y = screen.browse.y + 12.0
    let root_label = if viewer.folder.is_system_root(): "SYSTEM" else: "ROOT"
    let root_width = font.measure(root_label, 20.0)
    if point_in(x, y, root_width, pointer):
        return viewer.folder.root.as_str()

    let current = viewer.folder.folder.as_str()
    let root = viewer.folder.root.as_str()
    if current.equal(root):
        return ""
    var cursor = x + root_width + 8.0
    cursor += rl.measure_text("/", 20) + 8.0
    let parent = path.dirname(current)
    if not parent.equal(root):
        var parent_name: str_buffer[192]
        let parent_raw = path.basename(parent)
        let parent_prefix = utf8_prefix(parent_raw, BREADCRUMB_BYTES)
        parent_name.assign(parent_prefix)
        if parent_prefix.len < parent_raw.len:
            parent_name.append("...")
        cursor += rl.measure_text("...", 20) + 8.0
        cursor += rl.measure_text("/", 20) + 8.0
        if point_in(cursor, y, font.measure(parent_name.as_str(), 20.0), pointer):
            return parent
    return ""


function point_in(x: float, y: float, width: float, pointer: vec2) -> bool:
    return (
        pointer.x >= x
        and pointer.x < x + width
        and pointer.y >= y
        and pointer.y < y + 24.0
    )


public function draw(viewer: ref[model.Viewer], screen: layout.Layout) -> void:
    gui.panel(screen.browse, "")
    draw_header(ref_of(viewer), screen)
    let row_count = viewer.browse_row_count()
    var row: int = 0
    while row < screen.browse_rows:
        let index = viewer.browse_scroll + row
        if index >= row_count:
            break
        draw_row(ref_of(viewer), screen, row, index)
        row += 1
    if row_count > screen.browse_rows:
        draw_scrollbar(screen, viewer.browse_scroll, row_count)
    draw_empty_state(ref_of(viewer), screen)
    draw_error(ref_of(viewer), screen)


function draw_header(viewer: ref[model.Viewer], screen: layout.Layout) -> void:
    let x = screen.browse.x + 14.0
    let y = screen.browse.y + 12.0
    let root_label = if viewer.folder.is_system_root(): "SYSTEM" else: "ROOT"
    font.draw(root_label, x, y, 20.0, theme.ACCENT)
    var cursor = x + font.measure(root_label, 20.0)

    let current = viewer.folder.folder.as_str()
    let root = viewer.folder.root.as_str()
    if not current.equal(root):
        let current_raw = path.basename(current)
        var current_name: str_buffer[192]
        let current_prefix = utf8_prefix(current_raw, BREADCRUMB_BYTES)
        current_name.assign(current_prefix)
        if current_prefix.len < current_raw.len:
            current_name.append("...")
        sanitize_buffer(unsafe: ptr[char]<-current_name.as_cstr(), current_name.len())
        let parent = path.dirname(current)
        let has_parent = not parent.equal(root)
        cursor += 8.0
        rl.draw_text("/", int<-cursor, int<-y, 20, theme.MUTED)
        cursor += rl.measure_text("/", 20) + 8.0
        if has_parent:
            let parent_raw = path.basename(parent)
            var parent_name: str_buffer[192]
            let parent_prefix = utf8_prefix(parent_raw, BREADCRUMB_BYTES)
            parent_name.assign(parent_prefix)
            if parent_prefix.len < parent_raw.len:
                parent_name.append("...")
            sanitize_buffer(unsafe: ptr[char]<-parent_name.as_cstr(), parent_name.len())
            rl.draw_text("...", int<-cursor, int<-y, 20, theme.DIM)
            cursor += rl.measure_text("...", 20) + 8.0
            rl.draw_text("/", int<-cursor, int<-y, 20, theme.MUTED)
            cursor += rl.measure_text("/", 20) + 8.0
            font.draw(parent_name.as_str(), cursor, y, 20.0, theme.MUTED)
            cursor += font.measure(parent_name.as_str(), 20.0) + 8.0
            rl.draw_text("/", int<-cursor, int<-y, 20, theme.MUTED)
            cursor += rl.measure_text("/", 20) + 8.0
        font.draw(current_name.as_str(), cursor, y, 20.0, theme.TEXT)

    # The second header line carries the counts and skip summary.  Keeping it
    # below the 20-pixel breadcrumb means a long name can never run into it,
    # and an inline error can sit on the left of the same line.
    var counts: str_buffer[160]
    counts.assign_format(
        f"#{viewer.folder.directory_count()} DIR  #{viewer.folder.image_count()} IMG"
    )
    if viewer.folder.recursive and viewer.browse_error == model.BrowseError.none:
        counts.append("  RECURSIVE")
    if viewer.folder.skipped_non_utf8 > 0:
        counts.append_format(f"  #{int<-viewer.folder.skipped_non_utf8} skipped")
    if viewer.folder.skipped_unreadable > 0:
        counts.append_format(
            f"  #{int<-viewer.folder.skipped_unreadable} unreadable"
        )
    let counts_width = rl.measure_text(counts.as_str(), 10)
    rl.draw_text(
        counts.as_str(),
        int<-screen.browse.x + int<-screen.browse.width - 14 - counts_width,
        int<-screen.browse.y + 38,
        10,
        theme.MUTED,
    )


function draw_row(
    viewer: ref[model.Viewer],
    screen: layout.Layout,
    visible_row: int,
    row: int,
) -> void:
    let rect = screen.browse_row_rect(visible_row)
    let selected = row == viewer.browse_selected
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

    draw_row_glyph(ref_of(viewer), row, rect, selected)

    var label: str_buffer[192]
    if viewer.browse_is_parent(row):
        label.assign("..")
    else:
        let directory_index = viewer.browse_directory_index(row)
        if directory_index >= 0:
            let name = viewer.folder.directory_name_at(directory_index)
            let prefix = utf8_prefix(name, NAME_BYTES)
            label.assign(prefix)
            if prefix.len < name.len:
                label.append("...")
            sanitize_buffer(unsafe: ptr[char]<-label.as_cstr(), label.len())
        else:
            let image_index = viewer.browse_image_index(row)
            label.assign_format(f"#{image_index + 1}")
            label.append(" ")
            label.append(viewer.folder.extension_at(image_index))
    font.draw(
        label.as_str(),
        rect.x + 44.0,
        rect.y + 7.0,
        20.0,
        if selected: theme.ACCENT else: theme.TEXT,
    )
    let badge = row_badge(ref_of(viewer), row)
    let badge_width = rl.measure_text(badge, 10)
    rl.draw_text(
        badge,
        int<-rect.x + int<-rect.width - 14 - badge_width,
        int<-rect.y + 12,
        10,
        if selected: theme.ACCENT else: theme.DIM,
    )


function draw_scrollbar(
    screen: layout.Layout,
    first: int,
    count: int,
) -> void:
    let track_top = screen.browse_row_rect(0).y + 4.0
    let track = rl.Rectangle(
        x = screen.browse.x + screen.browse.width - 7.0,
        y = track_top,
        width = 3.0,
        height = screen.browse.y + screen.browse.height - track_top - 8.0,
    )
    rl.draw_rectangle_rec(track, theme.PANEL_RAISED)
    var fraction = float<-screen.browse_rows / float<-count
    if fraction > 1.0:
        fraction = 1.0
    var thumb_height = track.height * fraction
    if thumb_height < 24.0:
        thumb_height = 24.0
    let max_first = count - screen.browse_rows
    var progress = 0.0
    if max_first > 0:
        progress = float<-first / float<-max_first
    let thumb = track.with(
        y = track.y + (track.height - thumb_height) * progress,
        height = thumb_height,
    )
    rl.draw_rectangle_rec(thumb, theme.ACCENT)


function draw_empty_state(
    viewer: ref[model.Viewer],
    screen: layout.Layout,
) -> void:
    if viewer.folder.image_count() > 0 or viewer.folder.directory_count() > 0:
        return
    # Center the block in the list area under the header.  The parent row, when
    # present, stays at the top like a normal row.
    let list_top = screen.browse_row_rect(viewer.browse_parent_offset()).y
    let list_bottom = screen.browse.y + screen.browse.height
    let center_x = screen.browse.x + screen.browse.width * 0.5
    let text_y = list_top + (list_bottom - list_top) * 0.5 - 24.0
    let title = "EMPTY FOLDER"
    let hint = if viewer.browse_has_parent():
        "BACKSPACE: UP"
    else:
        "NO SUBFOLDERS OR IMAGES"
    let title_width = font.measure(title, 20.0)
    let hint_width = font.measure(hint, 20.0)
    font.draw(title, center_x - title_width * 0.5, text_y, 20.0, theme.MUTED)
    font.draw(
        hint, center_x - hint_width * 0.5, text_y + 28.0, 20.0, theme.DIM
    )


function draw_error(viewer: ref[model.Viewer], screen: layout.Layout) -> void:
    if viewer.browse_error == model.BrowseError.none:
        return
    let text_value = error_text(viewer.browse_error)
    let x = int<-screen.browse.x + 14
    let y = int<-screen.browse.y + 32
    # A warning bar and 20-pixel text make the refused target obvious without
    # stealing the right-aligned count line.
    rl.draw_rectangle(x, y + 2, 3, 18, theme.WARNING)
    rl.draw_text(text_value, x + 12, y, 20, theme.WARNING)
