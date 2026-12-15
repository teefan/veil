## The whole PeekTea frame: top command bar, viewer rail/pane or the full-width
## navigator, status bar, help overlay, and scripted screenshots.
##
## Raygui supplies the status bar and the reveal-lease progress bar; the plain
## panel frames are drawn from the shared palette.  The small command buttons
## are custom hit-tested from the latched snapshot so the hidden-window tour
## drives them without touching the OS pointer.

import core.mosaic as mosaic
import core.reveal as core_reveal
import core.scroll as scroll_ops
import media.mosaics as mosaics
import media.reveal_image as reveal_image
import model
import app_shell as sapp
import std.raylib as rl
import std.raygui as gui
import std.rlgl as rlgl
import ui.browse as browse
import ui.decoy as decoy
import ui.font as font
import ui.layout as layout
import ui.list as list_view
import ui.script as script
import ui.shelf as shelf_view
import ui.theme as theme
import version


type Viewer = model.Viewer

## The shortcut column in the help overlay.  Wide enough for
## "SPACE / R-CLICK" at the 20-pixel help size.
const HELP_DESCRIPTION_OFFSET: int = 260

## The focus lens: a sharp photo with a circular magnifier over it.  The lens
## magnifies around the pointer and adds a subtle barrel warp; the photo outside
## the circle stays sharp.
const LENS_RADIUS_FRACTION: float = 0.32
const LENS_MIN_RADIUS: float = 72.0
const LENS_MAX_RADIUS: float = 220.0
const LENS_FEATHER_FRACTION: float = 0.08

## An embossed metallic rim at the lens edge: a dark outer edge, a light band,
## then a top-left highlight and bottom-right shadow.  All of it is cosmetic and
## is clipped to the image.
const LENS_RIM: rl.Color = rl.Color(r = 226, g = 240, b = 234, a = 195)
const LENS_RIM_DARK: rl.Color = rl.Color(r = 6, g = 12, b = 12, a = 145)
const LENS_RIM_LIGHT: rl.Color = rl.Color(r = 250, g = 255, b = 252, a = 150)
const LENS_RIM_SHADOW: rl.Color = rl.Color(r = 0, g = 0, b = 0, a = 105)

## The upscaler used when the lens magnifies past the source density.  The
## shader's branch 1 is Lanczos3 and branch 0 is bicubic; Lanczos3 is the
## default, and switching is a one-line change to this value.
const LENS_UPSCALER: int = 1

## GLSL 330 matches raylib's default vertex shader.  The built-in vertex shader
## supplies fragTexCoord; this fragment shader samples the sharp full texture at
## the unzoomed position outside the lens and through a barrel-warped magnifier
## inside it.  The full texture is bound to texture0 by the draw call.
# lint: ignore(line-too-long)
const LENS_FRAGMENT_SHADER: cstr = c"#version 330\nin vec2 fragTexCoord;\nout vec4 finalColor;\nuniform sampler2D texture0;\nuniform vec2 imageSize;\nuniform vec2 lensOrigin;\nuniform vec2 lensSize;\nuniform vec2 lensCenter;\nuniform float lensRadius;\nuniform float lensFeather;\nuniform float lensZoom;\nuniform int lensFilter;\n\nconst float LENS_BARREL = 0.22;\n\nvec4 cubic(float v) {\n    vec4 n = vec4(1.0, 2.0, 3.0, 4.0) - v;\n    vec4 s = n * n * n;\n    float x = s.x;\n    float y = s.y - 4.0 * s.x;\n    float z = s.z - 4.0 * s.y + 6.0 * s.x;\n    float w = 6.0 - x - y - z;\n    return vec4(x, y, z, w) * (1.0 / 6.0);\n}\n\nvec3 textureBicubic(sampler2D tex, vec2 uv, vec2 texSize) {\n    vec2 texel = 1.0 / texSize;\n    uv = uv * texSize - 0.5;\n    vec2 f = fract(uv);\n    uv -= f;\n    vec4 xc = cubic(f.x);\n    vec4 yc = cubic(f.y);\n    vec4 c = uv.xxyy + vec4(-0.5, 1.5, -0.5, 1.5);\n    vec4 s = vec4(xc.xz + xc.yw, yc.xz + yc.yw);\n    vec4 offset = c + vec4(xc.yw, yc.yw) / s;\n    offset = clamp(offset * texel.xxyy, vec4(0.0), vec4(1.0));\n    vec4 s0 = texture(tex, offset.xz);\n    vec4 s1 = texture(tex, offset.yz);\n    vec4 s2 = texture(tex, offset.xw);\n    vec4 s3 = texture(tex, offset.yw);\n    float sx = s.x / (s.x + s.y);\n    float sy = s.z / (s.z + s.w);\n    return mix(mix(s3, s2, sx), mix(s1, s0, sx), sy).rgb;\n}\n\nfloat sinc(float x) {\n    if (abs(x) < 0.0001) {\n        return 1.0;\n    }\n    float pix = 3.14159265 * x;\n    return sin(pix) / pix;\n}\n\nfloat lanczos3(float x) {\n    float ax = abs(x);\n    if (ax >= 3.0) {\n        return 0.0;\n    }\n    return sinc(x) * sinc(x / 3.0);\n}\n\nvec3 textureLanczos3(sampler2D tex, vec2 uv, vec2 texSize) {\n    vec2 texel = 1.0 / texSize;\n    vec2 coord = uv * texSize;\n    vec2 base = floor(coord);\n    vec2 f = coord - base;\n    vec3 sum = vec3(0.0);\n    float total = 0.0;\n    for (int j = -3; j <= 3; ++j) {\n        float wy = lanczos3(float(j) + 0.5 - f.y);\n        for (int i = -3; i <= 3; ++i) {\n            float wx = lanczos3(float(i) + 0.5 - f.x);\n            float w = wx * wy;\n            vec2 suv = clamp((base + vec2(float(i), float(j)) + 0.5) * texel, vec2(0.0), vec2(1.0));\n            sum += texture(tex, suv).rgb * w;\n            total += w;\n        }\n    }\n    return clamp(sum / total, vec3(0.0), vec3(1.0));\n}\n\nvoid main() {\n    vec2 uv = fragTexCoord;\n    vec2 screen = lensOrigin + uv * lensSize;\n    vec2 center = (lensCenter - lensOrigin) / lensSize;\n    float radial = clamp(distance(screen, lensCenter) / lensRadius, 0.0, 1.0);\n    float bulge = 1.0 + LENS_BARREL * radial * radial;\n    vec2 lens = clamp(center + (uv - center) * bulge / lensZoom, vec2(0.0), vec2(1.0));\n    float sourcePerPixel = (imageSize.x / lensSize.x) / lensZoom;\n    vec3 magnified;\n    if (sourcePerPixel < 1.0) {\n        if (lensFilter == 1) {\n            magnified = textureLanczos3(texture0, lens, imageSize);\n        } else {\n            magnified = textureBicubic(texture0, lens, imageSize);\n        }\n    } else {\n        magnified = texture(texture0, lens).rgb;\n    }\n    vec3 plain = texture(texture0, uv).rgb;\n    float mask = smoothstep(lensRadius - lensFeather, lensRadius, distance(screen, lensCenter));\n    finalColor = vec4(mix(magnified, plain, mask), 1.0);\n}\n"

