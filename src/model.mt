## The viewer model: the selected image, the filmstrip position, the reveal
## state, and the session-only display settings.  No Raylib and no file I/O.

import core.library as core_library
import core.mosaic as mosaic
import core.reveal as core_reveal
import core.scroll as scroll_ops

public struct Viewer:
    library: core_library.Library
    ## Index into the sorted library.
    selected: int
    ## First filmstrip item currently visible.
    scroll_first: int
    reveal: core_reveal.Reveal
    ## Long-edge pixel count of the mosaic texture.
    mosaic_dim: int
    help_open: bool
    panic: bool


extending Viewer:
    public static function create(
        library: core_library.Library,
        mosaic_dim: int,
        reveal_seconds: int,
    ) -> Viewer:
        return Viewer(
            library = library,
            selected = 0,
            scroll_first = 0,
            reveal = core_reveal.Reveal.create(reveal_seconds),
            mosaic_dim = mosaic.clamp_dim(mosaic_dim),
            help_open = false,
            panic = false,
        )

    public editable function release() -> void:
        this.library.release()

    public function count() -> int:
        return this.library.count()

    public function current_path() -> str:
        return this.library.path_at(this.selected)

    public function current_extension() -> str:
        return this.library.extension_at(this.selected)

    ## True when navigation and settings changes are allowed.  While an image is
    ## revealed, the only accepted key is the panic key: letting the selection
    ## move under a held Space would reveal the next image without a fresh press.
    public function can_navigate() -> bool:
        return not this.reveal.revealed and not this.panic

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

    public editable function cycle_mosaic() -> void:
        this.mosaic_dim = mosaic.next_dim(this.mosaic_dim)

    public editable function toggle_help() -> void:
        this.help_open = not this.help_open

    public editable function begin_panic() -> void:
        this.panic = true
        this.reveal.force_hide()
