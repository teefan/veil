## The whole Veil frame: top command bar, mosaic filmstrip, focused pane, status
## bar, help overlay, and scripted screenshots.
##
## Raygui supplies the panels, the status bar, and the reveal-lease progress bar.
## The small command buttons are custom hit-tested from the latched snapshot so
## the hidden-window tour drives them without touching the OS pointer.

import core.mosaic as mosaic
import core.reveal as core_reveal
import media.mosaics as mosaics
import media.reveal_image as reveal_image
import model
import std.app as sapp
import std.raylib as rl
import std.raygui as gui
import std.rlgl as rlgl
import ui.layout as layout
import ui.script as script


type Viewer = model.Viewer

const BG: rl.Color = rl.Color(r = 12, g = 14, b = 18, a = 255)
const PANEL: rl.Color = rl.Color(r = 20, g = 23, b = 28, a = 255)
const PANEL_HI: rl.Color = rl.Color(r = 28, g = 33, b = 42, a = 255)
const LINE: rl.Color = rl.Color(r = 46, g = 53, b = 65, a = 255)
const TEXT: rl.Color = rl.Color(r = 230, g = 234, b = 242, a = 255)
const MUTED: rl.Color = rl.Color(r = 138, g = 147, b = 163, a = 255)
const DIM: rl.Color = rl.Color(r = 84, g = 92, b = 106, a = 255)
const ACCENT: rl.Color = rl.Color(r = 122, g = 217, b = 192, a = 255)
const WARN: rl.Color = rl.Color(r = 224, g = 107, b = 107, a = 255)
const WARN_BG: rl.Color = rl.Color(r = 58, g = 24, b = 28, a = 255)
const WARN_LINE: rl.Color = rl.Color(r = 126, g = 48, b = 54, a = 255)


## Install the dark Raygui theme once, before the window loop.
public function configure_styles() -> void:
    gui.set_style(gui.Control.DEFAULT, int<-gui.DefaultProperty.TEXT_SIZE, 20)
    gui.set_style(
        gui.Control.DEFAULT, int<-gui.DefaultProperty.BACKGROUND_COLOR, 0x14171CFF
    )
    gui.set_style(gui.Control.DEFAULT, int<-gui.DefaultProperty.LINE_COLOR, 0x2E3541FF)
    gui.set_style(gui.Control.LABEL, int<-gui.ControlProperty.TEXT_COLOR_NORMAL, -1)
    gui.set_style(
        gui.Control.BUTTON, int<-gui.ControlProperty.BASE_COLOR_NORMAL, 0x1C2028FF
    )
    gui.set_style(
        gui.Control.BUTTON, int<-gui.ControlProperty.BASE_COLOR_FOCUSED, 0x232936FF
    )
    gui.set_style(
        gui.Control.BUTTON, int<-gui.ControlProperty.BASE_COLOR_PRESSED, 0x2A3240FF
    )
    gui.set_style(
        gui.Control.BUTTON, int<-gui.ControlProperty.BORDER_COLOR_NORMAL, 0x39414FFF
    )
    gui.set_style(
        gui.Control.BUTTON, int<-gui.ControlProperty.BORDER_COLOR_FOCUSED, 0x7AD9C0FF
    )
    gui.set_style(
        gui.Control.BUTTON, int<-gui.ControlProperty.BORDER_COLOR_PRESSED, 0x7AD9C0FF
    )
    gui.set_style(gui.Control.BUTTON, int<-gui.ControlProperty.TEXT_COLOR_NORMAL, -1)
    gui.set_style(gui.Control.BUTTON, int<-gui.ControlProperty.TEXT_COLOR_FOCUSED, -1)
    gui.set_style(gui.Control.BUTTON, int<-gui.ControlProperty.TEXT_COLOR_PRESSED, -1)
    gui.set_style(gui.Control.BUTTON, int<-gui.ControlProperty.BORDER_WIDTH, 1)
    gui.set_style(
        gui.Control.STATUSBAR, int<-gui.ControlProperty.BASE_COLOR_NORMAL, 0x181C22FF
    )
    gui.set_style(
        gui.Control.STATUSBAR, int<-gui.ControlProperty.BORDER_COLOR_NORMAL, 0x2E3541FF
    )
    gui.set_style(gui.Control.STATUSBAR, int<-gui.ControlProperty.TEXT_COLOR_NORMAL, -1)
    gui.set_style(gui.Control.STATUSBAR, int<-gui.ControlProperty.BORDER_WIDTH, 1)
    gui.set_style(
        gui.Control.PROGRESSBAR, int<-gui.ControlProperty.BASE_COLOR_NORMAL, 0x181C22FF
    )
    gui.set_style(
        gui.Control.PROGRESSBAR,
        int<-gui.ControlProperty.BORDER_COLOR_NORMAL,
        0x2E3541FF,
    )
    gui.set_style(
        gui.Control.PROGRESSBAR, int<-gui.ControlProperty.BASE_COLOR_PRESSED, 0x7AD9C0FF
    )
    gui.set_style(gui.Control.PROGRESSBAR, int<-gui.ControlProperty.BORDER_WIDTH, 1)
    gui.set_style(
        gui.Control.PROGRESSBAR, int<-gui.ProgressBarProperty.PROGRESS_PADDING, 4
    )