## The reveal dissolve: the full texture is sampled on a cell grid that refines
## from the mosaic's cell count to one cell per screen pixel.  Four taps per
## cell keep the early blocks stable instead of point-sampling noise.  The exact
## CPU mosaic is drawn over this by `draw_dissolve_tiles` and leaves tile by
## tile, so the sharp photo is already underneath as the mosaic breaks up.
# lint: ignore(line-too-long)
const DISSOLVE_FRAGMENT_SHADER: cstr = c"#version 330\nin vec2 fragTexCoord;\nout vec4 finalColor;\nuniform sampler2D texture0;\nuniform vec2 mosaicCells;\nuniform vec2 sharpCells;\nuniform float progress;\n\nvec3 cellAverage(vec2 uv, vec2 cells) {\n    vec2 cell = (floor(uv * cells) + 0.5) / cells;\n    vec2 span = 0.25 / cells;\n    vec2 lo = clamp(cell - span, vec2(0.0), vec2(1.0));\n    vec2 hi = clamp(cell + span, vec2(0.0), vec2(1.0));\n    vec3 a = texture(texture0, vec2(lo.x, lo.y)).rgb;\n    vec3 b = texture(texture0, vec2(hi.x, lo.y)).rgb;\n    vec3 c = texture(texture0, vec2(lo.x, hi.y)).rgb;\n    vec3 d = texture(texture0, vec2(hi.x, hi.y)).rgb;\n    return (a + b + c + d) * 0.25;\n}\n\nvoid main() {\n    float t = clamp(progress, 0.0, 1.0);\n    vec2 startBlocks = sharpCells / mosaicCells;\n    vec2 blocks = mix(startBlocks, vec2(1.0), t);\n    vec2 cells = sharpCells / max(blocks, vec2(1.0));\n    finalColor = vec4(cellAverage(fragTexCoord, cells), 1.0);\n}\n"

## Tile dissolve timing: every mosaic texel leaves in a stable pseudo-random
## order, fading over `DISSOLVE_TILE_FADE`.  All tiles are gone by
## `DISSOLVE_TILE_END`, leaving the refining cell grid for the final third.
const DISSOLVE_TILE_END: float = 0.60
const DISSOLVE_TILE_FADE: float = 0.22


struct LensShader:
    shader: rl.Shader
    ready: bool
    valid: bool
    origin_location: int
    size_location: int
    center_location: int
    radius_location: int
    feather_location: int
    zoom_location: int
    image_size_location: int
    filter_location: int

var lens: LensShader


## The reveal-dissolve shader.  A compile failure is cosmetic: the pane falls
## back to the sharp image, and the mosaic tiles still fade tile by tile.
struct DissolveShader:
    shader: rl.Shader
    ready: bool
    valid: bool
    mosaic_cells_location: int
    sharp_cells_location: int
    progress_location: int

var dissolve: DissolveShader


## Install the dark Raygui theme once, before the window loop.
function configure_styles() -> void:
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


## Compile the lens shader on the first reveal.  A failure is cosmetic: the
## caller falls back to the sharp full-image draw, never to a veiled state.
function ensure_lens_shader() -> bool:
    if lens.ready:
        return lens.valid
    lens.ready = true
    lens.shader = rl.load_shader_from_memory(null, LENS_FRAGMENT_SHADER)
    lens.valid = rl.is_shader_valid(lens.shader)
    if not lens.valid:
        return false
    lens.origin_location = rl.get_shader_location(lens.shader, "lensOrigin")
    lens.size_location = rl.get_shader_location(lens.shader, "lensSize")
    lens.center_location = rl.get_shader_location(lens.shader, "lensCenter")
    lens.radius_location = rl.get_shader_location(lens.shader, "lensRadius")
    lens.feather_location = rl.get_shader_location(lens.shader, "lensFeather")
    lens.zoom_location = rl.get_shader_location(lens.shader, "lensZoom")
    lens.image_size_location = rl.get_shader_location(lens.shader, "imageSize")
    lens.filter_location = rl.get_shader_location(lens.shader, "lensFilter")
    return true


## Compile the reveal-dissolve shader on the first reveal.  A failure is
## cosmetic: the caller draws the sharp image and the tiles still fade.
function ensure_dissolve_shader() -> bool:
    if dissolve.ready:
        return dissolve.valid
    dissolve.ready = true
    dissolve.shader = rl.load_shader_from_memory(null, DISSOLVE_FRAGMENT_SHADER)
    dissolve.valid = rl.is_shader_valid(dissolve.shader)
    if not dissolve.valid:
        return false
    dissolve.mosaic_cells_location = rl.get_shader_location(
        dissolve.shader, "mosaicCells"
    )
    dissolve.sharp_cells_location = rl.get_shader_location(
        dissolve.shader, "sharpCells"
    )
    dissolve.progress_location = rl.get_shader_location(dissolve.shader, "progress")
    return true


## Unload both reveal shaders at shutdown.  Called from `app.finish` so no GPU
## program outlives the window.
public function release() -> void:
    if lens.ready and lens.valid:
        rl.unload_shader(lens.shader)
    lens = LensShader()
    if dissolve.ready and dissolve.valid:
        rl.unload_shader(dissolve.shader)
    dissolve = DissolveShader()
    font.release()


## True when the lens shader compiled successfully.  The smoke line reports it
## so a shader regression fails the zoom tour instead of falling back silently.
public function lens_valid() -> bool:
    return lens.ready and lens.valid


## True when the reveal-dissolve shader compiled successfully.  The smoke line
## reports it so the dissolve case pins the real effect, not a silent fallback.
public function dissolve_valid() -> bool:
    return dissolve.ready and dissolve.valid


