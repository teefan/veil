## Folder scanning for the viewer and the navigator.
##
## The library keeps only full paths, sorted once per folder.  It never stores
## thumbnails, file contents, or a recent list; the paths live in RAM for the
## session and are released on exit.  Image filenames are deliberately not
## exposed to the UI, but the path is needed to open the image.
##
## `root` bounds navigation.  The default app root is `/`; `--root PATH` makes
## the current session refuse a target outside that canonical subtree.  Both the
## folder and the root are canonical, so symlinks have already been resolved
## before `path.is_within_root` sees them.
##
## `recursive` extends `images` with every supported image under the folder, not
## just the top level.  Directories stay immediate, so the navigator still walks
## one folder at a time.  A recursive walk canonicalizes each directory before
## descending, stops at `root`, and skips a directory it has already visited (a
## symlink cycle).  A subdirectory that cannot be listed is skipped and counted
## in `skipped_unreadable`; the scan never decodes an image.

import std.fs as fs
import std.path as path
import std.str as text
import std.string as string
import std.vec as vec

public enum LibraryError: ubyte
    cannot_open = 0
    cannot_read = 1
    outside_root = 2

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
    ## Canonical current folder.
    folder: string.String
    ## Canonical navigation bound; `/` for a free session.
    root: string.String
    ## Full paths of visible subdirectories, sorted by name.
    directories: vec.Vec[string.String]
    ## Full paths of supported images, sorted by relative path.  In recursive
    ## mode this includes every supported image in the subtree.
    images: vec.Vec[string.String]
    ## True when `images` was collected from the whole subtree.
    recursive: bool
    ## Names skipped by `list_entries_lossy` because they are not valid UTF-8.
    skipped_non_utf8: ptr_uint
    ## Subdirectories skipped during a recursive scan because listing failed.
    skipped_unreadable: ptr_uint


