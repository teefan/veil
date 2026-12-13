## EXIF orientation transforms: the 2x2 pixel order for all eight values and a
## width/height swap for the quarter-turn cases.

import media.image_source as image_source
import std.raylib as rl

const RED: rl.Color = rl.Color(r = 255, g = 0, b = 0, a = 255)
const GREEN: rl.Color = rl.Color(r = 0, g = 255, b = 0, a = 255)
const BLUE: rl.Color = rl.Color(r = 0, g = 0, b = 255, a = 255)
const WHITE: rl.Color = rl.Color(r = 255, g = 255, b = 255, a = 255)


function sample(red: ubyte, green: ubyte, blue: ubyte) -> rl.Color:
    return rl.Color(r = red, g = green, b = blue, a = 255)


function make_quad() -> rl.Image:
    var image = rl.gen_image_color(2, 2, rl.BLACK)
    rl.image_draw_pixel(image, 0, 0, RED)
    rl.image_draw_pixel(image, 1, 0, GREEN)
    rl.image_draw_pixel(image, 0, 1, BLUE)
    rl.image_draw_pixel(image, 1, 1, WHITE)
    return image


function expect_color(value: rl.Color, expected: rl.Color) -> void:
    expect_eq(value.r, expected.r)
    expect_eq(value.g, expected.g)
    expect_eq(value.b, expected.b)
    expect_eq(value.a, expected.a)


function expect_quad(
    image: rl.Image,
    top_left: rl.Color,
    top_right: rl.Color,
    bottom_left: rl.Color,
    bottom_right: rl.Color,
) -> void:
    expect_color(rl.get_image_color(image, 0, 0), top_left)
    expect_color(rl.get_image_color(image, 1, 0), top_right)
    expect_color(rl.get_image_color(image, 0, 1), bottom_left)
    expect_color(rl.get_image_color(image, 1, 1), bottom_right)


@[test]
function test_all_orientation_pixel_orders() -> void:
    var one = make_quad()
    defer: rl.unload_image(one)
    image_source.apply_orientation(ref_of(one), 1)
    expect_quad(one, RED, GREEN, BLUE, WHITE)

    var two = make_quad()
    defer: rl.unload_image(two)
    image_source.apply_orientation(ref_of(two), 2)
    expect_quad(two, GREEN, RED, WHITE, BLUE)

    var three = make_quad()
    defer: rl.unload_image(three)
    image_source.apply_orientation(ref_of(three), 3)
    expect_quad(three, WHITE, BLUE, GREEN, RED)

    var four = make_quad()
    defer: rl.unload_image(four)
    image_source.apply_orientation(ref_of(four), 4)
    expect_quad(four, BLUE, WHITE, RED, GREEN)


@[test]
function test_transpose_and_transverse_pixel_orders() -> void:
    var image = make_quad()
    defer: rl.unload_image(image)
    image_source.apply_orientation(ref_of(image), 5)
    expect_quad(image, RED, BLUE, GREEN, WHITE)


@[test]
function test_quarter_turns_swap_dimensions() -> void:
    var image = make_quad()
    defer: rl.unload_image(image)
    image_source.apply_orientation(ref_of(image), 6)
    expect_quad(image, BLUE, RED, WHITE, GREEN)

    var other = make_quad()
    defer: rl.unload_image(other)
    image_source.apply_orientation(ref_of(other), 7)
    expect_quad(other, WHITE, GREEN, BLUE, RED)

    var last = make_quad()
    defer: rl.unload_image(last)
    image_source.apply_orientation(ref_of(last), 8)
    expect_quad(last, GREEN, WHITE, RED, BLUE)


@[test]
function test_quarter_turn_swaps_width_and_height() -> void:
    var image = rl.gen_image_color(3, 2, rl.BLACK)
    defer: rl.unload_image(image)
    image_source.apply_orientation(ref_of(image), 6)
    expect_eq(image.width, 2)
    expect_eq(image.height, 3)
