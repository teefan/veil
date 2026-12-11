## Folder scanning for the viewer.
##
## The library keeps only full file paths, sorted once at startup.  It never
## stores thumbnails, file contents, or a recent list; the paths live in RAM for
## the session and are released on exit.  Filenames are deliberately not exposed
## to the UI, but the path is needed to open the image.

import std.fs as fs
import std.path as path
import std.str as text
import std.string as string
import std.vec as vec

public enum LibraryError: ubyte
    cannot_open = 0
    cannot_read = 1
    empty = 2

## Extensions Raylib's image loader understands.  A file with one of these is
## still allowed to fail decoding; the viewer shows a neutral placeholder.
const IMAGE_EXTENSION_COUNT: int = 14
const IMAGE_EXTENSIONS: array[str, IMAGE_EXTENSION_COUNT] = array[
    str, IMAGE_EXTENSION_COUNT
](
    "png",
    "jpg",
    "jpeg",
    "bmp",
    "tga",
    "gif",
    "qoi",
    "hdr",
    "psd",
    "dds",
    "ktx",
    "astc",
    "pkm",
    "pvr",
)

public struct Library:
    folder: string.String
    paths: vec.Vec[string.String]


extending Library:
    ## Canonicalize `folder`, list its top-level entries, and keep regular files
    ## with a supported image extension.  Hidden files (leading `.`) are skipped
    ## so editor swap files and dotfiles do not enter the viewer.
    public static function open(folder: str) -> Result[Library, LibraryError]:
        var canonical: string.String
        match fs.canonicalize(folder):
            Result.success as payload:
                canonical = payload.value
            Result.failure as failure:
                var error = failure.error
                error.release()
                return Result[
                    Library, LibraryError
                ].failure(error = LibraryError.cannot_open)

        var paths = vec.Vec[string.String].create()
        match fs.list_entries(canonical.as_str()):
            Result.failure as failure:
                var error = failure.error
                error.release()
                canonical.release()
                paths.release()
                return Result[
                    Library, LibraryError
                ].failure(error = LibraryError.cannot_read)
            Result.success as payload:
                var entries = payload.value
                defer: entries.release()
                var index: ptr_uint = 0
                while index < entries.len():
                    match entries.get(index):
                        Option.some as name:
                            let entry_name = name.value
                            if (
                                not entry_name.starts_with(".")
                                and is_supported_image(entry_name)
                            ):
                                var joined = path.join(canonical.as_str(), entry_name)
                                let is_file = fs.is_file(joined.as_str())
                                if is_file: paths.push(joined) else: joined.release()
                        Option.none:
                            pass
                    index += 1

        if paths.len() == 0:
            canonical.release()
            paths.release()
            return Result[Library, LibraryError].failure(error = LibraryError.empty)

        paths.sort()
        return Result[Library, LibraryError].success(value = Library(
            folder = canonical, paths = paths
        ))

    public editable function release() -> void:
        var index: ptr_uint = 0
        while index < this.paths.len():
            let entry = this.paths.get(index) else:
                break
            unsafe:
                read(entry).release()
            index += 1
        this.paths.release()
        this.folder.release()

    public function count() -> int:
        return int<-this.paths.len()

    public function path_at(index: int) -> str:
        if index < 0:
            return ""
        let entry = this.paths.get(ptr_uint<-index) else:
            return ""
        unsafe:
            return read(entry).as_str()

    ## The extension of the selected image, without the dot.  Used only in the
    ## revealed status line; the basename itself is never shown.
    public function extension_at(index: int) -> str:
        let extension = path.extension(this.path_at(index)).unwrap_or("")
        if extension.len > 0 and extension.byte_at(0) == '.':
            return extension.slice(1, extension.len - 1)
        return extension


## ASCII-only lowercasing for extension comparison.  Image extensions are ASCII;
## a non-ASCII byte is left unchanged so the comparison simply fails.
function ascii_lower(value: ubyte) -> ubyte:
    if value >= 65 and value <= 90:
        return value + 32
    return value


## True when `name` ends in one of the supported image extensions, compared
## case-insensitively.  This is pure and public so it is tested without a folder.
public function is_supported_image(name: str) -> bool:
    let extension = path.extension(name) else:
        return false
    var suffix = extension
    if suffix.len > 0 and suffix.byte_at(0) == '.':
        suffix = suffix.slice(1, suffix.len - 1)
    if suffix.len == 0:
        return false
    var index: ptr_uint = 0
    while index < IMAGE_EXTENSIONS.as_span().len:
        let candidate = IMAGE_EXTENSIONS[index]
        if suffix.len == candidate.len:
            var same = true
            var offset: ptr_uint = 0
            while offset < suffix.len:
                if (
                    ascii_lower(suffix.byte_at(offset))
                    != ascii_lower(candidate.byte_at(offset))
                ):
                    same = false
                    break
                offset += 1
            if same:
                return true
        index += 1
    return false
