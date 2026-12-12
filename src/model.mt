## The viewer model: the current folder, the selected image, the navigator row,
## the reveal state, the focus-lens zoom, and the session-only display settings.
## No Raylib and no file I/O.

import core.library as core_library
import core.mosaic as mosaic
import core.reveal as core_reveal
import core.scroll as scroll_ops

## The focus lens while revealed: one wheel notch is a quarter of a step.
public const MIN_REVEAL_ZOOM: float = 1.0
public const MAX_REVEAL_ZOOM: float = 3.0

const REVEAL_ZOOM_STEP: float = 0.25

## Which full-window mode the app is showing.
public enum ViewerMode: ubyte
    viewer = 0
    browse = 1

## Why the navigator could not open the requested folder.  Kept as an enum so
## the UI owns the text and the model owns no allocation.
public enum BrowseError: ubyte
    none = 0
    cannot_open = 1
    cannot_read = 2
    outside_root = 3

## What Enter or a double-click should do for the selected navigator row.
public enum BrowseAction: ubyte
    none = 0
    parent = 1
    directory = 2
    image = 3

public struct Viewer:
    ## The current folder and its navigation bound.
    folder: core_library.Library
    ## Index into the folder's sorted image list.
    selected: int
    ## First filmstrip item currently visible.
    scroll_first: int
    reveal: core_reveal.Reveal
    ## Focus-lens magnification while revealed; 1.0 when veiled.
    reveal_zoom: float
    ## Long-edge pixel count of the mosaic texture.
    mosaic_dim: int
    help_open: bool
    ## The fake terminal screen is covering the viewer.
    decoy: bool
    panic: bool
    mode: ViewerMode
    ## Selected row in the navigator; 0 is `..` when a parent exists.
    browse_selected: int
    ## First visible navigator row.
    browse_scroll: int
    browse_error: BrowseError


