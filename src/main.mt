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
##   -h, --help           show help
##
## The viewer writes no thumbnails, history, config, or recent list.  The folder
## is read only, from the command line, and is never shown in the window title.

import app as viewer_app
import core.library as library
import core.mosaic as mosaic
import std.app as sapp
import std.libc as libc
import std.raylib as rl
import std.stdio as io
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
    io.print_line("  -h, --help           show this help")
    io.print_line("  -V, --version        show the version")
    io.print_line("")
    io.print_line("Veil reads images only. It writes no thumbnails, history, config,")
    io.print_line("or recent list, and it never shows the folder or a filename.")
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


function main(args: span[str]) -> int:
    var folder: str = ""
    var mosaic_dim: int = mosaic.DEFAULT_DIM
    var reveal_seconds: int = DEFAULT_REVEAL_SECONDS
    var fullscreen: bool = false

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

    let scripted = script.start_from_env()
    let config = viewer_app.Config(
        mosaic_dim = mosaic_dim,
        reveal_seconds = reveal_seconds,
        mosaic_cache_capacity = MOSAIC_CACHE_CAPACITY,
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
            var app_config = sapp.AppConfig.create(WINDOW_W, WINDOW_H, "Veil")
            app_config.env_var = "MT_VEIL_SMOKE_FRAMES"
            let headless = app_config.resolve_headless() > 0
            var window_flags = rl.ConfigFlags.FLAG_WINDOW_RESIZABLE
            if fullscreen:
                window_flags = window_flags | rl.ConfigFlags.FLAG_FULLSCREEN_MODE
            if scripted or headless:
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
