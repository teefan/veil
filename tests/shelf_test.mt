## The shelf index: percent-encoded folder paths, versioning, deduplication,
## display labels, and the session-only insert/remove operations.

import core.shelf as shelf


@[test]
function test_round_trip_preserves_utf8_and_escapes() -> void:
    var original = shelf.Shelf.create()
    defer: original.release()
    expect(original.add("/home/user/Pictures/Gia đình"))
    expect(original.add("/home/user/Pictures/100% real"))
    expect(original.add("/home/user/Pictures/a b\nc"))

    var text = shelf.render(ref_of(original))
    defer: text.release()
    expect(text.as_str().starts_with("veil-shelf 1\n"))

    var parsed = shelf.parse(text.as_str()) else:
        fatal(c"shelf_test: rendered shelf did not parse")
    defer: parsed.release()
    expect_eq(parsed.count(), 3)
    expect_eq(parsed.path_at(0), "/home/user/Pictures/Gia đình")
    expect_eq(parsed.path_at(1), "/home/user/Pictures/100% real")
    expect_eq(parsed.path_at(2), "/home/user/Pictures/a b\nc")
    expect_eq(parsed.missing_at(0), false)


@[test]
function test_empty_and_header_only_are_valid() -> void:
    var empty = shelf.parse("") else:
        fatal(c"shelf_test: empty shelf was rejected")
    defer: empty.release()
    expect_eq(empty.count(), 0)

    var blank = shelf.parse("\n\r\n  \n") else:
        fatal(c"shelf_test: blank shelf was rejected")
    defer: blank.release()
    expect_eq(blank.count(), 0)

    var header = shelf.parse("veil-shelf 1\n") else:
        fatal(c"shelf_test: header-only shelf was rejected")
    defer: header.release()
    expect_eq(header.count(), 0)


@[test]
function test_duplicate_paths_collapse() -> void:
    var parsed = shelf.parse(
        "veil-shelf 1\nf /home/u/a\nf /home/u/a\nf /home/u/b\n"
    ) else:
        fatal(c"shelf_test: duplicate shelf was rejected")
    defer: parsed.release()
    expect_eq(parsed.count(), 2)
    expect_eq(parsed.path_at(0), "/home/u/a")
    expect_eq(parsed.path_at(1), "/home/u/b")


@[test]
function test_crlf_is_tolerated() -> void:
    var parsed = shelf.parse("veil-shelf 1\r\nf /home/u/a\r\n") else:
        fatal(c"shelf_test: CRLF shelf was rejected")
    defer: parsed.release()
    expect_eq(parsed.count(), 1)
    expect_eq(parsed.path_at(0), "/home/u/a")


@[test]
function test_bad_header_is_rejected() -> void:
    match shelf.parse("nope\nf /home/u/a\n"):
        Result.failure as failure:
            expect_eq(failure.error, shelf.ParseError.bad_format)
        Result.success as payload:
            var parsed = payload.value
            parsed.release()
            fatal(c"shelf_test: bad header was accepted")


@[test]
function test_newer_version_is_unsupported() -> void:
    match shelf.parse("veil-shelf 2\n"):
        Result.failure as failure:
            expect_eq(failure.error, shelf.ParseError.unsupported_version)
        Result.success as payload:
            var parsed = payload.value
            parsed.release()
            fatal(c"shelf_test: a newer shelf version was accepted")


@[test]
function test_relative_and_malformed_paths_are_rejected() -> void:
    match shelf.parse("veil-shelf 1\nf home/u/a\n"):
        Result.failure as failure:
            expect_eq(failure.error, shelf.ParseError.bad_format)
        Result.success as payload:
            var parsed = payload.value
            parsed.release()
            fatal(c"shelf_test: relative path was accepted")

    match shelf.parse("veil-shelf 1\nf /home/u/%2\n"):
        Result.failure as failure:
            expect_eq(failure.error, shelf.ParseError.bad_format)
        Result.success as payload:
            var parsed = payload.value
            parsed.release()
            fatal(c"shelf_test: truncated escape was accepted")

    match shelf.parse("veil-shelf 1\nf /home/u/%FF\n"):
        Result.failure as failure:
            expect_eq(failure.error, shelf.ParseError.bad_format)
        Result.success as payload:
            var parsed = payload.value
            parsed.release()
            fatal(c"shelf_test: invalid UTF-8 was accepted")


@[test]
function test_unknown_directive_is_rejected() -> void:
    match shelf.parse("veil-shelf 1\nc 1 Favorites\n"):
        Result.failure as failure:
            expect_eq(failure.error, shelf.ParseError.bad_format)
        Result.success as payload:
            var parsed = payload.value
            parsed.release()
            fatal(c"shelf_test: unknown directive was accepted")


@[test]
function test_add_remove_insert_and_dedupe() -> void:
    var value = shelf.Shelf.create()
    defer: value.release()
    expect(value.add("/home/u/a"))
    expect_eq(value.add("/home/u/a"), false)
    expect_eq(value.add("relative"), false)
    expect(value.add("/home/u/b"))
    expect_eq(value.count(), 2)

    let removed = value.remove_at(0) else:
        fatal(c"shelf_test: removal returned nothing")
    var removed_path = removed
    defer: removed_path.release()
    expect_eq(removed_path.as_str(), "/home/u/a")
    expect_eq(value.count(), 1)
    expect_eq(value.path_at(0), "/home/u/b")

    value.insert(0, removed_path.as_str())
    expect_eq(value.count(), 2)
    expect_eq(value.path_at(0), "/home/u/a")
    expect_eq(value.path_at(1), "/home/u/b")

    let missing = value.remove_at(99) else:
        expect_eq(true, true)
        return
    var missing_path = missing
    missing_path.release()
    fatal(c"shelf_test: out-of-range removal returned a value")


@[test]
function test_labels_name_the_folder_not_the_absolute_path() -> void:
    var value = shelf.Shelf.create()
    defer: value.release()
    expect(value.add("/"))
    expect(value.add("/home"))
    expect(value.add("/home/u"))
    expect(value.add("/home/u/Pictures/2024"))
    expect(value.add("/home/u/Pictures/Gia đình"))

    expect_eq(value.display_name_at(0), "/")
    expect_eq(value.parent_label_at(0), "")
    expect_eq(value.display_name_at(1), "home")
    expect_eq(value.parent_label_at(1), "")
    expect_eq(value.display_name_at(2), "u")
    expect_eq(value.parent_label_at(2), "home")
    expect_eq(value.display_name_at(3), "2024")
    expect_eq(value.parent_label_at(3), "Pictures")
    expect_eq(value.display_name_at(4), "Gia đình")
    expect_eq(value.parent_label_at(4), "Pictures")


@[test]
function test_missing_is_runtime_only() -> void:
    var value = shelf.Shelf.create()
    defer: value.release()
    expect(value.add("/home/u/a"))
    value.set_missing(0, true)
    expect_eq(value.missing_at(0), true)
    var text = shelf.render(ref_of(value))
    defer: text.release()
    var parsed = shelf.parse(text.as_str()) else:
        fatal(c"shelf_test: rendered shelf did not parse")
    defer: parsed.release()
    expect_eq(parsed.missing_at(0), false)
