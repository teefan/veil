#!/usr/bin/env python3
"""Generate the PeekTea demo folder.

The images are deliberately abstract: large words on gradients so a mosaic is
recognizably a scene without being readable.  PIL and the system Inter font are
used when available; the fallback is a set of gradients with no text.
"""

from __future__ import annotations

import argparse
import math
import sys
from pathlib import Path

try:
    from PIL import Image, ImageDraw, ImageFont
except ImportError:  # pragma: no cover - dev-only helper
    Image = None


PALETTE = [
    ("calm", (18, 42, 38), (44, 122, 104)),
    ("city", (16, 24, 48), (54, 84, 156)),
    ("market", (48, 32, 12), (164, 104, 36)),
    ("coast", (10, 34, 52), (46, 128, 160)),
    ("night", (22, 16, 38), (80, 54, 122)),
    ("garden", (24, 36, 18), (86, 140, 54)),
    ("paper", (38, 36, 32), (142, 132, 112)),
]


def font(size: int):
    candidates = [
        Path("/usr/share/fonts/inter/Inter-Black.ttf"),
        Path.home() / ".local/share/fonts/Inter/Inter-Black.ttf",
        Path("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"),
    ]
    for candidate in candidates:
        if candidate.is_file():
            return ImageFont.truetype(str(candidate), size)
    return ImageFont.load_default()


def gradient(width: int, height: int, start, end):
    image = Image.new("RGB", (width, height))
    pixels = image.load()
    for y in range(height):
        t = y / max(1, height - 1)
        row = (
            int(start[0] + (end[0] - start[0]) * t),
            int(start[1] + (end[1] - start[1]) * t),
            int(start[2] + (end[2] - start[2]) * t),
        )
        for x in range(width):
            # A soft diagonal lift keeps the mosaic from being flat bands.
            lift = int(24 * math.sin((x / width) * math.pi * 2.0) * (1.0 - t))
            pixels[x, y] = tuple(max(0, min(255, c + lift)) for c in row)
    return image


def make_image(path: Path, label: str, start, end, index: int, orientation: int):
    width, height = 1200, 800
    image = gradient(width, height, start, end)
    draw = ImageDraw.Draw(image, "RGBA")
    # A few large blocks give the mosaic structure.
    for i in range(4):
        x = 80 + i * 260
        y = 120 + (i % 2) * 360
        draw.rounded_rectangle(
            (x, y, x + 200, y + 180),
            radius=24,
            fill=(255, 255, 255, 34 + i * 8),
        )
    face = font(150)
    text = f"{label.upper()} {index}"
    bbox = draw.textbbox((0, 0), text, font=face)
    tw = bbox[2] - bbox[0]
    th = bbox[3] - bbox[1]
    draw.text(
        ((width - tw) / 2, (height - th) / 2 - bbox[1]),
        text,
        font=face,
        fill=(255, 255, 255, 235),
    )
    if orientation and path.suffix.lower() in (".jpg", ".jpeg"):
        exif = Image.Exif()
        exif[0x0112] = orientation
        image.save(path, exif=exif)
    else:
        image.save(path)


def fallback(path: Path, start, end):
    width, height = 1200, 800
    data = bytearray()
    for y in range(height):
        t = y / max(1, height - 1)
        row = bytes(int(start[c] + (end[c] - start[c]) * t) for c in range(3))
        data.extend(row * width)
    # Minimal uncompressed-ish PNG writer via zlib.
    import struct
    import zlib

    def chunk(kind: bytes, payload: bytes) -> bytes:
        return (
            struct.pack(">I", len(payload))
            + kind
            + payload
            + struct.pack(">I", zlib.crc32(kind + payload) & 0xFFFFFFFF)
        )

    raw = bytearray()
    stride = width * 3
    for y in range(height):
        raw.append(0)
        raw.extend(data[y * stride : (y + 1) * stride])
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    path.write_bytes(png)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    parser.add_argument("--count", type=int, default=7)
    parser.add_argument(
        "--formats",
        default="png",
        help="comma-separated image extensions, cycled per image "
        "(default: png; Pillow is required for non-PNG)",
    )
    parser.add_argument(
        "--orientation",
        type=int,
        default=0,
        choices=range(1, 9),
        help="EXIF orientation tag for JPEG output (1-8; default: none)",
    )
    args = parser.parse_args()
    formats = [value.strip().lower().lstrip(".") for value in args.formats.split(",")]
    formats = [value for value in formats if value]
    if not formats:
        parser.error("--formats needs at least one extension")
    if args.orientation and not any(value in ("jpg", "jpeg") for value in formats):
        parser.error("--orientation requires a JPEG format")
    if Image is None and any(value != "png" for value in formats):
        print(
            "make-demo-images: Pillow is required for non-PNG formats",
            file=sys.stderr,
        )
        return 1
    args.folder.mkdir(parents=True, exist_ok=True)
    for index in range(args.count):
        label, start, end = PALETTE[index % len(PALETTE)]
        extension = formats[index % len(formats)]
        path = args.folder / f"{index + 1:02d}_{label}.{extension}"
        if Image is None:
            fallback(path, start, end)
        else:
            make_image(path, label, start, end, index + 1, args.orientation)
    print(f"wrote {args.count} demo images to {args.folder}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
