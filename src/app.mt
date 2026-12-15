## The app shell: input latch, viewer/navigator input, reveal transitions, folder
## changes, lazy mosaic loading, panic, and the frame callback.  The model owns
## selection and mode; the media modules own texture lifetimes; the `ui/` modules
## own pixels.

import core.library as library
import core.mosaic as mosaic
import core.reveal as core_reveal
import core.scroll as scroll_ops
import core.shelf_store as shelf_store
import media.mosaics as mosaics
import media.reveal_image as reveal_image
import model
import app_shell as sapp
import std.fs as fs
import input_state as inp
import std.path as path
import std.raylib as rl
import std.stdio as io
import std.string as string
import ui.browse as browse
import ui.decoy as decoy
import ui.draw as ui
import ui.layout as layout
import ui.list as list_view
import ui.script as script

## Fixed steps before a held Left/Right repeats, and between repeat moves.
const NAV_REPEAT_DELAY: int = 18
const NAV_REPEAT_RATE: int = 6

## Two presses within this many fixed steps (0.4 s at 60 Hz) are a double gesture.
const DECOY_DOUBLE_TICKS: int = 24

## A second click on the same navigator row within this window opens it.
const BROWSE_DOUBLE_TICKS: int = 24

## The smallest rectangle that counts as "the saved window is still visible".
const MIN_VISIBLE_WIDTH: int = 160
const MIN_VISIBLE_HEIGHT: int = 100

public struct Config:
    ## Mosaic long-edge size in pixels.
    mosaic_dim: int
    ## Reveal lease in seconds; 0 disables the cap.
    reveal_seconds: int
    ## Maximum number of tiny mosaic textures kept resident.
    mosaic_cache_capacity: int
    ## Where to persist window geometry; an empty string disables persistence.
    window_state_path: str
    ## Canonical navigation bound; "/" for a free session.
    root: str
    ## Start in the navigator even when the folder has images.
    force_browse: bool
    ## Include supported images from subdirectories in each folder listing.
    recursive: bool
    ## Where the saved-folder index lives; empty disables the shelf.
    shelf_path: str
    ## False under --no-shelf.
    shelf_enabled: bool
    ## Start on the shelf instead of the folder.
    start_in_shelf: bool
    ## The saved window position; only meaningful when `place_window` is true.
    window_x: int
    window_y: int
    ## Start hidden and apply the saved position before the first frame.
    place_window: bool

public struct App:
    viewer: model.Viewer
    mosaic_cache: mosaics.MosaicCache
    full_image: reveal_image.RevealImage
    ## Persisted geometry path, owned for the session.  Empty disables saving.
    window_state_path: string.String
    window_x: int
    window_y: int
    ## True until the hidden startup has applied the saved position and shown
    ## the window.
    show_on_first_step: bool
    ## True after the first step has applied the layout's minimum window size.
    window_ready: bool
    ## Ticks since the decoy screen was entered, for double gestures.
    decoy_ticks: int
    last_decoy_space: int
    last_decoy_right: int
    ## Ticks since startup, for navigator double clicks.
    browse_ticks: int
    ## Ticks since startup, for the double-press reveal gesture.
    reveal_ticks: int
    space_press: core_reveal.DoublePress
    right_press: core_reveal.DoublePress
    ## Left-button drag state for panning the whole-image zoom.
    pan_dragging: bool
    pan_last_x: float
    pan_last_y: float
    last_browse_click_row: int
    last_browse_click_tick: int
    ## The last displayed-frame latch consumed by `step`.  `app_shell` may run
    ## several fixed steps for one latched snapshot; one-shot keys and the wheel
    ## must only apply to the first.
    last_latch_generation: int
    nav_cooldown: int
    ## The mosaic strength the cache was built with.
    cache_mosaic_dim: int
    ## The shelf index path, owned for the session.  Empty means the feature is
    ## off even if the model flag was set.
    shelf_path: string.String
    ## The last removed folder, kept in RAM for U.  No disk history.
    shelf_undo_path: string.String
    shelf_undo_index: int
    ## Successful shelf writes, reported by the hidden-window smoke.
    shelf_writes: int

## Incremented once per `latch` (one displayed frame).
var latch_generation: int = 0


## Fill the snapshot from a UI script when one is active, otherwise from Raylib.
## `app_shell.latch_input` covers the common movement keys; the viewer adds the
## keys it needs (Home/End/Page, F1, F12, M) on top.
public function latch(snapshot: ref[inp.InputSnapshot], dt: double) -> void:
    if script.active():
        script.latch(snapshot, dt)
    else:
        sapp.latch_input(snapshot, dt)
        snapshot.set_key(
            rl.KeyboardKey.KEY_HOME, rl.is_key_down(rl.KeyboardKey.KEY_HOME)
        )
        snapshot.set_key(rl.KeyboardKey.KEY_END, rl.is_key_down(rl.KeyboardKey.KEY_END))
        snapshot.set_key(
            rl.KeyboardKey.KEY_PAGE_UP, rl.is_key_down(rl.KeyboardKey.KEY_PAGE_UP)
        )
        snapshot.set_key(
            rl.KeyboardKey.KEY_PAGE_DOWN, rl.is_key_down(rl.KeyboardKey.KEY_PAGE_DOWN)
        )
        snapshot.set_key(rl.KeyboardKey.KEY_F1, rl.is_key_down(rl.KeyboardKey.KEY_F1))
        snapshot.set_key(rl.KeyboardKey.KEY_F12, rl.is_key_down(rl.KeyboardKey.KEY_F12))
        snapshot.set_key(rl.KeyboardKey.KEY_M, rl.is_key_down(rl.KeyboardKey.KEY_M))
        snapshot.set_key(rl.KeyboardKey.KEY_V, rl.is_key_down(rl.KeyboardKey.KEY_V))
        snapshot.set_key(rl.KeyboardKey.KEY_B, rl.is_key_down(rl.KeyboardKey.KEY_B))
        snapshot.set_key(rl.KeyboardKey.KEY_X, rl.is_key_down(rl.KeyboardKey.KEY_X))
        snapshot.set_key(rl.KeyboardKey.KEY_U, rl.is_key_down(rl.KeyboardKey.KEY_U))
    latch_generation += 1


