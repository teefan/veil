## The transient full-resolution texture and its lens blur.
##
## Exactly one full image can be resident, and only between a reveal's `show` and
## the corresponding `hide`.  The CPU-side Image is freed immediately after the
## GPU upload; `veil()` frees the GPU texture.  The 1/8-resolution blur used by
## the focus lens is derived during the same reveal and unloaded with it.  No
## other module holds full pixels.

import std.raylib as rl

## The lens background is a downscaled, Gaussian-blurred copy.  It is small
## enough to be cheap and is never resident while browsing.
const BLUR_DIVISOR: int = 8
const BLUR_RADIUS: int = 4

public struct RevealImage:
    texture: rl.Texture2D
    loaded: bool
    source_width: int
    source_height: int
    blurred_texture: rl.Texture2D
    blurred_loaded: bool
    load_count: int
    unload_count: int
    failure_count: int


extending RevealImage:
    public static function create() -> RevealImage:
        return zero[RevealImage]

    ## Decode and upload `path`.  On failure the previous image is already gone
    ## and the viewer stays veiled.
    public editable function load(path: str) -> bool:
        this.veil()
        let image = rl.load_image(path)
        defer: rl.unload_image(image)
        if image.width <= 0 or image.height <= 0:
            this.failure_count += 1
            return false
        let texture = rl.load_texture_from_image(image)
        if texture.id == 0u:
            this.failure_count += 1
            return false
        rl.set_texture_filter(texture, rl.TextureFilter.TEXTURE_FILTER_BILINEAR)
        rl.set_texture_wrap(texture, int<-rl.TextureWrap.TEXTURE_WRAP_CLAMP)
        this.texture = texture
        this.loaded = true
        this.source_width = image.width
        this.source_height = image.height
        this.load_blur(image)
        this.load_count += 1
        return true

    ## Build the lens background from the same decoded image.  A failure is
    ## cosmetic: the UI falls back to a sharp full-image reveal.
    editable function load_blur(image: rl.Image) -> void:
        var blur_width = image.width / BLUR_DIVISOR
        var blur_height = image.height / BLUR_DIVISOR
        if blur_width < 1:
            blur_width = 1
        if blur_height < 1:
            blur_height = 1
        var blurred = rl.image_copy(image)
        defer: rl.unload_image(blurred)
        rl.image_resize(blurred, blur_width, blur_height)
        if blurred.format >= int<-rl.PixelFormat.PIXELFORMAT_COMPRESSED_DXT1_RGB:
            rl.image_format(
                blurred, int<-rl.PixelFormat.PIXELFORMAT_UNCOMPRESSED_R8G8B8A8
            )
        rl.image_blur_gaussian(blurred, BLUR_RADIUS)
        let texture = rl.load_texture_from_image(blurred)
        if texture.id == 0u:
            return
        rl.set_texture_filter(texture, rl.TextureFilter.TEXTURE_FILTER_BILINEAR)
        rl.set_texture_wrap(texture, int<-rl.TextureWrap.TEXTURE_WRAP_CLAMP)
        this.blurred_texture = texture
        this.blurred_loaded = true

    ## Unload the full image and its lens blur.  Safe to call when already veiled.
    public editable function veil() -> void:
        if this.loaded:
            rl.unload_texture(this.texture)
            this.texture = zero[rl.Texture2D]
            this.loaded = false
            this.unload_count += 1
        if this.blurred_loaded:
            rl.unload_texture(this.blurred_texture)
            this.blurred_texture = zero[rl.Texture2D]
            this.blurred_loaded = false

    public editable function release() -> void:
        this.veil()

    public function live_count() -> int:
        if this.loaded:
            return 1
        return 0

    public function blur_live_count() -> int:
        if this.blurred_loaded:
            return 1
        return 0
