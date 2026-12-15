## Shelf storage: missing-file semantics, atomic round trips, permissions,
## malformed and newer files, and missing-folder marking.

import core.shelf as shelf
import core.shelf_store as store
import std.fs as fs
import std.path as path
import std.string as string


function make_temp_dir() -> string.String:
    match fs.create_temporary_directory_in_system_temp("peektea-shelf-test-"):
        Result.success as payload:
            return payload.value
        Result.failure as failure:
            var error = failure.error
            error.release()
            fatal(c"shelf_store_test: cannot create a temporary directory")


function cleanup(dir: ref[string.String]) -> void:
    match fs.remove_tree(dir.as_str()):
        Result.failure as failure:
            var error = failure.error
            error.release()
        Result.success:
            pass
    dir.release()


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


@[test]
function test_missing_file_is_an_empty_shelf() -> void:
    var dir = make_temp_dir()
    defer: cleanup(ref_of(dir))
    var file = path.join(dir.as_str(), "shelf")
    defer: file.release()
    var loaded = store.load(file.as_str()) else:
        fatal(c"shelf_store_test: a missing file was an error")
    defer: loaded.release()
    expect_eq(loaded.count(), 0)


@[test]
function test_round_trip_creates_parent_and_permissions() -> void:
    var dir = make_temp_dir()
    defer: cleanup(ref_of(dir))
    var file = path.join(dir.as_str(), "state/veil/shelf")
    defer: file.release()

    var value = shelf.Shelf.create()
    defer: value.release()
    expect(value.add("/home/u/Pictures/2024"))
    expect(value.add("/home/u/Pictures/Gia đình"))
    let saved = store.save(file.as_str(), ref_of(value)) else:
        fatal(c"shelf_store_test: save failed")
    expect_eq(saved, true)

    var loaded = store.load(file.as_str()) else:
        fatal(c"shelf_store_test: saved shelf did not load")
    defer: loaded.release()
    expect_eq(loaded.count(), 2)
    expect_eq(loaded.path_at(1), "/home/u/Pictures/Gia đình")

    match fs.metadata(file.as_str()):
        Result.success as payload:
            expect_eq(payload.value.mode & 511, 384)
        Result.failure as failure:
            var error = failure.error
            error.release()
            fatal(c"shelf_store_test: saved shelf has no metadata")


@[test]
function test_missing_folder_is_marked_but_kept() -> void:
    var dir = make_temp_dir()
    defer: cleanup(ref_of(dir))
    var folder = path.join(dir.as_str(), "gone")
    defer: folder.release()
    let _ = fs.create_directories(folder.as_str())
    var file = path.join(dir.as_str(), "shelf")
    defer: file.release()

    var value = shelf.Shelf.create()
    defer: value.release()
    expect(value.add(folder.as_str()))
    let saved = store.save(file.as_str(), ref_of(value)) else:
        fatal(c"shelf_store_test: save failed")
    expect_eq(saved, true)

    match fs.remove_tree(folder.as_str()):
        Result.failure as failure:
            var error = failure.error
            error.release()
        Result.success:
            pass

    var loaded = store.load(file.as_str()) else:
        fatal(c"shelf_store_test: shelf with a missing folder did not load")
    defer: loaded.release()
    expect_eq(loaded.count(), 1)
    expect_eq(loaded.missing_at(0), true)


@[test]
function test_bad_file_is_reported_and_left_untouched() -> void:
    var dir = make_temp_dir()
    defer: cleanup(ref_of(dir))
    var file = path.join(dir.as_str(), "shelf")
    defer: file.release()
    expect(write_file(dir.as_str(), "shelf", "not a shelf\n"))

    match store.load(file.as_str()):
        Result.failure as failure:
            expect_eq(failure.error, store.StoreError.bad_format)
        Result.success as payload:
            var parsed = payload.value
            parsed.release()
            fatal(c"shelf_store_test: malformed shelf was accepted")

    var content = fs.read_text(file.as_str()) else:
        fatal(c"shelf_store_test: malformed shelf disappeared")
    defer: content.release()
    expect_eq(content.as_str(), "not a shelf\n")


@[test]
function test_newer_file_is_reported() -> void:
    var dir = make_temp_dir()
    defer: cleanup(ref_of(dir))
    var file = path.join(dir.as_str(), "shelf")
    defer: file.release()
    expect(write_file(dir.as_str(), "shelf", "veil-shelf 2\n"))

    match store.load(file.as_str()):
        Result.failure as failure:
            expect_eq(failure.error, store.StoreError.unsupported_version)
        Result.success as payload:
            var parsed = payload.value
            parsed.release()
            fatal(c"shelf_store_test: newer shelf was accepted")


@[test]
function test_oversized_file_is_rejected_before_parse() -> void:
    var dir = make_temp_dir()
    defer: cleanup(ref_of(dir))
    var file = path.join(dir.as_str(), "shelf")
    defer: file.release()

    var content = string.String.with_capacity(store.MAX_FILE_BYTES + 1024)
    defer: content.release()
    var chunk = string.String.with_capacity(1024)
    defer: chunk.release()
    for _ in 0..1024:
        chunk.push_byte(ubyte<-120)
    while content.len() <= store.MAX_FILE_BYTES:
        content.append(chunk.as_str())

    match fs.write_text(file.as_str(), content.as_str()):
        Result.success:
            pass
        Result.failure as failure:
            var error = failure.error
            error.release()
            fatal(c"shelf_store_test: cannot write the oversized fixture")

    match store.load(file.as_str()):
        Result.failure as failure:
            expect_eq(failure.error, store.StoreError.bad_format)
        Result.success as payload:
            var parsed = payload.value
            parsed.release()
            fatal(c"shelf_store_test: oversized shelf was accepted")
