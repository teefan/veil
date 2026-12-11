## Screen layout: a top command bar, a mosaic filmstrip on the left, the focused
## image in the centre, and a status/lease bar at the bottom.

import core.scroll as scroll_ops
import std.raylib as rl

public const TOP_H: int = 56
public const BOTTOM_H: int = 64
public const RAIL_W: int = 220
public const GAP: int = 12
public const THUMB_W: int = 196
public const THUMB_H: int = 112

public struct Layout:
    width: int
    height: int
    top: rl.Rectangle
    rail: rl.Rectangle
    pane: rl.Rectangle
    bottom: rl.Rectangle
    thumb_w: int
    thumb_h: int
    rows: int


extending Layout:
    public static function compute(width: int, height: int) -> Layout:
        var w = width
        var h = height
        if w < 640:
            w = 640
        if h < 480:
            h = 480
        let content_y = TOP_H + GAP
        var content_h = h - TOP_H - BOTTOM_H - GAP * 2
        if content_h < 120:
            content_h = 120
        var pane_w = w - RAIL_W - GAP * 3
        if pane_w < 200:
            pane_w = 200
        let rail = rl.Rectangle(
            x = GAP, y = content_y, width = RAIL_W, height = content_h
        )
        let pane = rl.Rectangle(
            x = GAP + RAIL_W + GAP,
            y = content_y,
            width = pane_w,
            height = content_h,
        )
        let bottom = rl.Rectangle(
            x = 0,
            y = h - BOTTOM_H,
            width = w,
            height = BOTTOM_H,
        )
        var rows = (content_h - GAP) / (THUMB_H + GAP)
        if rows < 1:
            rows = 1
        return Layout(
            width = w,
            height = h,
            top = rl.Rectangle(x = 0, y = 0, width = w, height = TOP_H),
            rail = rail,
            pane = pane,
            bottom = bottom,
            thumb_w = THUMB_W,
            thumb_h = THUMB_H,
            rows = rows,
        )

    ## The rectangle of a filmstrip row, where `row` is 0-based within the
    ## currently visible window.
    public function thumb_rect(row: int) -> rl.Rectangle:
        let row_f = float<-row
        let thumb_h_f = float<-this.thumb_h
        return rl.Rectangle(
            x = this.rail.x + 8.0,
            y = this.rail.y + 8.0 + row_f * (thumb_h_f + 8.0),
            width = float<-this.thumb_w,
            height = thumb_h_f,
        )

    public function first_visible(count: int, selected: int, scroll: int) -> int:
        return scroll_ops.ensure_visible(scroll, selected, this.rows, count)
