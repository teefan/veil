## Viewer selection, navigator rows, and the navigation lock while revealed.

import core.library as library
import core.reveal as core_reveal
import model
import std.fs as fs
import std.path as path
import std.string as string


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


function make_folder() -> string.String:
    match fs.create_temporary_directory_in_system_temp("peektea-model-"):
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
            let _ = make_directory(dir.as_str(), "album")
            return dir
        Result.failure as failure:
            var error = failure.error
            error.release()
            fatal(c"model_test: cannot create a temporary directory")


function make_empty_folder() -> string.String:
    match fs.create_temporary_directory_in_system_temp("peektea-model-empty-"):
        Result.success as payload:
            var dir = payload.value  # lint: ignore(prefer-let)
            let _ = make_directory(dir.as_str(), "album")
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


function settle_zoom(viewer: ref[model.Viewer]) -> void:
    for _ in 0..32:
        viewer.advance_zoom()


@[test]
function test_selection_clamps_and_wraps() -> void:
    var dir = make_folder()  # lint: ignore(prefer-let)
    defer: cleanup(ref_of(dir))
    let opened = library.Library.open(dir.as_str(), dir.as_str(), false) else:
        fatal(c"model_test: library open failed")
    var viewer = model.Viewer.create(opened, 24, 10)
    defer: viewer.release()
    expect_eq(viewer.image_count(), 5)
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
    let opened = library.Library.open(dir.as_str(), dir.as_str(), false) else:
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
    let opened = library.Library.open(dir.as_str(), dir.as_str(), false) else:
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
    let opened = library.Library.open(dir.as_str(), dir.as_str(), false) else:
        fatal(c"model_test: library open failed")
    var viewer = model.Viewer.create(opened, 16, 10)
    defer: viewer.release()
    expect_eq(viewer.reveal_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.reveal_zoom_target, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.lens_active(), false)
    expect_eq(viewer.image_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.image_zoom_target, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.image_zoom_active(), false)
    expect_eq(viewer.zoom_mode, model.ZoomMode.none)
    expect_eq(viewer.zoom_guard_ticks, 0)
    viewer.apply_zoom_wheel(1.0, 3.0)
    expect_eq(viewer.zoom_mode, model.ZoomMode.lens)
    expect_eq(viewer.reveal_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.reveal_zoom_target, 1.25)
    expect_eq(viewer.lens_active(), false)
    viewer.advance_zoom()
    expect(viewer.reveal_zoom > model.MIN_REVEAL_ZOOM)
    expect(viewer.reveal_zoom < viewer.reveal_zoom_target)
    expect_eq(viewer.lens_active(), true)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.reveal_zoom, 1.25)
    viewer.apply_zoom_wheel(1.0, 3.0)
    expect_eq(viewer.reveal_zoom_target, 1.5)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.reveal_zoom, 1.5)
    viewer.apply_zoom_wheel(100.0, 3.0)
    expect_eq(viewer.reveal_zoom_target, model.MAX_REVEAL_ZOOM)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.reveal_zoom, model.MAX_REVEAL_ZOOM)
    # Wheel-down smoothly zooms the lens back out instead of snapping.
    viewer.apply_zoom_wheel(-1.0, 3.0)
    expect_eq(viewer.zoom_mode, model.ZoomMode.lens)
    expect_eq(viewer.reveal_zoom_target, 2.75)
    viewer.advance_zoom()
    expect(viewer.reveal_zoom < model.MAX_REVEAL_ZOOM)
    expect(viewer.reveal_zoom > viewer.reveal_zoom_target)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.reveal_zoom, 2.75)
    # Parking at 1x blocks an immediate opposite step.
    viewer.apply_zoom_wheel(-100.0, 3.0)
    expect_eq(viewer.reveal_zoom_target, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.zoom_mode, model.ZoomMode.lens)
    expect(viewer.zoom_guard_ticks > 0)
    viewer.apply_zoom_wheel(-1.0, 3.0)
    expect_eq(viewer.zoom_mode, model.ZoomMode.lens)
    expect_eq(viewer.image_zoom_target, model.MIN_REVEAL_ZOOM)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.reveal_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.lens_active(), false)
    # At the parked base, the same wheel direction re-engages the lens.
    viewer.apply_zoom_wheel(1.0, 3.0)
    expect_eq(viewer.reveal_zoom_target, 1.25)
    expect_eq(viewer.zoom_guard_ticks, 0)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.reveal_zoom, 1.25)
    # Reset still clears mode, target, and display immediately.
    viewer.advance_zoom()
    viewer.reset_reveal_zoom()
    expect_eq(viewer.reveal_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.reveal_zoom_target, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.zoom_mode, model.ZoomMode.none)
    expect_eq(viewer.zoom_guard_ticks, 0)
    expect_eq(viewer.lens_active(), false)
    expect_eq(model.zoom_wheel_direction(0.0), 0)
    expect_eq(model.zoom_wheel_direction(0.19), 0)
    expect_eq(model.zoom_wheel_direction(-0.19), 0)
    expect_eq(model.zoom_wheel_direction(0.21), 1)
    expect_eq(model.zoom_wheel_direction(-0.21), -1)


