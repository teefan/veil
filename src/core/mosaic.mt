## Pure geometry for mosaics and aspect-fit panes.
##
## A mosaic is a bitmap downscaled to `long_edge` pixels on its long edge and
## then drawn with nearest-neighbour filtering, so each mosaic pixel is a
## visible block.  The target size is computed here; decode and upload live in
## `media/mosaics.mt`.

## A rectangle in screen coordinates.  Kept separate from Raylib so the core
## tests do not need a window.
public struct Rect:
    x: float
    y: float
    width: float
    height: float

## The supported range for a mosaic's long edge, and the default strength.
public const MIN_DIM: int = 8
public const MAX_DIM: int = 96
public const DEFAULT_DIM: int = 24


## Clamp a user-supplied mosaic long-edge size into the supported range.
public function clamp_dim(value: int) -> int:
    if value < MIN_DIM:
        return MIN_DIM
    if value > MAX_DIM:
        return MAX_DIM
    return value


## Cycle the mosaic strength through four useful steps.
public function next_dim(current: int) -> int:
    return match current:
        16: 24
        24: 32
        32: 48
        48: 16
        _: DEFAULT_DIM


## The downscaled dimensions for an image, preserving aspect ratio.  The long
## edge is `long_edge`; the short edge is at least 1 and never exceeds it.
public function mosaic_size(
    source_width: int,
    source_height: int,
    long_edge: int,
) -> (int, int):
    if source_width <= 0 or source_height <= 0:
        return (0, 0)
    let limit = clamp_dim(long_edge)
    if source_width >= source_height:
        var height = limit * source_height / source_width
        if height < 1:
            height = 1
        return (limit, height)
    var width = limit * source_width / source_height
    if width < 1:
        width = 1
    return (width, limit)


## Fit a source rectangle inside a destination rectangle, centred with
## letterboxing.  Returns a zero-size rectangle for a degenerate source.
public function fit_rect(
    source_width: int,
    source_height: int,
    dest_x: float,
    dest_y: float,
    dest_width: float,
    dest_height: float,
) -> Rect:
    if (
        source_width <= 0
        or source_height <= 0
        or dest_width <= 0.0
        or dest_height <= 0.0
    ):
        return Rect(x = dest_x, y = dest_y, width = 0.0, height = 0.0)
    var scale = dest_width / source_width
    let vertical = dest_height / source_height
    if vertical < scale:
        scale = vertical
    let width = source_width * scale
    let height = source_height * scale
    return Rect(
        x = dest_x + (dest_width - width) * 0.5,
        y = dest_y + (dest_height - height) * 0.5,
        width = width,
        height = height,
    )


## True when `x, y` is inside a rectangle.
public function rect_contains(rect: Rect, x: float, y: float) -> bool:
    return (
        x >= rect.x
        and x < rect.x + rect.width
        and y >= rect.y
        and y < rect.y + rect.height
    )