public function open(folder: str, config: Config) -> Result[App, library.LibraryError]:
    let opened = try library.Library.open(folder, config.root, config.recursive)
    var viewer = model.Viewer.create(opened, config.mosaic_dim, config.reveal_seconds)
    viewer.shelf_enabled = config.shelf_enabled and config.shelf_path.len > 0
    if config.force_browse:
        viewer.enter_browse()
    var app = App(
        viewer = viewer,
        mosaic_cache = mosaics.MosaicCache.create(config.mosaic_cache_capacity),
        full_image = reveal_image.RevealImage.create(),
        window_state_path = string.String.from_str(config.window_state_path),
        window_x = config.window_x,
        window_y = config.window_y,
        show_on_first_step = config.place_window,
        window_ready = false,
        decoy_ticks = 0,
        last_decoy_space = -1000,
        last_decoy_right = -1000,
        browse_ticks = 0,
        reveal_ticks = 0,
        space_press = core_reveal.DoublePress.create(),
        right_press = core_reveal.DoublePress.create(),
        pan_dragging = false,
        pan_last_x = 0.0,
        pan_last_y = 0.0,
        last_browse_click_row = -1000,
        last_browse_click_tick = -1000,
        last_latch_generation = -1,
        nav_cooldown = 0,
        cache_mosaic_dim = viewer.mosaic_dim,
        shelf_path = string.String.from_str(config.shelf_path),
        shelf_undo_path = string.String.create(),
        shelf_undo_index = 0,
        shelf_writes = 0,
    )
    if config.start_in_shelf and app.viewer.shelf_enabled:
        enter_shelf(ref_of(app))
    return Result[App, library.LibraryError].success(value = app)


## The layout for the current window.  Every mode uses the same geometry, so
## this keeps the many input/selection call sites from re-measuring the screen.
function current_layout() -> layout.Layout:
    return layout.Layout.compute(rl.get_screen_width(), rl.get_screen_height())


## Keep the selected navigator row inside the current window.
function ensure_browse_visible(app: ref[App]) -> void:
    let screen = current_layout()
    app.viewer.browse_ensure_visible(screen.browse_rows)


## Keep the selected shelf row inside the current window.
function ensure_shelf_visible(app: ref[App]) -> void:
    let screen = current_layout()
    app.viewer.shelf_ensure_visible(screen.browse_rows)


## The monitor with the largest overlap with a saved client rectangle, or -1
## when less than `MIN_VISIBLE_WIDTH` x `MIN_VISIBLE_HEIGHT` would be visible.
function monitor_for(x: int, y: int, width: int, height: int) -> int:
    let count = rl.get_monitor_count()
    var best = -1
    var best_area: int = 0
    var index: int = 0
    while index < count:
        let position = rl.get_monitor_position(index)
        let monitor_width = rl.get_monitor_width(index)
        let monitor_height = rl.get_monitor_height(index)
        let right_edge = int<-position.x + monitor_width
        let bottom_edge = int<-position.y + monitor_height
        let left = if x > int<-position.x: x else: int<-position.x
        let top = if y > int<-position.y: y else: int<-position.y
        let right = if x + width < right_edge: x + width else: right_edge
        let bottom = if y + height < bottom_edge: y + height else: bottom_edge
        let overlap_width = if right > left: right - left else: 0
        let overlap_height = if bottom > top: bottom - top else: 0
        let area = overlap_width * overlap_height
        if area > best_area:
            best_area = area
            best = index
        index += 1
    if best_area < MIN_VISIBLE_WIDTH * MIN_VISIBLE_HEIGHT:
        return -1
    return best


## Apply the saved position to the hidden startup window and show it.  A saved
## rectangle that no longer touches a monitor is centred on the primary monitor;
## its size is clamped to that monitor so it cannot open larger than the screen.
function show_saved_window(app: ref[App]) -> void:
    app.show_on_first_step = false
    let width = rl.get_screen_width()
    let height = rl.get_screen_height()
    let monitor = monitor_for(app.window_x, app.window_y, width, height)
    let monitor_count = rl.get_monitor_count()
    if monitor >= 0:
        rl.set_window_position(app.window_x, app.window_y)
    else if monitor_count > 0:
        let position = rl.get_monitor_position(0)
        let monitor_width = rl.get_monitor_width(0)
        let monitor_height = rl.get_monitor_height(0)
        var placed_width = width
        var placed_height = height
        if placed_width > monitor_width:
            placed_width = monitor_width
        if placed_height > monitor_height:
            placed_height = monitor_height
        if placed_width != width or placed_height != height:
            rl.set_window_size(placed_width, placed_height)
        rl.set_window_position(
            int<-position.x + (monitor_width - placed_width) / 2,
            int<-position.y + (monitor_height - placed_height) / 2,
        )
    rl.clear_window_state(rl.ConfigFlags.FLAG_WINDOW_HIDDEN)


## Save the window rectangle on an interactive exit, including panic.  The
## geometry is not image data, so writing it during a panic is safe.  Scripted
## and headless runs are skipped: their hidden window geometry is meaningless and
## a gate must not write to the user's state file.  Fullscreen, maximized, and
## minimized windows keep the previous normal geometry.
function save_window_state(app: ref[App]) -> void:
    if (
        rl.is_window_fullscreen()
        or rl.is_window_maximized()
        or rl.is_window_minimized()
    ):
        return
    let position = rl.get_window_position()
    var text: str_buffer[96]
    text.assign_format(f"#{rl.get_screen_width()} #{rl.get_screen_height()}")
    text.append_format(f" #{int<-position.x} #{int<-position.y}\n")
    let directory = path.dirname(app.window_state_path.as_str())
    match fs.create_directories(directory):
        Result.failure as failure:
            var error = failure.error
            error.release()
            return
        Result.success:
            pass
    match fs.write_text(app.window_state_path.as_str(), text.as_str()):
        Result.failure as failure:
            var error = failure.error
            error.release()
        Result.success:
            pass


## Drop both double-press latches, for any transition that must not carry a
## held reveal gesture across: decoy, navigator, and folder changes.
function reset_reveal_press(app: ref[App]) -> void:
    app.space_press = core_reveal.DoublePress.create()
    app.right_press = core_reveal.DoublePress.create()
    app.pan_dragging = false


## Replace the viewer with the fake terminal screen.  Every image texture is
## dropped: the decoy is a screen cover, not a second view of the folder.
function enter_decoy(app: ref[App]) -> void:
    app.viewer.begin_decoy()
    app.full_image.veil()
    app.mosaic_cache.drop_all()
    reset_reveal_press(ref_of(app))
    app.decoy_ticks = 0
    app.last_decoy_space = -1000
    app.last_decoy_right = -1000
    decoy.reset()
    rl.set_window_title("root@localhost: ~")


## Return to the viewer and require a fresh reveal press; the double gesture's
## final press is still down and must not immediately reveal an image.
function leave_decoy(app: ref[App]) -> void:
    app.viewer.end_decoy()
    app.viewer.reveal.lock(core_reveal.RevealLock.decoy)
    reset_reveal_press(ref_of(app))
    app.decoy_ticks = 0
    app.last_decoy_space = -1000
    app.last_decoy_right = -1000
    decoy.reset()
    rl.set_window_title("PeekTea")


