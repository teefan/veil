## Filmstrip scroll and selection clamping.

import core.scroll as scroll


@[test]
function test_ensure_visible_stays_put_when_visible() -> void:
    expect_eq(scroll.ensure_visible(0, 3, 5, 20), 0)
    expect_eq(scroll.ensure_visible(2, 4, 5, 20), 2)


@[test]
function test_ensure_visible_scrolls_down() -> void:
    expect_eq(scroll.ensure_visible(0, 7, 5, 20), 3)
    expect_eq(scroll.ensure_visible(10, 15, 5, 20), 11)


@[test]
function test_ensure_visible_scrolls_up() -> void:
    expect_eq(scroll.ensure_visible(10, 9, 5, 20), 9)


@[test]
function test_ensure_visible_clamps_to_count() -> void:
    expect_eq(scroll.ensure_visible(18, 19, 5, 20), 15)
    expect_eq(scroll.ensure_visible(99, 0, 5, 20), 0)


@[test]
function test_ensure_visible_empty_or_zero_rows() -> void:
    expect_eq(scroll.ensure_visible(4, 0, 5, 0), 0)
    expect_eq(scroll.ensure_visible(4, 0, 0, 20), 0)


@[test]
function test_clamp_selection() -> void:
    expect_eq(scroll.clamp_selection(-1, 10), 0)
    expect_eq(scroll.clamp_selection(4, 10), 4)
    expect_eq(scroll.clamp_selection(10, 10), 9)
    expect_eq(scroll.clamp_selection(0, 0), -1)
