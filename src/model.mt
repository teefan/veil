## The viewer model: the current folder, the selected image, the navigator row,
## the reveal state, the lens and whole-image zooms, and the session-only display
## settings.
## No Raylib and no file I/O.

import core.library as core_library
import core.mosaic as mosaic
import core.reveal as core_reveal
import core.scroll as scroll_ops
import core.shelf as core_shelf
import std.string as string

## The unzoomed fit factor shared by the focus lens and whole-image zoom.
public const MIN_REVEAL_ZOOM: float = 1.0
public const MAX_REVEAL_ZOOM: float = 3.0

## One wheel notch adds this much to either zoom factor.
const REVEAL_ZOOM_STEP: float = 0.25

## Each fixed step covers this fraction of the remaining zoom distance, so wheel
## steps ease out over about 0.15 s instead of popping.  Resets stay immediate.
const ZOOM_EASE_FACTOR: float = 0.4

## Snap to the target once the remaining distance is visually negligible.
const ZOOM_EASE_EPSILON: float = 0.002

## Wheel deltas inside this symmetric central deadzone do not select either zoom
## mode, so touchpad noise cannot flip between lens and whole-image zoom.
public const ZOOM_WHEEL_DEADZONE: float = 0.2

## Fixed steps the wheel must pause at 1x before the opposite direction may
## switch zoom modes (~0.25 s at 60 Hz).  The pause starts only after the
## displayed zoom finishes easing back to 1x.
public const ZOOM_SWITCH_GUARD_TICKS: int = 15


## Map a wheel delta to the zoom mode: +1 lens, -1 whole image, 0 deadzone.
public function zoom_wheel_direction(wheel: float) -> int:
    if wheel > ZOOM_WHEEL_DEADZONE:
        return 1
    if wheel < -ZOOM_WHEEL_DEADZONE:
        return -1
    return 0


## Exponential ease-out toward a target zoom value.
function ease_zoom(current: float, target: float) -> float:
    let delta = target - current
    if delta > -ZOOM_EASE_EPSILON and delta < ZOOM_EASE_EPSILON:
        return target
    return current + delta * ZOOM_EASE_FACTOR

## Which zoom mode the wheel is driving while revealed.
public enum ZoomMode: ubyte
    none = 0
    lens = 1
    image = 2

## Which full-window mode the app is showing.
public enum ViewerMode: ubyte
    viewer = 0
    browse = 1

## The active source: a folder tree or the saved-folder shelf.
public enum Source: ubyte
    folder = 0
    shelf = 1

## Why the shelf could not be loaded or opened.  Kept as an enum so the UI owns
## the text and the model owns no allocation.
public enum ShelfError: ubyte
    none = 0
    cannot_open = 1
    cannot_read = 2
    outside_root = 3
    bad_file = 4
    newer_file = 5
    disabled = 6

## A short-lived action result shown in the top bar.  It carries no folder name
## or path; the notice text is static.
public enum ShelfNotice: ubyte
    none = 0
    saved = 1
    already_saved = 2
    removed = 3
    restored = 4
    write_failed = 5
    disabled = 6
    read_only = 7
    outside_root = 8
    cannot_open = 9
    missing = 10

## How long a shelf notice stays visible, in fixed steps (1.5 s at 60 Hz).
public const SHELF_NOTICE_TICKS: int = 90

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

## The saved-folder list.  It owns the loaded index and its own selection; the
## folder viewer keeps its selection, so toggling sources round-trips cleanly.
public struct ShelfState:
    values: core_shelf.Shelf
    selected: int
    scroll: int
    ## True once a load has succeeded or failed; a failed load is not retried
    ## every frame.
    loaded: bool
    ## False when the file is damaged, newer, unreadable, or the shelf is off.
    writable: bool
    ## True while the session-only removed path can be restored.
    undo_available: bool
    error: ShelfError