## Two presses of the same gesture within `DECOY_DOUBLE_TICKS` return to the
## viewer.  The right button and Space are otherwise inert in decoy mode.
function handle_decoy_input(app: ref[App], input: ref[inp.InputSnapshot]) -> void:
    if input.just_pressed(rl.KeyboardKey.KEY_SPACE):
        if app.decoy_ticks - app.last_decoy_space <= DECOY_DOUBLE_TICKS:
            leave_decoy(ref_of(app))
            if not app.viewer.is_browsing() and not app.viewer.is_shelf():
                ensure_mosaics(ref_of(app), ref_of(app.viewer))
            return
        app.last_decoy_space = app.decoy_ticks
    if input.mouse_just_pressed(1):
        if app.decoy_ticks - app.last_decoy_right <= DECOY_DOUBLE_TICKS:
            leave_decoy(ref_of(app))
            if not app.viewer.is_browsing() and not app.viewer.is_shelf():
                ensure_mosaics(ref_of(app), ref_of(app.viewer))
            return
        app.last_decoy_right = app.decoy_ticks


## One fixed step.  The privacy-critical transitions happen here:
## reveal held -> load full; release/focus loss/lease expiry -> unload full.
## The reveal input is Space or the right mouse button, and either releases the
## hold; the state machine only sees the combined boolean.
public function step(app: ref[App], input: ref[inp.InputSnapshot], dt: double) -> void:
    let _ = dt
    if not app.window_ready:
        # The layout clamps to 640x480; make the actual window honor the same
        # minimum instead of clipping the frame in a smaller window.
        rl.set_window_min_size(layout.MIN_WIDTH, layout.MIN_HEIGHT)
        app.window_ready = true
    if app.show_on_first_step:
        show_saved_window(ref_of(app))
    if app.viewer.panic:
        # A draw-time PANIC button sets the flag; route it through the same
        # wipe/hide/exit path as the keyboard.
        panic(ref_of(app.viewer), ref_of(app.full_image), ref_of(app.mosaic_cache))
        return
    let new_frame = app.last_latch_generation != latch_generation
    if new_frame:
        app.last_latch_generation = latch_generation

    if input.just_pressed(rl.KeyboardKey.KEY_ESCAPE) or input.just_pressed(
        rl.KeyboardKey.KEY_F12
    ):
        panic(ref_of(app.viewer), ref_of(app.full_image), ref_of(app.mosaic_cache))
        return

    if app.viewer.decoy:
        app.decoy_ticks += 1
        if new_frame:
            handle_decoy_input(ref_of(app), input)
        return

    app.browse_ticks += 1
    app.reveal_ticks += 1
    app.viewer.tick_shelf_notice()

    # A top-bar SHELF/FOLDER click is drawn after the step, so it is consumed
    # here on the next fixed step.  The switch drops every texture in
    # enter_shelf/leave_shelf.
    if app.viewer.take_shelf_toggle_request():
        if not app.viewer.help_open and app.viewer.can_change_folder():
            toggle_shelf(ref_of(app))
        return

    if app.viewer.take_shelf_save_request():
        if (
            not app.viewer.help_open
            and app.viewer.can_change_folder()
            and not app.viewer.is_shelf()
        ):
            add_current_folder_to_shelf(ref_of(app))
        return

    if app.viewer.take_shelf_remove_request():
        if not app.viewer.help_open and app.viewer.is_shelf():
            remove_selected_shelf_folder(ref_of(app))
        return

    if app.viewer.take_shelf_undo_request():
        if not app.viewer.help_open and app.viewer.is_shelf():
            undo_shelf_removal(ref_of(app))
        return

    if new_frame and input.just_pressed(rl.KeyboardKey.KEY_F1):
        if not app.viewer.reveal.revealed:
            app.viewer.toggle_help()

    if (
        new_frame
        and input.just_pressed(rl.KeyboardKey.KEY_D)
        and not app.viewer.help_open
    ):
        enter_decoy(ref_of(app))
        return

    if (
        new_frame
        and input.just_pressed(rl.KeyboardKey.KEY_B)
        and app.viewer.can_change_folder()
        and not app.viewer.help_open
    ):
        toggle_shelf(ref_of(app))
        return

    if (
        new_frame
        and input.just_pressed(rl.KeyboardKey.KEY_V)
        and app.viewer.can_change_folder()
        and not app.viewer.help_open
        and not app.viewer.is_shelf()
    ):
        add_current_folder_to_shelf(ref_of(app))
        return

    if app.viewer.is_shelf():
        reset_reveal_press(ref_of(app))
        if not app.viewer.help_open:
            if app.nav_cooldown > 0:
                app.nav_cooldown -= 1
            if new_frame:
                handle_shelf_input(ref_of(app), input)
            repeat_shelf_navigation(ref_of(app), input)
        return

    if app.viewer.is_browsing():
        reset_reveal_press(ref_of(app))
        if not app.viewer.help_open:
            if app.nav_cooldown > 0:
                app.nav_cooldown -= 1
            if new_frame:
                handle_browse_input(ref_of(app), input)
            repeat_browse_navigation(ref_of(app), input)
        return

    if (
        new_frame
        and input.just_pressed(rl.KeyboardKey.KEY_TAB)
        and app.viewer.can_change_folder()
        and not app.viewer.help_open
    ):
        app.viewer.enter_browse()
        reset_reveal_press(ref_of(app))
        app.nav_cooldown = NAV_REPEAT_DELAY
        ensure_browse_visible(ref_of(app))
        return

    if (
        new_frame
        and input.mouse_just_pressed(0)
        and app.viewer.can_navigate()
        and not app.viewer.help_open
    ):
        let screen = current_layout()
        let pointer = input.pointer_position()
        if mosaic.rect_contains(
            mosaic.Rect(
                x = screen.pane.x,
                y = screen.pane.y,
                width = screen.pane.width,
                height = screen.pane.height,
            ),
            pointer.x,
            pointer.y,
        ):
            enter_decoy(ref_of(app))
            return

    update_reveal_press(ref_of(app), input, new_frame)
    let space = input.key_down(rl.KeyboardKey.KEY_SPACE) and not app.viewer.help_open
    let right_click = input.mouse_button_down(
        int<-rl.MouseButton.MOUSE_BUTTON_RIGHT
    ) and not app.viewer.help_open
    let reveal_held = (space and app.space_press.armed) or (
        right_click and app.right_press.armed
    )
    # A minimized window is not a viewing state: hide the reveal and require a
    # fresh press after the window is restored.
    let focused = (
        rl.is_window_focused() and not rl.is_window_minimized()
    ) or script.active()
    let change = app.viewer.reveal.update(reveal_held, focused)
    apply_reveal_change(ref_of(app), change)

    if app.viewer.reveal.revealed:
        # The wheel is an event: consume it once per displayed frame.  Wheel up
        # zooms the focus lens; wheel down zooms the whole image up to its
        # native pixel size.  Navigation is intentionally dead while revealed.
        if new_frame:
            let wheel = input.wheel_delta().y
            if wheel > 0.0:
                app.viewer.adjust_reveal_zoom(wheel)
            else if wheel < 0.0:
                let max_zoom = image_zoom_limit(ref_of(app))
                app.viewer.adjust_image_zoom(-wheel, max_zoom)
        if app.viewer.image_zoom_active():
            app.viewer.adjust_image_zoom(0.0, image_zoom_limit(ref_of(app)))
        update_image_pan(ref_of(app), input, new_frame)
        ensure_mosaics(ref_of(app), ref_of(app.viewer))
        return
    if app.viewer.help_open:
        return

    if app.nav_cooldown > 0:
        app.nav_cooldown -= 1
    if new_frame:
        handle_navigation(ref_of(app), ref_of(app.viewer), input)
        let wheel = input.wheel_delta().y
        if wheel > 0.0 and app.viewer.can_navigate():
            app.viewer.select_delta(-1)
        else if wheel < 0.0 and app.viewer.can_navigate():
            app.viewer.select_delta(1)
        if input.just_pressed(rl.KeyboardKey.KEY_M) and app.viewer.can_navigate():
            app.viewer.cycle_mosaic()
    # Held navigation repeats after the initial delay.  This runs on every
    # fixed step, including one-step frames, so a 60 Hz display repeats too.
    repeat_navigation(ref_of(app), ref_of(app.viewer), input)

    if app.viewer.mosaic_dim != app.cache_mosaic_dim:
        app.mosaic_cache.drop_all()
        app.cache_mosaic_dim = app.viewer.mosaic_dim
    ensure_mosaics(ref_of(app), ref_of(app.viewer))