extending Library:
    ## Canonicalize `folder` and `root`, enforce the root bound, then list the
    ## top-level entries.  Hidden entries are skipped, and supported images and
    ## subdirectories are kept in separate name-sorted lists.  With `recursive`,
    ## supported images from every subdirectory are appended to `images`.  An
    ## empty folder is valid: the navigator shows its empty state instead of the
    ## app exiting.
    public static function open(
        folder: str,
        root: str,
        recursive: bool,
    ) -> Result[Library, LibraryError]:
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

        var canonical_root: string.String
        match fs.canonicalize(root):
            Result.success as payload:
                canonical_root = payload.value
            Result.failure as failure:
                var error = failure.error
                error.release()
                canonical.release()
                return Result[
                    Library, LibraryError
                ].failure(error = LibraryError.cannot_open)

        if not path.is_within_root(canonical.as_str(), canonical_root.as_str()):
            canonical.release()
            canonical_root.release()
            return Result[
                Library, LibraryError
            ].failure(error = LibraryError.outside_root)

        var directories = vec.Vec[string.String].create()
        var images = vec.Vec[string.String].create()
        var skipped: ptr_uint = 0
        var skipped_unreadable: ptr_uint = 0
        match fs.list_entries_lossy(canonical.as_str()):
            Result.failure as failure:
                var error = failure.error
                error.release()
                canonical.release()
                canonical_root.release()
                directories.release()
                images.release()
                return Result[
                    Library, LibraryError
                ].failure(error = LibraryError.cannot_read)
            Result.success as payload:
                var entries = payload.value
                defer: entries.release()
                skipped = entries.skipped_non_utf8
                var index: ptr_uint = 0
                while index < entries.len():
                    match entries.get(index):
                        Option.some as name:
                            let entry_name = name.value
                            if not entry_name.starts_with("."):
                                var joined = path.join(
                                    canonical.as_str(), entry_name
                                )
                                if fs.is_directory(joined.as_str()):
                                    directories.push(joined)
                                else if (
                                    fs.is_file(joined.as_str())
                                    and is_supported_image(entry_name)
                                ):
                                    images.push(joined)
                                else:
                                    joined.release()
                        Option.none:
                            pass
                    index += 1

        if recursive:
            collect_subdirectories(
                canonical.as_str(),
                ref_of(directories),
                canonical_root.as_str(),
                ref_of(images),
                ref_of(skipped),
                ref_of(skipped_unreadable),
            )

        directories.sort_by(path_compare)
        images.sort_by(path_compare)
        return Result[Library, LibraryError].success(value = Library(
            folder = canonical,
            root = canonical_root,
            directories = directories,
            images = images,
            recursive = recursive,
            skipped_non_utf8 = skipped,
            skipped_unreadable = skipped_unreadable,
        ))

    public editable function release() -> void:
        release_paths(ref_of(this.directories))
        release_paths(ref_of(this.images))
        this.folder.release()
        this.root.release()

    public function image_count() -> int:
        return int<-this.images.len()

    public function directory_count() -> int:
        return int<-this.directories.len()

    public function image_path_at(index: int) -> str:
        if index < 0:
            return ""
        let entry = this.images.get(ptr_uint<-index) else:
            return ""
        unsafe:
            return read(entry).as_str()

    public function directory_path_at(index: int) -> str:
        if index < 0:
            return ""
        let entry = this.directories.get(ptr_uint<-index) else:
            return ""
        unsafe:
            return read(entry).as_str()

    ## The directory name for display.  The navigator shows folder names; image
    ## rows use the index and extension instead.
    public function directory_name_at(index: int) -> str:
        return path.basename(this.directory_path_at(index))

    ## The extension of the selected image, without the dot.  Used only in the
    ## revealed status line; the basename itself is never shown.
    public function extension_at(index: int) -> str:
        let extension = path.extension(this.image_path_at(index)).unwrap_or("")
        if extension.len > 0 and extension.byte_at(0) == '.':
            return extension.slice(1, extension.len - 1)
        return extension

    ## True when a parent directory exists inside the navigation bound.
    public function can_go_up() -> bool:
        if this.folder.len == 0 or this.root.len == 0:
            return false
        return not this.folder.as_str().equal(this.root.as_str())

    ## The parent path.  Only meaningful when `can_go_up` is true.
    public function parent_path() -> str:
        return path.dirname(this.folder.as_str())

    ## True when the navigation bound is the filesystem root, so the UI can label
    ## the breadcrumb "SYSTEM" instead of "ROOT".
    public function is_system_root() -> bool:
        return this.root.as_str().equal("/")

    ## The image index for a canonical path, or -1 when it is not in this folder.
    public function image_index_of(path_value: str) -> int:
        var index: ptr_uint = 0
        while index < this.images.len():
            let entry = this.images.get(index) else:
                break
            unsafe:
                if read(entry).as_str().equal(path_value):
                    return int<-index
            index += 1
        return -1

    ## The directory index for a canonical path, or -1.
    public function directory_index_of(path_value: str) -> int:
        var index: ptr_uint = 0
        while index < this.directories.len():
            let entry = this.directories.get(index) else:
                break
            unsafe:
                if read(entry).as_str().equal(path_value):
                    return int<-index
            index += 1
        return -1


function release_paths(paths: ref[vec.Vec[string.String]]) -> void:
    var index: ptr_uint = 0
    while index < paths.len():
        let entry = paths.get(index) else:
            break
        unsafe:
            read(entry).release()
        index += 1
    paths.release()


function bump_count(count: ref[ptr_uint], amount: ptr_uint) -> void:
    read(count) = read(count) + amount


## Walk every immediate subdirectory and append supported images from the whole
## subtree.  `visited` starts with the folder itself, so a symlink back to an
## ancestor is skipped instead of rescanning the tree.
function collect_subdirectories(
    folder: str,
    directories: ref[vec.Vec[string.String]],
    root: str,
    images: ref[vec.Vec[string.String]],
    skipped_non_utf8: ref[ptr_uint],
    skipped_unreadable: ref[ptr_uint],
) -> void:
    var visited = vec.Vec[string.String].create()
    defer: release_paths(ref_of(visited))
    visited.push(string.String.from_str(folder))
    var index: ptr_uint = 0
    while index < directories.len():
        let entry = directories.get(index) else:
            break
        unsafe:
            collect_subtree(
                read(entry).as_str(),
                root,
                images,
                visited,
                skipped_non_utf8,
                skipped_unreadable,
            )
        index += 1


