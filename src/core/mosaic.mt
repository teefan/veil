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

## An 8-bit colour, kept separate from Raylib for the pure tone tests.
public struct Rgb:
    red: ubyte
    green: ubyte
    blue: ubyte

## The supported range for a mosaic's long edge, and the default strength.
public const MIN_DIM: int = 8
public const MAX_DIM: int = 96
public const DEFAULT_DIM: int = 16

## Every mosaic pixel is mapped onto this many flat tones.  Quantizing away
## colour and gradients is what makes a mosaic a glance deterrent; a plain
## downscale keeps both, and faces survive at surprisingly low resolutions.
public const TONE_LEVELS: int = 5

## The fixed dark-to-light ramp.  It uses the app's teal/cream palette, so every
## folder looks like abstract tile work rather than a wall of tiny photographs.
const TONE_DARK: Rgb = Rgb(red = 10, green = 38, blue = 36)
const TONE_LIGHT: Rgb = Rgb(red = 226, green = 240, blue = 234)


## Clamp a user-supplied mosaic long-edge size into the supported range.
public function clamp_dim(value: int) -> int:
    if value < MIN_DIM:
        return MIN_DIM
    if value > MAX_DIM:
        return MAX_DIM
    return value


## Cycle the mosaic strength through the useful steps.  The strongest step is
## also the default; the cycle wraps from 48 back to 8.
public function next_dim(current: int) -> int:
    return match current:
        8: 16
        16: 24
        24: 32
        32: 48
        48: 8
        _: DEFAULT_DIM


## Rec. 601 luma in integer arithmetic.  The mosaic only needs five buckets, so
## the integer form is exact enough and has no float rounding to test.
public function luminance(red: ubyte, green: ubyte, blue: ubyte) -> ubyte:
    let weighted = int<-red * 77 + int<-green * 150 + int<-blue * 29
    return ubyte<-(weighted >> 8)


## Quantize luma into [0, TONE_LEVELS).  A higher luma maps to a lighter tone.
public function tone_level(value: ubyte) -> int:
    let level = (int<-value * TONE_LEVELS) / 256
    if level >= TONE_LEVELS:
        return TONE_LEVELS - 1
    return level


## Map a quantized tone level onto the fixed ramp.  Out-of-range levels clamp,
## so the media layer never has to validate a pixel.
public function tone_color(level: int) -> Rgb:
    var clamped = level
    if clamped < 0:
        clamped = 0
    if clamped >= TONE_LEVELS:
        clamped = TONE_LEVELS - 1
    let last = TONE_LEVELS - 1
    let low = last - clamped
    return Rgb(
        red = ubyte<-(
            (int<-TONE_DARK.red * low + int<-TONE_LIGHT.red * clamped) / last
        ),
        green = ubyte<-(
            (int<-TONE_DARK.green * low + int<-TONE_LIGHT.green * clamped) / last
        ),
        blue = ubyte<-(
            (int<-TONE_DARK.blue * low + int<-TONE_LIGHT.blue * clamped) / last
        ),
    )


## The complete pixel treatment: colour is discarded, luma is quantized, and
## the result is a flat tone on the ramp.  Composition survives; hue, skin tone,
## text edges, and smooth gradients do not.
public function privacy_tone(red: ubyte, green: ubyte, blue: ubyte) -> Rgb:
    return tone_color(tone_level(luminance(red, green, blue)))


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


## The largest whole-image zoom factor, relative to the fitted rectangle, that
## does not enlarge the source past one screen pixel per source pixel.  An image
## that is already fitted at or above its native size returns 1.0.
public function native_zoom_limit(
    source_width: int,
    source_height: int,
    dest_width: float,
    dest_height: float,
) -> float:
    if (
        source_width <= 0
        or source_height <= 0
        or dest_width <= 0.0
        or dest_height <= 0.0
    ):
        return 1.0
    var scale = dest_width / source_width
    let vertical = dest_height / source_height
    if vertical < scale:
        scale = vertical
    if scale >= 1.0:
        return 1.0
    return 1.0 / scale


## Pointer-driven pan offset for a whole-image zoom that overflows the pane.
## The pointer is mapped across the pane so the source point under the cursor
## matches the fitted view; a non-overflowing axis has no pan range.
public function cursor_pan(
    pointer_x: float,
    pointer_y: float,
    inner: Rect,
    content_width: float,
    content_height: float,
) -> (float, float):
    if inner.width <= 0.0 or inner.height <= 0.0:
        return (0.0, 0.0)
    let center_x = inner.x + inner.width * 0.5
    let center_y = inner.y + inner.height * 0.5
    var normalized_x = (pointer_x - center_x) / (inner.width * 0.5)
    var normalized_y = (pointer_y - center_y) / (inner.height * 0.5)
    if normalized_x < -1.0:
        normalized_x = -1.0
    if normalized_x > 1.0:
        normalized_x = 1.0
    if normalized_y < -1.0:
        normalized_y = -1.0
    if normalized_y > 1.0:
        normalized_y = 1.0
    var max_x = (content_width - inner.width) * 0.5
    var max_y = (content_height - inner.height) * 0.5
    if max_x < 0.0:
        max_x = 0.0
    if max_y < 0.0:
        max_y = 0.0
    return (-normalized_x * max_x, -normalized_y * max_y)


## True when `x, y` is inside a rectangle.
public function rect_contains(rect: Rect, x: float, y: float) -> bool:
    return (
        x >= rect.x
        and x < rect.x + rect.width
        and y >= rect.y
        and y < rect.y + rect.height
    )
