## Reading and writing the shelf index.
##
## The file is optional: a missing file is an empty shelf, not an error.  A
## corrupt, unreadable, or newer file is a load failure; the app opens the shelf
## read-only and never overwrites it.  Saving writes a temporary file in the same
## directory, tightens its permissions, and renames it over the index, so a
## failed write leaves the previous file intact.

import core.shelf as shelf
import std.fs as fs
import std.path as path

public enum StoreError: ubyte
    cannot_read = 0
    cannot_write = 1
    bad_format = 2
    unsupported_version = 3

## Bounds the number of paths checked for missing folders.  A shelf is a
## hand-curated list; a file far larger than this is treated as damaged.
const MAX_ENTRIES: int = 4096

## A hand-curated index is tiny.  Reject an oversized file before `read_text`
## so a damaged or replaced index cannot consume arbitrary memory.
public const MAX_FILE_BYTES: ptr_uint = 4 * 1024 * 1024


## Load the shelf at `path_value`.  A missing file returns an empty shelf; a
## present but unreadable, oversized, or malformed file returns a failure.  Every
## entry is checked with one metadata call so the UI can mark a folder as
## missing.  The check reads no pixels and never writes.
public function load(path_value: str) -> Result[shelf.Shelf, StoreError]:
    if not fs.exists(path_value):
        return Result[shelf.Shelf, StoreError].success(value = shelf.Shelf.create())
    match fs.metadata(path_value):
        Result.failure as failure:
            var error = failure.error
            error.release()
            return Result[
                shelf.Shelf, StoreError
            ].failure(error = StoreError.cannot_read)
        Result.success as payload:
            if payload.value.size > MAX_FILE_BYTES:
                return Result[
                    shelf.Shelf, StoreError
                ].failure(error = StoreError.bad_format)
    match fs.read_text(path_value):
        Result.failure as failure:
            var error = failure.error
            error.release()
            return Result[
                shelf.Shelf, StoreError
            ].failure(error = StoreError.cannot_read)
        Result.success as payload:
            var content = payload.value
            defer: content.release()
            match shelf.parse(content.as_str()):
                Result.failure as failure:
                    let mapped = match failure.error:
                        shelf.ParseError.bad_format: StoreError.bad_format
                        shelf.ParseError.unsupported_version: StoreError.unsupported_version
                    return Result[
                        shelf.Shelf, StoreError
                    ].failure(error = mapped)
                Result.success as parsed:
                    var result = parsed.value
                    if result.count() > MAX_ENTRIES:
                        result.release()
                        return Result[
                            shelf.Shelf, StoreError
                        ].failure(error = StoreError.bad_format)
                    var index: int = 0
                    while index < result.count():
                        result.set_missing(
                            index,
                            not fs.is_directory(result.path_at(index)),
                        )
                        index += 1
                    return Result[
                        shelf.Shelf, StoreError
                    ].success(value = result)


## Write the shelf atomically.  The caller must have a successfully loaded,
## writable shelf; this function does not merge with a file another process may
## have changed in the meantime.
public function save(
    path_value: str,
    value: ref[shelf.Shelf],
) -> Result[bool, StoreError]:
    let parent = path.dirname(path_value)
    match fs.create_directories(parent):
        Result.failure as failure:
            var error = failure.error
            error.release()
            return Result[bool, StoreError].failure(error = StoreError.cannot_write)
        Result.success:
            pass

    var content = shelf.render(value)
    defer: content.release()

    match fs.create_temporary_file(parent, ".shelf-", ".tmp"):
        Result.failure as failure:
            var error = failure.error
            error.release()
            return Result[bool, StoreError].failure(error = StoreError.cannot_write)
        Result.success as payload:
            var temporary = payload.value
            defer: temporary.release()
            match fs.write_text(temporary.as_str(), content.as_str()):
                Result.failure as failure:
                    var error = failure.error
                    error.release()
                    remove_quietly(temporary.as_str())
                    return Result[
                        bool, StoreError
                    ].failure(error = StoreError.cannot_write)
                Result.success:
                    pass
            # Best effort: a filesystem without chmod (a FAT mount, for example)
            # can still hold the index; the file is not encrypted either way.
            match fs.set_permissions(temporary.as_str(), 384):
                Result.failure as failure:
                    var error = failure.error
                    error.release()
                Result.success:
                    pass
            match fs.rename(temporary.as_str(), path_value):
                Result.failure as failure:
                    var error = failure.error
                    error.release()
                    remove_quietly(temporary.as_str())
                    return Result[
                        bool, StoreError
                    ].failure(error = StoreError.cannot_write)
                Result.success:
                    return Result[bool, StoreError].success(value = true)


function remove_quietly(path_value: str) -> void:
    match fs.remove(path_value):
        Result.failure as failure:
            var error = failure.error
            error.release()
        Result.success:
            pass
