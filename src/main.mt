## Veil - a privacy-first folder image viewer.
##
## Every supported image is shown as a mosaic.  Hold Space or the right mouse
## button to reveal the focused image; release, lose focus, or spend the reveal
## lease and it is unloaded again.  Esc or F12 hides the window and quits
## immediately.
##
## Usage: veil [options] <folder>
##   --mosaic N           mosaic long-edge size (default 16)
##   --reveal-seconds N   reveal lease per press, 0 disables (default 180)
##   --fullscreen         start fullscreen
##   --no-window-state    do not remember window size or position
##   --x11                force X11/XWayland (position memory on Wayland)
##   -h, --help           show help
##
## The viewer writes no thumbnails, history, or recent list.  Its only file is
## the tiny window-geometry state (`width height x y`); `--no-window-state`
## disables even that.  The folder is read only, from the command line, and is
## never shown in the window title.

import app as viewer_app
import core.library as library
import core.mosaic as mosaic
import core.window_state as window_state
import std.app as sapp
import std.env as env
import std.fs as fs
import std.libc as libc
import std.path as path
import std.raylib as rl
import std.stdio as io
import std.string as string
import ui.script as script

public const WINDOW_W: int = 1280
public const WINDOW_H: int = 800
public const VERSION: str = "0.1.0"

const DEFAULT_REVEAL_SECONDS: int = 180
const MOSAIC_CACHE_CAPACITY: int = 48


function print_usage() -> void:
    io.print_line("Veil - privacy-first image viewer")
    io.print_line("")
    io.print_line("Usage: veil [options] <folder>")
    io.print_line("")
    io.print_line("Every supported image in <folder> is shown as a mosaic. Hold")
    io.print_line("Space or the right mouse button to reveal the focused image;")
    io.print_line("release to veil it again. Esc or F12 hides the window and quits")
    io.print_line("immediately.")
    io.print_line("")
    io.print_line("Options:")
    io.print_line("  --mosaic N           mosaic long-edge size (default 16)")
    io.print_line("  --reveal-seconds N   reveal lease per press,")
    io.print_line("                       0 disables (default 180)")
    io.print_line("  --fullscreen         start fullscreen")
    io.print_line("  --no-window-state    do not remember window size or position")
    io.print_line("  --x11                force X11/XWayland")
    io.print_line("                       (position memory on Wayland)")
    io.print_line("  -h, --help           show this help")
    io.print_line("  -V, --version        show the version")
    io.print_line("")
    io.print_line("Veil reads images only. Its only file is the window-geometry state")
    io.print_line("(disable with --no-window-state). It writes no thumbnails, history,")
    io.print_line("or recent list, and never shows the folder or a filename.")
    io.print_line("Mosaic is a glance deterrent, not encryption.")


function all_digits(value: str) -> bool:
    if value.len == 0:
        return false
    var index: ptr_uint = 0
    while index < value.len:
        let value_byte = value.byte_at(index)
        if value_byte < 48 or value_byte > 57:
            return false
        index += 1
    return true


function usage_error(message: str) -> int:
    io.print_line(f"veil: #{message}")
    print_usage()
    return 2


## `$XDG_STATE_HOME/veil/window`, or `$HOME/.local/state/veil/window` when the
## variable is unset.  Returns an empty string when neither is usable, which
## disables persistence rather than writing somewhere unexpected.
function state_file_path() -> string.String:
    var base = string.String.create()
    var found = false
    match env.get("XDG_STATE_HOME"):
        Option.some as value:
            if value.value.len > 0 and value.value.byte_at(0) == '/':
                base.assign(value.value)
                found = true
        Option.none:
            pass
    if not found:
        match env.home():
            Option.some as value:
                if value.value.len > 0 and value.value.byte_at(0) == '/':
                    base.assign(value.value)
                    base.append("/.local/state")
                    found = true
            Option.none:
                pass
    if not found:
        base.release()
        return string.String.create()
    var veil_dir = path.join(base.as_str(), "veil")
    base.release()
    let state_path = path.join(veil_dir.as_str(), "window")
    veil_dir.release()
    return state_path


function load_window_state(state_path: str) -> Option[window_state.WindowState]:
    match fs.read_text(state_path):
        Result.failure as failure:
            var error = failure.error
            error.release()
            return Option[window_state.WindowState].none
        Result.success as payload:
            var content = payload.value
            defer: content.release()
            return window_state.parse(content.as_str())


function in_wayland_session() -> bool:
    match env.get("WAYLAND_DISPLAY"):
        Option.some as value:
            return value.value.len > 0
        Option.none:
            return false


