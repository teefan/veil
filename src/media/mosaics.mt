## The veiled-state texture cache.
##
## Every entry is a tiny downscaled bitmap: the full-resolution image is decoded,
## resized in CPU memory, tone-mapped to the fixed duotone ramp, uploaded as a
## mosaic texture, and then freed.  Only the tiny texture survives.  The cache is
## bounded and least-recently-used so a large folder cannot grow GPU memory
## without limit.
##
## The cache never keeps a full-resolution texture.  Full pixels live in
## `media/reveal_image.mt` and only while the reveal key is held.

import core.mosaic as mosaic
import media.image_source as image_source
import std.vec as vec
import std.raylib as rl

public struct MosaicSlot:
    index: int
    texture: rl.Texture2D
    loaded: bool
    failed: bool
    source_width: int
    source_height: int
    last_used: int

public struct MosaicCache:
    slots: vec.Vec[MosaicSlot]
    capacity: int
    ## Monotonic counter for the least-recently-used eviction.
    use_clock: int
    ## How many mosaic textures are currently uploaded.
    live_textures: int


extending MosaicCache:
    public static function create(capacity: int) -> MosaicCache:
        var cap = capacity
        if cap < 1:
            cap = 1
        return MosaicCache(
            slots = vec.Vec[MosaicSlot].create(),
            capacity = cap,
            use_clock = 0,
            live_textures = 0,
        )

    ## Ensure the mosaic for `index` exists.  Returns true when the slot has a
    ## usable texture.  A decode failure is cached as an empty slot, so a broken
    ## file is not retried every frame.
    public editable function ensure(index: int, path: str, mosaic_dim: int) -> bool:
        this.use_clock += 1
        var slot_position: int = -1
        var scan: ptr_uint = 0
        while scan < this.slots.len():
            let entry = this.slots.get(scan) else:
                break
            unsafe:
                if read(entry).index == index:
                    read(entry).last_used = this.use_clock
                    return read(entry).loaded
            scan += 1

        if int<-this.slots.len() < this.capacity:
            this.slots.push(MosaicSlot(
                index = -1,
                texture = zero[rl.Texture2D],
                loaded = false,
                failed = false,
                source_width = 0,
                source_height = 0,
                last_used = 0,
            ))
            slot_position = int<-this.slots.len() - 1
        else:
            slot_position = this.least_recent_slot()

        let slot_ptr = this.slots.get(ptr_uint<-slot_position) else:
            return false
        let was_loaded = unsafe: read(slot_ptr).loaded
        if was_loaded:
            rl.unload_texture(unsafe: read(slot_ptr).texture)
            if this.live_textures > 0:
                this.live_textures -= 1
        unsafe:
            read(slot_ptr).loaded = false
            read(slot_ptr).failed = false
            read(slot_ptr).index = index
            read(slot_ptr).source_width = 0
            read(slot_ptr).source_height = 0
            read(slot_ptr).last_used = this.use_clock

        var image = image_source.load(path)
        defer: rl.unload_image(image)
        if image.width <= 0 or image.height <= 0:
            unsafe:
                read(slot_ptr).failed = true
            return false
        let source_width = image.width
        let source_height = image.height
        let (mosaic_width, mosaic_height) = mosaic.mosaic_size(
            source_width, source_height, mosaic_dim
        )
        if mosaic_width <= 0 or mosaic_height <= 0:
            unsafe:
                read(slot_ptr).failed = true
            return false
        rl.image_resize(image, mosaic_width, mosaic_height)
        # Compressed sources (DDS/KTX/ASTC/PKM/PVR) resize back into their
        # compressed format, where pixel reads are unsupported.  Decompress the
        # real image here, not inside the tone helper, so the pointer stays owned
        # by this frame's `defer: unload_image`.
        if image.format >= int<-rl.PixelFormat.PIXELFORMAT_COMPRESSED_DXT1_RGB:
            rl.image_format(
                image, int<-rl.PixelFormat.PIXELFORMAT_UNCOMPRESSED_R8G8B8A8
            )
        apply_privacy_tone(image)
        let texture = rl.load_texture_from_image(image)
        rl.set_texture_filter(texture, rl.TextureFilter.TEXTURE_FILTER_POINT)
        unsafe:
            read(slot_ptr).texture = texture
            read(slot_ptr).loaded = texture.id != 0u
            read(slot_ptr).source_width = source_width
            read(slot_ptr).source_height = source_height
        let loaded = unsafe: read(slot_ptr).loaded
        if loaded:
            this.live_textures += 1
            return true
        unsafe:
            read(slot_ptr).failed = true
        return false

    function least_recent_slot() -> int:
        var victim: int = 0
        var oldest: int = 0
        var is_first = true
        var index: ptr_uint = 0
        while index < this.slots.len():
            let entry = this.slots.get(index) else:
                break
            unsafe:
                let stamp = read(entry).last_used
                if is_first or stamp < oldest:
                    victim = int<-index
                    oldest = stamp
                    is_first = false
            index += 1
        return victim

    public function source_width(index: int) -> int:
        let entry = this.find(index) else:
            return 0
        unsafe:
            if read(entry).loaded:
                return read(entry).source_width
            return 0

    public function source_height(index: int) -> int:
        let entry = this.find(index) else:
            return 0
        unsafe:
            if read(entry).loaded:
                return read(entry).source_height
            return 0

    ## True when the slot was decoded and failed, so the UI can say "no preview"
    ## instead of showing a decoding placeholder forever.
    public function failed(index: int) -> bool:
        let entry = this.find(index) else:
            return false
        unsafe:
            return read(entry).failed

    public function texture_for(index: int) -> Option[rl.Texture2D]:
        let entry = this.find(index) else:
            return Option[rl.Texture2D].none
        unsafe:
            if read(entry).loaded:
                return Option[rl.Texture2D].some(value = read(entry).texture)
            return Option[rl.Texture2D].none

    function find(index: int) -> ptr[MosaicSlot]?:
        var scan: ptr_uint = 0
        while scan < this.slots.len():
            let entry = this.slots.get(scan) else:
                return null
            unsafe:
                if read(entry).index == index:
                    return entry
            scan += 1
        return null

    ## Unload every mosaic.  Panic and shutdown use this as a GPU wipe.
    public editable function drop_all() -> void:
        var index: ptr_uint = 0
        while index < this.slots.len():
            let entry = this.slots.get(index) else:
                break
            unsafe:
                if read(entry).loaded:
                    rl.unload_texture(read(entry).texture)
                    read(entry).loaded = false
                    read(entry).texture = zero[rl.Texture2D]
                read(entry).failed = false
            index += 1
        this.slots.clear()
        this.use_clock = 0
        this.live_textures = 0

    public editable function release() -> void:
        this.drop_all()
        this.slots.release()

    public function live_count() -> int:
        return this.live_textures


## Replace every pixel of the downscaled image with the fixed duotone ramp.  The
## image is only a few hundred pixels at this point, so the two foreign calls per
## pixel are cheap; the decode and resize still dominate.  `image_draw_pixel`
## only writes into the existing buffer, so the by-value image shares the tone
## result with the caller.  Alpha is removed so a transparent cut-out cannot
## leak a silhouette.
function apply_privacy_tone(image: rl.Image) -> void:
    var y: int = 0
    while y < image.height:
        var x: int = 0
        while x < image.width:
            let source = rl.get_image_color(image, x, y)
            let tone = mosaic.privacy_tone(source.r, source.g, source.b)
            rl.image_draw_pixel(
                image,
                x,
                y,
                rl.Color(r = tone.red, g = tone.green, b = tone.blue, a = 255),
            )
            x += 1
        y += 1
