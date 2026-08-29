#!/usr/bin/env python3
from __future__ import annotations

import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "pets" / "zoro" / "spritesheet.webp"
TARGET = ROOT / "pets" / "zoro" / "spritesheet-awaken-row.webp"
PREVIEW = ROOT / "previews" / "zoro-awaken-row-contact-sheet.png"
AWAKEN_SOURCE_CELLS = (
    (0, 0),
    (1, 0),
    (2, 0),
    (3, 0),
    (4, 0),
    (5, 0),
    (0, 1),
    (1, 1),
)

COLS = 8
ROWS = 9
CELL_W = 192
CELL_H = 208


def clamp(value: float, low: int = 0, high: int = 255) -> int:
    return max(low, min(high, int(round(value))))


def alpha_mask(cell: Image.Image) -> Image.Image:
    return cell.getchannel("A").point(lambda a: 255 if a > 20 else 0)


def is_skin(r: int, g: int, b: int, a: int) -> bool:
    return a > 20 and r > 135 and g > 80 and b < 155 and r > g * 0.95


def is_green_cloth(r: int, g: int, b: int, a: int) -> bool:
    return a > 20 and 35 <= g <= 150 and g > r * 1.15 and g > b * 1.1 and r < 95 and b < 100


def is_hair_green(r: int, g: int, b: int, a: int) -> bool:
    return a > 20 and g > 95 and g > r * 1.05 and g > b * 1.08 and r < 175 and b < 165


def is_blade_pixel(r: int, g: int, b: int, a: int) -> bool:
    if a <= 20:
        return False
    bright = r > 105 and g > 105 and b > 105
    neutral = abs(r - g) < 38 and abs(g - b) < 52 and abs(r - b) < 58
    return bright and neutral


def find_face_bbox(cell: Image.Image, sprite_bbox: tuple[int, int, int, int]) -> tuple[int, int, int, int] | None:
    pix = cell.load()
    x0, y0, x1, y1 = sprite_bbox
    h = y1 - y0
    scan_bottom = y0 + int(h * 0.50)

    points: list[tuple[int, int]] = []
    for y in range(y0, min(scan_bottom, CELL_H)):
        for x in range(x0, min(x1, CELL_W)):
            r, g, b, a = pix[x, y]
            if is_skin(r, g, b, a):
                points.append((x, y))

    if len(points) < 20:
        return None

    xs = [p[0] for p in points]
    ys = [p[1] for p in points]
    return min(xs), min(ys), max(xs) + 1, max(ys) + 1


def add_green_aura(base: Image.Image, mask: Image.Image, seed: int) -> Image.Image:
    rng = random.Random(seed)
    bbox = mask.getbbox()
    if not bbox:
        return base

    outer = mask.filter(ImageFilter.MaxFilter(29)).filter(ImageFilter.GaussianBlur(5))
    mid = mask.filter(ImageFilter.MaxFilter(15)).filter(ImageFilter.GaussianBlur(2))

    aura_outer = Image.new("RGBA", base.size, (35, 255, 95, 0))
    aura_outer.putalpha(outer.point(lambda a: min(88, int(a * 0.42))))

    aura_mid = Image.new("RGBA", base.size, (105, 255, 130, 0))
    aura_mid.putalpha(mid.point(lambda a: min(120, int(a * 0.58))))

    lightning = Image.new("RGBA", base.size, (0, 0, 0, 0))
    draw = ImageDraw.Draw(lightning)
    x0, y0, x1, y1 = bbox

    for _ in range(5):
        side = rng.choice(("left", "right", "top"))
        if side == "left":
            start = (max(0, x0 - rng.randint(8, 16)), rng.randint(max(0, y0 - 5), min(CELL_H - 1, y1 + 5)))
            direction = -1
        elif side == "right":
            start = (min(CELL_W - 1, x1 + rng.randint(5, 14)), rng.randint(max(0, y0 - 5), min(CELL_H - 1, y1 + 5)))
            direction = 1
        else:
            start = (rng.randint(max(0, x0 - 8), min(CELL_W - 1, x1 + 8)), max(0, y0 - rng.randint(8, 16)))
            direction = rng.choice((-1, 1))

        points = [start]
        x, y = start
        for _ in range(rng.randint(2, 4)):
            x = clamp(x + direction * rng.randint(5, 15), 0, CELL_W - 1)
            y = clamp(y + rng.choice((-1, 1)) * rng.randint(4, 13), 0, CELL_H - 1)
            points.append((x, y))
        draw.line(points, fill=(92, 255, 115, 170), width=2)
        draw.line(points, fill=(220, 255, 210, 130), width=1)

    out = Image.alpha_composite(aura_outer, aura_mid)
    out = Image.alpha_composite(out, lightning)
    out = Image.alpha_composite(out, base)
    return out


