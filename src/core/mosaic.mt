## Pure geometry for mosaics and aspect-fit panes.
##
## A mosaic is a bitmap downscaled to `max_dim` pixels on its long edge and then
## drawn with nearest-neighbour filtering, so each mosaic pixel is a visible
## block.  The target size is computed here; the decode and upload live in
## `media/mosaics.mt`.

## A rectangle in screen coordinates.  Kept separate from Raylib so the core
## tests do not need a window.
public struct Rect:
    x: float
    y: float
    width: float
    height: float

## The smallest and largest mosaic long-edge sizes the viewer accepts.
public const MIN_MAX_DIM: int = 8
public const MAX_MAX_DIM: int = 96
public const DEFAULT_MAX_DIM: int = 24


## Clamp a user-supplied mosaic size into the supported range.
public function clamp_max_dim(value: int) -> int:
    if value < MIN_MAX_DIM:
        return MIN_MAX_DIM
    if value > MAX_MAX_DIM:
        return MAX_MAX_DIM
    return value


## Cycle the mosaic strength through four useful steps.
public function next_max_dim(current: int) -> int:
    return match current:
        16: 24
        24: 32
        32: 48
        48: 16
        _: DEFAULT_MAX_DIM


## The downscaled dimensions for an image, preserving aspect ratio.  The long
## edge is `max_dim`; the short edge is at least 1 and never exceeds `max_dim`.
public function target_size(src_w: int, src_h: int, max_dim: int) -> (int, int):
    if src_w <= 0 or src_h <= 0:
        return (0, 0)
    let limit = clamp_max_dim(max_dim)
    if src_w >= src_h:
        var height = limit * src_h / src_w
        if height < 1:
            height = 1
        return (limit, height)
    var width = limit * src_w / src_h
    if width < 1:
        width = 1
    return (width, limit)


## Fit a source rectangle inside a destination rectangle, centred with
## letterboxing.  Returns a zero-size rectangle for a degenerate source.
public function fit_rect(
    src_w: int,
    src_h: int,
    dst_x: float,
    dst_y: float,
    dst_w: float,
    dst_h: float,
) -> Rect:
    if src_w <= 0 or src_h <= 0 or dst_w <= 0.0 or dst_h <= 0.0:
        return Rect(x = dst_x, y = dst_y, width = 0.0, height = 0.0)
    var scale = dst_w / src_w
    let vertical = dst_h / src_h
    if vertical < scale:
        scale = vertical
    let width = src_w * scale
    let height = src_h * scale
    return Rect(
        x = dst_x + (dst_w - width) * 0.5,
        y = dst_y + (dst_h - height) * 0.5,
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
