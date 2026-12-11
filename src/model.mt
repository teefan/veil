## The viewer model: the selected image, the filmstrip position, the reveal
## state, the focus-lens zoom, and the session-only display settings.  No Raylib
## and no file I/O.

import core.library as core_library
import core.mosaic as mosaic
import core.reveal as core_reveal
import core.scroll as scroll_ops

## The focus lens while revealed: one wheel notch is a quarter of a step.
public const MIN_REVEAL_ZOOM: float = 1.0
public const MAX_REVEAL_ZOOM: float = 3.0

const REVEAL_ZOOM_STEP: float = 0.25

public struct Viewer:
    library: core_library.Library
    ## Index into the sorted library.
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
            reveal_zoom = MIN_REVEAL_ZOOM,
            mosaic_dim = mosaic.clamp_dim(mosaic_dim),
            help_open = false,
            decoy = false,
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
        return not this.reveal.revealed and not this.panic and not this.decoy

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
    ## 1x the pane draws the sharp full image; the feathered lens and its blurred
    ## surround appear above it.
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