## Draw the revealed image through the focus lens.  The circle follows the
## pointer, clamped to the fitted image; inside it the sharp texture is
## magnified with a subtle barrel warp, while outside it the photo stays sharp.
## Returns false when the shader is unavailable, so the caller can fall back.
function draw_lens(
    full_image: ref[reveal_image.RevealImage],
    fitted: rl.Rectangle,
    pointer: vec2,
    zoom: float,
) -> bool:
    if not ensure_lens_shader():
        return false

    var center_x = pointer.x
    var center_y = pointer.y
    if center_x < fitted.x:
        center_x = fitted.x
    if center_x > fitted.x + fitted.width:
        center_x = fitted.x + fitted.width
    if center_y < fitted.y:
        center_y = fitted.y
    if center_y > fitted.y + fitted.height:
        center_y = fitted.y + fitted.height

    var radius = fitted.width
    if fitted.height < radius:
        radius = fitted.height
    radius = radius * LENS_RADIUS_FRACTION
    if radius < LENS_MIN_RADIUS:
        radius = LENS_MIN_RADIUS
    if radius > LENS_MAX_RADIUS:
        radius = LENS_MAX_RADIUS
    let feather = radius * LENS_FEATHER_FRACTION
    let zoom_value = zoom

    let origin = rl.Vector2(x = fitted.x, y = fitted.y)
    let size = rl.Vector2(x = fitted.width, y = fitted.height)
    let center = rl.Vector2(x = center_x, y = center_y)
    rl.begin_shader_mode(lens.shader)
    rl.set_shader_value(
        lens.shader,
        lens.origin_location,
        origin,
        int<-rl.ShaderUniformDataType.SHADER_UNIFORM_VEC2,
    )
    rl.set_shader_value(
        lens.shader,
        lens.size_location,
        size,
        int<-rl.ShaderUniformDataType.SHADER_UNIFORM_VEC2,
    )
    rl.set_shader_value(
        lens.shader,
        lens.center_location,
        center,
        int<-rl.ShaderUniformDataType.SHADER_UNIFORM_VEC2,
    )
    rl.set_shader_value(
        lens.shader,
        lens.radius_location,
        radius,
        int<-rl.ShaderUniformDataType.SHADER_UNIFORM_FLOAT,
    )
    rl.set_shader_value(
        lens.shader,
        lens.feather_location,
        feather,
        int<-rl.ShaderUniformDataType.SHADER_UNIFORM_FLOAT,
    )
    rl.set_shader_value(
        lens.shader,
        lens.zoom_location,
        zoom_value,
        int<-rl.ShaderUniformDataType.SHADER_UNIFORM_FLOAT,
    )
    let image_size = rl.Vector2(
        x = float<-full_image.texture.width, y = float<-full_image.texture.height
    )
    rl.set_shader_value(
        lens.shader,
        lens.image_size_location,
        image_size,
        int<-rl.ShaderUniformDataType.SHADER_UNIFORM_VEC2,
    )
    let filter_value = LENS_UPSCALER
    rl.set_shader_value(
        lens.shader,
        lens.filter_location,
        filter_value,
        int<-rl.ShaderUniformDataType.SHADER_UNIFORM_INT,
    )
    let source = rl.Rectangle(
        x = 0.0,
        y = 0.0,
        width = float<-full_image.texture.width,
        height = float<-full_image.texture.height,
    )
    rl.draw_texture_pro(
        full_image.texture,
        source,
        fitted,
        rl.Vector2(x = 0.0, y = 0.0),
        0.0,
        rl.WHITE,
    )
    rl.end_shader_mode()
    let ring_radius = radius - feather * 0.5
    rl.begin_scissor_mode(
        int<-fitted.x, int<-fitted.y, int<-fitted.width, int<-fitted.height
    )
    # Embossed rim: dark outer edge, metallic band, then the offset highlight
    # and shadow that make it read as a bevel rather than a flat outline.  A
    # filled ring takes an explicit segment count; 128 keeps a 220-pixel rim
    # smooth.
    rl.draw_ring(
        center, ring_radius - 3.0, ring_radius + 3.0, 0.0, 360.0, 128, LENS_RIM_DARK
    )
    rl.draw_ring(
        center,
        ring_radius - 2.0,
        ring_radius + 2.0,
        0.0,
        360.0,
        128,
        LENS_RIM,
    )
    let upper = rl.Vector2(x = center.x - 1.0, y = center.y - 1.0)
    rl.draw_ring(
        upper,
        ring_radius - 1.5,
        ring_radius + 0.5,
        0.0,
        360.0,
        128,
        LENS_RIM_LIGHT,
    )
    let lower = rl.Vector2(x = center.x + 1.0, y = center.y + 1.0)
    rl.draw_ring(
        lower,
        ring_radius - 0.5,
        ring_radius + 2.5,
        0.0,
        360.0,
        128,
        LENS_RIM_SHADOW,
    )
    rl.end_scissor_mode()
    return true


## Draw the whole revealed image scaled around the pane centre and clipped to
## the pane.  Unlike the focus lens, this scales every pixel uniformly instead
## of magnifying a circle; the pointer position derives the pan so moving the
## cursor pans toward the part of the photo it points at.
function draw_image_zoom(
    full_image: ref[reveal_image.RevealImage],
    fitted: rl.Rectangle,
    inner_rect: rl.Rectangle,
    zoom: float,
    pointer: vec2,
) -> void:
    let zoomed_width = fitted.width * zoom
    let zoomed_height = fitted.height * zoom
    let pan = mosaic.cursor_pan(
        pointer.x,
        pointer.y,
        mosaic.Rect(
            x = inner_rect.x,
            y = inner_rect.y,
            width = inner_rect.width,
            height = inner_rect.height,
        ),
        zoomed_width,
        zoomed_height,
    )
    let (pan_x, pan_y) = pan
    let dest = rl.Rectangle(
        x = fitted.x - (zoomed_width - fitted.width) * 0.5 + pan_x,
        y = fitted.y - (zoomed_height - fitted.height) * 0.5 + pan_y,
        width = zoomed_width,
        height = zoomed_height,
    )
    let source = rl.Rectangle(
        x = 0.0,
        y = 0.0,
        width = float<-full_image.texture.width,
        height = float<-full_image.texture.height,
    )
    rl.begin_scissor_mode(
        int<-inner_rect.x,
        int<-inner_rect.y,
        int<-inner_rect.width,
        int<-inner_rect.height,
    )
    rl.draw_texture_pro(
        full_image.texture,
        source,
        dest,
        rl.Vector2(x = 0.0, y = 0.0),
        0.0,
        rl.WHITE,
    )
    rl.end_scissor_mode()


## A stable per-tile order for the dissolve.  No frame randomness, so a scripted
## screenshot is reproducible and a tile cannot flicker between frames.
function tile_threshold(column: int, row: int) -> float:
    let mixed = (
        column * 73
        + row * 151
        + column * row * 29
        + column * column * 7
        + row * row * 13
    ) % 251
    return mixed / 251.0


## Draw the full image through the refining cell grid.  Returns false when the
## shader is unavailable, so the caller can fall back to the sharp image.
function draw_dissolve_photo(
    full_image: ref[reveal_image.RevealImage],
    mosaic_cells_x: int,
    mosaic_cells_y: int,
    fitted: rl.Rectangle,
    progress: float,
) -> bool:
    if not ensure_dissolve_shader():
        return false
    let source = rl.Rectangle(
        x = 0.0,
        y = 0.0,
        width = float<-full_image.texture.width,
        height = float<-full_image.texture.height,
    )
    let mosaic_cells = rl.Vector2(
        x = float<-mosaic_cells_x, y = float<-mosaic_cells_y
    )
    let sharp_cells = rl.Vector2(x = fitted.width, y = fitted.height)
    rl.begin_shader_mode(dissolve.shader)
    rl.set_shader_value(
        dissolve.shader,
        dissolve.mosaic_cells_location,
        mosaic_cells,
        int<-rl.ShaderUniformDataType.SHADER_UNIFORM_VEC2,
    )
    rl.set_shader_value(
        dissolve.shader,
        dissolve.sharp_cells_location,
        sharp_cells,
        int<-rl.ShaderUniformDataType.SHADER_UNIFORM_VEC2,
    )
    rl.set_shader_value(
        dissolve.shader,
        dissolve.progress_location,
        progress,
        int<-rl.ShaderUniformDataType.SHADER_UNIFORM_FLOAT,
    )
    rl.draw_texture_pro(
        full_image.texture,
        source,
        fitted,
        rl.Vector2(x = 0.0, y = 0.0),
        0.0,
        rl.WHITE,
    )
    rl.end_shader_mode()
    return true


