import math, os, random, sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 1024          # draw big, then downsample for smooth edges
MINI = len(sys.argv) > 1 and sys.argv[1] == "minimap"   # bolder, simpler version for the minimap button
C = S // 2

def radial(size, inner, outer, center=None, radius=None, power=1.0):
    w, h = size
    cx, cy = center or (w / 2, h / 2)
    r = radius or min(w, h) / 2
    img = Image.new("RGBA", size)
    px = img.load()
    for y in range(h):
        for x in range(w):
            t = min(1.0, math.hypot(x - cx, y - cy) / r) ** power
            px[x, y] = tuple(int(inner[i] + (outer[i] - inner[i]) * t) for i in range(4))
    return img

def linear(size, top, bottom, angle=0):
    w, h = size
    img = Image.new("RGBA", size)
    px = img.load()
    ca, sa = math.cos(math.radians(angle)), math.sin(math.radians(angle))
    for y in range(h):
        for x in range(w):
            t = ((x - w / 2) * sa + (y - h / 2) * ca) / (max(w, h)) + 0.5
            t = max(0, min(1, t))
            px[x, y] = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(4))
    return img

def circle_mask(r, cx=C, cy=C):
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
    return m

def paste_masked(base, layer, mask):
    base.alpha_composite(Image.composite(layer, Image.new("RGBA", (S, S)), mask))

img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# 1. Soft drop shadow
sh = Image.new("RGBA", (S, S))
ImageDraw.Draw(sh).ellipse((40, 60, S - 40, S - 20), fill=(0, 0, 0, 170))
img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(24)))

# 2. Bronze outer ring
R_OUT, R_RING = (470, 385) if MINI else (470, 420)
paste_masked(img, linear((S, S), (250, 214, 140, 255), (110, 62, 20, 255), angle=-20), circle_mask(R_OUT))
paste_masked(img, linear((S, S), (95, 50, 15, 255), (225, 180, 105, 255), angle=-20), circle_mask(R_OUT - 14))
paste_masked(img, linear((S, S), (255, 226, 160, 255), (130, 78, 28, 255), angle=-20), circle_mask(R_OUT - 26))

# 3. Dark inner field (deep teal-navy, WoW UI feel)
paste_masked(img, radial((S, S), (36, 64, 92, 255), (8, 14, 26, 255), center=(C, C - 60), radius=R_RING, power=0.9),
             circle_mask(R_RING))
# subtle inner ring line
d = ImageDraw.Draw(img)
d.ellipse((C - R_RING + 8, C - R_RING + 8, C + R_RING - 8, C + R_RING - 8), outline=(200, 160, 90, 110), width=6)

# 4-6. Pile of gold coins: two coin stacks behind a heaped mound
CX, CY = C - 20, C + 40
pile = Image.new("RGBA", (S, S))


def coin_sprite(rx, ry, th, rot=0):
    w, h = 2 * rx + 8, 2 * ry + th + 8
    im = Image.new("RGBA", (w, h))
    d2 = ImageDraw.Draw(im)
    # edge (the coin's thickness), seen from slightly above
    d2.ellipse((4, 4 + th, 4 + 2 * rx, 4 + 2 * ry + th), fill=(132, 76, 6, 255))
    d2.rectangle((4, 4 + ry, 4 + 2 * rx, 4 + ry + th), fill=(168, 102, 12, 255))
    d2.line((4, 4 + ry + th // 2, 4 + 2 * rx, 4 + ry + th // 2), fill=(214, 150, 40, 255), width=max(2, th // 6))
    # face
    face = ImageDraw.Draw(m := Image.new("L", (w, h)))
    face.ellipse((4, 4, 4 + 2 * rx, 4 + 2 * ry), fill=255)
    paste_masked(im, linear((w, h), (255, 238, 156, 255), (200, 128, 18, 255), angle=-25), m)
    d2 = ImageDraw.Draw(im)
    ix, iy = int(rx * 0.16), int(ry * 0.16)
    d2.ellipse((4 + ix, 4 + iy, 4 + 2 * rx - ix, 4 + 2 * ry - iy), outline=(176, 108, 14, 230), width=4)
    ix2, iy2 = int(rx * 0.22), int(ry * 0.22)
    d2.ellipse((4 + ix2, 4 + iy2, 4 + 2 * rx - ix2, 4 + 2 * ry - iy2), outline=(255, 244, 186, 150), width=3)
    hl = Image.new("RGBA", (w, h))
    ImageDraw.Draw(hl).ellipse((4 + rx * 0.35, 4 + ry * 0.2, 4 + rx * 1.1, 4 + ry * 0.75), fill=(255, 255, 240, 120))
    paste_masked(im, hl.filter(ImageFilter.GaussianBlur(6)), m)
    if rot:
        im = im.rotate(rot, expand=True, resample=Image.BICUBIC)
    return im


def put(sprite, x, y):
    pile.alpha_composite(sprite, (int(x - sprite.width / 2), int(y - sprite.height / 2)))


rnd = random.Random(7)
RX, RY, TH = (150, 58, 32) if MINI else (92, 36, 20)

# soft shadow under the whole pile
shadow = Image.new("RGBA", (S, S))
ImageDraw.Draw(shadow).ellipse((CX - 330, CY + 120, CX + 320, CY + 250), fill=(0, 0, 0, 200))
pile.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(22)))

