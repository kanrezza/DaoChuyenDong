"""Vẽ biểu tượng Đảo Chuyển Động (1024×1024) theo khung biểu tượng macOS.

Ý tưởng "notch nở ra": đúng dáng notch của app (vai cong lõm, góc dưới bo tròn) thả xuống từ mép trên,
đang hiện nhạc (bìa đĩa, tên bài, sóng nhạc), trên nền chuyển màu cam → hồng → tím.

Vẽ lại (chỉ cần khi muốn đổi biểu tượng; bản đã vẽ nằm sẵn trong Support/):
    pip3 install cairocffi pillow
    python3 scripts/draw-icon.py
Ghi ra Support/AppIcon.png (1024×1024) và Support/AppIcon.icns (bundle.sh chép vào app).
"""
import io
import math
import os

import cairocffi as cairo
from PIL import Image, ImageFilter

SIZE = 1024
BODY = 824            # thân biểu tượng macOS: 824×824, cách mép 100
O = (SIZE - BODY) / 2


def squircle(ctx, x=O, y=O, w=BODY, h=BODY, n=5.0, steps=720):
    """Hình vuông bo kiểu Apple (siêu elip)."""
    cx, cy, a, b = x + w / 2, y + h / 2, w / 2, h / 2
    for i in range(steps + 1):
        t = 2 * math.pi * i / steps
        ct, st = math.cos(t), math.sin(t)
        px = cx + a * math.copysign(abs(ct) ** (2 / n), ct)
        py = cy + b * math.copysign(abs(st) ** (2 / n), st)
        (ctx.move_to if i == 0 else ctx.line_to)(px, py)
    ctx.close_path()


def rrect(ctx, x, y, w, h, r):
    ctx.new_sub_path()
    ctx.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    ctx.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    ctx.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    ctx.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    ctx.close_path()


def notch(ctx, cx, top, w, h, shoulder, bottom):
    """Dáng notch của app (NotchShape): vai cong lõm nối vào mép trên, hai góc dưới bo tròn."""
    x0, x1 = cx - w / 2 - shoulder, cx + w / 2 + shoulder
    y1 = top + h
    ctx.move_to(x0, top - 2)
    ctx.line_to(x0, top)
    ctx.curve_to(x0 + shoulder * 0.55, top, x0 + shoulder, top + shoulder * 0.45, x0 + shoulder, top + shoulder)
    ctx.line_to(x0 + shoulder, y1 - bottom)
    ctx.curve_to(x0 + shoulder, y1 - bottom * 0.45, x0 + shoulder + bottom * 0.45, y1, x0 + shoulder + bottom, y1)
    ctx.line_to(x1 - shoulder - bottom, y1)
    ctx.curve_to(x1 - shoulder - bottom * 0.45, y1, x1 - shoulder, y1 - bottom * 0.45, x1 - shoulder, y1 - bottom)
    ctx.line_to(x1 - shoulder, top + shoulder)
    ctx.curve_to(x1 - shoulder, top + shoulder * 0.45, x1 - shoulder * 0.55, top, x1, top)
    ctx.line_to(x1, top - 2)
    ctx.close_path()


def rgb(value, alpha=1.0):
    value = value.lstrip("#")
    return tuple(int(value[i:i + 2], 16) / 255 for i in (0, 2, 4)) + (alpha,)


def linear(x0, y0, x1, y1, stops):
    g = cairo.LinearGradient(x0, y0, x1, y1)
    for offset, color in stops:
        g.add_color_stop_rgba(offset, *(rgb(color) if isinstance(color, str) else color))
    return g


def layer():
    surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, SIZE, SIZE)
    ctx = cairo.Context(surface)
    ctx.set_antialias(cairo.ANTIALIAS_BEST)
    return surface, ctx


def to_pil(surface):
    buf = io.BytesIO()
    surface.write_to_png(buf)
    buf.seek(0)
    return Image.open(buf).convert("RGBA")