@[test]
function test_image_zoom_clamps_to_native_limit_and_switches_modes() -> void:
    var dir = make_folder()  # lint: ignore(prefer-let)
    defer: cleanup(ref_of(dir))
    let opened = library.Library.open(dir.as_str(), dir.as_str(), false) else:
        fatal(c"model_test: library open failed")
    var viewer = model.Viewer.create(opened, 16, 10)
    defer: viewer.release()
    expect_eq(viewer.image_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.image_zoom_target, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.image_zoom_active(), false)
    expect_eq(viewer.zoom_mode, model.ZoomMode.none)
    viewer.apply_zoom_wheel(-1.0, 1.25)
    expect_eq(viewer.zoom_mode, model.ZoomMode.image)
    expect_eq(viewer.image_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.image_zoom_target, 1.25)
    expect_eq(viewer.image_zoom_active(), false)
    viewer.advance_zoom()
    expect(viewer.image_zoom > model.MIN_REVEAL_ZOOM)
    expect(viewer.image_zoom < viewer.image_zoom_target)
    expect_eq(viewer.image_zoom_active(), true)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.image_zoom, 1.25)
    expect_eq(viewer.lens_active(), false)
    viewer.apply_zoom_wheel(-10.0, 1.25)
    expect_eq(viewer.image_zoom_target, 1.25)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.image_zoom, 1.25)
    # Wheel-up smoothly zooms the whole image back out to 1x.
    viewer.apply_zoom_wheel(1.0, 1.25)
    expect_eq(viewer.zoom_mode, model.ZoomMode.image)
    expect_eq(viewer.image_zoom_target, model.MIN_REVEAL_ZOOM)
    expect(viewer.zoom_guard_ticks > 0)
    expect_eq(viewer.reveal_zoom_target, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.lens_active(), false)
    viewer.advance_zoom()
    expect(viewer.image_zoom < 1.25)
    expect(viewer.image_zoom > viewer.image_zoom_target)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.image_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.image_zoom_active(), false)
    # At the parked base, wheel-down re-engages whole-image zoom.
    viewer.apply_zoom_wheel(-1.0, 2.0)
    expect_eq(viewer.zoom_mode, model.ZoomMode.image)
    expect_eq(viewer.image_zoom_target, 1.25)
    expect_eq(viewer.zoom_guard_ticks, 0)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.image_zoom, 1.25)
    # Zooming out to the base blocks an immediate mode switch.
    viewer.apply_zoom_wheel(100.0, 2.0)
    expect_eq(viewer.image_zoom_target, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.zoom_mode, model.ZoomMode.image)
    expect(viewer.zoom_guard_ticks > 0)
    viewer.apply_zoom_wheel(1.0, 2.0)
    expect_eq(viewer.zoom_mode, model.ZoomMode.image)
    expect_eq(viewer.reveal_zoom_target, model.MIN_REVEAL_ZOOM)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.image_zoom, model.MIN_REVEAL_ZOOM)
    # After the pause, the next wheel-up switches to the lens from 1x.
    viewer.apply_zoom_wheel(1.0, 2.0)
    expect_eq(viewer.zoom_mode, model.ZoomMode.lens)
    expect_eq(viewer.reveal_zoom_target, 1.25)
    expect_eq(viewer.image_zoom_target, model.MIN_REVEAL_ZOOM)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.reveal_zoom, 1.25)
    expect_eq(viewer.image_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.lens_active(), true)
    expect_eq(viewer.image_zoom_active(), false)
    # An image already fitted at or above native size cannot whole-zoom.
    viewer.reset_reveal_zoom()
    viewer.apply_zoom_wheel(-1.0, 1.0)
    expect_eq(viewer.zoom_mode, model.ZoomMode.none)
    expect_eq(viewer.image_zoom_target, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.image_zoom_active(), false)
    # The native-size ceiling snaps both the display and target down.
    viewer.apply_zoom_wheel(-1.0, 2.0)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.image_zoom, 1.25)
    viewer.apply_zoom_wheel(-1.0, 2.0)
    settle_zoom(ref_of(viewer))
    expect_eq(viewer.image_zoom, 1.5)
    viewer.clamp_image_zoom(1.0)
    expect_eq(viewer.image_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.image_zoom_target, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.image_zoom_active(), false)
    viewer.reset_reveal_zoom()
    expect_eq(viewer.image_zoom, model.MIN_REVEAL_ZOOM)
    expect_eq(viewer.image_zoom_target, model.MIN_REVEAL_ZOOM)


