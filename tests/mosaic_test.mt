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
    expect_eq(mosaic.next_dim(16), 24)
    expect_eq(mosaic.next_dim(24), 32)
    expect_eq(mosaic.next_dim(32), 48)
    expect_eq(mosaic.next_dim(48), 16)
    expect_eq(mosaic.next_dim(99), 24)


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
function test_rect_contains() -> void:
    let r = mosaic.Rect(x = 10.0, y = 20.0, width = 100.0, height = 50.0)
    expect_eq(mosaic.rect_contains(r, 10.0, 20.0), true)
    expect_eq(mosaic.rect_contains(r, 109.9, 69.9), true)
    expect_eq(mosaic.rect_contains(r, 110.0, 50.0), false)
    expect_eq(mosaic.rect_contains(r, 9.9, 30.0), false)