## Raygui's lazy default style calls `GetFontDefault()`, so `configure_styles`
## must run after `InitWindow`; doing it before the window exists caches a null
## font and `GuiStatusBar` segfaults on its first glyph.
var styles_ready: bool = false


public function frame(
    viewer: ref[Viewer],
    cache: ref[mosaics.MosaicCache],
    image: ref[reveal_image.RevealImage],
    frame_value: sapp.Frame,
) -> void:
    if not styles_ready:
        configure_styles()
        styles_ready = true
    rl.begin_drawing()
    if viewer.panic:
        rl.clear_background(rl.BLACK)
        rl.end_drawing()
        return
    let screen = layout.Layout.compute(frame_value.width, frame_value.height)
    rl.clear_background(BG)
    let pointer = unsafe: read(frame_value.input).pointer_position()
    let clicked = unsafe: read(frame_value.input).mouse_just_pressed(0)
    let space_held = unsafe: read(frame_value.input).key_down(
        int<-rl.KeyboardKey.KEY_SPACE
    )

    let ui_click = clicked and not viewer.help
    draw_top(ref_of(viewer), screen, pointer, ui_click, space_held)
    if viewer.panic:
        # The PANIC button only raises the flag.  Blank this frame before the
        # full texture is unloaded in the next step, so no revealed pixels are
        # presented after the click.
        rl.clear_background(rl.BLACK)
        rl.end_drawing()
        return
    draw_rail(ref_of(viewer), ref_of(cache), screen, pointer, ui_click)
    draw_pane(ref_of(viewer), ref_of(cache), ref_of(image), screen)
    draw_bottom(ref_of(viewer), screen)
    if viewer.help and clicked:
        viewer.toggle_help()
    if viewer.help and not clicked:
        draw_help(screen)
    take_script_shot(frame_value)
    rl.end_drawing()


function take_script_shot(frame_value: sapp.Frame) -> void:
    match script.shot_at(frame_value.index):
        Option.some as path:
            rlgl.draw_render_batch_active()
            rl.take_screenshot(path.value)
        Option.none:
            pass