extending Viewer:
    public static function create(
        folder: core_library.Library,
        mosaic_dim: int,
        reveal_seconds: int,
    ) -> Viewer:
        var start_mode = ViewerMode.browse
        if folder.image_count() > 0:
            start_mode = ViewerMode.viewer
        return Viewer(
            folder = folder,
            selected = 0,
            scroll_first = 0,
            reveal = core_reveal.Reveal.create(reveal_seconds),
            reveal_zoom = MIN_REVEAL_ZOOM,
            mosaic_dim = mosaic.clamp_dim(mosaic_dim),
            help_open = false,
            decoy = false,
            panic = false,
            mode = start_mode,
            browse_selected = 0,
            browse_scroll = 0,
            browse_error = BrowseError.none,
        )

    public editable function release() -> void:
        this.folder.release()

    ## Replace the current folder.  The app scans the target first, drops every
    ## texture, and then adopts it; the old folder's paths are released here.
    public editable function adopt_folder(folder: core_library.Library) -> void:
        this.folder.release()
        this.folder = folder
        this.selected = 0
        this.scroll_first = 0
        this.browse_selected = 0
        this.browse_scroll = 0
        this.browse_error = BrowseError.none
        this.reveal.force_hide()
        this.reset_reveal_zoom()

    public function image_count() -> int:
        return this.folder.image_count()

    public function directory_count() -> int:
        return this.folder.directory_count()

    public function current_path() -> str:
        return this.folder.image_path_at(this.selected)

    public function current_extension() -> str:
        return this.folder.extension_at(this.selected)

    ## True when image navigation and settings changes are allowed.  While an
    ## image is revealed, the only accepted key is the panic key: letting the
    ## selection move under a held reveal would reveal the next image without a
    ## fresh double press.
    public function can_navigate() -> bool:
        return not this.reveal.revealed and not this.panic and not this.decoy

    ## Folder changes and Tab share the same rule.
    public function can_change_folder() -> bool:
        return not this.reveal.revealed and not this.panic and not this.decoy

    public editable function select(index: int) -> void:
        if this.image_count() == 0:
            this.selected = 0
            return
        this.selected = scroll_ops.clamp_selection(index, this.image_count())

    public editable function select_delta(delta: int) -> void:
        this.select(this.selected + delta)

    public editable function select_home() -> void:
        this.select(0)

    public editable function select_end() -> void:
        this.select(this.image_count() - 1)

    ## Focus a canonical image path.  Returns false when it is not in the folder.
    public editable function select_image_path(path_value: str) -> bool:
        let index = this.folder.image_index_of(path_value)
        if index < 0:
            return false
        this.select(index)
        return true

    public editable function cycle_mosaic() -> void:
        this.mosaic_dim = mosaic.next_dim(this.mosaic_dim)

    ## One wheel notch while revealed.  The range is [MIN_REVEAL_ZOOM,
    ## MAX_REVEAL_ZOOM]; a large touchpad delta clamps instead of escaping it.
    public editable function adjust_reveal_zoom(wheel: float) -> void:
        var next = this.reveal_zoom + wheel * REVEAL_ZOOM_STEP
        if next < MIN_REVEAL_ZOOM:
            next = MIN_REVEAL_ZOOM
        if next > MAX_REVEAL_ZOOM:
            next = MAX_REVEAL_ZOOM
        this.reveal_zoom = next

    public editable function reset_reveal_zoom() -> void:
        this.reveal_zoom = MIN_REVEAL_ZOOM

    ## True only when the wheel has magnified past the full-image 1x state.  At
    ## 1x the pane draws the sharp full image; above it the magnifier lens warps
    ## the focused region while the rest of the photo stays sharp.
    public function lens_active() -> bool:
        return this.reveal_zoom > MIN_REVEAL_ZOOM

    public editable function toggle_help() -> void:
        this.help_open = not this.help_open

    ## Enter the fake-terminal screen.  The caller drops textures; the model
    ## only records the mode and hides any reveal.
    public editable function begin_decoy() -> void:
        this.decoy = true
        this.reveal.force_hide()

    public editable function end_decoy() -> void:
        this.decoy = false

    public editable function begin_panic() -> void:
        this.panic = true
        this.reveal.force_hide()
        this.reset_reveal_zoom()

    # ---------------------------------------------------------- navigator

    public function is_browsing() -> bool:
        return this.mode == ViewerMode.browse

    ## Show the navigator without changing folders.  The current image row is
    ## selected so Tab round-trips feel stable.
    public editable function enter_browse() -> void:
        this.reveal.force_hide()
        this.reset_reveal_zoom()
        this.mode = ViewerMode.browse
        this.browse_scroll = 0
        this.browse_error = BrowseError.none
        if this.image_count() > 0:
            this.browse_selected = this.browse_row_for_image(this.selected)
        else:
            this.browse_selected = 0

    ## Return to the viewer.  A folder with no images stays in the navigator.
    ## The reveal is locked until the holding input is released, so a held Space
    ## cannot reveal the moment the viewer appears.
    public editable function enter_viewer() -> bool:
        if this.image_count() == 0:
            this.mode = ViewerMode.browse
            return false
        if this.mode == ViewerMode.viewer:
            return true
        let image_index = this.browse_image_index(this.browse_selected)
        let next_selected = if image_index >= 0: image_index else: this.selected
        this.select(next_selected)
        this.mode = ViewerMode.viewer
        this.reveal.lock(core_reveal.RevealLock.browse)
        this.reset_reveal_zoom()
        this.browse_error = BrowseError.none
        return true

    public function browse_has_parent() -> bool:
        return this.folder.can_go_up()

    public function browse_parent_offset() -> int:
        if this.browse_has_parent():
            return 1
        return 0

    public function browse_row_count() -> int:
        return (
            this.browse_parent_offset()
            + this.directory_count()
            + this.image_count()
        )

    public editable function browse_select(row: int) -> void:
        let count = this.browse_row_count()
        if count <= 0:
            this.browse_selected = 0
            return
        this.browse_selected = scroll_ops.clamp_selection(row, count)

    public editable function browse_delta(delta: int) -> void:
        this.browse_select(this.browse_selected + delta)

    public editable function browse_home() -> void:
        this.browse_select(0)

    public editable function browse_end() -> void:
        this.browse_select(this.browse_row_count() - 1)

    ## Keep the selected navigator row in a window of `visible_rows` rows.
    public editable function browse_ensure_visible(visible_rows: int) -> void:
        this.browse_scroll = scroll_ops.ensure_visible(
            this.browse_scroll,
            this.browse_selected,
            visible_rows,
            this.browse_row_count(),
        )

    public function browse_is_parent(row: int) -> bool:
        return this.browse_has_parent() and row == 0

    public function browse_directory_index(row: int) -> int:
        let index = row - this.browse_parent_offset()
        if index < 0 or index >= this.directory_count():
            return -1
        return index

    public function browse_image_index(row: int) -> int:
        let index = row - this.browse_parent_offset() - this.directory_count()
        if index < 0 or index >= this.image_count():
            return -1
        return index

    public function browse_action_for(row: int) -> BrowseAction:
        if this.browse_is_parent(row):
            return BrowseAction.parent
        if this.browse_directory_index(row) >= 0:
            return BrowseAction.directory
        if this.browse_image_index(row) >= 0:
            return BrowseAction.image
        return BrowseAction.none

    public function browse_selected_action() -> BrowseAction:
        return this.browse_action_for(this.browse_selected)

    ## The path represented by a row: the parent, a directory, or an image.
    public function browse_path_for(row: int) -> str:
        if this.browse_is_parent(row):
            return this.folder.parent_path()
        let directory_index = this.browse_directory_index(row)
        if directory_index >= 0:
            return this.folder.directory_path_at(directory_index)
        let image_index = this.browse_image_index(row)
        if image_index >= 0:
            return this.folder.image_path_at(image_index)
        return ""

    ## The row for an image index.
    public function browse_row_for_image(image_index: int) -> int:
        return (
            this.browse_parent_offset()
            + this.directory_count()
            + image_index
        )

    ## Select the directory that matches `path_value`, for going up one level.
    ## Returns false when the path is not a child of the new folder.
    public editable function browse_select_directory_path(path_value: str) -> bool:
        let index = this.folder.directory_index_of(path_value)
        if index < 0:
            return false
        this.browse_selected = this.browse_parent_offset() + index
        this.browse_scroll = 0
        return true

    ## After descending into a folder, select its first non-parent row; an empty
    ## folder keeps the `..` row selected.
    public editable function browse_select_first_entry() -> void:
        let offset = this.browse_parent_offset()
        this.browse_selected = if this.browse_row_count() > offset: offset else: 0
        this.browse_scroll = 0

    public editable function set_browse_error(error: BrowseError) -> void:
        this.browse_error = error

    public editable function clear_browse_error() -> void:
        this.browse_error = BrowseError.none
