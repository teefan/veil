## The window-geometry state file: four integers, tolerant parsing, no pixels.

import core.window_state as window_state


@[test]
function test_parse_window_state() -> void:
    let state = window_state.parse("1280 800 100 50\n") else:
        fatal(c"window_state_test: valid state was rejected")
    expect_eq(state.width, 1280)
    expect_eq(state.height, 800)
    expect_eq(state.x, 100)
    expect_eq(state.y, 50)


@[test]
function test_parse_accepts_negative_monitor_positions() -> void:
    let state = window_state.parse(" 900 600 -1920 40 \n") else:
        fatal(c"window_state_test: negative position was rejected")
    expect_eq(state.width, 900)
    expect_eq(state.height, 600)
    expect_eq(state.x, -1920)
    expect_eq(state.y, 40)


@[test]
function test_parse_rejects_bad_state() -> void:
    expect_eq(window_state.parse("").is_none(), true)
    expect_eq(window_state.parse("1280 800 10").is_none(), true)
    expect_eq(window_state.parse("1280 x 10 20").is_none(), true)
    expect_eq(window_state.parse("200 800 0 0").is_none(), true)
    expect_eq(window_state.parse("1280 100 0 0").is_none(), true)
    expect_eq(window_state.parse("10000 800 0 0").is_none(), true)