function draw_top(
    viewer: ref[Viewer],
    screen: layout.Layout,
    pointer: vec2,
    clicked: bool,
    space_held: bool,
) -> void:
    rl.draw_rectangle(0, 0, int<-screen.top.width, int<-screen.top.height, PANEL)
    rl.draw_line(0, layout.TOP_H - 1, int<-screen.top.width, layout.TOP_H - 1, LINE)
    rl.draw_text("VEIL", 20, 13, 30, ACCENT)
    let word_w = rl.measure_text("VEIL", 30)
    rl.draw_text("PRIVACY IMAGE VIEWER", 20 + word_w + 14, 26, 10, MUTED)

    var hint = "HOLD SPACE TO REVEAL | ESC PANIC"
    var hint_color = MUTED
    if viewer.reveal.revealed:
        hint = "REVEALED | RELEASE SPACE TO VEIL"
        hint_color = ACCENT
    else if viewer.reveal.locked and space_held:
        hint = match viewer.reveal.lock_reason:
            core_reveal.RevealLock.lease: "LEASE EXPIRED | RELEASE SPACE TO RESET"
            core_reveal.RevealLock.focus: "FOCUS LOST | RELEASE SPACE TO RESET"
            core_reveal.RevealLock.decode: "DECODE FAILED | RELEASE SPACE TO RETRY"
            core_reveal.RevealLock.none: "RELEASE SPACE TO RESET"
        hint_color = WARN
    let hint_w = rl.measure_text(hint, 20)
    let hint_x = (int<-screen.top.width - hint_w) / 2

    let right = int<-screen.top.width - 20
    let panic_rect = rl.Rectangle(
        x = right - 76.0, y = 12.0, width = 76.0, height = 32.0
    )
    let mosaic_rect = rl.Rectangle(
        x = panic_rect.x - 82.0, y = 12.0, width = 74.0, height = 32.0
    )
    let next_rect = rl.Rectangle(
        x = mosaic_rect.x - 76.0, y = 12.0, width = 68.0, height = 32.0
    )
    let prev_rect = rl.Rectangle(
        x = next_rect.x - 72.0, y = 12.0, width = 68.0, height = 32.0
    )

    if hint_x > 270 and hint_x + hint_w < int<-prev_rect.x - 12:
        rl.draw_text(hint, hint_x, 18, 20, hint_color)

    if (
        command_button(prev_rect, "PREV", pointer, clicked, false)
        and viewer.can_navigate()
    ):
        viewer.select_delta(-1)
    if (
        command_button(next_rect, "NEXT", pointer, clicked, false)
        and viewer.can_navigate()
    ):
        viewer.select_delta(1)
    if (
        command_button(mosaic_rect, f"M #{viewer.mosaic_dim}", pointer, clicked, false)
        and viewer.can_navigate()
    ):
        viewer.cycle_mosaic()
    if command_button(panic_rect, "PANIC", pointer, clicked, true):
        viewer.begin_panic()


## A small dark command button.  Returns true only on a click inside the rect.
function command_button(
    rect: rl.Rectangle,
    label: str,
    pointer: vec2,
    clicked: bool,
    danger: bool,
) -> bool:
    let hover = mosaic.rect_contains(
        mosaic.Rect(x = rect.x, y = rect.y, width = rect.width, height = rect.height),
        pointer.x,
        pointer.y,
    )
    let base = if danger: WARN_BG else: PANEL_HI
    var border = LINE
    if danger:
        border = WARN_LINE
    else if hover:
        border = ACCENT
    rl.draw_rectangle_rounded(rect, 0.2, 6, base)
    rl.draw_rectangle_rounded_lines_ex(rect, 0.2, 6, 1.0, border)
    let text_w = rl.measure_text(label, 20)
    let x = int<-rect.x + (int<-rect.width - text_w) / 2
    let y = int<-rect.y + (int<-rect.height - 20) / 2
    rl.draw_text(label, x, y, 20, if danger: WARN else: TEXT)
    return clicked and hover


