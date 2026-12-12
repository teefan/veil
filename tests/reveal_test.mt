## The reveal contract: hold to reveal, release/focus-loss/lease to veil.

import core.reveal as reveal


@[test]
function test_starts_veiled() -> void:
    let state = reveal.Reveal.create(10)
    expect_eq(state.revealed, false)
    expect_eq(state.limit_ticks, 600)
    expect_eq(state.locked, false)


@[test]
function test_hold_shows_and_release_hides() -> void:
    var state = reveal.Reveal.create(10)
    expect_eq(state.update(true, true), reveal.RevealChange.show)
    expect_eq(state.revealed, true)
    expect_eq(state.update(true, true), reveal.RevealChange.none)
    expect_eq(state.update(false, true), reveal.RevealChange.hide)
    expect_eq(state.revealed, false)


@[test]
function test_focus_loss_hides_and_locks() -> void:
    var state = reveal.Reveal.create(10)
    let _ = state.update(true, true)
    expect_eq(state.update(true, false), reveal.RevealChange.hide)
    expect_eq(state.revealed, false)
    expect_eq(state.locked, true)
    expect_eq(state.lock_reason, reveal.RevealLock.focus)
    expect_eq(state.update(true, true), reveal.RevealChange.none)
    expect_eq(state.update(false, true), reveal.RevealChange.none)
    expect_eq(state.locked, false)
    expect_eq(state.lock_reason, reveal.RevealLock.none)
    expect_eq(state.update(true, true), reveal.RevealChange.show)


@[test]
function test_lease_expiry_hides_and_requires_release() -> void:
    var state = reveal.Reveal.create(2)
    expect_eq(state.limit_ticks, 120)
    # Make a short lease for the test by replacing the struct field.
    state.limit_ticks = 2
    expect_eq(state.update(true, true), reveal.RevealChange.show)
    expect_eq(state.update(true, true), reveal.RevealChange.none)
    expect_eq(state.update(true, true), reveal.RevealChange.hide)
    expect_eq(state.revealed, false)
    expect_eq(state.locked, true)
    expect_eq(state.lock_reason, reveal.RevealLock.lease)
    expect_eq(state.update(true, true), reveal.RevealChange.none)
    expect_eq(state.update(false, true), reveal.RevealChange.none)
    expect_eq(state.update(true, true), reveal.RevealChange.show)


@[test]
function test_decoy_lock_requires_release() -> void:
    var state = reveal.Reveal.create(10)
    expect_eq(state.update(true, true), reveal.RevealChange.show)
    state.lock(reveal.RevealLock.decoy)
    expect_eq(state.revealed, false)
    expect_eq(state.locked, true)
    expect_eq(state.lock_reason, reveal.RevealLock.decoy)
    expect_eq(state.update(true, true), reveal.RevealChange.none)
    expect_eq(state.update(false, true), reveal.RevealChange.none)
    expect_eq(state.locked, false)
    expect_eq(state.update(true, true), reveal.RevealChange.show)


@[test]
function test_browse_lock_requires_release() -> void:
    var state = reveal.Reveal.create(10)
    expect_eq(state.update(true, true), reveal.RevealChange.show)
    state.lock(reveal.RevealLock.browse)
    expect_eq(state.revealed, false)
    expect_eq(state.locked, true)
    expect_eq(state.lock_reason, reveal.RevealLock.browse)
    expect_eq(state.update(true, true), reveal.RevealChange.none)
    expect_eq(state.update(false, true), reveal.RevealChange.none)
    expect_eq(state.locked, false)
    expect_eq(state.update(true, true), reveal.RevealChange.show)


@[test]
function test_abort_locks_until_release() -> void:
    var state = reveal.Reveal.create(10)
    let _ = state.update(true, true)
    expect_eq(state.abort(), reveal.RevealChange.hide)
    expect_eq(state.revealed, false)
    expect_eq(state.locked, true)
    expect_eq(state.lock_reason, reveal.RevealLock.decode)
    expect_eq(state.update(true, true), reveal.RevealChange.none)
    expect_eq(state.update(false, true), reveal.RevealChange.none)
    expect_eq(state.update(true, true), reveal.RevealChange.show)


