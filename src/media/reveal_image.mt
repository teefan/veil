## The transient full-resolution texture.
##
## Exactly one full image can be resident, and only between a reveal's `show` and
## the corresponding `hide`.  The CPU-side Image is freed immediately after the
## GPU upload; `veil()` frees the GPU texture.  No other module holds full pixels.

import std.raylib as rl

public struct RevealImage:
    texture: rl.Texture2D
    loaded: bool
    src_w: int
    src_h: int
    loads: int
    unloads: int
    failures: int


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
            this.failures += 1
            return false
        let texture = rl.load_texture_from_image(image)
        if texture.id == 0u:
            this.failures += 1
            return false
        rl.set_texture_filter(texture, rl.TextureFilter.TEXTURE_FILTER_BILINEAR)
        this.texture = texture
        this.loaded = true
        this.src_w = image.width
        this.src_h = image.height
        this.loads += 1
        return true

    ## Unload the full image.  Safe to call when already veiled.
    public editable function veil() -> void:
        if this.loaded:
            rl.unload_texture(this.texture)
            this.texture = zero[rl.Texture2D]
            this.loaded = false
            this.unloads += 1

    public editable function release() -> void:
        this.veil()

    public function live_count() -> int:
        if this.loaded:
            return 1
        return 0