extending ShelfState:
    public static function create() -> ShelfState:
        return ShelfState(
            values = core_shelf.Shelf.create(),
            selected = 0,
            scroll = 0,
            loaded = false,
            writable = true,
            undo_available = false,
            error = ShelfError.none,
        )

    public editable function release() -> void:
        this.values.release()

    ## Adopt a successfully loaded index.  Ownership of `values` transfers.
    public editable function adopt(values: core_shelf.Shelf) -> void:
        this.values.release()
        this.values = values
        this.loaded = true
        this.writable = true
        this.undo_available = false
        this.error = ShelfError.none
        if this.selected >= this.count():
            this.selected = if this.count() > 0: this.count() - 1 else: 0
        if this.scroll >= this.count():
            this.scroll = 0

    ## Record a load failure and open the shelf read-only and empty.
    public editable function fail(error: ShelfError) -> void:
        this.values.release()
        this.values = core_shelf.Shelf.create()
        this.selected = 0
        this.scroll = 0
        this.loaded = true
        this.writable = false
        this.undo_available = false
        this.error = error

    public function count() -> int:
        return this.values.count()

    public function path_at(index: int) -> str:
        return this.values.path_at(index)

    public function missing_at(index: int) -> bool:
        return this.values.missing_at(index)

    public function index_of(path_value: str) -> int:
        return this.values.index_of(path_value)

    public editable function select(index: int) -> void:
        if this.count() == 0:
            this.selected = 0
            return
        this.selected = scroll_ops.clamp_selection(index, this.count())

    public editable function select_delta(delta: int) -> void:
        this.select(this.selected + delta)

    public editable function select_home() -> void:
        this.select(0)

    public editable function select_end() -> void:
        this.select(this.count() - 1)

    public editable function ensure_visible(visible_rows: int) -> void:
        this.scroll = scroll_ops.ensure_visible(
            this.scroll,
            this.selected,
            visible_rows,
            this.count(),
        )

