## The app shell: input latch, reveal transitions, lazy mosaic loading, panic,
## and the frame callback.  The model owns selection and the reveal state; the
## media modules own texture lifetimes; `ui/draw.mt` owns pixels.

import core.library as library
import core.reveal as core_reveal
import media.mosaics as mosaics
import media.reveal_image as reveal_image
import model
import std.app as sapp
import std.input as inp
import std.raylib as rl
import std.stdio as io
import ui.draw as ui
import ui.layout as layout
import ui.script as script

public struct Config:
    mosaic_dim: int
    reveal_seconds: int
    cache_capacity: int

public struct App:
    viewer: model.Viewer
    mosaics: mosaics.MosaicCache
    image: reveal_image.RevealImage
    config: Config
    ## The last displayed-frame token consumed by `step`.  `std.app` may run
    ## several fixed steps for one latched snapshot; one-shot keys and the wheel
    ## must only apply to the first.
    last_token: int
    nav_cooldown: int
    ## The mosaic strength the cache was built with.
    cache_dim: int

## Incremented once per `latch` (one displayed frame).
var latch_generation: int = 0


## Fill the snapshot from a UI script when one is active, otherwise from Raylib.
## `std.app.latch_input` covers the common movement keys; the viewer adds the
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
    latch_generation += 1


public function open(folder: str, config: Config) -> Result[App, library.LibraryError]:
    let library_value = try library.Library.open(folder)
    let viewer = model.Viewer.create(
        library_value, config.mosaic_dim, config.reveal_seconds
    )
    return Result[App, library.LibraryError].success(value = App(
        viewer = viewer,
        mosaics = mosaics.MosaicCache.create(config.cache_capacity),
        image = reveal_image.RevealImage.create(),
        config = config,
        last_token = -1,
        nav_cooldown = 0,
        cache_dim = viewer.mosaic_dim,
    ))


## One fixed step.  The privacy-critical transitions happen here:
## Space show -> load full; Space release/focus loss/lease expiry -> unload full.
public function step(app: ref[App], input: ref[inp.InputSnapshot], dt: double) -> void:
    let _ = dt
    if app.viewer.panic:
        # A draw-time PANIC button sets the flag; route it through the same
        # wipe/hide/exit path as the keyboard.
        panic(ref_of(app.viewer), ref_of(app.image), ref_of(app.mosaics))
        return
    let new_frame = app.last_token != latch_generation
    if new_frame:
        app.last_token = latch_generation

    if input.just_pressed(rl.KeyboardKey.KEY_ESCAPE) or input.just_pressed(
        rl.KeyboardKey.KEY_F12
    ):
        panic(ref_of(app.viewer), ref_of(app.image), ref_of(app.mosaics))
        return

    if new_frame and input.just_pressed(rl.KeyboardKey.KEY_F1):
        if not app.viewer.reveal.revealed:
            app.viewer.toggle_help()

    let space = input.key_down(rl.KeyboardKey.KEY_SPACE) and not app.viewer.help
    let focused = rl.is_window_focused() or script.active()
    let change = app.viewer.reveal.update(space, focused)
    apply_reveal_change(ref_of(app), change)

    if app.viewer.reveal.revealed:
        ensure_mosaics(ref_of(app), ref_of(app.viewer))
        return
    if app.viewer.help:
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
    # Held left/right repeats after the initial delay.  This runs on every
    # fixed step, including one-step frames, so a 60 Hz display repeats too.
    repeat_horizontal(ref_of(app), ref_of(app.viewer), input)

    if app.viewer.mosaic_dim != app.cache_dim:
        app.mosaics.drop_all()
        app.cache_dim = app.viewer.mosaic_dim
    ensure_mosaics(ref_of(app), ref_of(app.viewer))


## The reveal transition is deliberately explicit: `RevealChange.show` means
## "load now", and every hide path unloads.  Keeping this in one function is the
## whole privacy contract.
function apply_reveal_change(app: ref[App], change: core_reveal.RevealChange) -> void:
    match change:
        core_reveal.RevealChange.show:
            let path = app.viewer.current_path()
            if not app.image.load(path):
                let _ = app.viewer.reveal.abort()
        core_reveal.RevealChange.hide:
            app.image.veil()
        core_reveal.RevealChange.none:
            pass