## Handle one-shot navigator keys, the wheel, and row clicks.
function handle_browse_input(app: ref[App], input: ref[inp.InputSnapshot]) -> void:
    if input.just_pressed(rl.KeyboardKey.KEY_TAB):
        let _ = app.viewer.enter_viewer()
        reset_reveal_press(ref_of(app))
        app.nav_cooldown = NAV_REPEAT_DELAY
        return
    if input.just_pressed(rl.KeyboardKey.KEY_ENTER) or input.just_pressed(
        rl.KeyboardKey.KEY_RIGHT
    ):
        open_browse_selection(ref_of(app))
        return
    if input.just_pressed(rl.KeyboardKey.KEY_BACKSPACE) or input.just_pressed(
        rl.KeyboardKey.KEY_LEFT
    ):
        go_up(ref_of(app))
        return
    if input.just_pressed(rl.KeyboardKey.KEY_UP):
        app.viewer.browse_delta(-1)
        app.nav_cooldown = NAV_REPEAT_DELAY
    else if input.just_pressed(rl.KeyboardKey.KEY_DOWN):
        app.viewer.browse_delta(1)
        app.nav_cooldown = NAV_REPEAT_DELAY
    else if input.just_pressed(rl.KeyboardKey.KEY_PAGE_UP):
        app.viewer.browse_delta(-10)
    else if input.just_pressed(rl.KeyboardKey.KEY_PAGE_DOWN):
        app.viewer.browse_delta(10)
    else if input.just_pressed(rl.KeyboardKey.KEY_HOME):
        app.viewer.browse_home()
    else if input.just_pressed(rl.KeyboardKey.KEY_END):
        app.viewer.browse_end()

    let wheel = input.wheel_delta().y
    if wheel > 0.0:
        app.viewer.browse_delta(-1)
    else if wheel < 0.0:
        app.viewer.browse_delta(1)

    let screen = current_layout()
    app.viewer.browse_ensure_visible(screen.browse_rows)
    if input.mouse_just_pressed(0):
        let target = browse.breadcrumb_target(
            ref_of(app.viewer), screen, input.pointer_position()
        )
        if (
            target.len > 0
            and not target.equal(app.viewer.folder.folder.as_str())
        ):
            change_folder(ref_of(app), target, false, "")
            return
        handle_browse_click(ref_of(app), input, screen)


## A held Up/Down row step.  Up wins when both are down; zero means no repeat.
function held_row_delta(input: ref[inp.InputSnapshot]) -> int:
    let up = input.key_down(rl.KeyboardKey.KEY_UP)
    let down = input.key_down(rl.KeyboardKey.KEY_DOWN)
    if up and not down:
        return -1
    if down and not up:
        return 1
    return 0


## Repeat a held Up/Down in the navigator after the initial delay.  One-shots
## (Page/Home/End/open) still come from `handle_browse_input`; this runs every
## fixed step so a held direction keeps moving the cursor.
function repeat_browse_navigation(app: ref[App], input: ref[inp.InputSnapshot]) -> void:
    if app.nav_cooldown != 0 or app.viewer.help_open:
        return
    let delta = held_row_delta(input)
    if delta == 0:
        return
    app.viewer.browse_delta(delta)
    app.nav_cooldown = NAV_REPEAT_RATE
    ensure_browse_visible(ref_of(app))


## Open the selected navigator row.
function open_browse_selection(app: ref[App]) -> void:
    match app.viewer.browse_selected_action():
        model.BrowseAction.parent:
            go_up(ref_of(app))
        model.BrowseAction.directory:
            let target = app.viewer.browse_path_for(app.viewer.browse_selected)
            if target.len > 0:
                change_folder(ref_of(app), target, false, "")
        model.BrowseAction.image:
            let index = app.viewer.browse_image_index(app.viewer.browse_selected)
            if index >= 0:
                app.viewer.select(index)
                let _ = app.viewer.enter_viewer()
                reset_reveal_press(ref_of(app))
                app.nav_cooldown = NAV_REPEAT_DELAY
        model.BrowseAction.none:
            pass


## Move to the parent folder and keep the child folder selected.
function go_up(app: ref[App]) -> void:
    if not app.viewer.browse_has_parent():
        return
    var old_folder = string.String.from_str(app.viewer.folder.folder.as_str())
    defer: old_folder.release()
    let parent = app.viewer.folder.parent_path()
    if parent.len == 0:
        return
    change_folder(ref_of(app), parent, true, old_folder.as_str())