public struct Viewer:
    ## The current folder and its navigation bound.
    folder: core_library.Library
    ## Index into the folder's sorted image list.
    selected: int
    ## First filmstrip item currently visible.
    scroll_first: int
    reveal: core_reveal.Reveal
    ## Focus-lens magnification drawn while revealed; 1.0 when veiled or in
    ## whole-image zoom.  `advance_zoom` eases it toward `reveal_zoom_target`.
    reveal_zoom: float
    ## Requested focus-lens magnification set by wheel steps.
    reveal_zoom_target: float
    ## Whole-image zoom relative to the fitted rect; 1.0 when veiled or in
    ## lens zoom.  The caller clamps the target to the source's native pixel
    ## size, and pan is derived from the pointer while drawing.
    image_zoom: float
    ## Requested whole-image zoom set by wheel steps.
    image_zoom_target: float
    ## Active wheel-controlled zoom mode; `none` when both zooms are at 1x.
    zoom_mode: ZoomMode
    ## Fixed steps left before the opposite direction may switch zoom modes.
    zoom_guard_ticks: int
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
    ## The active source and its saved-folder list.
    source: Source
    shelf: ShelfState
    ## False under --no-shelf (and when no state directory is usable).
    shelf_enabled: bool
    ## A top-bar source button asks the app for a source switch on the next step.
    shelf_toggle_requested: bool
    ## A top-bar SAVE button asks the app to add the current/selected folder.
    shelf_save_requested: bool
    ## Top-bar shelf actions ask the app to mutate the list on the next step.
    shelf_remove_requested: bool
    shelf_undo_requested: bool
    shelf_notice: ShelfNotice
    shelf_notice_ticks: int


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
            reveal_zoom_target = MIN_REVEAL_ZOOM,
            image_zoom = MIN_REVEAL_ZOOM,
            image_zoom_target = MIN_REVEAL_ZOOM,
            zoom_mode = ZoomMode.none,
            zoom_guard_ticks = 0,
            mosaic_dim = mosaic.clamp_dim(mosaic_dim),
            help_open = false,
            decoy = false,
            panic = false,
            mode = start_mode,
            browse_selected = 0,
            browse_scroll = 0,
            browse_error = BrowseError.none,
            source = Source.folder,
            shelf = ShelfState.create(),
            shelf_enabled = true,
            shelf_toggle_requested = false,
            shelf_save_requested = false,
            shelf_remove_requested = false,
            shelf_undo_requested = false,
            shelf_notice = ShelfNotice.none,
            shelf_notice_ticks = 0,
        )

    public editable function release() -> void:
        this.folder.release()
        this.shelf.release()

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

    # ---------------------------------------------------------------- shelf

    public function is_shelf() -> bool:
        return this.source == Source.shelf

    ## Switch the source.  The app drops the full texture and every mosaic
    ## before calling these; the model only owns the mode and the reveal state.
    public editable function begin_shelf() -> void:
        this.reveal.force_hide()
        this.reset_reveal_zoom()
        this.source = Source.shelf

    public editable function begin_folder() -> void:
        this.reveal.force_hide()
        this.reset_reveal_zoom()
        this.source = Source.folder

    public function shelf_count() -> int:
        return this.shelf.count()

    public function shelf_path_at(index: int) -> str:
        return this.shelf.path_at(index)

    public function shelf_missing_at(index: int) -> bool:
        return this.shelf.missing_at(index)

    public function shelf_name_at(index: int) -> str:
        return this.shelf.values.display_name_at(index)

    public function shelf_parent_label_at(index: int) -> str:
        return this.shelf.values.parent_label_at(index)

    public function shelf_index_of(path_value: str) -> int:
        return this.shelf.index_of(path_value)

    public editable function shelf_select(index: int) -> void:
        this.shelf.select(index)

    public editable function shelf_delta(delta: int) -> void:
        this.shelf.select_delta(delta)

    public editable function shelf_home() -> void:
        this.shelf.select_home()

    public editable function shelf_end() -> void:
        this.shelf.select_end()

    public editable function shelf_ensure_visible(visible_rows: int) -> void:
        this.shelf.ensure_visible(visible_rows)

    public editable function adopt_shelf(values: core_shelf.Shelf) -> void:
        this.shelf.adopt(values)

    public editable function add_shelf_folder(path_value: str) -> bool:
        return this.shelf.values.add(path_value)

    public editable function remove_shelf_folder(index: int) -> Option[string.String]:
        return this.shelf.values.remove_at(index)

    public editable function insert_shelf_folder(index: int, path_value: str) -> void:
        this.shelf.values.insert(index, path_value)

    public editable function fail_shelf(error: ShelfError) -> void:
        this.shelf.fail(error)

    public editable function request_shelf_toggle() -> void:
        this.shelf_toggle_requested = true

    ## Consume the top-bar request.  Returns true exactly once per click.
    public editable function take_shelf_toggle_request() -> bool:
        if not this.shelf_toggle_requested:
            return false
        this.shelf_toggle_requested = false
        return true

    public editable function request_shelf_save() -> void:
        this.shelf_save_requested = true

    ## Consume the top-bar SAVE request.  Returns true exactly once per click.
    public editable function take_shelf_save_request() -> bool:
        if not this.shelf_save_requested:
            return false
        this.shelf_save_requested = false
        return true

    public editable function request_shelf_remove() -> void:
        this.shelf_remove_requested = true

    ## Consume the top-bar REMOVE request.  Returns true exactly once per click.
    public editable function take_shelf_remove_request() -> bool:
        if not this.shelf_remove_requested:
            return false
        this.shelf_remove_requested = false
        return true

    public editable function request_shelf_undo() -> void:
        this.shelf_undo_requested = true

    ## Consume the top-bar UNDO request.  Returns true exactly once per click.
    public editable function take_shelf_undo_request() -> bool:
        if not this.shelf_undo_requested:
            return false
        this.shelf_undo_requested = false
        return true

    public editable function set_shelf_notice(notice: ShelfNotice) -> void:
        this.shelf_notice = notice
        this.shelf_notice_ticks = if notice == ShelfNotice.none: 0 else: SHELF_NOTICE_TICKS

    public editable function tick_shelf_notice() -> void:
        if this.shelf_notice_ticks <= 0:
            this.shelf_notice_ticks = 0
            this.shelf_notice = ShelfNotice.none
            return
        this.shelf_notice_ticks -= 1
        if this.shelf_notice_ticks == 0:
            this.shelf_notice = ShelfNotice.none

    public editable function set_shelf_error(error: ShelfError) -> void:
        this.shelf.error = error

    public editable function clear_shelf_error() -> void:
        this.shelf.error = ShelfError.none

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

    editable function add_reveal_zoom(wheel: float) -> void:
        var next = this.reveal_zoom_target + wheel * REVEAL_ZOOM_STEP
        if next < MIN_REVEAL_ZOOM:
            next = MIN_REVEAL_ZOOM
        if next > MAX_REVEAL_ZOOM:
            next = MAX_REVEAL_ZOOM
        this.reveal_zoom_target = next

    editable function add_image_zoom(wheel: float, max_zoom: float) -> void:
        var limit = max_zoom
        if limit < MIN_REVEAL_ZOOM:
            limit = MIN_REVEAL_ZOOM
        var next = this.image_zoom_target + wheel * REVEAL_ZOOM_STEP
        if next < MIN_REVEAL_ZOOM:
            next = MIN_REVEAL_ZOOM
        if next > limit:
            next = limit
        this.image_zoom_target = next
        if this.image_zoom > limit:
            this.image_zoom = limit

    ## Handle one wheel step while revealed.  Inside the active zoom mode, the
    ## wheel zooms in its natural direction and the opposite direction eases the
    ## same zoom back toward 1x.  At 1x the mode parks for
    ## `ZOOM_SWITCH_GUARD_TICKS` after the display settles, so momentum cannot
    ## flip modes; the next deliberate opposite step switches mode from 1x.
    public editable function apply_zoom_wheel(wheel: float, max_zoom: float) -> void:
        let direction = zoom_wheel_direction(wheel)
        if direction == 0:
            return
        match this.zoom_mode:
            ZoomMode.lens:
                if this.reveal_zoom_target > MIN_REVEAL_ZOOM:
                    this.add_reveal_zoom(wheel)
                    if this.reveal_zoom_target <= MIN_REVEAL_ZOOM:
                        this.reveal_zoom_target = MIN_REVEAL_ZOOM
                        this.zoom_guard_ticks = ZOOM_SWITCH_GUARD_TICKS
                    return
                if direction > 0:
                    this.zoom_guard_ticks = 0
                    this.add_reveal_zoom(wheel)
                    return
                if this.zoom_guard_ticks > 0:
                    this.zoom_guard_ticks = ZOOM_SWITCH_GUARD_TICKS
                    return
                this.reveal_zoom = MIN_REVEAL_ZOOM
                this.reveal_zoom_target = MIN_REVEAL_ZOOM
                if max_zoom > MIN_REVEAL_ZOOM:
                    this.zoom_mode = ZoomMode.image
                    this.add_image_zoom(-wheel, max_zoom)
                else:
                    this.zoom_mode = ZoomMode.none
                return
            ZoomMode.image:
                if this.image_zoom_target > MIN_REVEAL_ZOOM:
                    this.add_image_zoom(-wheel, max_zoom)
                    if this.image_zoom_target <= MIN_REVEAL_ZOOM:
                        this.image_zoom_target = MIN_REVEAL_ZOOM
                        this.zoom_guard_ticks = ZOOM_SWITCH_GUARD_TICKS
                    return
                if direction < 0:
                    if max_zoom <= MIN_REVEAL_ZOOM:
                        this.zoom_mode = ZoomMode.none
                        this.zoom_guard_ticks = 0
                        return
                    this.zoom_guard_ticks = 0
                    this.add_image_zoom(-wheel, max_zoom)
                    return
                if this.zoom_guard_ticks > 0:
                    this.zoom_guard_ticks = ZOOM_SWITCH_GUARD_TICKS
                    return
                this.image_zoom = MIN_REVEAL_ZOOM
                this.image_zoom_target = MIN_REVEAL_ZOOM
                this.zoom_mode = ZoomMode.lens
                this.add_reveal_zoom(wheel)
                return
            ZoomMode.none:
                if direction > 0:
                    this.zoom_mode = ZoomMode.lens
                    this.add_reveal_zoom(wheel)
                else if max_zoom > MIN_REVEAL_ZOOM:
                    this.zoom_mode = ZoomMode.image
                    this.add_image_zoom(-wheel, max_zoom)
                return

    ## Clamp whole-image zoom to a changed native-size ceiling.  The ceiling is
    ## a hard limit, so both the target and displayed value snap down.
    public editable function clamp_image_zoom(max_zoom: float) -> void:
        var limit = max_zoom
        if limit < MIN_REVEAL_ZOOM:
            limit = MIN_REVEAL_ZOOM
        if this.image_zoom_target > limit:
            this.image_zoom_target = limit
        if this.image_zoom > limit:
            this.image_zoom = limit

    ## Advance the displayed zooms one fixed step toward their targets.  Resets
    ## and the native-size ceiling stay immediate; only wheel steps ease.
    public editable function advance_zoom() -> void:
        this.reveal_zoom = ease_zoom(this.reveal_zoom, this.reveal_zoom_target)
        this.image_zoom = ease_zoom(this.image_zoom, this.image_zoom_target)
        let lens_parked = (
            this.zoom_mode == ZoomMode.lens
            and this.reveal_zoom_target <= MIN_REVEAL_ZOOM
            and this.reveal_zoom <= MIN_REVEAL_ZOOM
        )
        let image_parked = (
            this.zoom_mode == ZoomMode.image
            and this.image_zoom_target <= MIN_REVEAL_ZOOM
            and this.image_zoom <= MIN_REVEAL_ZOOM
        )
        if (lens_parked or image_parked) and this.zoom_guard_ticks > 0:
            this.zoom_guard_ticks -= 1

    public editable function reset_reveal_zoom() -> void:
        this.reveal_zoom = MIN_REVEAL_ZOOM
        this.reveal_zoom_target = MIN_REVEAL_ZOOM
        this.image_zoom = MIN_REVEAL_ZOOM
        this.image_zoom_target = MIN_REVEAL_ZOOM
        this.zoom_mode = ZoomMode.none
        this.zoom_guard_ticks = 0

    ## True only when the wheel has magnified the focus lens past 1x.  At 1x the
    ## pane draws the sharp full image; above it the magnifier lens warps the
    ## focused region while the rest of the photo stays sharp.
    public function lens_active() -> bool:
        return (
            this.zoom_mode == ZoomMode.lens
            and this.reveal_zoom > MIN_REVEAL_ZOOM
        )

    ## True when the whole revealed image is scaled above the fitted rect.
    public function image_zoom_active() -> bool:
        return (
            this.zoom_mode == ZoomMode.image
            and this.image_zoom > MIN_REVEAL_ZOOM
        )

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
        if this.is_shelf():
            return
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
        if this.is_shelf():
            return false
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
