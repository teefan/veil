## The saved-folder shelf: a full-width list of folder names with a short parent
## label.  It draws no image pixels and no absolute path.  The app owns the
## source switch, opening, removal, and the session undo.

import model
import std.raylib as rl
import std.str as text
import ui.font as font
import ui.layout as layout
import ui.theme as theme

## The same row budget as the navigator, so both lists read at one text size.
const NAME_BYTES: ptr_uint = 48
const PARENT_BYTES: ptr_uint = 24


function utf8_prefix(value: str, max_bytes: ptr_uint) -> str:
    if value.len <= max_bytes:
        return value
    var end = max_bytes
    while end > 0 and text.utf8_continuation_byte(value.byte_at(end)):
        end -= 1
    return value.slice(0, end)


function sanitize_buffer(data: ptr[char], length: ptr_uint) -> void:
    unsafe:
        var index: ptr_uint = 0
        while index < length:
            let value_byte = ubyte<-read(data + index)
            if value_byte < 32:
                read(data + index) = 32
            index += 1


function error_text(error: model.ShelfError) -> str:
    return match error:
        model.ShelfError.cannot_open: "CANNOT OPEN FOLDER"
        model.ShelfError.cannot_read: "CANNOT READ FOLDER"
        model.ShelfError.outside_root: "OUTSIDE ROOT"
        model.ShelfError.bad_file: "SHELF FILE DAMAGED - READ ONLY"
        model.ShelfError.newer_file: "SHELF NEEDS A NEWER VEIL"
        model.ShelfError.disabled: "SHELF DISABLED"
        model.ShelfError.none: ""


public function draw(viewer: ref[model.Viewer], screen: layout.Layout) -> void:
    theme.panel(screen.browse)
    draw_header(ref_of(viewer), screen)
    let row_count = viewer.shelf_count()
    var row: int = 0
    while row < screen.browse_rows:
        let index = viewer.shelf.scroll + row
        if index >= row_count:
            break
        draw_row(ref_of(viewer), screen, row, index)
        row += 1
    if row_count > screen.browse_rows:
        draw_scrollbar(screen, viewer.shelf.scroll, row_count)
    draw_empty_state(ref_of(viewer), screen)
    draw_error(ref_of(viewer), screen)


function draw_header(viewer: ref[model.Viewer], screen: layout.Layout) -> void:
    let x = screen.browse.x + 14.0
    let y = screen.browse.y + 12.0
    rl.draw_text("SHELF", int<-x, int<-y, 20, theme.ACCENT)

    var counts: str_buffer[64]
    if viewer.shelf_count() == 1:
        counts.assign("1 FOLDER")
    else:
        counts.assign_format(f"#{viewer.shelf_count()} FOLDERS")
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
    index: int,
) -> void:
    let rect = screen.browse_row_rect(visible_row)
    let selected = index == viewer.shelf.selected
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

    draw_folder_glyph(rect, selected)

    var label: str_buffer[192]
    let name = viewer.shelf_name_at(index)
    let prefix = utf8_prefix(name, NAME_BYTES)
    label.assign(prefix)
    if prefix.len < name.len:
        label.append("...")
    sanitize_buffer(unsafe: ptr[char]<-label.as_cstr(), label.len())
    font.draw(
        label.as_str(),
        rect.x + 44.0,
        rect.y + 7.0,
        20.0,
        if selected: theme.ACCENT else: theme.TEXT,
    )

    if viewer.shelf_missing_at(index):
        let badge = "MISSING"
        let badge_width = rl.measure_text(badge, 10)
        rl.draw_text(
            badge,
            int<-rect.x + int<-rect.width - 14 - badge_width,
            int<-rect.y + 12,
            10,
            theme.WARNING,
        )
    else:
        let parent = viewer.shelf_parent_label_at(index)
        if parent.len > 0:
            let prefix_parent = utf8_prefix(parent, PARENT_BYTES)
            var parent_label: str_buffer[96]
            parent_label.assign(prefix_parent)
            if prefix_parent.len < parent.len:
                parent_label.append("...")
            sanitize_buffer(
                unsafe: ptr[char]<-parent_label.as_cstr(), parent_label.len()
            )
            let parent_width = font.measure(parent_label.as_str(), 10.0)
            font.draw(
                parent_label.as_str(),
                rect.x + rect.width - 14.0 - parent_width,
                rect.y + 12.0,
                10.0,
                if selected: theme.ACCENT else: theme.DIM,
            )


## A folder outline, small enough to match the navigator's row glyphs.
function draw_folder_glyph(rect: rl.Rectangle, selected: bool) -> void:
    let color = if selected: theme.ACCENT else: theme.MUTED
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
    if viewer.shelf_count() > 0:
        return
    let list_top = screen.browse_row_rect(0).y
    let list_bottom = screen.browse.y + screen.browse.height
    let center_x = screen.browse.x + screen.browse.width * 0.5
    let text_y = list_top + (list_bottom - list_top) * 0.5 - 36.0
    let title = "SHELF EMPTY"
    let hint = "PRESS V IN A FOLDER TO SAVE IT"
    let promise = "THE SHELF REMEMBERS FOLDERS, NOT PHOTOS"
    font.draw(
        title,
        center_x - font.measure(title, 20.0) * 0.5,
        text_y,
        20.0,
        theme.MUTED,
    )
    font.draw(
        hint,
        center_x - font.measure(hint, 20.0) * 0.5,
        text_y + 32.0,
        20.0,
        theme.DIM,
    )
    font.draw(
        promise,
        center_x - font.measure(promise, 10.0) * 0.5,
        text_y + 62.0,
        10.0,
        theme.DIM,
    )


function draw_error(viewer: ref[model.Viewer], screen: layout.Layout) -> void:
    if viewer.shelf.error == model.ShelfError.none:
        return
    let message = error_text(viewer.shelf.error)
    let x = int<-screen.browse.x + 14
    let y = int<-screen.browse.y + 32
    rl.draw_rectangle(x, y + 2, 3, 18, theme.WARNING)
    rl.draw_text(message, x + 12, y, 20, theme.WARNING)
