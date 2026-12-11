## The viewer model: the selected image, the filmstrip position, the reveal
## state, and the session-only display settings.  No Raylib and no file I/O.

import core.library as library
import core.mosaic as mosaic
import core.reveal as reveal

public struct Viewer:
    library: library.Library
    selected: int
    scroll: int
    reveal: reveal.Reveal
    mosaic_dim: int
    help: bool
    panic: bool


extending Viewer:
    public static function create(
        library_value: library.Library,
        mosaic_dim: int,
        reveal_seconds: int,
    ) -> Viewer:
        return Viewer(
            library = library_value,
            selected = 0,
            scroll = 0,
            reveal = reveal.Reveal.create(reveal_seconds),
            mosaic_dim = mosaic.clamp_max_dim(mosaic_dim),
            help = false,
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
        if index < 0:
            this.selected = 0
        else if index >= this.count():
            this.selected = this.count() - 1
        else:
            this.selected = index

    public editable function select_delta(delta: int) -> void:
        this.select(this.selected + delta)

    public editable function select_home() -> void:
        this.select(0)

    public editable function select_end() -> void:
        this.select(this.count() - 1)

    public editable function cycle_mosaic() -> void:
        this.mosaic_dim = mosaic.next_max_dim(this.mosaic_dim)

    public editable function toggle_help() -> void:
        this.help = not this.help

    public editable function begin_panic() -> void:
        this.panic = true
        this.reveal.force_hide()
