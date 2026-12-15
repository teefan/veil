## Mosaic target sizes and aspect-fit geometry.

import core.mosaic as mosaic


@[test]
function test_mosaic_size_landscape() -> void:
    let (width, height) = mosaic.mosaic_size(4000, 3000, 24)
    expect_eq(width, 24)
    expect_eq(height, 18)


@[test]
function test_mosaic_size_portrait() -> void:
    let (width, height) = mosaic.mosaic_size(3000, 4000, 24)
    expect_eq(width, 18)
    expect_eq(height, 24)


@[test]
function test_mosaic_size_extreme_panorama_keeps_one_pixel() -> void:
    let (width, height) = mosaic.mosaic_size(10000, 10, 24)
    expect_eq(width, 24)
    expect_eq(height, 1)


@[test]
function test_mosaic_size_degenerate_source() -> void:
    let (width, height) = mosaic.mosaic_size(0, 100, 24)
    expect_eq(width, 0)
    expect_eq(height, 0)


@[test]
function test_clamp_and_cycle() -> void:
    expect_eq(mosaic.clamp_dim(2), 8)
    expect_eq(mosaic.clamp_dim(200), 96)
    expect_eq(mosaic.next_dim(8), 16)
    expect_eq(mosaic.next_dim(16), 24)
    expect_eq(mosaic.next_dim(24), 32)
    expect_eq(mosaic.next_dim(32), 48)
    expect_eq(mosaic.next_dim(48), 8)
    expect_eq(mosaic.next_dim(99), 16)


@[test]
function test_luminance_and_tone_levels() -> void:
    expect_eq(int<-mosaic.luminance(0, 0, 0), 0)
    expect_eq(int<-mosaic.luminance(255, 255, 255), 255)
    expect_eq(mosaic.tone_level(0), 0)
    expect_eq(mosaic.tone_level(255), mosaic.TONE_LEVELS - 1)
    var previous = 0
    var value: int = 0
    while value < 256:
        let level = mosaic.tone_level(ubyte<-value)
        expect(level >= previous)
        expect(level >= 0)
        expect(level < mosaic.TONE_LEVELS)
        previous = level
        value += 1


@[test]
function test_tone_color_ramp() -> void:
    let dark = mosaic.tone_color(0)
    expect_eq(int<-dark.red, 10)
    expect_eq(int<-dark.green, 38)
    expect_eq(int<-dark.blue, 36)
    let light = mosaic.tone_color(mosaic.TONE_LEVELS - 1)
    expect_eq(int<-light.red, 226)
    expect_eq(int<-light.green, 240)
    expect_eq(int<-light.blue, 234)
    let clamped_low = mosaic.tone_color(-3)
    expect_eq(int<-clamped_low.red, int<-dark.red)
    let clamped_high = mosaic.tone_color(99)
    expect_eq(int<-clamped_high.red, int<-light.red)


@[test]
function test_privacy_tone_quantizes_colour_away() -> void:
    let black = mosaic.privacy_tone(0, 0, 0)
    expect_eq(int<-black.red, 10)
    let white = mosaic.privacy_tone(255, 255, 255)
    expect_eq(int<-white.red, 226)
    # Neighbouring luminances collapse to a single flat tone, so a smooth
    # gradient in the source cannot survive as a readable ramp.
    let lower = mosaic.privacy_tone(120, 120, 120)
    let higher = mosaic.privacy_tone(121, 121, 121)
    expect_eq(int<-lower.red, int<-higher.red)
    expect_eq(int<-lower.green, int<-higher.green)
    expect_eq(int<-lower.blue, int<-higher.blue)


@[test]
function test_fit_rect_letterboxes_landscape() -> void:
    let r = mosaic.fit_rect(1200, 800, 0.0, 0.0, 900.0, 600.0)
    expect_eq(r.x, 0.0)
    expect_eq(r.y, 0.0)
    expect_eq(r.width, 900.0)
    expect_eq(r.height, 600.0)


@[test]
function test_fit_rect_letterboxes_portrait() -> void:
    let r = mosaic.fit_rect(800, 1200, 0.0, 0.0, 900.0, 600.0)
    expect_eq(r.x, 250.0)
    expect_eq(r.y, 0.0)
    expect_eq(r.width, 400.0)
    expect_eq(r.height, 600.0)


@[test]
function test_fit_rect_degenerate() -> void:
    let r = mosaic.fit_rect(0, 800, 10.0, 20.0, 300.0, 200.0)
    expect_eq(r.x, 10.0)
    expect_eq(r.y, 20.0)
    expect_eq(r.width, 0.0)
    expect_eq(r.height, 0.0)


@[test]
function test_native_zoom_limit() -> void:
    # 1200x800 fitted into 1008x640 is downscaled 0.8x; 100% native is 1.25x.
    expect_eq(mosaic.native_zoom_limit(1200, 800, 1008.0, 640.0), 1.25)
    # A small image fitted larger than its source cannot zoom past 1.0.
    expect_eq(mosaic.native_zoom_limit(400, 300, 1008.0, 640.0), 1.0)
    expect_eq(mosaic.native_zoom_limit(0, 300, 1008.0, 640.0), 1.0)
    expect_eq(mosaic.native_zoom_limit(400, 300, 0.0, 640.0), 1.0)


@[test]
function test_cursor_pan() -> void:
    let inner = mosaic.Rect(x = 0.0, y = 0.0, width = 1008.0, height = 640.0)
    let (center_x, center_y) = mosaic.cursor_pan(
        504.0, 320.0, inner, 1200.0, 800.0
    )
    expect_eq(center_x, 0.0)
    expect_eq(center_y, 0.0)
    let (right_x, right_y) = mosaic.cursor_pan(
        1008.0, 0.0, inner, 1200.0, 800.0
    )
    expect_eq(right_x, -96.0)
    expect_eq(right_y, 80.0)
    let (left_x, left_y) = mosaic.cursor_pan(
        0.0, 640.0, inner, 1200.0, 800.0
    )
    expect_eq(left_x, 96.0)
    expect_eq(left_y, -80.0)
    # A non-overflowing axis stays centered.
    let (flat_x, _) = mosaic.cursor_pan(
        1008.0, 320.0, inner, 900.0, 800.0
    )
    expect_eq(flat_x, 0.0)
    # A pointer outside the pane clamps to the nearest edge.
    let (out_x, out_y) = mosaic.cursor_pan(
        2000.0, -100.0, inner, 1200.0, 800.0
    )
    expect_eq(out_x, -96.0)
    expect_eq(out_y, 80.0)


@[test]
function test_rect_contains() -> void:
    let r = mosaic.Rect(x = 10.0, y = 20.0, width = 100.0, height = 50.0)
    expect_eq(mosaic.rect_contains(r, 10.0, 20.0), true)
    expect_eq(mosaic.rect_contains(r, 109.9, 69.9), true)
    expect_eq(mosaic.rect_contains(r, 110.0, 50.0), false)
    expect_eq(mosaic.rect_contains(r, 9.9, 30.0), false)
