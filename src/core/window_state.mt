## Window geometry persistence.
##
## The app remembers only the window size and position.  The file is four
## integers: `width height x y`.  Parsing is pure so the format is testable
## without a window or a filesystem; `main.mt` owns the path and the I/O.
##
## The state deliberately contains no folder, filename, or image data.  A missing
## or malformed file is ignored, and `--no-window-state` disables the file
## entirely.

## `std.str` brings the `str` byte helpers (`byte_at`) into scope.
import std.str as text

public const MIN_WIDTH: int = 640
public const MIN_HEIGHT: int = 480
public const MAX_WIDTH: int = 8192
public const MAX_HEIGHT: int = 8192

public struct WindowState:
    width: int
    height: int
    x: int
    y: int


struct Cursor:
    text: str
    index: ptr_uint


function is_space(value: ubyte) -> bool:
    return value == 32 or value == 9 or value == 10 or value == 13


function scan_int(cursor: ref[Cursor]) -> Option[int]:
    let source = cursor.text
    while cursor.index < source.len and is_space(source.byte_at(cursor.index)):
        cursor.index += 1
    if cursor.index >= source.len:
        return Option[int].none
    var negative = false
    if source.byte_at(cursor.index) == 45:
        negative = true
        cursor.index += 1
    let start = cursor.index
    var value: int = 0
    while cursor.index < source.len:
        let value_byte = source.byte_at(cursor.index)
        if value_byte < 48 or value_byte > 57:
            break
        value = value * 10 + int<-value_byte - 48
        cursor.index += 1
    if cursor.index == start:
        return Option[int].none
    if negative:
        value = -value
    return Option[int].some(value = value)


## Parse `width height x y` from `text`.  A malformed line or a window size
## outside the supported range returns none; negative positions are allowed for
## monitors left of the primary.
public function parse(text: str) -> Option[WindowState]:
    var cursor = Cursor(text = text, index = 0)
    let width = scan_int(ref_of(cursor)) else:
        return Option[WindowState].none
    let height = scan_int(ref_of(cursor)) else:
        return Option[WindowState].none
    let x = scan_int(ref_of(cursor)) else:
        return Option[WindowState].none
    let y = scan_int(ref_of(cursor)) else:
        return Option[WindowState].none
    if width < MIN_WIDTH or width > MAX_WIDTH:
        return Option[WindowState].none
    if height < MIN_HEIGHT or height > MAX_HEIGHT:
        return Option[WindowState].none
    return Option[WindowState].some(value = WindowState(
        width = width,
        height = height,
        x = x,
        y = y,
    ))