## Scan and adopt a new folder.  The full texture is unloaded before the scan;
## all mosaics are dropped only after a successful scan, and the old folder is
## released by `adopt_folder`.
function change_folder(
    app: ref[App],
    target: str,
    select_child: bool,
    child_path: str,
) -> void:
    app.full_image.veil()
    app.viewer.reset_reveal_zoom()
    app.nav_cooldown = NAV_REPEAT_DELAY
    reset_reveal_press(ref_of(app))
    let root = app.viewer.folder.root.as_str()
    let recursive = app.viewer.folder.recursive
    match library.Library.open(target, root, recursive):
        Result.failure as failure:
            app.viewer.set_browse_error(browse_error_for(failure.error))
        Result.success as payload:
            app.mosaic_cache.drop_all()
            app.viewer.adopt_folder(payload.value)
            app.last_browse_click_row = -1000
            app.last_browse_click_tick = -1000
            if select_child:
                let _ = app.viewer.browse_select_directory_path(child_path)
            else:
                app.viewer.browse_select_first_entry()
            ensure_browse_visible(ref_of(app))


function browse_error_for(error: library.LibraryError) -> model.BrowseError:
    return match error:
        library.LibraryError.cannot_open: model.BrowseError.cannot_open
        library.LibraryError.cannot_read: model.BrowseError.cannot_read
        library.LibraryError.outside_root: model.BrowseError.outside_root


function shelf_error_for(error: library.LibraryError) -> model.ShelfError:
    return match error:
        library.LibraryError.cannot_open: model.ShelfError.cannot_open
        library.LibraryError.cannot_read: model.ShelfError.cannot_read
        library.LibraryError.outside_root: model.ShelfError.outside_root


function store_error_for(error: shelf_store.StoreError) -> model.ShelfError:
    return match error:
        shelf_store.StoreError.cannot_read
        | shelf_store.StoreError.cannot_write
        | shelf_store.StoreError.bad_format: model.ShelfError.bad_file
        shelf_store.StoreError.unsupported_version: model.ShelfError.newer_file


## Load the shelf once per session.  A failure is remembered as a read-only
## empty list, so a damaged file is never overwritten by a later save.
function ensure_shelf_loaded(app: ref[App]) -> bool:
    if not app.viewer.shelf_enabled:
        return false
    if app.viewer.shelf.loaded:
        return app.viewer.shelf.writable
    if app.shelf_path.len() == 0:
        app.viewer.fail_shelf(model.ShelfError.disabled)
        return false
    match shelf_store.load(app.shelf_path.as_str()):
        Result.failure as failure:
            app.viewer.fail_shelf(store_error_for(failure.error))
            return false
        Result.success as payload:
            app.viewer.adopt_shelf(payload.value)
            return true


## Persist the current in-memory shelf.  The caller rolls back its mutation when
## this returns false.
function save_shelf(app: ref[App]) -> bool:
    if not app.viewer.shelf.loaded or not app.viewer.shelf.writable:
        return false
    match shelf_store.save(
        app.shelf_path.as_str(), ref_of(app.viewer.shelf.values)
    ):
        Result.failure:
            return false
        Result.success:
            app.shelf_writes += 1
            return true


function enter_shelf(app: ref[App]) -> void:
    if not app.viewer.shelf_enabled:
        app.viewer.set_shelf_notice(model.ShelfNotice.disabled)
        return
    if app.viewer.is_shelf():
        return
    let _ = ensure_shelf_loaded(ref_of(app))
    app.full_image.veil()
    app.mosaic_cache.drop_all()
    app.viewer.begin_shelf()
    app.viewer.reveal.lock(core_reveal.RevealLock.shelf)
    reset_reveal_press(ref_of(app))
    app.nav_cooldown = NAV_REPEAT_DELAY
    app.last_browse_click_row = -1000
    app.last_browse_click_tick = -1000
    ensure_shelf_visible(ref_of(app))


function leave_shelf(app: ref[App]) -> void:
    if not app.viewer.is_shelf():
        return
    app.full_image.veil()
    app.mosaic_cache.drop_all()
    app.viewer.begin_folder()
    app.viewer.reveal.lock(core_reveal.RevealLock.shelf)
    reset_reveal_press(ref_of(app))
    app.nav_cooldown = NAV_REPEAT_DELAY
    app.last_browse_click_row = -1000
    app.last_browse_click_tick = -1000


function toggle_shelf(app: ref[App]) -> void:
    if not app.viewer.shelf_enabled:
        app.viewer.set_shelf_notice(model.ShelfNotice.disabled)
        return
    # lint: ignore(prefer-inline-if)
    if app.viewer.is_shelf():
        leave_shelf(ref_of(app))
    else:
        enter_shelf(ref_of(app))


## The folder a V press saves: a selected directory row, otherwise the current
## folder.  The returned path is borrowed from the current library.
function shelf_target_folder(app: ref[App]) -> str:
    if (
        app.viewer.is_browsing()
        and app.viewer.browse_selected_action() == model.BrowseAction.directory
    ):
        return app.viewer.browse_path_for(app.viewer.browse_selected)
    return app.viewer.folder.folder.as_str()


## Save the current/selected folder.  The canonical target must stay inside the
## session root; an outside symlink is refused, not silently stored.
function add_current_folder_to_shelf(app: ref[App]) -> void:
    if not app.viewer.shelf_enabled:
        app.viewer.set_shelf_notice(model.ShelfNotice.disabled)
        return
    if not ensure_shelf_loaded(ref_of(app)) or not app.viewer.shelf.writable:
        app.viewer.set_shelf_notice(model.ShelfNotice.read_only)
        return
    let target = shelf_target_folder(ref_of(app))
    if target.len == 0:
        app.viewer.set_shelf_notice(model.ShelfNotice.cannot_open)
        return
    var canonical: string.String
    match fs.canonicalize(target):
        Result.failure as failure:
            var error = failure.error
            error.release()
            app.viewer.set_shelf_notice(model.ShelfNotice.cannot_open)
            return
        Result.success as payload:
            canonical = payload.value
    defer: canonical.release()
    if not fs.is_directory(canonical.as_str()):
        app.viewer.set_shelf_notice(model.ShelfNotice.cannot_open)
        return
    if not path.is_within_root(canonical.as_str(), app.viewer.folder.root.as_str()):
        app.viewer.set_shelf_notice(model.ShelfNotice.outside_root)
        return
    let existing = app.viewer.shelf_index_of(canonical.as_str())
    if existing >= 0:
        app.viewer.shelf_select(existing)
        app.viewer.set_shelf_notice(model.ShelfNotice.already_saved)
        return
    if not app.viewer.add_shelf_folder(canonical.as_str()):
        app.viewer.set_shelf_notice(model.ShelfNotice.write_failed)
        return
    let added_index = app.viewer.shelf_count() - 1
    if not save_shelf(ref_of(app)):
        let removed = app.viewer.remove_shelf_folder(added_index) else:
            app.viewer.set_shelf_notice(model.ShelfNotice.write_failed)
            return
        var rolled_back = removed  # lint: ignore(prefer-let)
        rolled_back.release()
        app.viewer.set_shelf_notice(model.ShelfNotice.write_failed)
        return
    app.viewer.shelf_select(added_index)
    app.viewer.clear_shelf_error()
    app.viewer.set_shelf_notice(model.ShelfNotice.saved)
    ensure_shelf_visible(ref_of(app))


