"""Generate FlowDrop's original geometric brand icon. No external artwork or dependencies."""
from pathlib import Path
import math
import struct
import zlib

TEAL = (8, 115, 105)
WHITE = (255, 255, 255)
# Coordinates in a 100x100 square. Opposing, rounded transfer arrows.
ARROWS = (
    ((26, 35), (74, 35)), ((61, 23), (74, 35)), ((74, 35), (61, 47)),
    ((74, 65), (26, 65)), ((39, 53), (26, 65)), ((26, 65), (39, 77)),
)
STROKE = 8.5
RADIUS = 23


def distance_to_segment(x, y, start, end):
    ax, ay = start
    dx, dy = end[0] - ax, end[1] - ay
    t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
    return math.hypot(x - ax - t * dx, y - ay - t * dy)


def icon_pixels(size):
    """Render antialiased RGBA without using fonts, downloaded art or image libraries."""
    pixels = bytearray()
    for iy in range(size):
        for ix in range(size):
            rgb = [0, 0, 0]
            coverage = 0
            for sy in (.25, .75):
                for sx in (.25, .75):
                    x, y = ((ix + sx) * 100 / size, (iy + sy) * 100 / size)
                    # Rounded-square signed distance, transparent outside.
                    if math.hypot(max(abs(x - 50) - (50 - RADIUS), 0),
                                  max(abs(y - 50) - (50 - RADIUS), 0)) > RADIUS:
                        continue
                    color = WHITE if any(distance_to_segment(x, y, a, b) <= STROKE / 2
                                         for a, b in ARROWS) else TEAL
                    for i, value in enumerate(color):
                        rgb[i] += value
                    coverage += 1
            if coverage:
                pixels.extend((*[round(v / coverage) for v in rgb], round(255 * coverage / 4)))
            else:
                pixels.extend((0, 0, 0, 0))
    return bytes(pixels)


def png(size, pixels):
    def chunk(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
    lines = b"".join(b"\x00" + pixels[i:i + size * 4] for i in range(0, len(pixels), size * 4))
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(lines, 9)) + chunk(b"IEND", b""))


def dib(size, pixels):
    """Traditional BGRA Windows icon bitmap with a transparency mask."""
    pixels_bgra = bytearray()
    stride_mask = ((size + 31) // 32) * 4
    mask = bytearray()
    for y in reversed(range(size)):
        mask_row = bytearray(stride_mask)
        for x in range(size):
            off = (y * size + x) * 4
            r, g, b, a = pixels[off:off + 4]
            pixels_bgra.extend((b, g, r, a))
            if a == 0:
                mask_row[x // 8] |= 0x80 >> (x % 8)
        mask.extend(mask_row)
    header = struct.pack("<IiiHHIIiiII", 40, size, size * 2, 1, 32, 0,
                         len(pixels_bgra), 0, 0, 0, 0)
    return header + pixels_bgra + mask


def ico():
    sizes = (16, 24, 32, 48, 64, 128, 256)
    entries = bytearray()
    images = []
    offset = 6 + 16 * len(sizes)
    for size in sizes:
        pixels = icon_pixels(size)
        data = png(size, pixels) if size == 256 else dib(size, pixels)
        entries.extend(struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32,
                                   len(data), offset))
        images.append(data)
        offset += len(data)
    return struct.pack("<HHH", 0, 1, len(sizes)) + entries + b"".join(images)


def install_brand_icons(app: Path, platform: str):
    if platform == "windows":
        resource = app / "windows/runner/resources/app_icon.ico"
        resource.parent.mkdir(parents=True, exist_ok=True)
        resource.write_bytes(ico())
    elif platform == "android":
        res = app / "android/app/src/main/res"
        for density, size in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96),
                              ("xxhdpi", 144), ("xxxhdpi", 192)):
            folder = res / ("mipmap-" + density)
            folder.mkdir(parents=True, exist_ok=True)
            # The Flutter template uses this exact resource name.
            data = png(size, icon_pixels(size))
            (folder / "ic_launcher.png").write_bytes(data)
            (folder / "ic_launcher_round.png").write_bytes(data)
        drawable = res / "drawable"
        drawable.mkdir(parents=True, exist_ok=True)
        (drawable / "flowdrop_icon_foreground.xml").write_text(
            '<vector xmlns:android="http://schemas.android.com/apk/res/android" '
            'android:width="108dp" android:height="108dp" android:viewportWidth="100" android:viewportHeight="100">\n'
            '    <path android:strokeColor="#FFFFFF" android:strokeWidth="8.5" '
            'android:strokeLineCap="round" android:strokeLineJoin="round" '
            'android:fillColor="#00000000" android:pathData="M26,35 H74 M61,23 L74,35 L61,47 '
            'M74,65 H26 M39,53 L26,65 L39,77" />\n</vector>\n', encoding="utf-8")
        values = res / "values"
        values.mkdir(parents=True, exist_ok=True)
        (values / "flowdrop_icon_colors.xml").write_text(
            '<resources><color name="flowdrop_icon_background">#087369</color></resources>\n',
            encoding="utf-8")
        adaptive = res / "mipmap-anydpi-v26"
        adaptive.mkdir(parents=True, exist_ok=True)
        content = ('<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
                   '    <background android:drawable="@color/flowdrop_icon_background" />\n'
                   '    <foreground android:drawable="@drawable/flowdrop_icon_foreground" />\n'
                   '</adaptive-icon>\n')
        for name in ("ic_launcher", "ic_launcher_round"):
            (adaptive / (name + ".xml")).write_text(content, encoding="utf-8")
    else:
        raise ValueError(f"Unsupported icon platform: {platform}")