## Draw the veiled mosaic one texel at a time.  Each tile leaves in a stable
## pseudo-random order, fading in place, so the resolving image appears
## underneath as the mosaic breaks up instead of through one global cross-fade.
function draw_dissolve_tiles(
    texture: rl.Texture2D,
    fitted: rl.Rectangle,
    progress: float,
) -> void:
    let columns = texture.width
    let rows = texture.height
    if columns <= 0 or rows <= 0 or fitted.width <= 0.0 or fitted.height <= 0.0:
        return
    let cell_width = fitted.width / columns
    let cell_height = fitted.height / rows
    let latest_start = DISSOLVE_TILE_END - DISSOLVE_TILE_FADE
    for row in 0..rows:
        for column in 0..columns:
            let start = tile_threshold(column, row) * latest_start
            var local = (progress - start) / DISSOLVE_TILE_FADE
            if local >= 1.0:
                continue
            if local < 0.0:
                local = 0.0
            let alpha = ubyte<-(255.0 * (1.0 - local))
            if alpha == 0:
                continue
            # Sample the texel centre (zero-size source) so the quad's UVs
            # cannot bleed the neighbouring mosaic texel onto the tile edge.
            let source = rl.Rectangle(
                x = column + 0.5,
                y = row + 0.5,
                width = 0.0,
                height = 0.0,
            )
            let dest = rl.Rectangle(
                x = fitted.x + column * cell_width,
                y = fitted.y + row * cell_height,
                width = cell_width,
                height = cell_height,
            )
            rl.draw_texture_pro(
                texture,
                source,
                dest,
                rl.Vector2(x = 0.0, y = 0.0),
                0.0,
                rl.Color(r = 255, g = 255, b = 255, a = alpha),
            )


## Compose the 1.5-second reveal: the full texture refines behind the exact
## veiled mosaic, whose tiles then leave one by one.  A missing mosaic still
## resolves from blocky to sharp; a shader failure still dissolves to sharp.
function draw_dissolve(
    full_image: ref[reveal_image.RevealImage],
    mosaic_texture: Option[rl.Texture2D],
    mosaic_dim: int,
    fitted: rl.Rectangle,
    progress: float,
) -> void:
    var mosaic_cells_x: int = 1
    var mosaic_cells_y: int = 1
    match mosaic_texture:
        Option.some as texture:
            mosaic_cells_x = texture.value.width
            mosaic_cells_y = texture.value.height
        Option.none:
            let (width, height) = mosaic.mosaic_size(
                full_image.source_width, full_image.source_height, mosaic_dim
            )
            mosaic_cells_x = width
            mosaic_cells_y = height
    if mosaic_cells_x < 1:
        mosaic_cells_x = 1
    if mosaic_cells_y < 1:
        mosaic_cells_y = 1
    if not draw_dissolve_photo(
        full_image, mosaic_cells_x, mosaic_cells_y, fitted, progress
    ):
        draw_fit(
            full_image.texture,
            full_image.source_width,
            full_image.source_height,
            fitted,
            0.0,
            rl.WHITE,
        )
    match mosaic_texture:
        Option.some as texture:
            draw_dissolve_tiles(texture.value, fitted, progress)
        Option.none:
            pass


public function draw_frame(
    viewer: ref[Viewer],
    cache: ref[mosaics.MosaicCache],
    full_image: ref[reveal_image.RevealImage],
    frame: sapp.Frame,
) -> void:
    if not styles_ready:
        configure_styles()
        styles_ready = true
    font.ensure()
    rl.begin_drawing()
    if viewer.panic:
        rl.clear_background(rl.BLACK)
        rl.end_drawing()
        return
    if viewer.decoy:
        decoy.draw(frame)
        take_requested_screenshot(frame)
        rl.end_drawing()
        return
    let screen = layout.Layout.compute(frame.width, frame.height)
    rl.clear_background(theme.BACKGROUND)
    let pointer = unsafe: read(frame.input).pointer_position()
    let clicked = unsafe: read(frame.input).mouse_just_pressed(0)
    let reveal_held = unsafe: read(frame.input).key_down(
        int<-rl.KeyboardKey.KEY_SPACE
    ) or unsafe: read(frame.input).mouse_button_down(
        int<-rl.MouseButton.MOUSE_BUTTON_RIGHT
    )

    let ui_click = clicked and not viewer.help_open
    if viewer.is_shelf():
        draw_top(ref_of(viewer), screen, pointer, ui_click, reveal_held, false, true)
        if viewer.panic:
            rl.clear_background(rl.BLACK)
            rl.end_drawing()
            return
        shelf_view.draw(ref_of(viewer), screen)
        draw_bottom(ref_of(viewer), screen, false, true)
        if viewer.help_open and clicked:
            viewer.toggle_help()
        if viewer.help_open and not clicked:
            draw_help(ref_of(viewer), screen)
        take_requested_screenshot(frame)
        rl.end_drawing()
        return
    if viewer.is_browsing():
        draw_top(ref_of(viewer), screen, pointer, ui_click, reveal_held, true, false)
        if viewer.panic:
            rl.clear_background(rl.BLACK)
            rl.end_drawing()
            return
        browse.draw(ref_of(viewer), screen)
        draw_bottom(ref_of(viewer), screen, true, false)
        if viewer.help_open and clicked:
            viewer.toggle_help()
        if viewer.help_open and not clicked:
            draw_help(ref_of(viewer), screen)
        take_requested_screenshot(frame)
        rl.end_drawing()
        return
    draw_top(ref_of(viewer), screen, pointer, ui_click, reveal_held, false, false)
    if viewer.panic:
        # The PANIC button only raises the flag.  Blank this frame before the
        # full texture is unloaded in the next step, so no revealed pixels are
        # presented after the click.
        rl.clear_background(rl.BLACK)
        rl.end_drawing()
        return
    draw_rail(ref_of(viewer), ref_of(cache), screen, pointer, ui_click)
    draw_pane(ref_of(viewer), ref_of(cache), ref_of(full_image), screen, pointer)
    draw_bottom(ref_of(viewer), screen, false, false)
    if viewer.help_open and clicked:
        viewer.toggle_help()
    if viewer.help_open and not clicked:
        draw_help(ref_of(viewer), screen)
    take_requested_screenshot(frame)
    rl.end_drawing()


