## The shared dark palette.  Text drawn with the default font stays ASCII; the
## navigator's Unicode names live in `ui/font.mt`.

import std.raylib as rl

public const BACKGROUND: rl.Color = rl.Color(r = 12, g = 14, b = 18, a = 255)
public const PANEL: rl.Color = rl.Color(r = 20, g = 23, b = 28, a = 255)
public const PANEL_RAISED: rl.Color = rl.Color(r = 28, g = 33, b = 42, a = 255)
public const LINE: rl.Color = rl.Color(r = 46, g = 53, b = 65, a = 255)
public const TEXT: rl.Color = rl.Color(r = 230, g = 234, b = 242, a = 255)
public const MUTED: rl.Color = rl.Color(r = 138, g = 147, b = 163, a = 255)
public const DIM: rl.Color = rl.Color(r = 84, g = 92, b = 106, a = 255)
public const ACCENT: rl.Color = rl.Color(r = 122, g = 217, b = 192, a = 255)
public const WARNING: rl.Color = rl.Color(r = 224, g = 107, b = 107, a = 255)
public const WARNING_BG: rl.Color = rl.Color(r = 58, g = 24, b = 28, a = 255)
public const WARNING_LINE: rl.Color = rl.Color(r = 126, g = 48, b = 54, a = 255)


## Draw a plain panel frame.  Raygui's `GuiPanel` reserves a 24-pixel header bar
## whenever its text pointer is non-NULL, so `gui.panel(rect, "")` drew a
## separator through the navigator breadcrumb (and a hidden header on the rail
## and pane).  Drawing the frame directly keeps the palette without that bar.
public function panel(rect: rl.Rectangle) -> void:
    rl.draw_rectangle_rec(rect, PANEL)
    rl.draw_rectangle_lines_ex(rect, 1.0, LINE)