function draw_rail(
    viewer: ref[Viewer],
    cache: ref[mosaics.MosaicCache],
    screen: layout.Layout,
    pointer: vec2,
    clicked: bool,
) -> void:
    gui.panel(screen.rail, "")
    let first = screen.first_visible(viewer.count(), viewer.selected, viewer.scroll)
    viewer.scroll = first
    let visible = viewer.count() - first
    var rows = screen.rows
    if visible < rows:
        rows = visible
    if rows < 0:
        rows = 0
    for row in 0..rows:
        let index = first + row
        let rect = screen.thumb_rect(row)
        rl.draw_rectangle_rec(rect, BG)
        match cache.texture_for(index):
            Option.some as texture:
                let src_w = cache.source_width(index)
                let src_h = cache.source_height(index)
                draw_fit(texture.value, src_w, src_h, rect, 4.0, rl.WHITE)
            Option.none:
                if cache.failed(index): draw_failed(
                    rect, 4.0
                ) else: draw_placeholder(rect, 4.0)
        let selected = index == viewer.selected
        let border = if selected: ACCENT else: LINE
        let thick = if selected: 2.0 else: 1.0
        rl.draw_rectangle_lines_ex(rect, thick, border)
        var label: str_buffer[24]
        label.assign_format(f"#{index + 1}")
        rl.draw_text(
            label.as_str(),
            int<-rect.x + 8,
            int<-rect.y + int<-rect.height - 22,
            10,
            if selected: ACCENT else: MUTED,
        )
        if clicked and viewer.can_navigate() and mosaic.rect_contains(
            mosaic.Rect(
                x = rect.x, y = rect.y, width = rect.width, height = rect.height
            ),
            pointer.x,
            pointer.y,
        ):
            viewer.select(index)

    if viewer.count() > screen.rows:
        draw_scrollbar(screen, first, viewer.count(), screen.rows)


function draw_scrollbar(
    screen: layout.Layout,
    first: int,
    count: int,
    rows: int,
) -> void:
    let track = rl.Rectangle(
        x = screen.rail.x + screen.rail.width - 6.0,
        y = screen.rail.y + 8.0,
        width = 3.0,
        height = screen.rail.height - 16.0,
    )
    rl.draw_rectangle_rec(track, PANEL_HI)
    var fraction = float<-rows / float<-count
    if fraction > 1.0:
        fraction = 1.0
    var thumb_h = track.height * fraction
    if thumb_h < 24.0:
        thumb_h = 24.0
    let max_first = count - rows
    var progress = 0.0
    if max_first > 0:
        progress = float<-first / float<-max_first
    let thumb = track.with(
        y = track.y + (track.height - thumb_h) * progress,
        height = thumb_h,
    )
    rl.draw_rectangle_rec(thumb, ACCENT)


function draw_pane(
    viewer: ref[Viewer],
    cache: ref[mosaics.MosaicCache],
    image: ref[reveal_image.RevealImage],
    screen: layout.Layout,
) -> void:
    gui.panel(screen.pane, "")
    let inner = rl.Rectangle(
        x = screen.pane.x + 8.0,
        y = screen.pane.y + 8.0,
        width = screen.pane.width - 16.0,
        height = screen.pane.height - 16.0,
    )
    rl.draw_rectangle_rec(inner, BG)
    let revealed = viewer.reveal.revealed and image.loaded
    if revealed:
        draw_fit(image.texture, image.src_w, image.src_h, inner, 0.0, rl.WHITE)
    else:
        match cache.texture_for(viewer.selected):
            Option.some as texture:
                let src_w = cache.source_width(viewer.selected)
                let src_h = cache.source_height(viewer.selected)
                draw_fit(texture.value, src_w, src_h, inner, 0.0, rl.WHITE)
            Option.none:
                if cache.failed(viewer.selected): draw_failed(
                    inner, 0.0
                ) else: draw_placeholder(inner, 0.0)

    let border = if revealed: ACCENT else: LINE
    rl.draw_rectangle_lines_ex(screen.pane, 1.0, border)
    draw_badge(
        rl.Rectangle(
            x = screen.pane.x + 18.0,
            y = screen.pane.y + 18.0,
            width = 108.0,
            height = 30.0,
        ),
        if revealed: "REVEALED" else: "VEILED",
        if revealed: ACCENT else: MUTED,
    )
    if image.failures > 0 and viewer.reveal.locked:
        draw_badge(
            rl.Rectangle(
                x = screen.pane.x + 18.0,
                y = screen.pane.y + 56.0,
                width = 240.0,
                height = 30.0,
            ),
            "DECODE FAILED - RELEASE AND RETRY",
            WARN,
        )


