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
function test_visible_range_reports_the_occupied_rows() -> void:
    let (first, rows) = scroll.visible_range(0, 3, 5, 20)
    expect_eq(first, 0)
    expect_eq(rows, 5)
    let (near_end, end_rows) = scroll.visible_range(18, 19, 5, 20)
    expect_eq(near_end, 15)
    expect_eq(end_rows, 5)
    let (short_first, short_rows) = scroll.visible_range(0, 1, 5, 3)
    expect_eq(short_first, 0)
    expect_eq(short_rows, 3)


@[test]
function test_visible_range_is_empty_for_an_empty_list() -> void:
    let (first, rows) = scroll.visible_range(4, 0, 5, 0)
    expect_eq(first, 0)
    expect_eq(rows, 0)
    let (no_space_first, no_space_rows) = scroll.visible_range(4, 0, 0, 20)
    expect_eq(no_space_first, 0)
    expect_eq(no_space_rows, 0)


@[test]
function test_clamp_selection() -> void:
    expect_eq(scroll.clamp_selection(-1, 10), 0)
    expect_eq(scroll.clamp_selection(4, 10), 4)
    expect_eq(scroll.clamp_selection(10, 10), 9)
    expect_eq(scroll.clamp_selection(0, 0), -1)