## Remove the selected shelf entry.  The removed path is kept in RAM for one
## undo; no removal history is written.
function remove_selected_shelf_folder(app: ref[App]) -> void:
    if not app.viewer.shelf.loaded or not app.viewer.shelf.writable:
        app.viewer.set_shelf_notice(model.ShelfNotice.read_only)
        return
    if app.viewer.shelf_count() == 0:
        return
    let index = app.viewer.shelf.selected
    let removed = app.viewer.remove_shelf_folder(index) else:
        return
    let removed_path = removed
    app.shelf_undo_path.release()
    app.shelf_undo_path = removed_path
    app.shelf_undo_index = index
    app.viewer.shelf.undo_available = true
    if not save_shelf(ref_of(app)):
        app.viewer.insert_shelf_folder(index, app.shelf_undo_path.as_str())
        app.shelf_undo_path.release()
        app.shelf_undo_path = string.String.create()
        app.viewer.shelf.undo_available = false
        app.viewer.set_shelf_notice(model.ShelfNotice.write_failed)
        return
    if app.viewer.shelf.selected >= app.viewer.shelf_count():
        app.viewer.shelf_select(app.viewer.shelf_count() - 1)
    app.viewer.set_shelf_notice(model.ShelfNotice.removed)
    ensure_shelf_visible(ref_of(app))


## Restore the last removed folder.  The undo slot is session-only and is
## cleared after a successful write.
function undo_shelf_removal(app: ref[App]) -> void:
    if not app.viewer.shelf.undo_available or not app.viewer.shelf.writable:
        if not app.viewer.shelf.writable:
            app.viewer.set_shelf_notice(model.ShelfNotice.read_only)
        return
    let index = app.shelf_undo_index
    app.viewer.insert_shelf_folder(index, app.shelf_undo_path.as_str())
    if not save_shelf(ref_of(app)):
        let removed = app.viewer.remove_shelf_folder(index) else:
            app.viewer.set_shelf_notice(model.ShelfNotice.write_failed)
            return
        var rolled_back = removed  # lint: ignore(prefer-let)
        rolled_back.release()
        app.viewer.set_shelf_notice(model.ShelfNotice.write_failed)
        return
    app.viewer.shelf_select(index)
    app.shelf_undo_path.release()
    app.shelf_undo_path = string.String.create()
    app.viewer.shelf.undo_available = false
    app.viewer.set_shelf_notice(model.ShelfNotice.restored)
    ensure_shelf_visible(ref_of(app))


## Open the selected saved folder.  A failure keeps the shelf visible and shows
## the reason inline; the folder library is not replaced.
function open_shelf_selection(app: ref[App]) -> void:
    if app.viewer.shelf_count() == 0:
        return
    let target = app.viewer.shelf_path_at(app.viewer.shelf.selected)
    let missing = app.viewer.shelf_missing_at(app.viewer.shelf.selected)
    app.full_image.veil()
    app.viewer.reset_reveal_zoom()
    app.nav_cooldown = NAV_REPEAT_DELAY
    reset_reveal_press(ref_of(app))
    let root = app.viewer.folder.root.as_str()
    let recursive = app.viewer.folder.recursive
    match library.Library.open(target, root, recursive):
        Result.failure as failure:
            app.viewer.set_shelf_error(shelf_error_for(failure.error))
            let notice = match failure.error:
                library.LibraryError.outside_root: model.ShelfNotice.outside_root
                library.LibraryError.cannot_read: model.ShelfNotice.cannot_open
                library.LibraryError.cannot_open: if missing:
                    model.ShelfNotice.missing
                else:
                    model.ShelfNotice.cannot_open
            app.viewer.set_shelf_notice(notice)
        Result.success as payload:
            app.mosaic_cache.drop_all()
            app.viewer.adopt_folder(payload.value)
            app.viewer.begin_folder()
            app.viewer.clear_shelf_error()
            app.viewer.reveal.lock(core_reveal.RevealLock.shelf)
            reset_reveal_press(ref_of(app))
            app.last_browse_click_row = -1000
            app.last_browse_click_tick = -1000
            app.nav_cooldown = NAV_REPEAT_DELAY
            # lint: ignore(prefer-inline-if)
            if app.viewer.image_count() > 0:
                let _ = app.viewer.enter_viewer()
            else:
                app.viewer.enter_browse()
            app.viewer.reveal.lock(core_reveal.RevealLock.shelf)
            ensure_browse_visible(ref_of(app))


## One-shot shelf keys.  B/FOLDER and V are handled before the source branch;
## this function owns Enter, Up/Down/Page/Home/End, X, U, the wheel, and clicks.
function handle_shelf_input(app: ref[App], input: ref[inp.InputSnapshot]) -> void:
    if input.just_pressed(rl.KeyboardKey.KEY_BACKSPACE) or input.just_pressed(
        rl.KeyboardKey.KEY_LEFT
    ):
        leave_shelf(ref_of(app))
        return
    if input.just_pressed(rl.KeyboardKey.KEY_ENTER) or input.just_pressed(
        rl.KeyboardKey.KEY_RIGHT
    ):
        open_shelf_selection(ref_of(app))
        return
    if input.just_pressed(rl.KeyboardKey.KEY_X):
        remove_selected_shelf_folder(ref_of(app))
        return
    if input.just_pressed(rl.KeyboardKey.KEY_U):
        undo_shelf_removal(ref_of(app))
        return
    if input.just_pressed(rl.KeyboardKey.KEY_UP):
        app.viewer.shelf_delta(-1)
        app.nav_cooldown = NAV_REPEAT_DELAY
    else if input.just_pressed(rl.KeyboardKey.KEY_DOWN):
        app.viewer.shelf_delta(1)
        app.nav_cooldown = NAV_REPEAT_DELAY
    else if input.just_pressed(rl.KeyboardKey.KEY_PAGE_UP):
        app.viewer.shelf_delta(-10)
    else if input.just_pressed(rl.KeyboardKey.KEY_PAGE_DOWN):
        app.viewer.shelf_delta(10)
    else if input.just_pressed(rl.KeyboardKey.KEY_HOME):
        app.viewer.shelf_home()
    else if input.just_pressed(rl.KeyboardKey.KEY_END):
        app.viewer.shelf_end()

    let wheel = input.wheel_delta().y
    if wheel > 0.0:
        app.viewer.shelf_delta(-1)
    else if wheel < 0.0:
        app.viewer.shelf_delta(1)

    let screen = current_layout()
    app.viewer.shelf_ensure_visible(screen.browse_rows)
    if input.mouse_just_pressed(0):
        handle_shelf_click(ref_of(app), input, screen)