function draw_badge(rect: rl.Rectangle, text: str, color: rl.Color) -> void:
    rl.draw_rectangle_rounded(rect, 0.35, 6, PANEL_HI)
    rl.draw_rectangle_rounded_lines_ex(rect, 0.35, 6, 1.0, color)
    let width = rl.measure_text(text, 10)
    rl.draw_text(
        text, int<-rect.x + (int<-rect.width - width) / 2, int<-rect.y + 10, 10, color
    )


function draw_bottom(viewer: ref[Viewer], screen: layout.Layout) -> void:
    rl.draw_rectangle(
        0,
        int<-screen.bottom.y,
        int<-screen.bottom.width,
        int<-screen.bottom.height,
        PANEL,
    )
    rl.draw_line(
        0, int<-screen.bottom.y, int<-screen.bottom.width, int<-screen.bottom.y, LINE
    )
    var status: str_buffer[256]
    let revealed = viewer.reveal.revealed
    status.assign_format(f"#{viewer.selected + 1}/#{viewer.count()}")
    if revealed:
        status.append_format(f"  |  #{viewer.current_extension()}  |  FULL RESOLUTION")
        if viewer.reveal.limit_ticks > 0:
            status.append_format("  |  lease ")
            status.append_format(f"#{viewer.reveal.remaining_ticks() / 60.0:.1f}s")
    else:
        status.append_format("  |  VEILED  |  mosaic ")
        status.append_format(f"#{viewer.mosaic_dim}")
        status.append_format("  |  hold SPACE")
    let status_rect = rl.Rectangle(
        x = 16.0,
        y = screen.bottom.y + 16.0,
        width = screen.bottom.width * 0.58,
        height = 32.0,
    )
    gui.status_bar(status_rect, status.as_str())

    if revealed:
        if viewer.reveal.limit_ticks > 0:
            var lease = viewer.reveal.remaining_fraction()
            let lease_rect = rl.Rectangle(
                x = status_rect.x + status_rect.width + 16.0,
                y = status_rect.y,
                width = screen.bottom.width * 0.18,
                height = 32.0,
            )
            gui.progress_bar(lease_rect, "", "", lease, 0.0, 1.0)
        else:
            rl.draw_text(
                "NO LEASE LIMIT",
                int<-status_rect.x + int<-status_rect.width + 24,
                int<-status_rect.y + 6,
                20,
                ACCENT,
            )
    let panic_x = int<-screen.bottom.width - 148
    rl.draw_text("ESC / F12", panic_x, int<-screen.bottom.y + 10, 10, MUTED)
    rl.draw_text("PANIC QUIT", panic_x, int<-screen.bottom.y + 26, 20, WARN)

    let help_hint = "F1 HELP"
    let help_w = rl.measure_text(help_hint, 10)
    rl.draw_text(
        help_hint,
        int<-screen.bottom.width - 16 - help_w,
        int<-screen.bottom.y + 10,
        10,
        DIM,
    )


