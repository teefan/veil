## The shelf: a user-curated list of folder paths.
##
## It stores folder paths only.  No image paths, filenames, thumbnails, pixels,
## or view history are written.  The file is a versioned ASCII list so it can be
## audited with a text editor; paths and names outside the safe set are
## percent-encoded as UTF-8 bytes.
##
## The model is intentionally plain: one ordered list, deduplicated by canonical
## path.  The display name is the final path component; the parent component is
## shown as a short secondary label, never the absolute path.

import std.path as path
import std.string as string
import std.vec as vec

## The one header line accepted by `parse` and written by `render`.
const HEADER: str = "veil-shelf 1"

public const MAX_PATH_BYTES: ptr_uint = 4096

## A path longer than this cannot be represented by the format.
const MAX_LINE_BYTES: ptr_uint = MAX_PATH_BYTES * 3 + 2

## Why a shelf file could not be parsed.  The UI maps these to short, generic
## labels; the path and line never reach the screen.
public enum ParseError: ubyte
    bad_format = 0
    unsupported_version = 1

## One saved folder.  `missing` is a runtime flag: it is set after loading when
## the path no longer names a directory, and is never written to the file.
public struct Entry:
    path: string.String
    missing: bool

public struct Shelf:
    entries: vec.Vec[Entry]


extending Shelf:
    public static function create() -> Shelf:
        return Shelf(entries = vec.Vec[Entry].create())

    public editable function release() -> void:
        var index: ptr_uint = 0
        while index < this.entries.len():
            let entry = this.entries.get(index) else:
                break
            unsafe:
                read(entry).path.release()
            index += 1
        this.entries.release()

    public function count() -> int:
        return int<-this.entries.len()

    public function path_at(index: int) -> str:
        if index < 0:
            return ""
        let entry = this.entries.get(ptr_uint<-index) else:
            return ""
        unsafe:
            return read(entry).path.as_str()

    public function missing_at(index: int) -> bool:
        if index < 0:
            return false
        let entry = this.entries.get(ptr_uint<-index) else:
            return false
        unsafe:
            return read(entry).missing

    public editable function set_missing(index: int, missing: bool) -> void:
        if index < 0:
            return
        let entry = this.entries.get(ptr_uint<-index) else:
            return
        unsafe:
            read(entry).missing = missing

    public function contains(path_value: str) -> bool:
        return this.index_of(path_value) >= 0

    public function index_of(path_value: str) -> int:
        var index: ptr_uint = 0
        while index < this.entries.len():
            let entry = this.entries.get(index) else:
                break
            unsafe:
                if read(entry).path.as_str().equal(path_value):
                    return int<-index
            index += 1
        return -1

    ## Append a canonical absolute folder path.  Returns false for a duplicate
    ## or a value the format cannot represent.
    public editable function add(path_value: str) -> bool:
        if not is_storable_path(path_value):
            return false
        if this.contains(path_value):
            return false
        this.entries.push(Entry(
            path = string.String.from_str(path_value),
            missing = false,
        ))
        return true

    ## Restore an entry at a known position for the session-only undo.
    public editable function insert(index: int, path_value: str) -> void:
        if not is_storable_path(path_value):
            return
        var target = index
        if target < 0:
            target = 0
        if target > this.count():
            target = this.count()
        this.entries.insert(ptr_uint<-target, Entry(
            path = string.String.from_str(path_value),
            missing = false,
        ))

    ## Remove an entry and transfer ownership of its path to the caller.  The
    ## caller releases the returned string.
    public editable function remove_at(index: int) -> Option[string.String]:
        if index < 0 or index >= this.count():
            return Option[string.String].none
        let entry = this.entries.remove(ptr_uint<-index) else:
            return Option[string.String].none
        return Option[string.String].some(value = entry.path)

    ## The final path component, or "/" for the filesystem root.  The returned
    ## slice borrows the entry's path and must not outlive it.
    public function display_name_at(index: int) -> str:
        let value = this.path_at(index)
        if value.len == 0:
            return ""
        return path.basename(value)

    ## A short parent label, or "" when the parent is the filesystem root.
    public function parent_label_at(index: int) -> str:
        let value = this.path_at(index)
        if value.len == 0 or value.equal("/"):
            return ""
        let parent = path.dirname(value)
        if parent.len == 0 or parent.equal("/") or parent.equal("."):
            return ""
        let label = path.basename(parent)
        if label.equal("/"):
            return ""
        return label


function is_storable_path(path_value: str) -> bool:
    if (
        path_value.len == 0
        or path_value.len > MAX_PATH_BYTES
        or path_value.byte_at(0) != 47
        or not path_value.is_valid_utf8()
    ):
        return false
    var index: ptr_uint = 0
    while index < path_value.len:
        if path_value.byte_at(index) == 0:
            return false
        index += 1
    return true


function is_safe_byte(value: ubyte) -> bool:
    return (
        (value >= 65 and value <= 90)
        or (value >= 97 and value <= 122)
        or (value >= 48 and value <= 57)
        or value == 45
        or value == 46
        or value == 47
        or value == 95
        or value == 126
    )

