"""Regenerates every platform's launcher icon from the AppIcons artwork.

The artwork is a rounded tile on a white square. That white is removed:
Windows, web and older Android get the tile on transparency; iOS, maskable web
and adaptive Android icons, which the system rounds itself, get the tile's
green carried out to the edges.

Requires: pip install pillow numpy
Usage:    python scripts/generate_app_icons.py
"""

import struct
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "apps" / "restaurant_app"
SOURCE = ROOT / "AppIcons" / "AppIcon.icon" / "Assets" / "icon.png"
SIZE = 1024


def load_tile() -> Image.Image:
    """The tile alone, filling a SIZE square, with transparent corners."""
    art = Image.open(SOURCE).convert("RGB")
    near_white = art.convert("L").point(lambda v: 255 if v > 150 else 0)
    # Only white connected to the corners is frame; the fork and plate stay.
    w, h = near_white.size
    for corner in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]:
        if near_white.getpixel(corner) == 255:
            ImageDraw.floodfill(near_white, corner, 128)
    mask = near_white.point(lambda v: 0 if v == 128 else 255)
    # Step inside the blended edge so no pale outline is left.
    mask = mask.filter(ImageFilter.MinFilter(7)).filter(ImageFilter.GaussianBlur(1))
    box = mask.point(lambda v: 255 if v > 127 else 0).getbbox()
    art.putalpha(mask)
    return art.crop(box).resize((SIZE, SIZE), Image.Resampling.LANCZOS)


def full_bleed(tile: Image.Image, scale: float = 1.0) -> Image.Image:
    """An opaque square with the tile at `scale`, its edge colour continued."""
    pixels = np.asarray(tile)
    solid = pixels[..., 3] >= 250
    centre = (SIZE - 1) / 2
    ys, xs = np.mgrid[0:SIZE, 0:SIZE]
    dx, dy = (xs - centre) / scale, (ys - centre) / scale
    out = np.zeros((SIZE, SIZE, 3), np.uint8)
    todo = np.ones((SIZE, SIZE), bool)
    # Walk each outside pixel toward the centre until it meets the tile.
    for factor in np.linspace(1, 0.3, 700):
        x = np.rint(centre + dx * factor).astype(int)
        y = np.rint(centre + dy * factor).astype(int)
        inside = (x >= 0) & (x < SIZE) & (y >= 0) & (y < SIZE)
        hit = todo & inside & solid[y.clip(0, SIZE - 1), x.clip(0, SIZE - 1)]
        out[hit] = pixels[y[hit], x[hit], :3]
        todo &= ~hit
        if not todo.any():
            break
    base = Image.fromarray(out).filter(ImageFilter.GaussianBlur(6))
    inner = tile.resize((round(SIZE * scale),) * 2, Image.Resampling.LANCZOS)
    offset = (SIZE - inner.width) // 2
    base.paste(inner, (offset, offset), inner)
    return base


def save(image: Image.Image, size: int, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.resize((size, size), Image.Resampling.LANCZOS).save(path, optimize=True)


def save_ico(image: Image.Image, path: Path) -> None:
    """Classic 32-bit bitmap entries, which every part of Windows can show.

    Pillow's own .ico files hold PNG entries; Explorer can draw those blank.
    """
    sizes = (256, 128, 64, 48, 32, 24, 16)
    entries, blobs = b"", b""
    offset = 6 + 16 * len(sizes)
    for size in sizes:
        icon = image.resize((size, size), Image.Resampling.LANCZOS)
        flipped = icon.transpose(Image.Transpose.FLIP_TOP_BOTTOM)
        pixels = flipped.tobytes("raw", "BGRA")
        # One bit per pixel, 1 = see-through, each row padded to 4 bytes.
        alpha = np.asarray(flipped)[..., 3]
        bits = np.packbits(alpha == 0, axis=1)
        row = (size + 31) // 32 * 4
        mask = np.pad(bits, ((0, 0), (0, row - bits.shape[1]))).tobytes()
        header = struct.pack(
            "<IiiHHIIiiII", 40, size, size * 2, 1, 32, 0, len(pixels) + len(mask),
            0, 0, 0, 0,
        )
        blob = header + pixels + mask
        entries += struct.pack(
            "<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(blob), offset
        )
        offset += len(blob)
        blobs += blob
    path.write_bytes(struct.pack("<HHH", 0, 1, len(sizes)) + entries + blobs)


def main() -> None:
    tile = load_tile()
    square = full_bleed(tile)
    save(tile, SIZE, APP / "assets/app_icons/app_icon.png")

    res = APP / "android/app/src/main/res"
    # An adaptive layer is 108dp of which the launcher shows the middle 72dp.
    adaptive = full_bleed(tile, 72 / 108)
    for density, factor in {
        "mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4,
    }.items():
        folder = res / f"mipmap-{density}"
        save(tile, round(48 * factor), folder / "ic_launcher.png")
        save(adaptive, round(108 * factor), folder / "ic_launcher_foreground.png")

    for path in (APP / "ios/Runner/Assets.xcassets/AppIcon.appiconset").glob("*.png"):
        points, scale = path.stem.removeprefix("Icon-App-").split("@")
        pixels = float(points.split("x")[0]) * int(scale.removesuffix("x"))
        save(square, round(pixels), path)

    web = APP / "web"
    save(tile, 32, web / "favicon.png")
    save(square, 180, web / "icons/apple-touch-icon.png")
    for size in (192, 512):
        save(tile, size, web / f"icons/Icon-{size}.png")
        save(square, size, web / f"icons/Icon-maskable-{size}.png")

    save_ico(tile, APP / "windows/runner/resources/app_icon.ico")
    print("App icons regenerated.")


if __name__ == "__main__":
    main()