@[test]
function test_zero_limit_disables_the_lease() -> void:
    var state = reveal.Reveal.create(0)
    expect_eq(state.limit_ticks, 0)
    let _ = state.update(true, true)
    for _ in 0..10000:
        let _ = state.update(true, true)
    expect_eq(state.revealed, true)
    expect_eq(state.remaining_fraction(), 1.0)


@[test]
function test_reveal_seconds_are_clamped() -> void:
    let huge = reveal.Reveal.create(999999999)
    expect_eq(huge.limit_ticks, reveal.MAX_REVEAL_SECONDS * 60)
    let negative = reveal.Reveal.create(-5)
    expect_eq(negative.limit_ticks, 0)


@[test]
function test_reveal_dissolve_is_1500ms() -> void:
    expect_eq(reveal.REVEAL_ANIM_MS, 1500)
    expect_eq(reveal.REVEAL_ANIM_TICKS, 90)


@[test]
function test_double_press_requires_a_fresh_pair() -> void:
    var gesture = reveal.DoublePress.create()
    expect_eq(gesture.press(0), false)
    expect_eq(gesture.armed, false)
    expect_eq(gesture.press(1), true)
    expect_eq(gesture.armed, true)
    gesture.disarm()
    expect_eq(gesture.armed, false)
    # The completed pair is consumed: this press starts a new pair.
    expect_eq(gesture.press(100), false)
    expect_eq(gesture.armed, false)
    expect_eq(gesture.press(101), true)


@[test]
function test_double_press_window_is_inclusive() -> void:
    var inside = reveal.DoublePress.create()
    expect_eq(inside.press(0), false)
    expect_eq(inside.press(reveal.DOUBLE_PRESS_TICKS), true)

    var outside = reveal.DoublePress.create()
    expect_eq(outside.press(0), false)
    expect_eq(outside.press(reveal.DOUBLE_PRESS_TICKS + 1), false)
    expect_eq(outside.armed, false)
    # The late press becomes the first press of a new pair.
    expect_eq(outside.press(reveal.DOUBLE_PRESS_TICKS + 2), true)


@[test]
function test_reveal_progress_resolves_then_resets() -> void:
    var state = reveal.Reveal.create(10)
    # A veiled reveal is not mid-dissolve.
    expect_eq(state.reveal_progress(), 1.0)
    expect_eq(state.update(true, true), reveal.RevealChange.show)
    expect_eq(state.reveal_progress(), 0.0)
    state.ticks = reveal.REVEAL_ANIM_TICKS / 2
    expect_eq(state.reveal_progress(), 0.5)
    state.ticks = reveal.REVEAL_ANIM_TICKS - 1
    expect_eq(state.update(true, true), reveal.RevealChange.none)
    expect_eq(state.reveal_progress(), 1.0)
    expect_eq(state.update(false, true), reveal.RevealChange.hide)
    expect_eq(state.reveal_progress(), 1.0)


@[test]
function test_remaining_fraction_counts_down() -> void:
    var state = reveal.Reveal.create(2)
    state.limit_ticks = 4
    let _ = state.update(true, true)
    let _ = state.update(true, true)
    let _ = state.update(true, true)
    expect_eq(state.ticks, 2)
    expect_eq(state.remaining_ticks(), 2)
    expect_eq(state.remaining_fraction(), 0.5)


@[test]
function test_remaining_seconds_rounds_up_and_holds_the_last_second() -> void:
    var state = reveal.Reveal.create(2)
    expect_eq(state.remaining_seconds(), 2)
    state.ticks = 1
    expect_eq(state.remaining_seconds(), 2)
    state.ticks = 60
    expect_eq(state.remaining_seconds(), 1)
    state.ticks = 119
    expect_eq(state.remaining_seconds(), 1)
    state.ticks = 120
    expect_eq(state.remaining_seconds(), 0)
    let disabled = reveal.Reveal.create(0)
    expect_eq(disabled.remaining_seconds(), 0)
