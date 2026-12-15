## The double-press reveal state machine.
##
## This is the privacy contract in code: a full-resolution image is visible only
## while the reveal input is held, and only until the reveal lease expires.  A
## focus loss, decode failure, decoy, or navigator round-trip also requires a
## fresh double press.  The module is free of Raylib and file I/O so the rules can
## be tested without a window.
##
## The reveal resolves from the mosaic over `REVEAL_ANIM_MS`; hiding is immediate.
## `reveal_progress` exposes the dissolve clock so the UI never needs a second
## timer that could disagree with the lease or the hold.
##
## The caller maps a `show` to "load the full image" and a `hide` to "unload the
## full image".  The state machine never holds pixels; it only decides when the
## caller may.

## What the caller must do after an update.
public enum RevealChange: ubyte
    none = 0
    show = 1
    hide = 2

## Why a fresh double press is required.
public enum RevealLock: ubyte
    none = 0
    lease = 1
    focus = 2
    decode = 3
    decoy = 4
    browse = 5
    shelf = 6

## The longest accepted reveal lease.  A day is already far beyond a viewing
## session; the bound keeps `seconds * TICKS_PER_SECOND` from overflowing on a
## hostile value.
public const MAX_REVEAL_SECONDS: int = 86400

## Fixed steps per second.  The lease and the reveal dissolve both count fixed
## steps, so animation timing is independent of the display refresh rate.
public const TICKS_PER_SECOND: int = 60

## How long the mosaic takes to resolve into the sharp photo.  Hiding stays
## immediate; only the reveal is gradual.
public const REVEAL_ANIM_MS: int = 1500
public const REVEAL_ANIM_TICKS: int = REVEAL_ANIM_MS * TICKS_PER_SECOND / 1000

## Two presses within this many fixed steps (0.4 s at 60 Hz) arm a held reveal.
## A single press never reveals, so a stray key or click cannot show a photo.
public const DOUBLE_PRESS_TICKS: int = 24

## A two-press latch for the reveal hold.  The first press records its tick and
## does nothing else; the second press within `DOUBLE_PRESS_TICKS` arms the
## gesture.  The caller keeps it armed only while the input is down and calls
## `disarm` on the up edge, so a double-press that is not held cannot leave the
## photo revealed.
public struct DoublePress:
    last_press_tick: int
    armed: bool


extending DoublePress:
    public static function create() -> DoublePress:
        return DoublePress(last_press_tick = -1000, armed = false)

    ## Register a press edge.  Returns true when this press completed the double
    ## gesture.  A completed pair is consumed, so showing another photo needs
    ## two fresh presses.
    public editable function press(tick: int) -> bool:
        if tick - this.last_press_tick <= DOUBLE_PRESS_TICKS:
            this.armed = true
            this.last_press_tick = -1000
            return true
        this.armed = false
        this.last_press_tick = tick
        return false

    ## The input went up: the hold ends.  The next reveal needs a fresh pair.
    public editable function disarm() -> void:
        this.armed = false

## The reveal state.
##
## `ticks` counts fixed steps while revealed.  `limit_ticks` is the reveal lease
## (0 disables it).  `locked` requires a fresh double press after the lease
## expires or the window loses focus while revealed, so an input that is still
## held cannot silently re-reveal the image.
public struct Reveal:
    revealed: bool
    ticks: int
    limit_ticks: int
    locked: bool
    lock_reason: RevealLock


extending Reveal:
    public static function create(limit_seconds: int) -> Reveal:
        var seconds = limit_seconds
        if seconds < 0:
            seconds = 0
        if seconds > MAX_REVEAL_SECONDS:
            seconds = MAX_REVEAL_SECONDS
        let limit: int = seconds * TICKS_PER_SECOND
        return Reveal(
            revealed = false,
            ticks = 0,
            limit_ticks = limit,
            locked = false,
            lock_reason = RevealLock.none,
        )

    ## Advance one fixed step.  `focused` is the window's focus state; a lost
    ## focus always wins over a held input.
    public editable function update(reveal_down: bool, focused: bool) -> RevealChange:
        if not focused:
            if this.revealed:
                this.revealed = false
                this.ticks = 0
                this.locked = true
                this.lock_reason = RevealLock.focus
                return RevealChange.hide
            if not reveal_down:
                this.locked = false
                this.lock_reason = RevealLock.none
            return RevealChange.none

        if this.locked:
            if not reveal_down:
                this.locked = false
                this.lock_reason = RevealLock.none
            return RevealChange.none

        if reveal_down:
            if not this.revealed:
                this.revealed = true
                this.ticks = 0
                return RevealChange.show
            this.ticks += 1
            if this.limit_ticks > 0 and this.ticks >= this.limit_ticks:
                this.revealed = false
                this.ticks = 0
                this.locked = true
                this.lock_reason = RevealLock.lease
                return RevealChange.hide
            return RevealChange.none

        if this.revealed:
            this.revealed = false
            this.ticks = 0
            return RevealChange.hide
        return RevealChange.none

    ## The full image could not be decoded or uploaded.  Stay veiled and require
    ## a fresh double press; retrying every fixed step while the input is held
    ## would stall the loop on the same broken file.
    public editable function abort() -> RevealChange:
        let was_revealed = this.revealed
        this.revealed = false
        this.ticks = 0
        this.locked = true
        this.lock_reason = RevealLock.decode
        if was_revealed:
            return RevealChange.hide
        return RevealChange.none

    ## Force the veil, for panic and shutdown.  The lock is left to the caller:
    ## panic exits, and shutdown has no next frame.
    public editable function force_hide() -> void:
        this.revealed = false
        this.ticks = 0

    ## PeekTea and require a fresh double press, for a mode switch such as the decoy
    ## screen.  The caller chooses the reason so the UI can explain the lock.
    public editable function lock(reason: RevealLock) -> void:
        this.revealed = false
        this.ticks = 0
        this.locked = true
        this.lock_reason = reason

    ## Progress of the mosaic-to-photo dissolve, in [0, 1].  Zero on the reveal
    ## step, one once the 1.5-second dissolve has finished.  A veiled reveal
    ## reports one, so a caller never draws the dissolve outside a reveal.
    public function reveal_progress() -> float:
        if not this.revealed:
            return 1.0
        if this.ticks >= REVEAL_ANIM_TICKS:
            return 1.0
        return float<-this.ticks / float<-REVEAL_ANIM_TICKS

    ## Ticks left in the current lease.  A zero limit reports 0.
    public function remaining_ticks() -> int:
        if this.limit_ticks <= 0:
            return 0
        let left = this.limit_ticks - this.ticks
        if left < 0:
            return 0
        return left

    ## Whole seconds left in the lease, rounded up so the display stays on the
    ## last second until the lease is actually spent.  A zero limit reports 0.
    public function remaining_seconds() -> int:
        let ticks = this.remaining_ticks()
        if ticks <= 0:
            return 0
        return (ticks + TICKS_PER_SECOND - 1) / TICKS_PER_SECOND

    ## Lease fraction left, in [0, 1].  A zero limit reports 1.
    public function remaining_fraction() -> float:
        if this.limit_ticks <= 0:
            return 1.0
        return float<-this.remaining_ticks() / float<-this.limit_ticks