@[test]
function test_browse_rows_and_mode_round_trip() -> void:
    var dir = make_folder()  # lint: ignore(prefer-let)
    defer: cleanup(ref_of(dir))
    let opened = library.Library.open(dir.as_str(), dir.as_str(), false) else:
        fatal(c"model_test: library open failed")
    var viewer = model.Viewer.create(opened, 16, 10)
    defer: viewer.release()
    expect_eq(viewer.is_browsing(), false)
    viewer.select(2)
    viewer.enter_browse()
    expect_eq(viewer.is_browsing(), true)
    # row 0 is the album, rows 1..5 are the five images.
    expect_eq(viewer.browse_row_count(), 6)
    expect_eq(viewer.browse_directory_index(0), 0)
    expect_eq(viewer.browse_image_index(1), 0)
    expect_eq(viewer.browse_selected_action(), model.BrowseAction.image)
    expect_eq(viewer.browse_selected, 3)
    viewer.browse_select(0)
    expect_eq(viewer.browse_selected_action(), model.BrowseAction.directory)
    let entered = viewer.enter_viewer()
    expect_eq(entered, true)
    expect_eq(viewer.is_browsing(), false)
    expect_eq(viewer.selected, 2)
    expect_eq(viewer.reveal.locked, true)
    expect_eq(viewer.reveal.lock_reason, core_reveal.RevealLock.browse)
    let _ = viewer.reveal.update(false, true)
    expect_eq(viewer.reveal.locked, false)
    viewer.enter_browse()
    viewer.browse_select(5)
    expect_eq(viewer.browse_image_index(5), 4)
    let _ = viewer.enter_viewer()
    expect_eq(viewer.selected, 4)


@[test]
function test_empty_folder_starts_in_browse() -> void:
    var dir = make_empty_folder()  # lint: ignore(prefer-let)
    defer: cleanup(ref_of(dir))
    let opened = library.Library.open(dir.as_str(), dir.as_str(), false) else:
        fatal(c"model_test: library open failed")
    var viewer = model.Viewer.create(opened, 16, 10)
    defer: viewer.release()
    expect_eq(viewer.is_browsing(), true)
    expect_eq(viewer.browse_row_count(), 1)
    expect_eq(viewer.enter_viewer(), false)
    expect_eq(viewer.is_browsing(), true)