function draw_help(screen: layout.Layout) -> void:
    rl.draw_rectangle(
        0,
        0,
        screen.width,
        screen.height,
        rl.Color(r = 0, g = 0, b = 0, a = 220),
    )
    var panel_w = 720.0
    var panel_h = 470.0
    if panel_w > screen.width - 40.0:
        panel_w = screen.width - 40.0
    if panel_h > screen.height - 40.0:
        panel_h = screen.height - 40.0
    let panel = rl.Rectangle(
        x = (screen.width - panel_w) * 0.5,
        y = (screen.height - panel_h) * 0.5,
        width = panel_w,
        height = panel_h,
    )
    rl.draw_rectangle_rounded(panel, 0.02, 8, PANEL)
    rl.draw_rectangle_rounded_lines_ex(panel, 0.02, 8, 1.0, LINE)
    rl.draw_text("VEIL", int<-panel.x + 32, int<-panel.y + 24, 30, ACCENT)
    rl.draw_text(
        "HOLD-TO-REVEAL | NOTHING PERSISTS",
        int<-panel.x + 32,
        int<-panel.y + 60,
        10,
        MUTED,
    )

    let left = int<-panel.x + 32
    var y = int<-panel.y + 100
    draw_help_line(left, y, "HOLD SPACE", "reveal the focused image; release to veil")
    y += 34
    draw_help_line(left, y, "LEFT / RIGHT", "previous / next image")
    y += 34
    draw_help_line(left, y, "UP / DOWN", "jump 5 images")
    y += 34
    draw_help_line(left, y, "HOME / END", "first / last image")
    y += 34
    draw_help_line(left, y, "M", "cycle mosaic strength 16 / 24 / 32 / 48")
    y += 34
    draw_help_line(left, y, "F1", "hide this help")
    y += 34
    draw_help_line(left, y, "ESC / F12", "PANIC: hide the window and quit now")
    y += 50
    rl.draw_text(
        "No thumbnails, history, config, or recent list is written.", left, y, 20, MUTED
    )
    y += 26
    rl.draw_text(
        "Mosaic is a glance deterrent, not encryption. Use disk encryption",
        left,
        y,
        20,
        MUTED,
    )
    y += 24
    rl.draw_text("and a locked screen for a real adversary.", left, y, 20, MUTED)


function draw_help_line(x: int, y: int, key: str, text: str) -> void:
    rl.draw_text(key, x, y, 20, ACCENT)
    rl.draw_text(text, x + 190, y, 20, TEXT)


function draw_fit(
    texture: rl.Texture2D,
    src_w: int,
    src_h: int,
    dst: rl.Rectangle,
    inset: float,
    tint: rl.Color,
) -> void:
    let fitted = mosaic.fit_rect(
        src_w,
        src_h,
        dst.x + inset,
        dst.y + inset,
        dst.width - inset * 2.0,
        dst.height - inset * 2.0,
    )
    if fitted.width <= 0.0 or fitted.height <= 0.0:
        return
    let source = rl.Rectangle(
        x = 0.0, y = 0.0, width = float<-texture.width, height = float<-texture.height
    )
    let target = rl.Rectangle(
        x = fitted.x, y = fitted.y, width = fitted.width, height = fitted.height
    )
    rl.draw_texture_pro(
        texture, source, target, rl.Vector2(x = 0.0, y = 0.0), 0.0, tint
    )


function draw_failed(rect: rl.Rectangle, inset: float) -> void:
    let inner = rl.Rectangle(
        x = rect.x + inset,
        y = rect.y + inset,
        width = rect.width - inset * 2.0,
        height = rect.height - inset * 2.0,
    )
    if inner.width <= 0.0 or inner.height <= 0.0:
        return
    rl.draw_rectangle_rec(inner, PANEL)
    let label = "NO PREVIEW"
    let width = rl.measure_text(label, 10)
    rl.draw_text(
        label,
        int<-inner.x + (int<-inner.width - width) / 2,
        int<-inner.y + int<-inner.height / 2 - 5,
        10,
        WARN,
    )


function draw_placeholder(rect: rl.Rectangle, inset: float) -> void:
    let inner = rl.Rectangle(
        x = rect.x + inset,
        y = rect.y + inset,
        width = rect.width - inset * 2.0,
        height = rect.height - inset * 2.0,
    )
    if inner.width <= 0.0 or inner.height <= 0.0:
        return
    rl.draw_rectangle_rec(inner, PANEL)
    var y = inner.y
    var row: int = 0
    while y < inner.y + inner.height:
        let color = if row % 2 == 0: rl.Color(
            r = 24, g = 28, b = 35, a = 255
        ) else: rl.Color(r = 20, g = 23, b = 28, a = 255)
        rl.draw_rectangle(int<-inner.x, int<-y, int<-inner.width, 16, color)
        y += 16.0
        row += 1
    let label = "DECODING"
    let width = rl.measure_text(label, 10)
    rl.draw_text(
        label,
        int<-inner.x + (int<-inner.width - width) / 2,
        int<-inner.y + int<-inner.height / 2 - 5,
        10,
        DIM,
    )
