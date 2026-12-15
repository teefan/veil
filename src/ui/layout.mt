## Screen layout: a top command bar, a mosaic filmstrip and focused image, or a
## full-width navigator, and a status/lease bar at the bottom.

import std.raylib as rl

public const TOP_BAR_HEIGHT: int = 56

## The layout's minimum window; `main` also applies it as the window minimum so
## the frame cannot be resized into a clipped state.
public const MIN_WIDTH: int = 640
public const MIN_HEIGHT: int = 480

const BOTTOM_BAR_HEIGHT: int = 64
const RAIL_WIDTH: int = 220
const GAP: int = 12
const THUMB_WIDTH: int = 196
const THUMB_HEIGHT: int = 112
const PANE_INSET: float = 8.0

## The navigator is a full-width list under the top bar.  The header is two
## text lines (breadcrumb, then counts/errors), so it is taller than one row.
const BROWSE_HEADER_HEIGHT: int = 64
const BROWSE_ROW_HEIGHT: int = 34

public struct Layout:
    width: int
    height: int
    top_bar: rl.Rectangle
    rail: rl.Rectangle
    pane: rl.Rectangle
    bottom_bar: rl.Rectangle
    ## Full-width navigator rectangle; unused while only the viewer is drawn.
    browse: rl.Rectangle
    thumb_width: int
    thumb_height: int
    visible_rows: int
    ## Number of navigator rows that fit below the breadcrumb.
    browse_rows: int


extending Layout:
    public static function compute(width: int, height: int) -> Layout:
        var layout_width = width
        var layout_height = height
        if layout_width < MIN_WIDTH:
            layout_width = MIN_WIDTH
        if layout_height < MIN_HEIGHT:
            layout_height = MIN_HEIGHT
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
        let browse = rl.Rectangle(
            x = GAP,
            y = content_y,
            width = layout_width - GAP * 2,
            height = content_height,
        )
        var visible_rows = (content_height - GAP) / (THUMB_HEIGHT + GAP)
        if visible_rows < 1:
            visible_rows = 1
        var browse_rows = (
            content_height - BROWSE_HEADER_HEIGHT - GAP
        ) / BROWSE_ROW_HEIGHT
        if browse_rows < 1:
            browse_rows = 1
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
            browse = browse,
            thumb_width = THUMB_WIDTH,
            thumb_height = THUMB_HEIGHT,
            visible_rows = visible_rows,
            browse_rows = browse_rows,
        )

    ## The focused-image drawing area inside the pane frame.
    public function pane_inner() -> rl.Rectangle:
        return rl.Rectangle(
            x = this.pane.x + PANE_INSET,
            y = this.pane.y + PANE_INSET,
            width = this.pane.width - PANE_INSET * 2.0,
            height = this.pane.height - PANE_INSET * 2.0,
        )

    ## The rectangle of a navigator row, where `row` is 0-based within the
    ## currently visible window.
    public function browse_row_rect(row: int) -> rl.Rectangle:
        let header = float<-BROWSE_HEADER_HEIGHT
        let row_height = float<-BROWSE_ROW_HEIGHT
        let row_float = float<-row
        return rl.Rectangle(
            x = this.browse.x + 8.0,
            y = this.browse.y + header + row_float * row_height,
            width = this.browse.width - 16.0,
            height = row_height,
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
