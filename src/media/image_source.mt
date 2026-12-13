## The one image decode path.
##
## Read the file, apply its EXIF orientation, and return a decoded CPU image.
## This module owns no texture and keeps no file data: the caller uploads or
## resizes the image and frees it.  Keeping the orientation step here means the
## mosaic and the full reveal share the same geometry and the same pixels.

import core.exif as exif
import std.path as path
import std.raylib as rl


## Decode `path_value`, apply the JPEG EXIF orientation, and return the image.
## The caller owns the returned image and must unload it.  A read or decode
## failure returns a zero image, matching the Raylib failure contract.
public function load(path_value: str) -> rl.Image:
    var data_size: int = 0
    let file_data = rl.load_file_data(path_value, data_size) else:
        return zero[rl.Image]
    if data_size <= 0:
        rl.unload_file_data(file_data)
        return zero[rl.Image]
    let file_bytes = span[ubyte](data = file_data, len = ptr_uint<-data_size)
    let orientation = exif.orientation(file_bytes)

    var extension = path.extension(path_value).unwrap_or("")
    if extension.equal(".jpeg"):
        extension = ".jpg"
    var image = rl.load_image_from_memory(extension, file_bytes)
    rl.unload_file_data(file_data)
    if image.width <= 0 or image.height <= 0:
        # A format Raylib can open from a path but not from memory still gets a
        # normal decode; the orientation transform applies below either way.
        rl.unload_image(image)
        image = rl.load_image(path_value)
    if image.width > 0 and image.height > 0:
        apply_orientation(ref_of(image), orientation)
    return image


## Apply the EXIF orientation to a decoded image.  Values follow the EXIF 1..8
## table; the neutral value does nothing.  This is a CPU transform on the
## decode buffer, not a second texture or a retained copy.
public function apply_orientation(image: ref[rl.Image], orientation: int) -> void:
    if orientation == 2:
        image.flip_horizontal()
    else if orientation == 3:
        # Two quarter turns keep the transform on the well-tested path; the
        # vendored raylib's 180-degree rotate corrupted a 2x2 fixture.
        image.rotate_cw()
        image.rotate_cw()
    else if orientation == 4:
        image.flip_vertical()
    else if orientation == 5:
        # Transpose: mirror across the main diagonal.
        image.flip_horizontal()
        image.rotate_ccw()
    else if orientation == 6:
        image.rotate_cw()
    else if orientation == 7:
        # Transverse: mirror across the anti-diagonal.
        image.flip_horizontal()
        image.rotate_cw()
    else if orientation == 8:
        image.rotate_ccw()