def draw():
    # Nền: cam → hồng → tím, sáng nhẹ ở trên.
    s, c = layer()
    c.set_source(linear(O, O, O + BODY, O + BODY, [(0, "#FF8A4C"), (0.5, "#FF3E7A"), (1, "#7B3BFF")]))
    c.paint()
    top_light = linear(0, O, 0, O + BODY * 0.6, [(0, (1, 1, 1, 0.14)), (1, (1, 1, 1, 0))])
    c.set_source(top_light)
    c.paint()
    image = to_pil(s)

    cx, top, w, h, shoulder, bottom = SIZE / 2, O, 500, 352, 50, 118

    # Bóng mờ dưới notch.
    s, c = layer()
    notch(c, cx, top + 20, w, h, shoulder, bottom)
    c.set_source_rgba(0.14, 0.0, 0.18, 0.5)
    c.fill()
    image.alpha_composite(to_pil(s).filter(ImageFilter.GaussianBlur(30)))

    s, c = layer()
    notch(c, cx, top, w, h, shoulder, bottom)
    c.set_source_rgba(*rgb("#050506"))
    c.fill()

    # Đang phát: bìa đĩa, hai dòng chữ, sóng nhạc.
    art = 128
    ax, ay = cx - w / 2 + 40, top + 168
    rrect(c, ax, ay, art, art, 30)
    c.set_source(linear(ax, ay, ax + art, ay + art, [(0, "#FFC14D"), (1, "#FF4F8B")]))
    c.fill()
    tx = ax + art + 30
    rrect(c, tx, ay + 26, 170, 26, 13)
    c.set_source_rgba(1, 1, 1, 0.92)
    c.fill()
    rrect(c, tx, ay + 74, 112, 22, 11)
    c.set_source_rgba(1, 1, 1, 0.4)
    c.fill()
    heights = (34, 62, 44, 74)
    bar, gap = 13, 10
    bx = cx + w / 2 - 40 - (len(heights) * bar + (len(heights) - 1) * gap)
    for i, bar_height in enumerate(heights):
        rrect(c, bx + i * (bar + gap), ay + art / 2 - bar_height / 2, bar, bar_height, bar / 2)
        c.set_source_rgba(*rgb("#36E2B4"))
        c.fill()
    image.alpha_composite(to_pil(s))

    # Cắt theo thân, thêm viền sáng mảnh.
    s, c = layer()
    squircle(c)
    c.set_source_rgba(1, 1, 1, 1)
    c.fill()
    mask = to_pil(s).getchannel("A")
    body = Image.new("RGBA", image.size, (0, 0, 0, 0))
    body.paste(image, (0, 0), mask)
    s, c = layer()
    squircle(c, O + 1, O + 1, BODY - 2, BODY - 2)
    c.set_source_rgba(1, 1, 1, 0.16)
    c.set_line_width(2)
    c.stroke()
    body.alpha_composite(to_pil(s))

    # Bóng đổ dưới thân, như biểu tượng macOS.
    shadow = Image.new("RGBA", body.size, (0, 0, 0, 0))
    shadow.putalpha(body.getchannel("A").point(lambda v: int(v * 0.3)))
    shadow = shadow.filter(ImageFilter.GaussianBlur(14))
    canvas = Image.new("RGBA", body.size, (0, 0, 0, 0))
    canvas.alpha_composite(shadow, (0, 12))
    canvas.alpha_composite(body)
    return canvas


if __name__ == "__main__":
    support = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Support")
    os.makedirs(support, exist_ok=True)
    icon = draw()
    icon.save(os.path.join(support, "AppIcon.png"))
    # Pillow tự tạo đủ các cỡ 16–1024 (cả bản @2x) trong file .icns.
    icon.save(os.path.join(support, "AppIcon.icns"), format="ICNS")
    print("Đã ghi Support/AppIcon.png và Support/AppIcon.icns")