## Repeat a held Up/Down on the shelf after the initial delay.
function repeat_shelf_navigation(app: ref[App], input: ref[inp.InputSnapshot]) -> void:
    if app.nav_cooldown != 0 or app.viewer.help_open:
        return
    let delta = held_row_delta(input)
    if delta == 0:
        return
    app.viewer.shelf_delta(delta)
    app.nav_cooldown = NAV_REPEAT_RATE
    ensure_shelf_visible(ref_of(app))


## A click selects a shelf row; a second click on the same row opens it, using
## the same timing as the folder navigator.
function handle_shelf_click(
    app: ref[App],
    input: ref[inp.InputSnapshot],
    screen: layout.Layout,
) -> void:
    let index = list_view.row_at_pointer(
        screen,
        app.viewer.shelf.scroll,
        app.viewer.shelf_count(),
        input.pointer_position(),
    )
    if index < 0:
        return
    let is_double = (
        app.last_browse_click_row == index
        and app.browse_ticks - app.last_browse_click_tick <= BROWSE_DOUBLE_TICKS
    )
    app.viewer.shelf_select(index)
    app.last_browse_click_row = index
    app.last_browse_click_tick = app.browse_ticks
    if is_double:
        open_shelf_selection(ref_of(app))


## A click selects a row; a second click on the same row within the window opens
## it.  The geometry is shared with `ui/browse.mt`.
function handle_browse_click(
    app: ref[App],
    input: ref[inp.InputSnapshot],
    screen: layout.Layout,
) -> void:
    let index = list_view.row_at_pointer(
        screen,
        app.viewer.browse_scroll,
        app.viewer.browse_row_count(),
        input.pointer_position(),
    )
    if index < 0:
        return
    let is_double = (
        app.last_browse_click_row == index
        and app.browse_ticks - app.last_browse_click_tick <= BROWSE_DOUBLE_TICKS
    )
    app.viewer.browse_select(index)
    app.last_browse_click_row = index
    app.last_browse_click_tick = app.browse_ticks
    if is_double:
        open_browse_selection(ref_of(app))


## A reveal needs a deliberate double press: the first press only records the
## gesture, and the second press within `DOUBLE_PRESS_TICKS` arms the hold.
## Press edges are consumed once per displayed frame; releases are checked every
## fixed step so a hold that ends between frames disarms immediately.
function update_reveal_press(
    app: ref[App],
    input: ref[inp.InputSnapshot],
    new_frame: bool,
) -> void:
    let space_down = input.key_down(rl.KeyboardKey.KEY_SPACE)
    let right_down = input.mouse_button_down(int<-rl.MouseButton.MOUSE_BUTTON_RIGHT)
    if new_frame and not app.viewer.help_open:
        if space_down and input.just_pressed(rl.KeyboardKey.KEY_SPACE):
            let _ = app.space_press.press(app.reveal_ticks)
        if right_down and input.mouse_just_pressed(
            int<-rl.MouseButton.MOUSE_BUTTON_RIGHT
        ):
            let _ = app.right_press.press(app.reveal_ticks)
    if not space_down:
        app.space_press.disarm()
    if not right_down:
        app.right_press.disarm()


## The privacy contract: `show` loads the one full texture, every `hide`
## unloads it, and `none` does nothing.  No other function creates one.
function apply_reveal_change(app: ref[App], change: core_reveal.RevealChange) -> void:
    match change:
        core_reveal.RevealChange.show:
            app.pan_dragging = false
            if app.viewer.image_count() == 0:
                let _ = app.viewer.reveal.abort()
                return
            let path = app.viewer.current_path()
            if not app.full_image.load(path):
                let _ = app.viewer.reveal.abort()
        core_reveal.RevealChange.hide:
            app.full_image.veil()
            app.viewer.reset_reveal_zoom()
            app.pan_dragging = false
        core_reveal.RevealChange.none:
            pass


## The largest whole-image zoom factor for the current source and pane.  A
## source already displayed at or above its native size returns 1.0, so wheel
## down cannot upscale past one screen pixel per source pixel.
function image_zoom_limit(app: ref[App]) -> float:
    if (
        not app.full_image.loaded
        or app.full_image.source_width <= 0
        or app.full_image.source_height <= 0
    ):
        return model.MIN_REVEAL_ZOOM
    let screen = current_layout()
    let inner = screen.pane_inner()
    return mosaic.native_zoom_limit(
        app.full_image.source_width,
        app.full_image.source_height,
        inner.width,
        inner.height,
    )


## Left-drag pans the whole-image zoom inside the pane.  The reveal gesture
## uses Space or the right mouse button, so the left button is free while the
## image is revealed and cannot enter the decoy until the reveal is released.
function update_image_pan(
    app: ref[App],
    input: ref[inp.InputSnapshot],
    new_frame: bool,
) -> void:
    if not new_frame:
        return
    let active = (
        app.viewer.image_zoom_active()
        and app.viewer.reveal.reveal_progress() >= 1.0
    )
    if not active:
        app.pan_dragging = false
        return
    let pointer = input.pointer_position()
    if input.mouse_just_pressed(0):
        app.pan_dragging = true
        app.pan_last_x = pointer.x
        app.pan_last_y = pointer.y
        return
    if not input.mouse_button_down(0):
        app.pan_dragging = false
        return
    if not app.pan_dragging:
        return
    let delta_x = pointer.x - app.pan_last_x
    let delta_y = pointer.y - app.pan_last_y
    app.pan_last_x = pointer.x
    app.pan_last_y = pointer.y
    if delta_x == 0.0 and delta_y == 0.0:
        return
    let screen = current_layout()
    let inner = screen.pane_inner()
    let fitted = mosaic.fit_rect(
        app.full_image.source_width,
        app.full_image.source_height,
        inner.x,
        inner.y,
        inner.width,
        inner.height,
    )
    let zoomed_width = fitted.width * app.viewer.image_zoom
    let zoomed_height = fitted.height * app.viewer.image_zoom
    let next_x = mosaic.clamp_pan(
        app.viewer.image_pan_x + delta_x, zoomed_width, inner.width
    )
    let next_y = mosaic.clamp_pan(
        app.viewer.image_pan_y + delta_y, zoomed_height, inner.height
    )
    app.viewer.set_image_pan(next_x, next_y)