const HEX_DIGITS: str = "0123456789ABCDEF"


function append_encoded(output: ref[string.String], value: str) -> void:
    var index: ptr_uint = 0
    while index < value.len:
        let value_byte = value.byte_at(index)
        if is_safe_byte(value_byte):
            output.push_byte(value_byte)
        else:
            output.push_byte(37)
            output.push_byte(
                HEX_DIGITS.byte_at(ptr_uint<-((int<-value_byte) / 16))
            )
            output.push_byte(
                HEX_DIGITS.byte_at(ptr_uint<-((int<-value_byte) % 16))
            )
        index += 1


function hex_value(value: ubyte) -> int:
    if value >= 48 and value <= 57:
        return int<-value - 48
    if value >= 65 and value <= 70:
        return int<-value - 55
    if value >= 97 and value <= 102:
        return int<-value - 87
    return -1


## Decode one percent-encoded path into an owned UTF-8 string.  The result is
## absolute and no longer than `MAX_PATH_BYTES`.
function decode_path(encoded: str) -> Option[string.String]:
    if encoded.len == 0 or encoded.len > MAX_LINE_BYTES:
        return Option[string.String].none
    var result = string.String.with_capacity(encoded.len)
    var index: ptr_uint = 0
    while index < encoded.len:
        let value = encoded.byte_at(index)
        if value == 37:
            if index + 2 >= encoded.len:
                result.release()
                return Option[string.String].none
            let high = hex_value(encoded.byte_at(index + 1))
            let low = hex_value(encoded.byte_at(index + 2))
            if high < 0 or low < 0:
                result.release()
                return Option[string.String].none
            let decoded = high * 16 + low
            if decoded == 0:
                result.release()
                return Option[string.String].none
            result.push_byte(ubyte<-decoded)
            index += 3
        else:
            if value == 0:
                result.release()
                return Option[string.String].none
            result.push_byte(value)
            index += 1
        if result.len() > MAX_PATH_BYTES:
            result.release()
            return Option[string.String].none
    let raw = unsafe: str(data = ptr[char]<-result.data, len = result.len())
    if not raw.is_valid_utf8() or raw.byte_at(0) != 47:
        result.release()
        return Option[string.String].none
    return Option[string.String].some(value = result)


## Parse a shelf file.  Blank lines are ignored; the header is required before
## any entry.  Duplicate paths collapse to the first occurrence.
public function parse(content: str) -> Result[Shelf, ParseError]:
    var result = Shelf.create()
    var saw_header = false
    var saw_line = false
    var line_start: ptr_uint = 0
    while line_start <= content.len:
        var line_end = line_start
        while line_end < content.len and content.byte_at(line_end) != 10:
            line_end += 1
        var line = content.slice(line_start, line_end - line_start)
        if line.len > 0 and line.byte_at(line.len - 1) == 13:
            line = line.slice(0, line.len - 1)
        line = line.trim_ascii_whitespace()
        if line.len > MAX_LINE_BYTES:
            result.release()
            return Result[Shelf, ParseError].failure(error = ParseError.bad_format)
        if line.len > 0:
            saw_line = true
            if not saw_header:
                if line.equal(HEADER):
                    saw_header = true
                else if line.starts_with("veil-shelf "):
                    result.release()
                    return Result[
                        Shelf, ParseError
                    ].failure(error = ParseError.unsupported_version)
                else:
                    result.release()
                    return Result[
                        Shelf, ParseError
                    ].failure(error = ParseError.bad_format)
            else if line.starts_with("f "):
                let encoded = line.slice(2, line.len - 2)
                match decode_path(encoded):
                    Option.some as decoded:
                        var value = decoded.value
                        if result.contains(value.as_str()):
                            value.release()
                        else:
                            result.entries.push(Entry(
                                path = value,
                                missing = false,
                            ))
                    Option.none:
                        result.release()
                        return Result[
                            Shelf, ParseError
                        ].failure(error = ParseError.bad_format)
            else:
                result.release()
                return Result[
                    Shelf, ParseError
                ].failure(error = ParseError.bad_format)
        if line_end >= content.len:
            break
        line_start = line_end + 1
    if not saw_line:
        return Result[Shelf, ParseError].success(value = result)
    if not saw_header:
        result.release()
        return Result[Shelf, ParseError].failure(error = ParseError.bad_format)
    return Result[Shelf, ParseError].success(value = result)


## Render a shelf with a trailing newline.  This is the only writer of the
## format; `missing` flags are runtime-only.
public function render(shelf: ref[Shelf]) -> string.String:
    var output = string.String.with_capacity(32 + ptr_uint<-shelf.count() * 32)
    output.append(HEADER)
    output.push_byte(10)
    var index: ptr_uint = 0
    while index < shelf.entries.len():
        let entry = shelf.entries.get(index) else:
            break
        output.append("f ")
        unsafe:
            append_encoded(ref_of(output), read(entry).path.as_str())
        output.push_byte(10)
        index += 1
    return output