@[test]
function test_shelf_source_and_selection() -> void:
    var dir = make_empty_folder()
    defer: cleanup(ref_of(dir))
    let opened = library.Library.open(dir.as_str(), dir.as_str(), false) else:
        fatal(c"model_test: library open failed")
    var viewer = model.Viewer.create(opened, 24, 10)
    defer: viewer.release()

    expect_eq(viewer.source, model.Source.folder)
    expect_eq(viewer.is_shelf(), false)
    viewer.begin_shelf()
    expect_eq(viewer.is_shelf(), true)
    expect_eq(viewer.source, model.Source.shelf)
    expect_eq(viewer.enter_viewer(), false)
    viewer.begin_folder()
    expect_eq(viewer.source, model.Source.folder)

    expect(viewer.shelf.values.add("/home/u/Pictures/2024"))
    expect(viewer.shelf.values.add("/home/u/Pictures/Gia đình"))
    viewer.shelf.loaded = true
    expect_eq(viewer.shelf_count(), 2)
    expect_eq(viewer.shelf_path_at(1), "/home/u/Pictures/Gia đình")
    expect_eq(viewer.shelf_index_of("/home/u/Pictures/2024"), 0)
    expect_eq(viewer.shelf_index_of("/home/u/Pictures/nope"), -1)

    viewer.shelf_select(9)
    expect_eq(viewer.shelf.selected, 1)
    viewer.shelf_select(-3)
    expect_eq(viewer.shelf.selected, 0)
    viewer.shelf_end()
    expect_eq(viewer.shelf.selected, 1)
    viewer.shelf_home()
    expect_eq(viewer.shelf.selected, 0)


@[test]
function test_shelf_notice_ticks_and_toggle_request() -> void:
    var dir = make_empty_folder()
    defer: cleanup(ref_of(dir))
    let opened = library.Library.open(dir.as_str(), dir.as_str(), false) else:
        fatal(c"model_test: library open failed")
    var viewer = model.Viewer.create(opened, 24, 10)
    defer: viewer.release()

    viewer.set_shelf_notice(model.ShelfNotice.saved)
    expect_eq(viewer.shelf_notice, model.ShelfNotice.saved)
    expect_eq(viewer.shelf_notice_ticks, model.SHELF_NOTICE_TICKS)
    var tick: int = 0
    while tick < model.SHELF_NOTICE_TICKS:
        viewer.tick_shelf_notice()
        tick += 1
    expect_eq(viewer.shelf_notice, model.ShelfNotice.none)
    expect_eq(viewer.shelf_notice_ticks, 0)

    expect_eq(viewer.take_shelf_toggle_request(), false)
    viewer.request_shelf_toggle()
    expect_eq(viewer.take_shelf_toggle_request(), true)
    expect_eq(viewer.take_shelf_toggle_request(), false)

    expect_eq(viewer.take_shelf_save_request(), false)
    viewer.request_shelf_save()
    expect_eq(viewer.take_shelf_save_request(), true)
    expect_eq(viewer.take_shelf_save_request(), false)

    expect_eq(viewer.take_shelf_remove_request(), false)
    viewer.request_shelf_remove()
    expect_eq(viewer.take_shelf_remove_request(), true)
    expect_eq(viewer.take_shelf_remove_request(), false)

    expect_eq(viewer.take_shelf_undo_request(), false)
    viewer.request_shelf_undo()
    expect_eq(viewer.take_shelf_undo_request(), true)
    expect_eq(viewer.take_shelf_undo_request(), false)

    expect_eq(viewer.shelf.undo_available, false)
    viewer.shelf.undo_available = true
    expect_eq(viewer.shelf.undo_available, true)