function take_requested_screenshot(frame: sapp.Frame) -> void:
    match script.shot_at(frame.index):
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
    reveal_held: bool,
    browse_mode: bool,
    shelf_mode: bool,
) -> void:
    rl.draw_rectangle(
        0, 0, int<-screen.top_bar.width, int<-screen.top_bar.height, theme.PANEL
    )
    rl.draw_line(
        0,
        layout.TOP_BAR_HEIGHT - 1,
        int<-screen.top_bar.width,
        layout.TOP_BAR_HEIGHT - 1,
        theme.LINE,
    )
    rl.draw_text("PEEK TEA", 20, 13, 30, theme.ACCENT)
    let word_width = rl.measure_text("PEEK TEA", 30)
    var version_text: str_buffer[16]
    version_text.assign_format(f"v#{version.VALUE}")
    let version_x = 20 + word_width + 8
    let version_width = rl.measure_text(version_text.as_str(), 10)
    rl.draw_text(version_text.as_str(), version_x, 26, 10, theme.MUTED)
    # On a narrow top bar the decorative subtitle yields its space to the mode
    # button, keeping EXPLORE/VIEWER clear of PREV.  The version stays visible.
    let compact_top = screen.width < 900
    var mode_x = version_x + version_width + 14
    if not compact_top:
        let subtitle_x = version_x + version_width + 12
        rl.draw_text(
            "PRIVACY IMAGE VIEWER",
            subtitle_x,
            26,
            10,
            theme.MUTED,
        )
        mode_x = subtitle_x + rl.measure_text("PRIVACY IMAGE VIEWER", 10) + 14
    let mode_rect = rl.Rectangle(
        x = float<-mode_x,
        y = 12.0,
        width = 96.0,
        height = 32.0,
    )
    let show_mode = not shelf_mode and (not browse_mode or viewer.image_count() > 0)
    let mode_label = if browse_mode: "VIEWER" else: "EXPLORE"

    # In the shelf the mode button is hidden and the source button says FOLDER.
    # In a folder the source button says SHELF; at compact widths it is omitted
    # and B/F1 remain the way in, so PREV/NEXT never collide with it.
    let show_source = viewer.shelf_enabled and (shelf_mode or not compact_top)
    # Keep the source button in the same slot whether the mode button is hidden
    # (an image-free navigator) or visible; only the shelf moves it left because
    # the mode button has no meaning there.
    var source_x = mode_x + 96 + 6
    if shelf_mode:
        source_x = mode_x
    let source_rect = rl.Rectangle(
        x = float<-source_x,
        y = 12.0,
        width = 88.0,
        height = 32.0,
    )
    let source_label = if shelf_mode: "FOLDER" else: "SHELF"
    let show_save = viewer.shelf_enabled and not shelf_mode and not compact_top
    let save_rect = rl.Rectangle(
        x = source_rect.x + 88.0 + 6.0,
        y = 12.0,
        width = 68.0,
        height = 32.0,
    )
    let show_remove = (
        shelf_mode
        and viewer.shelf.writable
        and viewer.shelf_count() > 0
    )
    let remove_rect = rl.Rectangle(
        x = source_rect.x + 88.0 + 6.0,
        y = 12.0,
        width = 88.0,
        height = 32.0,
    )
    let show_undo = shelf_mode and viewer.shelf.writable and viewer.shelf.undo_available
    var undo_x = remove_rect.x
    if show_remove:
        undo_x = remove_rect.x + 88.0 + 6.0
    let undo_rect = rl.Rectangle(
        x = undo_x,
        y = 12.0,
        width = 72.0,
        height = 32.0,
    )

    var hint = "SPACE/R-CLICK 2x + HOLD"
    var hint_color = theme.MUTED
    if shelf_mode:
        hint = "UP/DOWN SELECT | ENTER OPEN | B FOLDER"
    else if browse_mode:
        hint = "UP/DOWN SELECT | ENTER OPEN"
        if viewer.image_count() > 0:
            hint = "UP/DOWN | ENTER OPEN | TAB VIEWER"
    else if viewer.reveal.revealed:
        if viewer.reveal.reveal_progress() < 1.0:
            hint = "REVEALING | RELEASE TO VEIL"
        else:
            hint = "REVEALED | SCROLL TO ZOOM | RELEASE TO VEIL"
        hint_color = theme.ACCENT
    else if viewer.reveal.locked and reveal_held:
        hint = match viewer.reveal.lock_reason:
            core_reveal.RevealLock.lease: "LEASE EXPIRED | RELEASE TO RESET"
            core_reveal.RevealLock.focus: "FOCUS LOST | RELEASE TO RESET"
            core_reveal.RevealLock.decode: "DECODE FAILED | RELEASE TO RETRY"
            core_reveal.RevealLock.decoy: "DECOY CLOSED | RELEASE TO RESET"
            core_reveal.RevealLock.browse: "BROWSER CLOSED | RELEASE TO RESET"
            core_reveal.RevealLock.shelf: "SHELF CLOSED | RELEASE TO RESET"
            core_reveal.RevealLock.none: "RELEASE TO RESET"
        hint_color = theme.WARNING

    # A shelf action result gets the hint slot for 1.5 seconds.  While a photo
    # is revealed the reveal state is more important, so the notice waits.
    if viewer.shelf_notice_ticks > 0 and not viewer.reveal.revealed:
        hint = shelf_notice_text(viewer.shelf_notice)
        hint_color = shelf_notice_color(viewer.shelf_notice)

    let hint_width = rl.measure_text(hint, 20)
    let right_edge = int<-screen.top_bar.width - 20
    let panic_rect = rl.Rectangle(
        x = right_edge - 76.0, y = 12.0, width = 76.0, height = 32.0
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

    var hint_right = int<-panic_rect.x - 12
    if not browse_mode and not shelf_mode:
        hint_right = int<-prev_rect.x - 12
    var hint_left = 270
    if show_mode:
        hint_left = int<-mode_rect.x + 96 + 6
    if show_source:
        hint_left = int<-source_rect.x + 88 + 6
    if show_save:
        hint_left = int<-save_rect.x + 68 + 6
    if show_remove:
        hint_left = int<-remove_rect.x + 88 + 6
    if show_undo:
        hint_left = int<-undo_rect.x + 72 + 6
    # Center the hint in the free span instead of the whole bar, so the source
    # button does not push it under the PREV/PANIC cluster.
    let available_width = hint_right - hint_left
    if hint_width <= available_width:
        let hint_x = hint_left + (available_width - hint_width) / 2
        rl.draw_text(hint, hint_x, 18, 20, hint_color)

    if show_mode and command_button(mode_rect, mode_label, pointer, clicked, false):
        if browse_mode:
            let _ = viewer.enter_viewer()
        else if viewer.can_change_folder():
            viewer.enter_browse()
            viewer.browse_ensure_visible(screen.browse_rows)

    if show_source and command_button(
        source_rect, source_label, pointer, clicked, false
    ):
        viewer.request_shelf_toggle()

    if show_save and command_button(save_rect, "SAVE", pointer, clicked, false):
        viewer.request_shelf_save()

    if show_remove and command_button(
        remove_rect, "UNSAVE", pointer, clicked, false
    ):
        viewer.request_shelf_remove()

    if show_undo and command_button(undo_rect, "UNDO", pointer, clicked, false):
        viewer.request_shelf_undo()

    if not browse_mode and not shelf_mode:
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
            command_button(
                mosaic_rect, f"M #{viewer.mosaic_dim}", pointer, clicked, false
            )
            and viewer.can_navigate()
        ):
            viewer.cycle_mosaic()
    if command_button(panic_rect, "PANIC", pointer, clicked, true):
        viewer.begin_panic()


function shelf_notice_text(notice: model.ShelfNotice) -> str:
    return match notice:
        model.ShelfNotice.saved: "SAVED TO SHELF"
        model.ShelfNotice.already_saved: "ALREADY IN SHELF"
        model.ShelfNotice.removed: "UNSAVED - U TO UNDO"
        model.ShelfNotice.restored: "RESTORED"
        model.ShelfNotice.write_failed: "SHELF WRITE FAILED"
        model.ShelfNotice.disabled: "SHELF DISABLED"
        model.ShelfNotice.read_only: "SHELF READ-ONLY"
        model.ShelfNotice.outside_root: "OUTSIDE ROOT"
        model.ShelfNotice.cannot_open: "CANNOT OPEN FOLDER"
        model.ShelfNotice.missing: "FOLDER MISSING"
        model.ShelfNotice.none: ""