function ensure_mosaics(app: ref[App], viewer: ref[model.Viewer]) -> void:
    let screen = layout.Layout.compute(rl.get_screen_width(), rl.get_screen_height())
    let first = screen.first_visible(viewer.count(), viewer.selected, viewer.scroll)
    viewer.scroll = first
    var rows = screen.rows
    let visible = viewer.count() - first
    if visible < rows:
        rows = visible
    if rows < 0:
        rows = 0
    for row in 0..rows:
        let index = first + row
        let _ = app.mosaics.ensure(
            index, viewer.library.path_at(index), viewer.mosaic_dim
        )
    let _ = app.mosaics.ensure(
        viewer.selected,
        viewer.library.path_at(viewer.selected),
        viewer.mosaic_dim,
    )


function handle_navigation(
    app: ref[App],
    viewer: ref[model.Viewer],
    input: ref[inp.InputSnapshot],
) -> void:
    if not viewer.can_navigate():
        return
    if input.just_pressed(rl.KeyboardKey.KEY_LEFT):
        viewer.select_delta(-1)
        app.nav_cooldown = 18
    else if input.just_pressed(rl.KeyboardKey.KEY_RIGHT):
        viewer.select_delta(1)
        app.nav_cooldown = 18
    else if input.just_pressed(rl.KeyboardKey.KEY_UP):
        viewer.select_delta(-5)
    else if input.just_pressed(rl.KeyboardKey.KEY_DOWN):
        viewer.select_delta(5)
    else if input.just_pressed(rl.KeyboardKey.KEY_HOME):
        viewer.select_home()
    else if input.just_pressed(rl.KeyboardKey.KEY_END):
        viewer.select_end()
    else if input.just_pressed(rl.KeyboardKey.KEY_PAGE_UP):
        viewer.select_delta(-10)
    else if input.just_pressed(rl.KeyboardKey.KEY_PAGE_DOWN):
        viewer.select_delta(10)


function repeat_horizontal(
    app: ref[App],
    viewer: ref[model.Viewer],
    input: ref[inp.InputSnapshot],
) -> void:
    if not viewer.can_navigate() or app.nav_cooldown != 0:
        return
    let left = input.key_down(rl.KeyboardKey.KEY_LEFT)
    let right = input.key_down(rl.KeyboardKey.KEY_RIGHT)
    if left and not right:
        viewer.select_delta(-1)
        app.nav_cooldown = 6
    else if right and not left:
        viewer.select_delta(1)
        app.nav_cooldown = 6


## Hide first, then wipe every GPU texture.  The black frame is drawn by
## `ui.draw.frame` after the exit request, so no revealed frame is presented.
function panic(
    viewer: ref[model.Viewer],
    image: ref[reveal_image.RevealImage],
    cache: ref[mosaics.MosaicCache],
) -> void:
    viewer.begin_panic()
    image.veil()
    cache.drop_all()
    rl.set_window_state(rl.ConfigFlags.FLAG_WINDOW_HIDDEN)
    sapp.request_exit()


public function draw(app: ref[App], frame: sapp.Frame) -> void:
    ui.frame(ref_of(app.viewer), ref_of(app.mosaics), ref_of(app.image), frame)


## Release every texture before the window closes.  A headless run reports the
## leak counters; a non-zero return fails the smoke gate.
public function finish(app: ref[App], headless_frames: int) -> int:
    let loads = app.image.loads
    let mosaic_live = app.mosaics.live_count()
    let full_live = app.image.live_count()
    app.image.release()
    app.mosaics.release()
    app.viewer.release()
    # Read after release: closing the window while Space is held unloads here,
    # and the smoke must count that final unload rather than report a leak.
    let unloads = app.image.unloads
    if headless_frames > 0:
        io.print_format(
            "veil smoke: frames=%d full_loads=%d full_unloads=%d failures=%d mosaics_before_release=%d full_before_release=%d\n",
            headless_frames,
            loads,
            unloads,
            app.image.failures,
            mosaic_live,
            full_live,
        )
        if loads != unloads:
            return 1
    return 0