## Decode the focused image and every visible filmstrip item into tiny textures.
function ensure_mosaics(app: ref[App], viewer: ref[model.Viewer]) -> void:
    if viewer.image_count() == 0:
        return
    let screen = current_layout()
    let (first_index, visible_rows) = scroll_ops.visible_range(
        viewer.scroll_first,
        viewer.selected,
        screen.visible_rows,
        viewer.image_count(),
    )
    viewer.scroll_first = first_index
    for row in 0..visible_rows:
        let index = first_index + row
        let _ = app.mosaic_cache.ensure(
            index, viewer.folder.image_path_at(index), viewer.mosaic_dim
        )
    let _ = app.mosaic_cache.ensure(
        viewer.selected,
        viewer.folder.image_path_at(viewer.selected),
        viewer.mosaic_dim,
    )


## One-shot navigation keys.  Held arrows repeat in `repeat_navigation`.
function handle_navigation(
    app: ref[App],
    viewer: ref[model.Viewer],
    input: ref[inp.InputSnapshot],
) -> void:
    if not viewer.can_navigate():
        return
    if input.just_pressed(rl.KeyboardKey.KEY_LEFT):
        viewer.select_delta(-1)
        app.nav_cooldown = NAV_REPEAT_DELAY
    else if input.just_pressed(rl.KeyboardKey.KEY_RIGHT):
        viewer.select_delta(1)
        app.nav_cooldown = NAV_REPEAT_DELAY
    else if input.just_pressed(rl.KeyboardKey.KEY_UP):
        viewer.select_delta(-1)
        app.nav_cooldown = NAV_REPEAT_DELAY
    else if input.just_pressed(rl.KeyboardKey.KEY_DOWN):
        viewer.select_delta(1)
        app.nav_cooldown = NAV_REPEAT_DELAY
    else if input.just_pressed(rl.KeyboardKey.KEY_HOME):
        viewer.select_home()
    else if input.just_pressed(rl.KeyboardKey.KEY_END):
        viewer.select_end()
    else if input.just_pressed(rl.KeyboardKey.KEY_PAGE_UP):
        viewer.select_delta(-10)
    else if input.just_pressed(rl.KeyboardKey.KEY_PAGE_DOWN):
        viewer.select_delta(10)


## Repeat held movement keys after the initial delay.  All four arrows move one
## image; the Page keys keep their larger one-shot jumps.  This runs on every
## fixed step, including one-step frames, so a 60 Hz display repeats too.
function repeat_navigation(
    app: ref[App],
    viewer: ref[model.Viewer],
    input: ref[inp.InputSnapshot],
) -> void:
    if not viewer.can_navigate() or app.nav_cooldown != 0:
        return
    let left = input.key_down(rl.KeyboardKey.KEY_LEFT)
    let right = input.key_down(rl.KeyboardKey.KEY_RIGHT)
    let up = input.key_down(rl.KeyboardKey.KEY_UP)
    let down = input.key_down(rl.KeyboardKey.KEY_DOWN)
    if left and not right:
        viewer.select_delta(-1)
        app.nav_cooldown = NAV_REPEAT_RATE
    else if right and not left:
        viewer.select_delta(1)
        app.nav_cooldown = NAV_REPEAT_RATE
    else if up and not down:
        viewer.select_delta(-1)
        app.nav_cooldown = NAV_REPEAT_RATE
    else if down and not up:
        viewer.select_delta(1)
        app.nav_cooldown = NAV_REPEAT_RATE


## Hide first, then wipe every GPU texture.  The black frame is drawn by
## `ui.draw_frame` after the exit request, so no revealed frame is presented.
function panic(
    viewer: ref[model.Viewer],
    full_image: ref[reveal_image.RevealImage],
    mosaic_cache: ref[mosaics.MosaicCache],
) -> void:
    viewer.begin_panic()
    full_image.veil()
    mosaic_cache.drop_all()
    rl.set_window_state(rl.ConfigFlags.FLAG_WINDOW_HIDDEN)
    sapp.request_exit()


public function draw(app: ref[App], frame: sapp.Frame) -> void:
    ui.draw_frame(
        ref_of(app.viewer), ref_of(app.mosaic_cache), ref_of(app.full_image), frame
    )


## Release every texture before the window closes.  A headless run reports the
## leak counters; a non-zero return fails the smoke gate.
public function finish(app: ref[App], headless_frames: int) -> int:
    if (
        app.window_state_path.len() > 0
        and headless_frames == 0
        and not script.active()
        and not app.show_on_first_step
    ):
        save_window_state(ref_of(app))
    let load_count = app.full_image.load_count
    let mosaic_live_count = app.mosaic_cache.live_count()
    let full_live_count = app.full_image.live_count()
    let full_width = app.full_image.source_width
    let full_height = app.full_image.source_height
    let image_count = app.viewer.image_count()
    let browse_row = app.viewer.browse_selected
    let shelf_folders = app.viewer.shelf_count()
    let shelf_writes = app.shelf_writes
    let shelf_error = int<-app.viewer.shelf.error
    let image_zoom = int<-(app.viewer.image_zoom * 100.0 + 0.5)
    let lens_valid = ui.lens_valid()
    let dissolve_valid = ui.dissolve_valid()
    app.full_image.release()
    app.mosaic_cache.release()
    app.viewer.release()
    app.shelf_path.release()
    app.shelf_undo_path.release()
    app.window_state_path.release()
    ui.release()
    # Read after release: closing the window while Space is held unloads here,
    # and the smoke must count that final unload rather than report a leak.
    let unload_count = app.full_image.unload_count
    if headless_frames > 0:
        io.print_format(
            "peektea smoke: frames=%d full_loads=%d full_unloads=%d failures=%d mosaics_before_release=%d full_before_release=%d full_width=%d full_height=%d images=%d lens=%d dissolve=%d browse_row=%d shelf_folders=%d shelf_writes=%d shelf_error=%d image_zoom=%d\n",
            headless_frames,
            load_count,
            unload_count,
            app.full_image.failure_count,
            mosaic_live_count,
            full_live_count,
            full_width,
            full_height,
            image_count,
            if lens_valid: 1 else: 0,
            if dissolve_valid: 1 else: 0,
            browse_row,
            shelf_folders,
            shelf_writes,
            shelf_error,
            image_zoom,
        )
        if load_count != unload_count:
            return 1
    return 0