function main(args: span[str]) -> int:
    var folder: str = ""
    var mosaic_dim: int = mosaic.DEFAULT_DIM
    var reveal_seconds: int = DEFAULT_REVEAL_SECONDS
    var fullscreen: bool = false
    var remember_window: bool = true
    var force_x11: bool = false

    var index: ptr_uint = 1
    var end_of_options = false
    while index < args.len:
        let arg = unsafe: read(args.data + index)
        if not end_of_options and arg.equal("--"):
            end_of_options = true
        else if not end_of_options and (arg.equal("-h") or arg.equal("--help")):
            print_usage()
            return 0
        else if not end_of_options and (arg.equal("-V") or arg.equal("--version")):
            io.print_line(f"veil #{VERSION}")
            return 0
        else if not end_of_options and arg.equal("--fullscreen"):
            fullscreen = true
        else if not end_of_options and arg.equal("--no-window-state"):
            remember_window = false
        else if not end_of_options and arg.equal("--x11"):
            force_x11 = true
        else if not end_of_options and arg.equal("--mosaic"):
            index += 1
            if index >= args.len:
                return usage_error("--mosaic needs a value")
            let value = unsafe: read(args.data + index)
            if not all_digits(value):
                return usage_error("--mosaic needs a positive integer")
            mosaic_dim = libc.parse_int(value)
        else if not end_of_options and arg.equal("--reveal-seconds"):
            index += 1
            if index >= args.len:
                return usage_error("--reveal-seconds needs a value")
            let value = unsafe: read(args.data + index)
            if not all_digits(value):
                return usage_error("--reveal-seconds needs a non-negative integer")
            reveal_seconds = libc.parse_int(value)
        else if not end_of_options and arg.len > 1 and arg.byte_at(0) == 45:
            io.print_line(f"veil: unknown option #{arg}")
            print_usage()
            return 2
        else:
            if folder.len > 0:
                return usage_error("only one folder may be opened at a time")
            folder = arg
        index += 1

    if folder.len == 0:
        print_usage()
        return 2

    if force_x11:
        let _ = env.remove("WAYLAND_DISPLAY")
    let wayland = in_wayland_session()

    let scripted = script.start_from_env()
    var app_config = sapp.AppConfig.create(WINDOW_W, WINDOW_H, "Veil")
    app_config.env_var = "MT_VEIL_SMOKE_FRAMES"
    let headless = app_config.resolve_headless() > 0
    let use_state = remember_window and not fullscreen and not scripted and not headless
    var state_path = string.String.create()
    defer: state_path.release()
    var saved = Option[window_state.WindowState].none
    if use_state:
        var loaded = state_file_path()
        state_path.assign(loaded.as_str())
        loaded.release()
        if state_path.len() > 0:
            saved = load_window_state(state_path.as_str())

    var window_x = -1
    var window_y = -1
    var place_window = false
    match saved:
        Option.some as payload:
            app_config.width = payload.value.width
            app_config.height = payload.value.height
            if not wayland:
                window_x = payload.value.x
                window_y = payload.value.y
                place_window = true
        Option.none:
            pass

    let config = viewer_app.Config(
        mosaic_dim = mosaic_dim,
        reveal_seconds = reveal_seconds,
        mosaic_cache_capacity = MOSAIC_CACHE_CAPACITY,
        window_state_path = if use_state: state_path.as_str() else: "",
        window_x = window_x,
        window_y = window_y,
        place_window = place_window,
    )
    match viewer_app.open(folder, config):
        Result.failure as failure:
            match failure.error:
                library.LibraryError.cannot_open:
                    io.print_line("veil: cannot open that folder")
                library.LibraryError.cannot_read:
                    io.print_line("veil: cannot read that folder")
                library.LibraryError.empty:
                    io.print_line("veil: no supported images in that folder")
            return 3
        Result.success as payload:
            var state = payload.value
            var window_flags = rl.ConfigFlags.FLAG_WINDOW_RESIZABLE
            if fullscreen:
                window_flags = window_flags | rl.ConfigFlags.FLAG_FULLSCREEN_MODE
            if scripted or headless or place_window:
                window_flags = window_flags | rl.ConfigFlags.FLAG_WINDOW_HIDDEN
            rl.set_config_flags(window_flags)
            rl.set_trace_log_level(int<-rl.TraceLogLevel.LOG_NONE)
            return sapp.run[viewer_app.App](
                app_config,
                ref_of(state),
                viewer_app.latch,
                viewer_app.step,
                viewer_app.draw,
                viewer_app.finish,
            )
