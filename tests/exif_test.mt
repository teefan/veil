## EXIF orientation parsing: little/big-endian TIFF, all eight values, and
## malformed or non-JPEG sources falling back to the neutral orientation.

import core.exif as exif


## A minimal JPEG with one APP1/Exif segment and one Orientation tag.  The
## segment runs from byte 6 to byte 37; EOI closes the stream at byte 38.
function make_exif_jpeg(orientation: int, little: bool) -> array[ubyte, 40]:
    var data: array[ubyte, 40]
    data[0] = 0xFF
    data[1] = 0xD8
    data[2] = 0xFF
    data[3] = 0xE1
    data[5] = 0x22
    # "Exif\0\0"
    data[6] = 0x45
    data[7] = 0x78
    data[8] = 0x69
    data[9] = 0x66
    if little:
        data[12] = 0x49
        data[13] = 0x49
        data[14] = 42
        data[16] = 8
        data[20] = 1
        data[22] = 0x12
        data[23] = 0x01
        data[24] = 3
        data[26] = 1
        data[30] = ubyte<-orientation
    else:
        data[12] = 0x4D
        data[13] = 0x4D
        data[15] = 42
        data[19] = 8
        data[21] = 1
        data[22] = 0x01
        data[23] = 0x12
        data[25] = 3
        data[29] = 1
        data[31] = ubyte<-orientation
    data[38] = 0xFF
    data[39] = 0xD9
    return data


function orientation_at(value: int, little: bool) -> int:
    let data = make_exif_jpeg(value, little)
    return exif.orientation(data.as_span())


@[test]
function test_reads_all_little_endian_orientations() -> void:
    for orientation in 1..9:
        expect_eq(orientation_at(orientation, true), orientation)


@[test]
function test_reads_all_big_endian_orientations() -> void:
    for orientation in 1..9:
        expect_eq(orientation_at(orientation, false), orientation)


@[test]
function test_rejects_invalid_orientation_value() -> void:
    expect_eq(orientation_at(0, true), 1)
    expect_eq(orientation_at(9, true), 1)


@[test]
function test_non_jpeg_and_truncated_sources_are_neutral() -> void:
    let png = array[ubyte, 4](0x89, 0x50, 0x4E, 0x47)
    expect_eq(exif.orientation(png.as_span()), 1)

    let truncated = array[ubyte, 4](0xFF, 0xD8, 0xFF, 0xE1)
    expect_eq(exif.orientation(truncated.as_span()), 1)

    let bare_jpeg = array[ubyte, 4](0xFF, 0xD8, 0xFF, 0xD9)
    expect_eq(exif.orientation(bare_jpeg.as_span()), 1)