## Recursive half of `Library.open`: canonicalize one directory, enforce the
## root, skip a visited target, then descend.  Listing failures are counted, not
## fatal, so one unreadable subfolder does not hide the rest of the tree.
function collect_subtree(
    directory: str,
    root: str,
    images: ref[vec.Vec[string.String]],
    visited: ref[vec.Vec[string.String]],
    skipped_non_utf8: ref[ptr_uint],
    skipped_unreadable: ref[ptr_uint],
) -> void:
    var canonical: string.String
    match fs.canonicalize(directory):
        Result.success as payload:
            canonical = payload.value
        Result.failure as failure:
            var error = failure.error
            error.release()
            bump_count(skipped_unreadable, 1)
            return
    if not path.is_within_root(canonical.as_str(), root):
        canonical.release()
        return
    if visited_contains(visited, canonical.as_str()):
        canonical.release()
        return
    visited.push(canonical)
    let stored = visited.get(visited.len() - 1) else:
        fatal(c"library: recursive scan lost its directory")
    let canonical_path = unsafe: read(stored).as_str()

    match fs.list_entries_lossy(canonical_path):
        Result.failure as failure:
            var error = failure.error
            error.release()
            bump_count(skipped_unreadable, 1)
            return
        Result.success as payload:
            var entries = payload.value
            defer: entries.release()
            bump_count(skipped_non_utf8, entries.skipped_non_utf8)
            var index: ptr_uint = 0
            while index < entries.len():
                match entries.get(index):
                    Option.some as name:
                        let entry_name = name.value
                        if not entry_name.starts_with("."):
                            var joined = path.join(canonical_path, entry_name)
                            if fs.is_directory(joined.as_str()):
                                collect_subtree(
                                    joined.as_str(),
                                    root,
                                    images,
                                    visited,
                                    skipped_non_utf8,
                                    skipped_unreadable,
                                )
                                joined.release()
                            else if (
                                fs.is_file(joined.as_str())
                                and is_supported_image(entry_name)
                            ):
                                images.push(joined)
                            else:
                                joined.release()
                    Option.none:
                        pass
                index += 1


function visited_contains(
    visited: ref[vec.Vec[string.String]],
    value: str,
) -> bool:
    var index: ptr_uint = 0
    while index < visited.len():
        let entry = visited.get(index) else:
            break
        unsafe:
            if read(entry).as_str().equal(value):
                return true
        index += 1
    return false


## ASCII-only lowercasing for extension comparison.  Image extensions are ASCII;
## a non-ASCII byte is left unchanged so the comparison simply fails.
function ascii_lower(value: ubyte) -> ubyte:
    if value >= 65 and value <= 90:
        return value + 32
    return value


## Compare full paths case-insensitively, with an exact byte tiebreak.  Paths in
## one listing share the folder prefix, so this orders by relative path: a
## recursive tree is grouped by directory and stays deterministic when two names
## differ only by case.
function path_compare(
    left: ptr[string.String],
    right: ptr[string.String],
) -> int:
    let left_path = unsafe: read(left).as_str()
    let right_path = unsafe: read(right).as_str()
    var index: ptr_uint = 0
    let shared_len = if left_path.len < right_path.len: left_path.len else: right_path.len
    while index < shared_len:
        let left_byte = ascii_lower(left_path.byte_at(index))
        let right_byte = ascii_lower(right_path.byte_at(index))
        if left_byte < right_byte:
            return -1
        if left_byte > right_byte:
            return 1
        index += 1
    if left_path.len < right_path.len:
        return -1
    if left_path.len > right_path.len:
        return 1
    index = 0
    while index < shared_len:
        let left_byte = left_path.byte_at(index)
        let right_byte = right_path.byte_at(index)
        if left_byte < right_byte:
            return -1
        if left_byte > right_byte:
            return 1
        index += 1
    return 0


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
