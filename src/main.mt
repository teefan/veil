## PeekTea - a privacy-first folder image viewer.
##
## Every supported image is shown as a mosaic.  Double-press Space or the right
## mouse button, then hold the second press, to reveal the focused image; the
## photo resolves over 1.5 seconds.  Release, lose focus, or spend the reveal
## lease and it is unloaded again.  A folder with no images, or Tab, opens the
## folder navigator.  Esc or F12 hides the window and quits immediately.
##
## Usage: peektea [options] [folder|image]
##   --root PATH          bound navigation to PATH (default: filesystem)
##   --browse             start in the navigator even when images exist
##   --recursive          include images from subfolders
##   --shelf              start in the saved-folder shelf
##   --shelf-file PATH    use a specific shelf index
##   --no-shelf           disable the shelf for this session
##   --mosaic N           mosaic long-edge size (default 16)
##   --reveal-seconds N   reveal lease per hold, 0 disables (default 180)
##   --fullscreen         start fullscreen
##   --no-window-state    do not remember window size or position
##   --x11                force X11/XWayland (position memory on Wayland)
##   -h, --help           show help
##   -V, --version        show the version
##
## The viewer writes no thumbnails, history, or recent list.  It writes only the
## tiny window-geometry state (`width height x y`) and, when folders are saved, a
## shelf index of folder paths.  `--no-window-state` and `--no-shelf` disable
## those writes.  The folder and its images are read only.  Image filenames and
## the absolute path are never shown; directory names appear only in the
## navigator and shelf.

import app as viewer_app
import core.library as library
import core.mosaic as mosaic
import core.window_state as window_state
import app_shell as sapp
import std.env as env
import std.fs as fs
import std.libc as libc
import std.path as path
import std.raylib as rl
import std.stdio as io
import std.string as string
import ui.script as script
import version

public const WINDOW_W: int = 1280
public const WINDOW_H: int = 800

const DEFAULT_REVEAL_SECONDS: int = 180
const MOSAIC_CACHE_CAPACITY: int = 48


function print_usage() -> void:
    io.print_line(f"PeekTea #{version.VALUE} - privacy-first image viewer")
    io.print_line("")
    io.print_line("Usage: peektea [options] [folder|image]")
    io.print_line("")
    io.print_line("Every supported image in the folder is shown as a mosaic. Double-")
    io.print_line("press Space or the right mouse button, then hold the second")
    io.print_line("press: the mosaic resolves to the photo over 1.5 seconds. Release")
    io.print_line("to veil it again. Esc or F12 hides the window and quits")
    io.print_line("immediately. With no path, PeekTea starts in the current directory;")
    io.print_line("a folder without images opens in the folder navigator.")
    io.print_line("With --recursive, the filmstrip also includes images from")
    io.print_line("subfolders; the scan reads names only, never pixels.")
    io.print_line("")
    io.print_line("Options:")
    io.print_line("  --root PATH          bound navigation to PATH")
    io.print_line("                       (default: the filesystem)")
    io.print_line("  --browse             start in the navigator")
    io.print_line("                       even when images exist")
    io.print_line("  --recursive          include images from subfolders")
    io.print_line("                       in the filmstrip and counts")
    io.print_line("  --shelf              start in the saved-folder shelf")
    io.print_line("  --shelf-file PATH    use a specific shelf index")
    io.print_line("  --no-shelf           disable the shelf for this session")
    io.print_line("  --mosaic N           mosaic long-edge size (default 16)")
    io.print_line("  --reveal-seconds N   reveal lease per hold,")
    io.print_line("                       0 disables (default 180)")
    io.print_line("  --fullscreen         start fullscreen")
    io.print_line("  --no-window-state    do not remember window size or position")
    io.print_line("  --x11                force X11/XWayland")
    io.print_line("                       (position memory on Wayland)")
    io.print_line("  -h, --help           show this help")
    io.print_line("  -V, --version        show the version")
    io.print_line("")
    io.print_line("PeekTea never modifies your photos. It writes the window geometry")
    io.print_line("and, when you save folders, a shelf index of folder paths. The")
    io.print_line("shelf stores no image paths, thumbnails, pixels, or history; use")
    io.print_line("--no-window-state or --no-shelf to disable either file. It never")
    io.print_line("shows an image filename or the absolute path. Folder names appear")
    io.print_line("only in the navigator and shelf.")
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
    io.print_line(f"peektea: #{message}")
    print_usage()
    return 2


## A path that Linux accepts but the text UI cannot represent.  This is a
## normal open failure, not a CLI usage mistake.
function path_error(message: str) -> int:
    io.print_line(f"peektea: #{message}")
    return 3


## `$XDG_STATE_HOME/veil`, or `$HOME/.local/state/veil` when the variable is
## unset.  Returns an empty string when neither is usable.
function state_directory_path() -> string.String:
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
    let veil_dir = path.join(base.as_str(), "veil")
    base.release()
    return veil_dir


