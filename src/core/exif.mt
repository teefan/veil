## JPEG EXIF orientation reader.
##
## The app decodes an image once and applies the EXIF orientation before the
## mosaic resize or the full texture upload.  This module only reads the first
## APP1/Exif segment; a missing, malformed, or non-JPEG source reports the
## neutral orientation (1).  It is pure and tested without a window.

## Read a big-endian unsigned 16-bit value from the JPEG stream.
function read_u16_be(data: const_span[ubyte], offset: ptr_uint) -> int:
    if offset + 2 > data.len:
        return 0
    return (int<-data[offset] << 8) | int<-data[offset + 1]


## Read a TIFF-endian unsigned 16-bit value.
function read_u16(
    data: const_span[ubyte],
    offset: ptr_uint,
    little: bool,
) -> int:
    if offset + 2 > data.len:
        return 0
    let first = int<-data[offset]
    let second = int<-data[offset + 1]
    if little:
        return first | (second << 8)
    return (first << 8) | second


## Read a TIFF-endian unsigned 32-bit value.
function read_u32(
    data: const_span[ubyte],
    offset: ptr_uint,
    little: bool,
) -> ptr_uint:
    if offset + 4 > data.len:
        return 0
    var value: ptr_uint = 0
    if little:
        value = data[offset]
        value = value | (ptr_uint<-data[offset + 1] << 8)
        value = value | (ptr_uint<-data[offset + 2] << 16)
        value = value | (ptr_uint<-data[offset + 3] << 24)
    else:
        value = ptr_uint<-data[offset] << 24
        value = value | (ptr_uint<-data[offset + 1] << 16)
        value = value | (ptr_uint<-data[offset + 2] << 8)
        value = value | ptr_uint<-data[offset + 3]
    return value


## Parse the TIFF header at `start` inside the APP1 payload.  Returns 0 when no
## valid Orientation tag is present, otherwise the 1..8 orientation value.
function parse_tiff(
    data: const_span[ubyte],
    start: ptr_uint,
    limit: ptr_uint,
) -> int:
    if start + 8 > limit:
        return 0
    let order = read_u16_be(data, start)
    if order != 0x4949 and order != 0x4D4D:
        return 0
    let little = order == 0x4949
    if read_u16(data, start + 2, little) != 42:
        return 0
    let ifd_offset = read_u32(data, start + 4, little)
    if ifd_offset > limit - start - 2:
        return 0
    let ifd = start + ifd_offset
    let entry_count = read_u16(data, ifd, little)
    let entries = ifd + 2
    if entries + ptr_uint<-entry_count * 12 > limit:
        return 0
    var index: ptr_uint = 0
    while index < ptr_uint<-entry_count:
        let entry = entries + index * 12
        let tag = read_u16(data, entry, little)
        if tag == 0x0112:
            let field_type = read_u16(data, entry + 2, little)
            let count = read_u32(data, entry + 4, little)
            if field_type != 3 or count != 1:
                return 0
            let value = read_u16(data, entry + 8, little)
            if value >= 1 and value <= 8:
                return value
            return 0
        index += 1
    return 0


## The EXIF orientation for a JPEG byte stream.  Returns 1 when the source is
## not a JPEG, has no Exif APP1 segment, or the segment is malformed.
public function orientation(data: const_span[ubyte]) -> int:
    if data.len < 4:
        return 1
    if int<-data[0] != 0xFF or int<-data[1] != 0xD8:
        return 1
    var position: ptr_uint = 2
    while position + 3 < data.len:
        if int<-data[position] != 0xFF:
            position += 1
            continue
        let marker = int<-data[position + 1]
        if marker == 0xFF:
            position += 1
            continue
        # Standalone markers carry no length field.
        if (
            marker == 0xD8
            or marker == 0xD9
            or marker == 0x01
            or (marker >= 0xD0 and marker <= 0xD7)
        ):
            position += 2
            continue
        # Everything after the start of scan is entropy-coded image data.
        if marker == 0xDA:
            return 1
        if position + 5 > data.len:
            return 1
        let segment_length = read_u16_be(data, position + 2)
        if segment_length < 2:
            return 1
        let segment_end = position + 2 + ptr_uint<-segment_length
        if segment_end > data.len:
            return 1
        if marker == 0xE1:
            let app1 = position + 4
            if app1 + 6 <= segment_end:
                if (
                    int<-data[app1] == 0x45
                    and int<-data[app1 + 1] == 0x78
                    and int<-data[app1 + 2] == 0x69
                    and int<-data[app1 + 3] == 0x66
                    and int<-data[app1 + 4] == 0
                    and int<-data[app1 + 5] == 0
                ):
                    let value = parse_tiff(data, app1 + 6, segment_end)
                    if value != 0:
                        return value
        position = segment_end
    return 1
