## The saved-folder shelf: a full-width list of folder names with a short parent
## label.  It draws no image pixels and no absolute path.  The app owns the
## source switch, opening, removal, and the session undo.

import model
import std.raylib as rl
import ui.font as font
import ui.layout as layout
import ui.list as list_view
import ui.theme as theme

## Parent labels are secondary and may be shorter than a row name.
const PARENT_BYTES: ptr_uint = 24


function error_text(error: model.ShelfError) -> str:
    return match error:
        model.ShelfError.cannot_open: "CANNOT OPEN FOLDER"
        model.ShelfError.cannot_read: "CANNOT READ FOLDER"
        model.ShelfError.outside_root: "OUTSIDE ROOT"
        model.ShelfError.bad_file: "SHELF FILE DAMAGED - READ ONLY"
        model.ShelfError.newer_file: "SHELF NEEDS A NEWER PEEK TEA"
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
        list_view.draw_scrollbar(screen, viewer.shelf.scroll, row_count)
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
    list_view.draw_header_counts(screen, counts.as_str())


function draw_row(
    viewer: ref[model.Viewer],
    screen: layout.Layout,
    visible_row: int,
    index: int,
) -> void:
    let rect = screen.browse_row_rect(visible_row)
    let selected = index == viewer.shelf.selected
    list_view.draw_row_frame(rect, selected)

    list_view.draw_folder_glyph(
        rect, if selected: theme.ACCENT else: theme.MUTED
    )
    list_view.draw_name_label(
        viewer.shelf_name_at(index),
        list_view.ROW_NAME_BYTES,
        rect,
        selected,
    )

    if viewer.shelf_missing_at(index):
        list_view.draw_row_badge(rect, "MISSING", theme.WARNING)
    else:
        let parent = viewer.shelf_parent_label_at(index)
        if parent.len > 0:
            let prefix_parent = list_view.utf8_prefix(parent, PARENT_BYTES)
            var parent_label: str_buffer[96]
            parent_label.assign(prefix_parent)
            if prefix_parent.len < parent.len:
                parent_label.append("...")
            list_view.sanitize_buffer(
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
    let hint = "PRESS V OR SAVE IN A FOLDER"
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