function shelf_notice_color(notice: model.ShelfNotice) -> rl.Color:
    return match notice:
        model.ShelfNotice.saved | model.ShelfNotice.restored: theme.ACCENT
        model.ShelfNotice.already_saved
        | model.ShelfNotice.disabled
        | model.ShelfNotice.none: theme.MUTED
        model.ShelfNotice.removed
        | model.ShelfNotice.write_failed
        | model.ShelfNotice.read_only
        | model.ShelfNotice.outside_root
        | model.ShelfNotice.cannot_open
        | model.ShelfNotice.missing: theme.WARNING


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
    let base = if danger: theme.WARNING_BG else: theme.PANEL_RAISED
    var border = theme.LINE
    if danger:
        border = theme.WARNING_LINE
    else if hover:
        border = theme.ACCENT
    rl.draw_rectangle_rounded(rect, 0.2, 6, base)
    rl.draw_rectangle_rounded_lines_ex(rect, 0.2, 6, 1.0, border)
    let text_width = rl.measure_text(label, 20)
    let x = int<-rect.x + (int<-rect.width - text_width) / 2
    let y = int<-rect.y + (int<-rect.height - 20) / 2
    rl.draw_text(label, x, y, 20, if danger: theme.WARNING else: theme.TEXT)
    return clicked and hover


function draw_rail(
    viewer: ref[Viewer],
    cache: ref[mosaics.MosaicCache],
    screen: layout.Layout,
    pointer: vec2,
    clicked: bool,
) -> void:
    theme.panel(screen.rail)
    let (first_index, visible_rows) = scroll_ops.visible_range(
        viewer.scroll_first,
        viewer.selected,
        screen.visible_rows,
        viewer.image_count(),
    )
    viewer.scroll_first = first_index
    for row in 0..visible_rows:
        let index = first_index + row
        let row_rect = screen.thumb_rect(row)
        rl.draw_rectangle_rec(row_rect, theme.BACKGROUND)
        match cache.texture_for(index):
            Option.some as texture:
                let source_width = cache.source_width(index)
                let source_height = cache.source_height(index)
                draw_fit(
                    texture.value,
                    source_width,
                    source_height,
                    row_rect,
                    4.0,
                    rl.WHITE,
                )
            Option.none:
                draw_slot_placeholder(ref_of(cache), index, row_rect, 4.0)
        let selected = index == viewer.selected
        let border = if selected: theme.ACCENT else: theme.LINE
        let border_thickness = if selected: 2.0 else: 1.0
        rl.draw_rectangle_lines_ex(row_rect, border_thickness, border)
        var label: str_buffer[24]
        label.assign_format(f"#{index + 1}")
        rl.draw_text(
            label.as_str(),
            int<-row_rect.x + 8,
            int<-row_rect.y + int<-row_rect.height - 22,
            10,
            if selected: theme.ACCENT else: theme.MUTED,
        )
        if clicked and viewer.can_navigate() and mosaic.rect_contains(
            mosaic.Rect(
                x = row_rect.x,
                y = row_rect.y,
                width = row_rect.width,
                height = row_rect.height,
            ),
            pointer.x,
            pointer.y,
        ):
            viewer.select(index)

    if viewer.image_count() > screen.visible_rows:
        let track = rl.Rectangle(
            x = screen.rail.x + screen.rail.width - 6.0,
            y = screen.rail.y + 8.0,
            width = 3.0,
            height = screen.rail.height - 16.0,
        )
        list_view.draw_track_scrollbar(
            track, first_index, screen.visible_rows, viewer.image_count()
        )


function draw_pane(
    viewer: ref[Viewer],
    cache: ref[mosaics.MosaicCache],
    full_image: ref[reveal_image.RevealImage],
    screen: layout.Layout,
    pointer: vec2,
) -> void:
    theme.panel(screen.pane)
    let inner_rect = screen.pane_inner()
    rl.draw_rectangle_rec(inner_rect, theme.BACKGROUND)
    let revealed = viewer.reveal.revealed and full_image.loaded
    var resolving = false
    if revealed:
        let progress = viewer.reveal.reveal_progress()
        resolving = progress < 1.0
        let fitted_rect = mosaic.fit_rect(
            full_image.source_width,
            full_image.source_height,
            inner_rect.x,
            inner_rect.y,
            inner_rect.width,
            inner_rect.height,
        )
        let fitted = rl.Rectangle(
            x = fitted_rect.x,
            y = fitted_rect.y,
            width = fitted_rect.width,
            height = fitted_rect.height,
        )
        if resolving:
            draw_dissolve(
                ref_of(full_image),
                cache.texture_for(viewer.selected),
                viewer.mosaic_dim,
                fitted,
                progress,
            )
        else if viewer.lens_active():
            if not draw_lens(
                ref_of(full_image), fitted, pointer, viewer.reveal_zoom
            ):
                draw_fit(
                    full_image.texture,
                    full_image.source_width,
                    full_image.source_height,
                    inner_rect,
                    0.0,
                    rl.WHITE,
                )
        else if viewer.image_zoom_active():
            draw_image_zoom(
                ref_of(full_image), fitted, inner_rect, viewer.image_zoom, pointer
            )
        else:
            draw_fit(
                full_image.texture,
                full_image.source_width,
                full_image.source_height,
                inner_rect,
                0.0,
                rl.WHITE,
            )
    else:
        match cache.texture_for(viewer.selected):
            Option.some as texture:
                let source_width = cache.source_width(viewer.selected)
                let source_height = cache.source_height(viewer.selected)
                draw_fit(
                    texture.value,
                    source_width,
                    source_height,
                    inner_rect,
                    0.0,
                    rl.WHITE,
                )
            Option.none:
                draw_slot_placeholder(
                    ref_of(cache), viewer.selected, inner_rect, 0.0
                )

    let border = if revealed: theme.ACCENT else: theme.LINE
    rl.draw_rectangle_lines_ex(screen.pane, 1.0, border)
    let badge_text = if resolving: "REVEALING" else: "REVEALED"
    draw_badge(
        rl.Rectangle(
            x = screen.pane.x + 18.0,
            y = screen.pane.y + 18.0,
            width = 108.0,
            height = 30.0,
        ),
        if revealed: badge_text else: "VEILED",
        if revealed: theme.ACCENT else: theme.MUTED,
    )
    if (
        full_image.failure_count > 0
        and viewer.reveal.locked
        and viewer.reveal.lock_reason == core_reveal.RevealLock.decode
    ):
        draw_badge(
            rl.Rectangle(
                x = screen.pane.x + 18.0,
                y = screen.pane.y + 56.0,
                width = 240.0,
                height = 30.0,
            ),
            "DECODE FAILED - RELEASE AND RETRY",
            theme.WARNING,
        )


function draw_badge(rect: rl.Rectangle, text: str, color: rl.Color) -> void:
    rl.draw_rectangle_rounded(rect, 0.35, 6, theme.PANEL_RAISED)
    rl.draw_rectangle_rounded_lines_ex(rect, 0.35, 6, 1.0, color)
    let text_width = rl.measure_text(text, 10)
    rl.draw_text(
        text,
        int<-rect.x + (int<-rect.width - text_width) / 2,
        int<-rect.y + 10,
        10,
        color,
    )