# stacks behind the mound
STACKS = ((CX - 175, CY + 10, 5), (CX + 165, CY - 30, 7)) if MINI else ((CX - 190, CY + 10, 9), (CX + 175, CY - 20, 12))
for sx, sy, n in STACKS:
    for k in range(n):
        put(coin_sprite(RX, RY, TH), sx + rnd.randint(-6, 6), sy - k * (TH + 2))

# the mound: wide bottom layers first, narrower and higher layers on top,
# back coins (higher on screen) before front ones
if MINI:
    layers = [(230, 150, 7), (170, 95, 5), (100, 40, 3), (30, -10, 1)]
else:
    layers = [(300, 160, 16), (255, 122, 14), (205, 84, 11), (155, 46, 9), (105, 8, 6), (60, -30, 4), (20, -66, 2)]
for spread, base, n in layers:
    coins = [(CX + rnd.uniform(-spread, spread), CY + base + rnd.uniform(-22, 22)) for _ in range(n)]
    for x, y in sorted(coins, key=lambda c: c[1]):
        put(coin_sprite(RX, RY, TH, rot=rnd.uniform(-14, 14)), x, y)

# two coins tipped up against the heap
if MINI:
    put(coin_sprite(RX, RY, TH, rot=4), CX, CY - 50)
else:
    put(coin_sprite(RX, RY + 26, TH, rot=-28), CX - 130, CY + 50)
    put(coin_sprite(RX, RY + 30, TH, rot=24), CX + 85, CY + 10)
    put(coin_sprite(RX, RY, TH, rot=4), CX - 5, CY - 84)

# keep the pile inside the dark field
paste_masked(img, pile, circle_mask(R_RING - 6))
d = ImageDraw.Draw(img)

# 6b. CraftProfit's hammer coin standing in the pile, with a few coins in front of it
HX, HY, R_COIN = C - 22, C - 40, 205
coin_shadow = Image.new("RGBA", (S, S))
ImageDraw.Draw(coin_shadow).ellipse((HX - R_COIN + 10, HY - R_COIN + 24, HX + R_COIN + 10, HY + R_COIN + 24), fill=(0, 0, 0, 170))
img.alpha_composite(coin_shadow.filter(ImageFilter.GaussianBlur(14)))
paste_masked(img, linear((S, S), (255, 236, 150, 255), (176, 106, 14, 255), angle=-25), circle_mask(R_COIN, HX, HY))
paste_masked(img, linear((S, S), (168, 98, 10, 255), (255, 228, 130, 255), angle=-25), circle_mask(R_COIN - 18, HX, HY))
paste_masked(img, radial((S, S), (255, 222, 110, 255), (214, 146, 30, 255), center=(HX - 50, HY - 60), radius=R_COIN, power=1.2),
             circle_mask(R_COIN - 28, HX, HY))
d = ImageDraw.Draw(img)
for k in range(40):
    a_ = 2 * math.pi * k / 40
    x, y = HX + math.cos(a_) * (R_COIN - 9), HY + math.sin(a_) * (R_COIN - 9)
    d.ellipse((x - 4, y - 4, x + 4, y + 4), fill=(255, 240, 180, 200))
ham = Image.new("RGBA", (S, S))
hd = ImageDraw.Draw(ham)
k = 0.68   # CraftProfit's hammer, scaled to this coin
hd.rounded_rectangle((C - 26 * k, C - 90 * k, C + 26 * k, C + 230 * k), radius=int(24 * k), fill=(255, 255, 255, 255))
hd.rounded_rectangle((C - 150 * k, C - 190 * k, C + 150 * k, C - 70 * k), radius=int(30 * k), fill=(255, 255, 255, 255))
hd.polygon([(C + 150 * k, C - 175 * k), (C + 210 * k, C - 150 * k), (C + 210 * k, C - 110 * k), (C + 150 * k, C - 85 * k)],
           fill=(255, 255, 255, 255))