def recolor_torso(cell: Image.Image, sprite_bbox: tuple[int, int, int, int], face_bbox: tuple[int, int, int, int] | None) -> None:
    pix = cell.load()
    x0, y0, x1, y1 = sprite_bbox
    w = x1 - x0
    h = y1 - y0

    torso_x0 = x0 + int(w * 0.24)
    torso_x1 = x0 + int(w * 0.76)
    torso_y0 = (face_bbox[3] + 2) if face_bbox else (y0 + int(h * 0.36))
    torso_y1 = y0 + int(h * 0.72)
    if torso_y1 <= torso_y0:
        return

    changed: list[tuple[int, int]] = []
    for y in range(max(0, torso_y0), min(CELL_H, torso_y1)):
        for x in range(max(0, torso_x0), min(CELL_W, torso_x1)):
            r, g, b, a = pix[x, y]
            if is_green_cloth(r, g, b, a):
                shade = (0.299 * r + 0.587 * g + 0.114 * b) / 95.0
                skin = (230 * shade, 158 * shade, 91 * shade)
                pix[x, y] = (clamp(skin[0], 130, 250), clamp(skin[1], 82, 190), clamp(skin[2], 48, 125), a)
                changed.append((x, y))

    if len(changed) < 12:
        return

    xs = [p[0] for p in changed]
    ys = [p[1] for p in changed]
    cx0, cy0, cx1, cy1 = min(xs), min(ys), max(xs), max(ys)
    draw = ImageDraw.Draw(cell)
    line = (95, 55, 35, 210)
    glow = (250, 205, 125, 115)
    draw.line((cx0 + 2, cy0 + 2, cx1 - 2, cy1 - 3), fill=line, width=1)
    mid_x = (cx0 + cx1) // 2
    draw.line((mid_x, cy0 + 3, mid_x, cy1 - 4), fill=line, width=1)
    rib_y = cy0 + max(5, (cy1 - cy0) // 2)
    draw.line((mid_x - 8, rib_y, mid_x + 8, rib_y), fill=glow, width=1)


def recolor_swords(cell: Image.Image, face_bbox: tuple[int, int, int, int] | None) -> None:
    pix = cell.load()
    for y in range(CELL_H):
        for x in range(CELL_W):
            if face_bbox:
                fx0, fy0, fx1, fy1 = face_bbox
                if fx0 - 2 <= x <= fx1 + 2 and fy0 - 2 <= y <= fy1 + 2:
                    continue

            r, g, b, a = pix[x, y]
            if is_blade_pixel(r, g, b, a):
                shade = (r + g + b) / (3 * 255)
                pix[x, y] = (
                    clamp(105 + 105 * shade),
                    clamp(28 + 44 * shade),
                    clamp(190 + 65 * shade),
                    a,
                )


def add_bandana_and_red_eyes(
    cell: Image.Image,
    sprite_bbox: tuple[int, int, int, int],
    face_bbox: tuple[int, int, int, int] | None,
) -> None:
    if not face_bbox:
        return

    pix = cell.load()
    fx0, fy0, fx1, fy1 = face_bbox
    fw = fx1 - fx0
    fh = fy1 - fy0
    if fw < 12 or fh < 12:
        return

    x0, y0, x1, y1 = sprite_bbox
    sw = x1 - x0
    sh = y1 - y0

    draw = ImageDraw.Draw(cell, "RGBA")
    cap_left = max(0, fx0 - int(fw * 0.18))
    cap_right = min(CELL_W - 1, fx1 + int(fw * 0.16))
    cap_top = max(0, fy0 - int(fh * 0.26))
    cap_front = min(CELL_H - 1, fy0 + int(fh * 0.28))
    cap_mid = (cap_left + cap_right) // 2

    bandana = (1, 1, 2, 255)
    bandana_hi = (31, 34, 34, 210)
    bandana_shadow = (0, 0, 0, 255)

    draw.polygon(
        [
            (cap_left + 8, cap_front),
            (cap_left + int(fw * 0.20), cap_top + 6),
            (cap_mid, cap_top),
            (cap_right - int(fw * 0.20), cap_top + 6),
            (cap_right - 5, cap_front),
            (cap_right - 14, cap_front + 7),
            (cap_left + 14, cap_front + 7),
        ],
        fill=bandana,
    )
    draw.arc(
        (cap_left + 4, cap_top, cap_right - 4, cap_front + 13),
        start=184,
        end=356,
        fill=bandana_hi,
        width=1,
    )
    draw.line((cap_left + 10, cap_front + 6, cap_right - 12, cap_front + 6), fill=bandana_shadow, width=3)
    draw.line((cap_left + 12, cap_front + 5, cap_right - 14, cap_front + 5), fill=bandana_hi, width=1)

    knot_x = cap_right - max(9, fw // 8)
    knot_y = cap_front + 3
    draw.ellipse((knot_x - 4, knot_y - 4, knot_x + 5, knot_y + 5), fill=bandana_shadow)
    draw.polygon(
        [
            (knot_x + 2, knot_y),
            (min(CELL_W - 1, knot_x + 22), knot_y + 4),
            (min(CELL_W - 1, knot_x + 10), knot_y + 13),
        ],
        fill=bandana,
    )
    draw.polygon(
        [
            (knot_x, knot_y + 3),
            (min(CELL_W - 1, knot_x + 16), knot_y + 16),
            (min(CELL_W - 1, knot_x + 3), knot_y + 20),
        ],
        fill=(0, 0, 0, 235),
    )

    eye_y0 = y0 + int(sh * 0.22)
    eye_y1 = y0 + int(sh * 0.47)
    eye_x0 = x0 + int(sw * 0.18)
    eye_x1 = x0 + int(sw * 0.82)
    eye_candidates: list[tuple[int, int]] = []
    for y in range(max(0, eye_y0), min(CELL_H, eye_y1)):
        for x in range(max(0, eye_x0), min(CELL_W, eye_x1)):
            r, g, b, a = pix[x, y]
            if a <= 20:
                continue
            eye_white = r > 185 and g > 175 and b > 140 and abs(r - g) < 55
            if eye_white:
                eye_candidates.append((x, y))

    if not eye_candidates:
        return

    remaining = set(eye_candidates)
    components: list[list[tuple[int, int]]] = []
    while remaining:
        start = remaining.pop()
        stack = [start]
        comp = [start]
        while stack:
            px, py = stack.pop()
            for nx in (px - 1, px, px + 1):
                for ny in (py - 1, py, py + 1):
                    if (nx, ny) in remaining:
                        remaining.remove((nx, ny))
                        stack.append((nx, ny))
                        comp.append((nx, ny))
        components.append(comp)

    open_eye = max(components, key=len)
    draw = ImageDraw.Draw(cell, "RGBA")
    ex0 = min(x for x, _ in open_eye)
    ey0 = min(y for _, y in open_eye)
    ex1 = max(x for x, _ in open_eye)
    ey1 = max(y for _, y in open_eye)
    for x, y in open_eye:
        pix[x, y] = (255, 0, 0, pix[x, y][3])
        draw.point((x - 1, y), fill=(255, 0, 0, 100))
        draw.point((x + 1, y), fill=(255, 0, 0, 100))
    draw.rectangle((ex0 - 1, ey0, ex1 + 1, ey1), outline=(255, 0, 0, 235), width=1)
    draw.line((ex0, ey0 + 1, ex1, ey1 - 1), fill=(255, 0, 0, 220), width=1)


def transform_cell(cell: Image.Image, index: int) -> Image.Image:
    cell = cell.copy()
    mask = alpha_mask(cell)
    bbox = mask.getbbox()
    if not bbox:
        return cell

    face_bbox = find_face_bbox(cell, bbox)
    recolor_torso(cell, bbox, face_bbox)
    recolor_swords(cell, face_bbox)
    add_bandana_and_red_eyes(cell, bbox, face_bbox)
    return add_green_aura(cell, mask, seed=7100 + index)


def build() -> None:
    source = Image.open(SOURCE).convert("RGBA")
    expected = (COLS * CELL_W, ROWS * CELL_H)
    if source.size != expected:
        raise SystemExit(f"Unexpected spritesheet size {source.size}; expected {expected}")

    target = Image.new("RGBA", (source.size[0], source.size[1] + CELL_H), (0, 0, 0, 0))
    target.alpha_composite(source, (0, 0))

    target_y = ROWS * CELL_H
    for col, (source_col, source_row) in enumerate(AWAKEN_SOURCE_CELLS):
        source_x = source_col * CELL_W
        source_y = source_row * CELL_H
        box = (source_x, source_y, source_x + CELL_W, source_y + CELL_H)
        target.alpha_composite(transform_cell(source.crop(box), col), (col * CELL_W, target_y))

    TARGET.parent.mkdir(parents=True, exist_ok=True)
    target.save(TARGET, "WEBP", lossless=True, quality=100, method=6)

    preview_bg = Image.new("RGBA", target.size, (17, 19, 24, 255))
    preview = Image.alpha_composite(preview_bg, target)
    draw = ImageDraw.Draw(preview)
    for x in range(0, target.size[0] + 1, CELL_W):
        draw.line((x, 0, x, target.size[1]), fill=(255, 255, 255, 28), width=1)
    for y in range(0, target.size[1] + 1, CELL_H):
        draw.line((0, y, target.size[0], y), fill=(255, 255, 255, 28), width=1)
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    preview.convert("RGB").save(PREVIEW)


if __name__ == "__main__":
    build()