function draw_bottom(
    viewer: ref[Viewer],
    screen: layout.Layout,
    browse_mode: bool,
    shelf_mode: bool,
) -> void:
    rl.draw_rectangle(
        0,
        int<-screen.bottom_bar.y,
        int<-screen.bottom_bar.width,
        int<-screen.bottom_bar.height,
        theme.PANEL,
    )
    rl.draw_line(
        0, int<-screen.bottom_bar.y, int<-screen.bottom_bar.width, int<-screen.bottom_bar.y, theme.LINE
    )
    var status: str_buffer[256]
    let revealed = viewer.reveal.revealed and not browse_mode and not shelf_mode
    let resolving = revealed and viewer.reveal.reveal_progress() < 1.0
    if shelf_mode:
        if viewer.shelf_count() == 1:
            status.assign("1 folder")
        else:
            status.assign_format(f"#{viewer.shelf_count()} folders")
        status.append("  |  SHELF")
        if viewer.shelf.loaded and not viewer.shelf.writable:
            status.append("  |  READ-ONLY")
    else if browse_mode:
        status.assign_format(f"#{viewer.folder.directory_count()} folders")
        status.append_format(f"  |  #{viewer.folder.image_count()} images")
        if viewer.folder.recursive:
            status.append("  |  RECURSIVE")
    else:
        status.assign_format(f"#{viewer.selected + 1}/#{viewer.image_count()}")
        if viewer.folder.recursive:
            status.append("  |  RECURSIVE")
        if revealed:
            status.append_format(f"  |  #{viewer.current_extension()}")
            status.append(if resolving: "  |  RESOLVING" else: "  |  FULL")
            if viewer.reveal.limit_ticks > 0:
                let seconds = viewer.reveal.remaining_seconds()
                let remainder = seconds % 60
                status.append_format("  |  lease ")
                status.append_format(f"#{seconds / 60}:")
                status.append(if remainder < 10: "0" else: "")
                status.append_format(f"#{remainder}")
            else:
                status.append_format("  |  NO LEASE CAP")
            if viewer.lens_active() and not resolving:
                status.append_format(f"  |  LENS #{viewer.reveal_zoom:.1f}x")
            else if viewer.image_zoom_active() and not resolving:
                status.append_format(f"  |  IMAGE #{viewer.image_zoom:.2f}x")
        else:
            status.append_format("  |  VEILED  |  mosaic ")
            status.append_format(f"#{viewer.mosaic_dim}")
    let status_rect = rl.Rectangle(
        x = 16.0,
        y = screen.bottom_bar.y + 16.0,
        width = screen.bottom_bar.width * 0.58,
        height = 32.0,
    )
    gui.status_bar(status_rect, status.as_str())

    if revealed and viewer.reveal.limit_ticks > 0 and screen.bottom_bar.width >= 900:
        var lease_fraction = viewer.reveal.remaining_fraction()
        let lease_rect = rl.Rectangle(
            x = status_rect.x + status_rect.width + 16.0,
            y = status_rect.y,
            width = screen.bottom_bar.width * 0.18,
            height = 32.0,
        )
        gui.progress_bar(lease_rect, "", "", lease_fraction, 0.0, 1.0)

    # A persistent discoverability hint in the empty space beside the status
    # bar.  It disappears while the lease bar is in use and at narrow widths.
    var action_hint: str
    if shelf_mode:
        action_hint = "ENTER OPEN  |  X UNSAVE  |  U UNDO"
    else if browse_mode:
        action_hint = "ENTER OPEN  |  BACKSPACE UP"
        if viewer.image_count() > 0:
            action_hint = "ENTER OPEN  |  BACKSPACE UP  |  TAB VIEWER"
    else:
        action_hint = "TAB EXPLORE"
        if viewer.shelf_enabled:
            action_hint = "TAB EXPLORE  |  V SAVE FOLDER  |  B SHELF"
    if (
        not revealed
        and action_hint.len > 0
        and screen.bottom_bar.width >= 900
    ):
        let action_width = rl.measure_text(action_hint, 10)
        let action_x = int<-status_rect.x + int<-status_rect.width + 16
        if action_x + action_width < int<-screen.bottom_bar.width - 148 - 12:
            rl.draw_text(
                action_hint,
                action_x,
                int<-screen.bottom_bar.y + 24,
                10,
                theme.DIM,
            )
    let panic_text_x = int<-screen.bottom_bar.width - 148
    rl.draw_text(
        "ESC / F12", panic_text_x, int<-screen.bottom_bar.y + 10, 10, theme.MUTED
    )
    rl.draw_text(
        "PANIC QUIT", panic_text_x, int<-screen.bottom_bar.y + 26, 20, theme.WARNING
    )

    let help_hint = "F1 HELP"
    let help_width = rl.measure_text(help_hint, 10)
    rl.draw_text(
        help_hint,
        int<-screen.bottom_bar.width - 16 - help_width,
        int<-screen.bottom_bar.y + 10,
        10,
        theme.DIM,
    )


