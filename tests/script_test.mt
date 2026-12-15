## The hidden-window script driver: parsing, held state, wheel, and screenshots.

import app_shell as sapp
import input_state as inp
import std.raylib as rl
import ui.script as script


@[test]
function test_script_drives_held_keys() -> void:
    expect(script.use("2 key space 1;4 key space 0"))
    var snapshot = inp.InputSnapshot.create()
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_SPACE), false)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_SPACE), false)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_SPACE), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_SPACE), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_SPACE), false)


@[test]
function test_script_reports_a_screenshot() -> void:
    expect(script.use("0 shot /tmp/opencode/peektea-shot.png"))
    match script.shot_at(0):
        Option.some as path:
            expect_eq(path.value, "/tmp/opencode/peektea-shot.png")
        Option.none:
            fatal(c"script_test: screenshot was not parsed")


@[test]
function test_script_quit_requests_exit() -> void:
    expect(script.use("1 quit"))
    var snapshot = inp.InputSnapshot.create()
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    # `sapp` has no test-time reset; the contract is that the quit command
    # raises the exit request, which the run loop consumes.
    expect_eq(sapp.exit_was_requested(), true)


@[test]
function test_script_wheel_is_one_frame() -> void:
    expect(script.use("1 wheel 0 -2"))
    var snapshot = inp.InputSnapshot.create()
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.wheel_delta().y, 0.0)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.wheel_delta().y, -2.0)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.wheel_delta().y, 0.0)


@[test]
function test_script_ignores_unknown_commands() -> void:
    expect_eq(script.use("0 nope;1 key nope 1"), false)
    expect_eq(script.active(), false)


@[test]
function test_script_pointer_and_mouse() -> void:
    expect(script.use("0 move 120 240;0 left 1"))
    var snapshot = inp.InputSnapshot.create()
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    let pointer = snapshot.pointer_position()
    expect_eq(pointer.x, 120.0)
    expect_eq(pointer.y, 240.0)
    expect_eq(snapshot.mouse_button_down(0), true)


@[test]
function test_script_right_button_hold() -> void:
    expect(script.use("0 right 1;2 right 0"))
    var snapshot = inp.InputSnapshot.create()
    let right = int<-rl.MouseButton.MOUSE_BUTTON_RIGHT
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.mouse_button_down(right), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.mouse_button_down(right), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.mouse_button_down(right), false)


@[test]
function test_script_tracks_navigator_keys() -> void:
    expect(script.use(
        "0 key tab 1;1 key tab 0;2 key enter 1;3 key enter 0;4 key backspace 1;5 key backspace 0;6 key d 1;7 key d 0"
    ))
    var snapshot = inp.InputSnapshot.create()
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_TAB), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_TAB), false)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_ENTER), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_ENTER), false)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_BACKSPACE), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_BACKSPACE), false)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_D), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_D), false)


@[test]
function test_script_tracks_shelf_keys() -> void:
    expect(script.use(
        "0 key v 1;1 key v 0;2 key b 1;3 key b 0;4 key x 1;5 key x 0;6 key u 1;7 key u 0"
    ))
    var snapshot = inp.InputSnapshot.create()
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_V), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_V), false)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_B), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_B), false)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_X), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_X), false)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_U), true)
    script.latch(ref_of(snapshot), 1.0 / 60.0)
    expect_eq(snapshot.key_down(int<-rl.KeyboardKey.KEY_U), false)
