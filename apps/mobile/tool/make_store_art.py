"""Google Play listing art: framed phone screenshots (1080 x 1920) and the feature graphic
(1024 x 500), made from screenshots/*.png (flutter test --update-goldens screenshots/shots_test.dart).
Run from apps/mobile:  python3 tool/make_store_art.py"""
from PIL import Image, ImageDraw, ImageFilter, ImageFont

TEAL = (0x1F, 0x6F, 0x78)
DEEP = (0x16, 0x55, 0x5C)
PAPER = (0xF6, 0xF4, 0xEF)
SEMI = 'assets/fonts/Inter-SemiBold.ttf'
REG = 'assets/fonts/Inter-Regular.ttf'

SHOTS = [
    ('home_light', 'Every PDF tool, offline', 'Scan, merge, compress and sign. Your files never leave your phone.'),
    ('merge', 'Merge PDFs in seconds', 'Pick your files, drag them into order, done.'),
    ('organise', 'Reorder, rotate, remove', 'Fix any page of a PDF without a computer.'),
    ('compress', 'Make big PDFs small', 'Text stays sharp. Only the pictures shrink.'),
    ('result', 'Share or save anywhere', 'Send it in any app, or save it to Downloads.'),
    ('home_dark', 'Easy on the eyes', 'Calm colours in light and dark mode.'),
]

def wrap(draw, text, font, width):
    words, lines, line = text.split(), [], ''
    for w in words:
        t = (line + ' ' + w).strip()
        if draw.textlength(t, font=font) <= width:
            line = t
        else:
            lines.append(line)
            line = w
    lines.append(line)
    return lines

def gradient(w, h):
    img = Image.new('RGB', (w, h))
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / h
        d.line([(0, y), (w, y)], fill=tuple(int(TEAL[i] * (1 - t) + DEEP[i] * t) for i in range(3)))
    return img

def framed(name, title, sub, out):
    W, H = 1080, 1920
    img = gradient(W, H)
    d = ImageDraw.Draw(img)
    ft, fs = ImageFont.truetype(SEMI, 76), ImageFont.truetype(REG, 38)
    y = 110
    for line in wrap(d, title, ft, W - 140):
        d.text((W / 2, y), line, font=ft, fill='white', anchor='ma')
        y += 92
    y += 14
    for line in wrap(d, sub, fs, W - 180):
        d.text((W / 2, y), line, font=fs, fill=(225, 240, 238), anchor='ma')
        y += 52
    top = y + 50
    shot = Image.open(f'screenshots/{name}.png').convert('RGB')
    sh = H - top + 60  # runs off the bottom edge
    sw = int(shot.width * (sh / shot.height))
    if sw > 820:
        sw, sh = 820, int(shot.height * 820 / shot.width)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    x = (W - sw) // 2
    r = 44
    mask = Image.new('L', (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, sw, sh], r, fill=255)
    shadow = Image.new('L', (W, H), 0)
    ImageDraw.Draw(shadow).rounded_rectangle([x, top + 16, x + sw, top + sh + 16], r, fill=110)
    shadow = shadow.filter(ImageFilter.GaussianBlur(28))
    img.paste((8, 40, 44), (0, 0), shadow)
    # A thin bezel.
    ImageDraw.Draw(img).rounded_rectangle([x - 10, top - 10, x + sw + 10, top + sh + 10], r + 10, fill=(20, 26, 30))
    img.paste(shot, (x, top), mask)
    img.save(out, quality=95)

def feature(out):
    W, H = 1024, 500
    img = gradient(W, H)
    d = ImageDraw.Draw(img)
    logo = Image.open('assets/images/logo.png').convert('RGBA').resize((230, 230), Image.LANCZOS)
    # A paper card behind the logo so the teal tile stands out on teal.
    d.rounded_rectangle([86, 125, 336, 375], 60, fill=PAPER)
    img.paste(logo, (96, 135), logo)
    d.text((392, 150), 'W3Converter', font=ImageFont.truetype(SEMI, 74), fill='white')
    d.text((396, 250), 'Offline PDF tools', font=ImageFont.truetype(REG, 40), fill=(225, 240, 238))
    d.text((396, 306), 'Scan · Merge · Compress · Sign', font=ImageFont.truetype(REG, 30), fill=(200, 226, 223))
    img.save(out, quality=95)

if __name__ == '__main__':
    for i, (n, t, s) in enumerate(SHOTS, 1):
        framed(n, t, s, f'store/screenshots/{i}-{n.replace("_", "-")}.png')
    feature('store/feature-graphic-1024x500.png')
    print('done')