function draw_help(viewer: ref[Viewer], screen: layout.Layout) -> void:
    let browse_mode = viewer.is_browsing()
    let shelf_mode = viewer.is_shelf()
    let can_view = viewer.image_count() > 0
    let shelf_enabled = viewer.shelf_enabled
    var written_line = "Only window geometry is written."
    if shelf_enabled:
        written_line = "Only window geometry and the shelf index are written."
    rl.draw_rectangle(
        0,
        0,
        screen.width,
        screen.height,
        rl.Color(r = 0, g = 0, b = 0, a = 220),
    )
    var panel_width = 720.0
    var panel_height = 610.0
    if panel_width > screen.width - 40.0:
        panel_width = screen.width - 40.0
    if panel_height > screen.height - 40.0:
        panel_height = screen.height - 40.0
    let panel = rl.Rectangle(
        x = (screen.width - panel_width) * 0.5,
        y = (screen.height - panel_height) * 0.5,
        width = panel_width,
        height = panel_height,
    )
    rl.draw_rectangle_rounded(panel, 0.02, 8, theme.PANEL)
    rl.draw_rectangle_rounded_lines_ex(panel, 0.02, 8, 1.0, theme.LINE)
    rl.draw_text("PEEK TEA", int<-panel.x + 32, int<-panel.y + 24, 30, theme.ACCENT)
    var subtitle: str_buffer[128]
    if shelf_mode:
        subtitle.assign("FOLDER PATHS ONLY | NO PHOTOS OR HISTORY")
    else if browse_mode:
        subtitle.assign("FOLDER NAMES ONLY | NO IMAGE IS DECODED")
    else:
        subtitle.assign("EVERY PHOTO IS A MOSAIC | DOUBLE-PRESS + HOLD TO REVEAL")
    subtitle.append(" | v")
    subtitle.append(version.VALUE)
    rl.draw_text(
        subtitle.as_str(),
        int<-panel.x + 32,
        int<-panel.y + 60,
        10,
        theme.MUTED,
    )

    # The fixed 20-pixel help overflows a 640x480 window; at small sizes the
    # whole body drops to the 10-pixel font, the description column narrows,
    # and the rows tighten so the whole contract still fits the panel.
    let compact = screen.width < 900 or screen.height < 720
    let body_size = if compact: 10 else: 20
    let description_offset = if compact: 200 else: HELP_DESCRIPTION_OFFSET
    let row_step = if compact: 22 else: 34
    let footer_gap = if compact: 30 else: 50
    let footer_step = if compact: 16 else: 26

    let left_x = int<-panel.x + 32
    var line_y = int<-panel.y + 100
    if shelf_mode:
        draw_help_line(
            left_x,
            line_y,
            "UP / DOWN",
            "move one row; hold to repeat",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "ENTER / RIGHT",
            "open the saved folder",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "X",
            "unsave it from the shelf",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "U",
            "undo the last unsave",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "B / FOLDER",
            "return to the last folder",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "V",
            "in a folder: save the current folder",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "D",
            "decoy screen; 2x Space returns",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x, line_y, "F1", "hide this help", body_size, description_offset
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "ESC / F12",
            "PANIC: hide the window and quit now",
            body_size,
            description_offset,
        )
        line_y += footer_gap
        rl.draw_text(
            "The shelf stores folder paths, not photos.",
            left_x,
            line_y,
            body_size,
            theme.MUTED,
        )
        line_y += footer_step
        rl.draw_text(
            "It does not copy, encrypt, or delete anything.",
            left_x,
            line_y,
            body_size,
            theme.MUTED,
        )
        line_y += footer_step
        rl.draw_text(
            written_line,
            left_x,
            line_y,
            body_size,
            theme.MUTED,
        )
    else if browse_mode:
        draw_help_line(
            left_x,
            line_y,
            "UP / DOWN",
            "move one row; hold to repeat",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "ENTER / RIGHT",
            "open the folder or image",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "BACKSPACE / LEFT",
            "up one folder",
            body_size,
            description_offset,
        )
        line_y += row_step
        if can_view:
            draw_help_line(
                left_x,
                line_y,
                "TAB",
                "return to the viewer",
                body_size,
                description_offset,
            )
            line_y += row_step
        if shelf_enabled:
            draw_help_line(
                left_x,
                line_y,
                "V / B",
                "save folder / open the shelf",
                body_size,
                description_offset,
            )
            line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "D",
            "decoy screen; 2x Space returns",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x, line_y, "F1", "hide this help", body_size, description_offset
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "ESC / F12",
            "PANIC: hide the window and quit now",
            body_size,
            description_offset,
        )
        line_y += footer_gap
        rl.draw_text(
            "Folder names are shown. Image filenames are not.",
            left_x,
            line_y,
            body_size,
            theme.MUTED,
        )
        line_y += footer_step
        rl.draw_text(
            written_line,
            left_x,
            line_y,
            body_size,
            theme.MUTED,
        )
        line_y += footer_step
        rl.draw_text(
            "Mosaic is a glance deterrent, not encryption.",
            left_x,
            line_y,
            body_size,
            theme.MUTED,
        )
    else:
        draw_help_line(
            left_x,
            line_y,
            "SPACE / R-CLICK",
            "2x press, then hold; release to veil",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "CLICK PANE",
            "decoy screen; 2x R-click/Space returns",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "SCROLL (REVEALED)",
            "up: lens; down: image to 1:1",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "LEFT / RIGHT",
            "previous / next image",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "UP / DOWN",
            "previous / next image",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "HOME / END",
            "first / last image",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "M",
            "cycle 8 / 16 / 24 / 32 / 48",
            body_size,
            description_offset,
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "TAB",
            "open the folder navigator",
            body_size,
            description_offset,
        )
        line_y += row_step
        if shelf_enabled:
            draw_help_line(
                left_x,
                line_y,
                "V / B",
                "save this folder / open the shelf",
                body_size,
                description_offset,
            )
            line_y += row_step
        draw_help_line(
            left_x, line_y, "F1", "hide this help", body_size, description_offset
        )
        line_y += row_step
        draw_help_line(
            left_x,
            line_y,
            "ESC / F12",
            "PANIC: hide the window and quit now",
            body_size,
            description_offset,
        )
        line_y += footer_gap
        rl.draw_text(
            written_line,
            left_x,
            line_y,
            body_size,
            theme.MUTED,
        )
        line_y += footer_step
        rl.draw_text(
            "Mosaic is a glance deterrent, not encryption. Use disk encryption",
            left_x,
            line_y,
            body_size,
            theme.MUTED,
        )
        line_y += footer_step
        rl.draw_text(
            "and a locked screen for a real adversary.",
            left_x,
            line_y,
            body_size,
            theme.MUTED,
        )


function draw_help_line(
    x: int,
    y: int,
    shortcut: str,
    description: str,
    body_size: int,
    description_offset: int,
) -> void:
    rl.draw_text(shortcut, x, y, body_size, theme.ACCENT)
    rl.draw_text(
        description,
        x + description_offset,
        y,
        body_size,
        theme.TEXT,
    )


function draw_fit(
    texture: rl.Texture2D,
    source_width: int,
    source_height: int,
    dest: rl.Rectangle,
    inset: float,
    tint: rl.Color,
) -> void:
    let fitted = mosaic.fit_rect(
        source_width,
        source_height,
        dest.x + inset,
        dest.y + inset,
        dest.width - inset * 2.0,
        dest.height - inset * 2.0,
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


function draw_slot_placeholder(
    cache: ref[mosaics.MosaicCache],
    index: int,
    bounds: rl.Rectangle,
    inset: float,
) -> void:
    let failed = cache.failed(index)
    if failed: draw_failed(bounds, inset) else: draw_placeholder(bounds, inset)


function draw_failed(bounds: rl.Rectangle, inset: float) -> void:
    let inner_rect = rl.Rectangle(
        x = bounds.x + inset,
        y = bounds.y + inset,
        width = bounds.width - inset * 2.0,
        height = bounds.height - inset * 2.0,
    )
    if inner_rect.width <= 0.0 or inner_rect.height <= 0.0:
        return
    rl.draw_rectangle_rec(inner_rect, theme.PANEL)
    let label = "NO PREVIEW"
    let text_width = rl.measure_text(label, 10)
    rl.draw_text(
        label,
        int<-inner_rect.x + (int<-inner_rect.width - text_width) / 2,
        int<-inner_rect.y + int<-inner_rect.height / 2 - 5,
        10,
        theme.WARNING,
    )


function draw_placeholder(bounds: rl.Rectangle, inset: float) -> void:
    let inner_rect = rl.Rectangle(
        x = bounds.x + inset,
        y = bounds.y + inset,
        width = bounds.width - inset * 2.0,
        height = bounds.height - inset * 2.0,
    )
    if inner_rect.width <= 0.0 or inner_rect.height <= 0.0:
        return
    rl.draw_rectangle_rec(inner_rect, theme.PANEL)
    var band_y = inner_rect.y
    var band_row: int = 0
    while band_y < inner_rect.y + inner_rect.height:
        let color = if band_row % 2 == 0: rl.Color(
            r = 24, g = 28, b = 35, a = 255
        ) else: rl.Color(r = 20, g = 23, b = 28, a = 255)
        rl.draw_rectangle(
            int<-inner_rect.x, int<-band_y, int<-inner_rect.width, 16, color
        )
        band_y += 16.0
        band_row += 1
    let label = "DECODING"
    let text_width = rl.measure_text(label, 10)
    rl.draw_text(
        label,
        int<-inner_rect.x + (int<-inner_rect.width - text_width) / 2,
        int<-inner_rect.y + int<-inner_rect.height / 2 - 5,
        10,
        theme.DIM,
    )
