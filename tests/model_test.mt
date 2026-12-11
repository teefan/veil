## Viewer selection and the navigation lock while an image is revealed.

import core.library as library
import model
import std.fs as fs
import std.path as path
import std.string as string


function make_folder() -> string.String:
    match fs.create_temporary_directory_in_system_temp("veil-model-"):
        Result.success as payload:
            var dir = payload.value  # lint: ignore(prefer-let)
            for index in 0..5:
                var name = string.String.create()
                name.assign_format(f"image_#{index}.png")
                var full = path.join(dir.as_str(), name.as_str())
                match fs.write_text(full.as_str(), "x"):
                    Result.failure as failure:
                        var error = failure.error
                        error.release()
                    Result.success:
                        pass
                full.release()
                name.release()
            return dir
        Result.failure as failure:
            var error = failure.error
            error.release()
            fatal(c"model_test: cannot create a temporary directory")


function cleanup(dir: ref[string.String]) -> void:
    match fs.remove_tree(dir.as_str()):
        Result.failure as failure:
            var error = failure.error
            error.release()
        Result.success:
            pass
    dir.release()


@[test]
function test_selection_clamps_and_wraps() -> void:
    var dir = make_folder()  # lint: ignore(prefer-let)
    defer: cleanup(ref_of(dir))
    let opened = library.Library.open(dir.as_str()) else:
        fatal(c"model_test: library open failed")
    var viewer = model.Viewer.create(opened, 24, 10)
    defer: viewer.release()
    expect_eq(viewer.count(), 5)
    expect_eq(viewer.selected, 0)
    viewer.select_delta(-1)
    expect_eq(viewer.selected, 0)
    viewer.select_delta(2)
    expect_eq(viewer.selected, 2)
    viewer.select_end()
    expect_eq(viewer.selected, 4)
    viewer.select_delta(10)
    expect_eq(viewer.selected, 4)
    viewer.select_home()
    expect_eq(viewer.selected, 0)


@[test]
function test_navigation_is_locked_while_revealed() -> void:
    var dir = make_folder()  # lint: ignore(prefer-let)
    defer: cleanup(ref_of(dir))
    let opened = library.Library.open(dir.as_str()) else:
        fatal(c"model_test: library open failed")
    var viewer = model.Viewer.create(opened, 24, 10)
    defer: viewer.release()
    expect_eq(viewer.can_navigate(), true)
    let _ = viewer.reveal.update(true, true)
    expect_eq(viewer.can_navigate(), false)
    let _ = viewer.reveal.update(false, true)
    expect_eq(viewer.can_navigate(), true)
    viewer.begin_decoy()
    expect_eq(viewer.can_navigate(), false)
    viewer.end_decoy()
    expect_eq(viewer.can_navigate(), true)


@[test]
function test_mosaic_cycle() -> void:
    var dir = make_folder()  # lint: ignore(prefer-let)
    defer: cleanup(ref_of(dir))
    let opened = library.Library.open(dir.as_str()) else:
        fatal(c"model_test: library open failed")
    var viewer = model.Viewer.create(opened, 16, 10)
    defer: viewer.release()
    expect_eq(viewer.mosaic_dim, 16)
    viewer.cycle_mosaic()
    expect_eq(viewer.mosaic_dim, 24)
    viewer.cycle_mosaic()
    expect_eq(viewer.mosaic_dim, 32)
    viewer.cycle_mosaic()
    expect_eq(viewer.mosaic_dim, 48)
    viewer.cycle_mosaic()
    expect_eq(viewer.mosaic_dim, 8)
    viewer.cycle_mosaic()
    expect_eq(viewer.mosaic_dim, 16)


@[test]
function test_reveal_zoom_clamps_and_resets() -> void:
    var dir = make_folder()  # lint: ignore(prefer-let)
    defer: cleanup(ref_of(dir))
    let opened = library.Library.open(dir.as_str()) else:
        fatal(c"model_test: library open failed")
    var viewer = model.Viewer.create(opened, 16, 10)
    defer: viewer.release()
    expect_eq(viewer.reveal_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.lens_active(), false)
    viewer.adjust_reveal_zoom(1.0)
    expect_eq(viewer.reveal_zoom, 1.25)
    expect_eq(viewer.lens_active(), true)
    viewer.adjust_reveal_zoom(1.0)
    expect_eq(viewer.reveal_zoom, 1.5)
    viewer.adjust_reveal_zoom(100.0)
    expect_eq(viewer.reveal_zoom, model.MAX_REVEAL_ZOOM)
    viewer.adjust_reveal_zoom(-100.0)
    expect_eq(viewer.reveal_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.lens_active(), false)
    viewer.adjust_reveal_zoom(1.0)
    viewer.reset_reveal_zoom()
    expect_eq(viewer.reveal_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.lens_active(), false)
