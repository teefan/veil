## Folder scanning: extension filtering, hidden-file skipping, directories, root
## containment, and deterministic order.  Each test uses its own temporary
## directory.

import core.library as library
import std.fs as fs
import std.path as path
import std.string as string


function write_file(dir: str, name: str, content: str) -> bool:
    var full = path.join(dir, name)
    defer: full.release()
    match fs.write_text(full.as_str(), content):
        Result.success:
            return true
        Result.failure as failure:
            var error = failure.error
            error.release()
            return false


function make_directory(dir: str, name: str) -> bool:
    var full = path.join(dir, name)
    defer: full.release()
    match fs.create_directories(full.as_str()):
        Result.success:
            return true
        Result.failure as failure:
            var error = failure.error
            error.release()
            return false


function make_temp_dir() -> string.String:
    match fs.create_temporary_directory_in_system_temp("veil-test-"):
        Result.success as payload:
            return payload.value
        Result.failure as failure:
            var error = failure.error
            error.release()
            fatal(c"library_test: cannot create a temporary directory")


function cleanup(dir: ref[string.String]) -> void:
    match fs.remove_tree(dir.as_str()):
        Result.failure as failure:
            var error = failure.error
            error.release()
        Result.success:
            pass
    dir.release()


@[test]
function test_supported_extensions_are_case_insensitive() -> void:
    expect_eq(library.is_supported_image("a.png"), true)
    expect_eq(library.is_supported_image("a.PNG"), true)
    expect_eq(library.is_supported_image("a.JpEg"), true)
    expect_eq(library.is_supported_image("a.webp"), false)
    expect_eq(library.is_supported_image("a.txt"), false)
    expect_eq(library.is_supported_image("a"), false)
    expect_eq(library.is_supported_image(".png"), false)


@[test]
function test_library_filters_and_sorts() -> void:
    var dir = make_temp_dir()
    defer: cleanup(ref_of(dir))
    expect(write_file(dir.as_str(), "beta.JPG", "x"))
    expect(write_file(dir.as_str(), "alpha.png", "x"))
    expect(write_file(dir.as_str(), "gamma.jpeg", "x"))
    expect(write_file(dir.as_str(), "note.txt", "x"))
    expect(write_file(dir.as_str(), ".hidden.png", "x"))
    expect(make_directory(dir.as_str(), "dir.png"))
    expect(make_directory(dir.as_str(), "z_dir"))
    expect(make_directory(dir.as_str(), "A_dir"))

    let opened = library.Library.open(dir.as_str(), dir.as_str()) else:
        fatal(c"library_test: library open failed")
    var lib = opened
    defer: lib.release()
    expect_eq(lib.image_count(), 3)
    expect_eq(lib.directory_count(), 3)
    expect_eq(path.basename(lib.image_path_at(0)).equal("alpha.png"), true)
    expect_eq(path.basename(lib.image_path_at(1)).equal("beta.JPG"), true)
    expect_eq(path.basename(lib.image_path_at(2)).equal("gamma.jpeg"), true)
    expect_eq(lib.directory_name_at(0), "A_dir")
    expect_eq(lib.directory_name_at(1), "dir.png")
    expect_eq(lib.directory_name_at(2), "z_dir")
    expect_eq(lib.extension_at(1), "JPG")
    expect_eq(lib.can_go_up(), false)
    expect_eq(int<-lib.skipped_non_utf8, 0)


@[test]
function test_library_allows_an_empty_folder() -> void:
    var dir = make_temp_dir()
    defer: cleanup(ref_of(dir))
    expect(write_file(dir.as_str(), "note.txt", "x"))

    let opened = library.Library.open(dir.as_str(), dir.as_str()) else:
        fatal(c"library_test: empty folder should open")
    var lib = opened
    defer: lib.release()
    expect_eq(lib.image_count(), 0)
    expect_eq(lib.directory_count(), 0)
    expect_eq(lib.can_go_up(), false)


@[test]
function test_library_rejects_a_missing_folder() -> void:
    let missing = "/tmp/opencode/veil-no-such-folder-9f1a"
    match library.Library.open(missing, missing):
        Result.success:
            fatal(c"library_test: missing folder should fail")
        Result.failure as failure:
            expect_eq(failure.error, library.LibraryError.cannot_open)


@[test]
function test_library_rejects_a_folder_outside_root() -> void:
    var dir = make_temp_dir()
    defer: cleanup(ref_of(dir))
    expect(make_directory(dir.as_str(), "root"))
    expect(make_directory(dir.as_str(), "outside"))

    var root = path.join(dir.as_str(), "root")
    defer: root.release()
    var outside = path.join(dir.as_str(), "outside")
    defer: outside.release()

    match library.Library.open(outside.as_str(), root.as_str()):
        Result.success:
            fatal(c"library_test: outside folder should fail")
        Result.failure as failure:
            expect_eq(failure.error, library.LibraryError.outside_root)


@[test]
function test_library_parent_navigation_stops_at_root() -> void:
    var dir = make_temp_dir()
    defer: cleanup(ref_of(dir))
    expect(make_directory(dir.as_str(), "album"))

    var album = path.join(dir.as_str(), "album")
    defer: album.release()

    let child_opened = library.Library.open(album.as_str(), dir.as_str()) else:
        fatal(c"library_test: child open failed")
    var child = child_opened
    defer: child.release()
    expect_eq(child.can_go_up(), true)
    expect_eq(child.parent_path().equal(dir.as_str()), true)

    let root_opened = library.Library.open(dir.as_str(), dir.as_str()) else:
        fatal(c"library_test: root open failed")
    var root = root_opened
    defer: root.release()
    expect_eq(root.can_go_up(), false)
