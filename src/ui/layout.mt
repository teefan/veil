## Screen layout: a top command bar, a mosaic filmstrip on the left, the focused
## image in the centre, and a status/lease bar at the bottom.

import core.scroll as scroll_ops
import std.raylib as rl

public const TOP_BAR_HEIGHT: int = 56

const BOTTOM_BAR_HEIGHT: int = 64
const RAIL_WIDTH: int = 220
const GAP: int = 12
const THUMB_WIDTH: int = 196
const THUMB_HEIGHT: int = 112

public struct Layout:
    width: int
    height: int
    top_bar: rl.Rectangle
    rail: rl.Rectangle
    pane: rl.Rectangle
    bottom_bar: rl.Rectangle
    thumb_width: int
    thumb_height: int
    visible_rows: int


extending Layout:
    public static function compute(width: int, height: int) -> Layout:
        var layout_width = width
        var layout_height = height
        if layout_width < 640:
            layout_width = 640
        if layout_height < 480:
            layout_height = 480
        let content_y = TOP_BAR_HEIGHT + GAP
        var content_height = (
            layout_height - TOP_BAR_HEIGHT - BOTTOM_BAR_HEIGHT - GAP * 2
        )
        if content_height < 120:
            content_height = 120
        var pane_width = layout_width - RAIL_WIDTH - GAP * 3
        if pane_width < 200:
            pane_width = 200
        let rail = rl.Rectangle(
            x = GAP,
            y = content_y,
            width = RAIL_WIDTH,
            height = content_height,
        )
        let pane = rl.Rectangle(
            x = GAP + RAIL_WIDTH + GAP,
            y = content_y,
            width = pane_width,
            height = content_height,
        )
        let bottom_bar = rl.Rectangle(
            x = 0,
            y = layout_height - BOTTOM_BAR_HEIGHT,
            width = layout_width,
            height = BOTTOM_BAR_HEIGHT,
        )
        var visible_rows = (content_height - GAP) / (THUMB_HEIGHT + GAP)
        if visible_rows < 1:
            visible_rows = 1
        return Layout(
            width = layout_width,
            height = layout_height,
            top_bar = rl.Rectangle(
                x = 0,
                y = 0,
                width = layout_width,
                height = TOP_BAR_HEIGHT,
            ),
            rail = rail,
            pane = pane,
            bottom_bar = bottom_bar,
            thumb_width = THUMB_WIDTH,
            thumb_height = THUMB_HEIGHT,
            visible_rows = visible_rows,
        )

    ## The rectangle of a filmstrip row, where `row` is 0-based within the
    ## currently visible window.
    public function thumb_rect(row: int) -> rl.Rectangle:
        let row_float = float<-row
        let thumb_height_float = float<-this.thumb_height
        return rl.Rectangle(
            x = this.rail.x + 8.0,
            y = this.rail.y + 8.0 + row_float * (thumb_height_float + 8.0),
            width = float<-this.thumb_width,
            height = thumb_height_float,
        )

    public function first_visible(
        count: int,
        selected: int,
        scroll_first: int,
    ) -> int:
        return scroll_ops.ensure_visible(
            scroll_first, selected, this.visible_rows, count
        )