## `$XDG_STATE_HOME/veil/window` and `$XDG_STATE_HOME/veil/shelf` share this
## directory; an empty string means no state directory is usable.
function state_child_path(name: str) -> string.String:
    var veil_dir = state_directory_path()
    defer: veil_dir.release()
    if veil_dir.len() == 0:
        return string.String.create()
    return path.join(veil_dir.as_str(), name)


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
    var root_arg: str = ""
    var mosaic_dim: int = mosaic.DEFAULT_DIM
    var reveal_seconds: int = DEFAULT_REVEAL_SECONDS
    var fullscreen: bool = false
    var remember_window: bool = true
    var force_x11: bool = false
    var force_browse: bool = false
    var recursive: bool = false
    var shelf_enabled: bool = true
    var start_in_shelf: bool = false
    var shelf_file_arg: str = ""
    var shelf_path = string.String.create()
    defer: shelf_path.release()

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
            io.print_line(f"peektea #{version.VALUE}")
            return 0
        else if not end_of_options and arg.equal("--fullscreen"):
            fullscreen = true
        else if not end_of_options and arg.equal("--no-window-state"):
            remember_window = false
        else if not end_of_options and arg.equal("--x11"):
            force_x11 = true
        else if not end_of_options and arg.equal("--browse"):
            force_browse = true
        else if not end_of_options and arg.equal("--recursive"):
            recursive = true
        else if not end_of_options and arg.equal("--shelf"):
            start_in_shelf = true
        else if not end_of_options and arg.equal("--no-shelf"):
            shelf_enabled = false
        else if not end_of_options and arg.equal("--shelf-file"):
            index += 1
            if index >= args.len:
                return usage_error("--shelf-file needs a value")
            shelf_file_arg = unsafe: read(args.data + index)
            if shelf_file_arg.len == 0:
                return usage_error("--shelf-file needs a value")
        else if not end_of_options and arg.equal("--root"):
            index += 1
            if index >= args.len:
                return usage_error("--root needs a value")
            root_arg = unsafe: read(args.data + index)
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
            io.print_line(f"peektea: unknown option #{arg}")
            print_usage()
            return 2
        else:
            if folder.len > 0:
                return usage_error("only one folder may be opened at a time")
            folder = arg
        index += 1

    if not shelf_enabled and (start_in_shelf or shelf_file_arg.len > 0):
        return usage_error("--no-shelf cannot be combined with --shelf or --shelf-file")
    if shelf_enabled:
        if shelf_file_arg.len > 0:
            shelf_path.assign(shelf_file_arg)
        else:
            var default_path = state_child_path("shelf")
            shelf_path.assign(default_path.as_str())
            default_path.release()
        if shelf_path.len() == 0:
            shelf_enabled = false
    if start_in_shelf and not shelf_enabled:
        return usage_error("cannot start in the shelf without a state directory")

    if force_x11:
        let _ = env.remove("WAYLAND_DISPLAY")
    let wayland = in_wayland_session()

    ## Resolve the start folder, an optional start image, and the root bound.
    var start: string.String
    var start_file: string.String
    var root: string.String
    defer: start.release()
    defer: start_file.release()
    defer: root.release()

    if root_arg.len > 0:
        match fs.canonicalize(root_arg):
            Result.success as payload:
                root = payload.value
            Result.failure as failure:
                var error = failure.error
                error.release()
                return usage_error("--root is not a readable folder")
        if not root.as_str().is_valid_utf8():
            return usage_error("--root is not valid UTF-8")
        if not fs.is_directory(root.as_str()):
            return usage_error("--root is not a directory")
    else:
        root = string.String.from_str("/")

    if folder.len > 0:
        match fs.canonicalize(folder):
            Result.success as payload:
                var canonical = payload.value
                if fs.is_directory(canonical.as_str()):
                    start = string.String.from_str(canonical.as_str())
                else if fs.is_file(canonical.as_str()):
                    if not library.is_supported_image(canonical.as_str()):
                        canonical.release()
                        return usage_error("that file is not a supported image")
                    start_file = string.String.from_str(canonical.as_str())
                    start = string.String.from_str(path.dirname(canonical.as_str()))
                else:
                    canonical.release()
                    io.print_line("peektea: cannot open that folder")
                    return 3
                canonical.release()
            Result.failure as failure:
                var error = failure.error
                error.release()
                io.print_line("peektea: cannot open that folder")
                return 3
    else:
        if root_arg.len > 0:
            start = string.String.from_str(root.as_str())
        else:
            match fs.current_directory():
                Result.success as payload:
                    start = payload.value
                Result.failure as failure:
                    var error = failure.error
                    error.release()
                    io.print_line("peektea: cannot read the current directory")
                    return 3

    if not start.as_str().is_valid_utf8():
        return path_error("cannot open a folder whose path is not valid UTF-8")
    if start_file.len > 0 and not start_file.as_str().is_valid_utf8():
        return path_error("that image path is not valid UTF-8")
    if not path.is_within_root(start.as_str(), root.as_str()):
        return usage_error("the start folder is outside --root")

    let scripted = script.start_from_env()
    var app_config = sapp.AppConfig.create(WINDOW_W, WINDOW_H, "PeekTea")
    app_config.env_var = "MT_PEEKTEA_SMOKE_FRAMES"
    let headless = app_config.resolve_headless() > 0
    let use_state = remember_window and not fullscreen and not scripted and not headless
    var state_path = string.String.create()
    defer: state_path.release()
    var saved = Option[window_state.WindowState].none
    if use_state:
        var loaded = state_child_path("window")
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
        root = root.as_str(),
        force_browse = force_browse,
        recursive = recursive,
        shelf_path = if shelf_enabled: shelf_path.as_str() else: "",
        shelf_enabled = shelf_enabled,
        start_in_shelf = start_in_shelf,
        window_x = window_x,
        window_y = window_y,
        place_window = place_window,
    )
    match viewer_app.open(start.as_str(), config):
        Result.failure as failure:
            match failure.error:
                library.LibraryError.cannot_open:
                    io.print_line("peektea: cannot open that folder")
                library.LibraryError.cannot_read:
                    io.print_line("peektea: cannot read that folder")
                library.LibraryError.outside_root:
                    io.print_line("peektea: that folder is outside the root")
            return 3
        Result.success as payload:
            var state = payload.value
            if start_file.len > 0:
                let _ = state.viewer.select_image_path(start_file.as_str())
            if force_browse:
                state.viewer.enter_browse()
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
