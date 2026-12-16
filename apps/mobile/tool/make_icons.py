"""Draws the W3Converter mark: a white page with a folded corner and two turning
arrows (convert) on a teal tile. Writes every icon size the app and store need.
Run from apps/mobile:  pip install cairocffi && python3 tool/make_icons.py .
"""
import math, os, sys
import cairocffi as cairo

TEAL = (0x1F/255, 0x6F/255, 0x78/255)
FOLD = (0xCF/255, 0xE3/255, 0xE1/255)
WHITE = (1, 1, 1)

def page_path(ctx, x0, y0, w, h, r, fold):
    x1, y1 = x0 + w, y0 + h
    ctx.new_path()
    ctx.move_to(x0 + r, y0)
    ctx.line_to(x1 - fold, y0)
    ctx.line_to(x1, y0 + fold)
    ctx.line_to(x1, y1 - r)
    ctx.arc(x1 - r, y1 - r, r, 0, math.pi / 2)
    ctx.line_to(x0 + r, y1)
    ctx.arc(x0 + r, y1 - r, r, math.pi / 2, math.pi)
    ctx.line_to(x0, y0 + r)
    ctx.arc(x0 + r, y0 + r, r, math.pi, 1.5 * math.pi)
    ctx.close_path()

def arrows(ctx, cx, cy, rad, width, head):
    ctx.set_line_width(width)
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    for start, end in ((205, 325), (25, 145)):
        a0, a1 = math.radians(start), math.radians(end)
        ctx.new_path()
        ctx.arc(cx, cy, rad, a0, a1)
        ctx.stroke()
        # Arrowhead at the end, pointing along the clockwise tangent.
        px, py = cx + rad * math.cos(a1), cy + rad * math.sin(a1)
        dx, dy = -math.sin(a1), math.cos(a1)
        nx, ny = -dy, dx
        tip = (px + dx * head * 0.9, py + dy * head * 0.9)
        ctx.new_path()
        ctx.move_to(*tip)
        ctx.line_to(px + nx * head * 0.75 - dx * head * 0.2, py + ny * head * 0.75 - dy * head * 0.2)
        ctx.line_to(px - nx * head * 0.75 - dx * head * 0.2, py - ny * head * 0.75 - dy * head * 0.2)
        ctx.close_path()
        ctx.fill()

def mark(ctx, s, ox=0.0, oy=0.0, mono=False):
    """The page and arrows inside a square of side s at (ox, oy)."""
    x0, y0, w, h = ox + 0.25 * s, oy + 0.17 * s, 0.50 * s, 0.66 * s
    r, fold = 0.06 * s, 0.15 * s
    ctx.set_source_rgb(*WHITE)
    page_path(ctx, x0, y0, w, h, r, fold)
    ctx.fill()
    if not mono:
        # The folded corner.
        ctx.set_source_rgb(*FOLD)
        ctx.new_path()
        ctx.move_to(x0 + w - fold, y0)
        ctx.line_to(x0 + w - fold, y0 + fold - r * 0.4)
        ctx.arc_negative(x0 + w - fold + r * 0.4, y0 + fold - r * 0.4, r * 0.4, math.pi, math.pi / 2)
        ctx.line_to(x0 + w, y0 + fold)
        ctx.close_path()
        ctx.fill()
        ctx.set_source_rgb(*TEAL)
    else:
        ctx.set_operator(cairo.OPERATOR_CLEAR)
        ctx.set_line_width(0.02 * s)
        ctx.new_path()
        ctx.move_to(x0 + w - fold, y0)
        ctx.line_to(x0 + w - fold, y0 + fold)
        ctx.line_to(x0 + w, y0 + fold)
        ctx.stroke()
    arrows(ctx, x0 + w / 2, y0 + h * 0.56, 0.135 * s, 0.05 * s, 0.085 * s)
    ctx.set_operator(cairo.OPERATOR_OVER)

def rounded_tile(ctx, s, radius):
    ctx.set_source_rgb(*TEAL)
    ctx.new_path()
    ctx.arc(s - radius, radius, radius, -math.pi / 2, 0)
    ctx.arc(s - radius, s - radius, radius, 0, math.pi / 2)
    ctx.arc(radius, s - radius, radius, math.pi / 2, math.pi)
    ctx.arc(radius, radius, radius, math.pi, 1.5 * math.pi)
    ctx.close_path()
    ctx.fill()

def surface(size):
    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, size, size)
    return surf, cairo.Context(surf)

def full_icon(size, radius_frac=0.22, square=False):
    surf, ctx = surface(size)
    if square:
        ctx.set_source_rgb(*TEAL); ctx.paint()
    else:
        rounded_tile(ctx, size, size * radius_frac)
    mark(ctx, size)
    return surf

def round_icon(size):
    surf, ctx = surface(size)
    ctx.set_source_rgb(*TEAL)
    ctx.arc(size / 2, size / 2, size / 2, 0, 2 * math.pi); ctx.fill()
    mark(ctx, size * 0.92, size * 0.04, size * 0.04)
    return surf

def adaptive_layer(size, mono=False):
    # 108dp canvas; the visible safe zone is the middle 66dp. Draw the mark in ~64dp.
    surf, ctx = surface(size)
    art = size * 72 / 108
    off = (size - art) / 2
    mark(ctx, art, off, off, mono=mono)
    return surf

def main(out):
    res = os.path.join(out, 'android/app/src/main/res')
    dens = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
    for name, k in dens.items():
        d = os.path.join(res, f'mipmap-{name}')
        os.makedirs(d, exist_ok=True)
        full_icon(round(48 * k)).write_to_png(os.path.join(d, 'ic_launcher.png'))
        round_icon(round(48 * k)).write_to_png(os.path.join(d, 'ic_launcher_round.png'))
        adaptive_layer(round(108 * k)).write_to_png(os.path.join(d, 'ic_launcher_foreground.png'))
        adaptive_layer(round(108 * k), mono=True).write_to_png(os.path.join(d, 'ic_launcher_monochrome.png'))
    os.makedirs(os.path.join(out, 'assets/images'), exist_ok=True)
    full_icon(512).write_to_png(os.path.join(out, 'assets/images/logo.png'))
    os.makedirs(os.path.join(out, 'store'), exist_ok=True)
    # Google Play wants a full square; Play rounds the corners itself.
    full_icon(512, square=True).write_to_png(os.path.join(out, 'store/play-icon-512.png'))
    for s in (24, 48, 96):
        full_icon(s).write_to_png(f'/tmp/w3c_icon_{s}.png')

if __name__ == '__main__':
    main(sys.argv[1])