ham = ham.rotate(38, resample=Image.BICUBIC, center=(C, C), translate=(HX - C - 4, HY - C + 20))
hm = ham.split()[3]
paste_masked(img, Image.new("RGBA", (S, S), (110, 60, 5, 230)), ImageChops.offset(hm, 7, 8))
paste_masked(img, Image.new("RGBA", (S, S), (255, 248, 200, 220)), ImageChops.offset(hm, -5, -6))
paste_masked(img, linear((S, S), (196, 124, 18, 255), (150, 86, 8, 255), angle=-25), hm)
shine = Image.new("RGBA", (S, S))
ImageDraw.Draw(shine).ellipse((HX - 150, HY - 175, HX + 30, HY - 80), fill=(255, 255, 255, 90))
paste_masked(img, shine.filter(ImageFilter.GaussianBlur(22)), circle_mask(R_COIN - 28, HX, HY))
front = Image.new("RGBA", (S, S))
pile = front
for x, y, rot in ((CX - 175, CY + 150, -10), (CX - 60, CY + 178, 6), (CX + 70, CY + 165, -4), (CX + 180, CY + 140, 12)):
    put(coin_sprite(RX, RY, TH, rot=rot), x, y)
paste_masked(img, front, circle_mask(R_RING - 6))
d = ImageDraw.Draw(img)

# 7. Green profit arrow badge, lower right (full icon only; the minimap button keeps just the pile)
if not MINI:
    BX, BY, BR = C + 255, C + 250, 150
    badge_sh = Image.new("RGBA", (S, S))
    ImageDraw.Draw(badge_sh).ellipse((BX - BR + 6, BY - BR + 16, BX + BR + 6, BY + BR + 16), fill=(0, 0, 0, 170))
    img.alpha_composite(badge_sh.filter(ImageFilter.GaussianBlur(12)))
    paste_masked(img, linear((S, S), (255, 230, 160, 255), (120, 70, 20, 255), angle=-20), circle_mask(BR, BX, BY))
    paste_masked(img, radial((S, S), (90, 220, 90, 255), (16, 110, 30, 255), center=(BX - 40, BY - 50), radius=BR, power=1.0),
                 circle_mask(BR - 18, BX, BY))
    pin = Image.new("RGBA", (S, S))
    pd = ImageDraw.Draw(pin)
    pd.ellipse((BX - 62, BY - 100, BX + 62, BY + 24), fill=(255, 255, 255, 255))
    pd.polygon([(BX - 54, BY - 20), (BX + 54, BY - 20), (BX, BY + 98)], fill=(255, 255, 255, 255))
    pd.ellipse((BX - 24, BY - 62, BX + 24, BY - 14), fill=(0, 0, 0, 0))
    pm = pin.split()[3]
    paste_masked(img, Image.new("RGBA", (S, S), (0, 60, 10, 200)), ImageChops.offset(pm, 5, 7))
    paste_masked(img, Image.new("RGBA", (S, S), (250, 255, 240, 255)), pm)
    # badge shine
    bs = Image.new("RGBA", (S, S))
    ImageDraw.Draw(bs).ellipse((BX - 110, BY - 130, BX + 20, BY - 60), fill=(255, 255, 255, 80))
    paste_masked(img, bs.filter(ImageFilter.GaussianBlur(14)), circle_mask(BR - 18, BX, BY))

# 8. Sparkles on the top of the pile and the field
def sparkle(draw, x, y, r, w):
    draw.polygon([(x, y - r), (x + w, y - w), (x + r, y), (x + w, y + w), (x, y + r), (x - w, y + w), (x - r, y), (x - w, y - w)],
                 fill=(255, 255, 235, 255))
sp = Image.new("RGBA", (S, S))
sparkle(ImageDraw.Draw(sp), CX + 40, CY - 120, 70, 14)
img.alpha_composite(sp.filter(ImageFilter.GaussianBlur(2)))
sp2 = Image.new("RGBA", (S, S))
sparkle(ImageDraw.Draw(sp2), C - 300, C - 250, 34, 8)
img.alpha_composite(sp2.filter(ImageFilter.GaussianBlur(1)))

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)))
MEDIA = os.path.join(OUT, "..", "ProfitHound", "Media")
if MINI:
    # 64x64: the minimap button shows it at about 31 pixels
    img.resize((64, 64), Image.LANCZOS).save(os.path.join(MEDIA, "MinimapIcon.tga"), compression=None)
    img.save(os.path.join(OUT, "MinimapIcon-1024.png"))
else:
    img.save(os.path.join(OUT, "Icon-1024.png"))
    # 32-bit uncompressed TGA with alpha, origin top-left
    img.resize((128, 128), Image.LANCZOS).save(os.path.join(MEDIA, "Icon.tga"), compression=None)

# preview sheet: dark UI background at the sizes the game uses
sheet = Image.new("RGBA", (128 + 64 + 32 + 20 + 120, 160), (24, 20, 16, 255))
x = 10
for sz in (128, 64, 31, 20):
    t = img.resize((sz, sz), Image.LANCZOS)
    sheet.alpha_composite(t, (x, 16 + (128 - sz) // 2))
    x += sz + 24
sheet = sheet.resize((sheet.width * 2, sheet.height * 2), Image.NEAREST)
sheet.save(os.path.join(OUT, ("minimap" if MINI else "icon") + "-preview.png"))
print("ok")
