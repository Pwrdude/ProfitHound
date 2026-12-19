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

# 4-6. The Profit Hound: a sitting hound with a gold hammer and gold coins tattooed
# on its shoulder and side, drawn as SVG and rendered with rsvg-convert.
import subprocess, tempfile
DOG_SVG = """<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs>
  <linearGradient id="fur" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="#dfa463"/><stop offset="1" stop-color="#94592a"/></linearGradient>
  <linearGradient id="furDark" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="#b9783d"/><stop offset="1" stop-color="#7a4520"/></linearGradient>
  <linearGradient id="ear" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="#7d4520"/><stop offset="1" stop-color="#4e2810"/></linearGradient>
  <linearGradient id="gold" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="#fff0a8"/><stop offset="0.5" stop-color="#f3c548"/><stop offset="1" stop-color="#b9780f"/></linearGradient>
  <clipPath id="skin">
    <path d="M330 500 C300 600 300 720 330 820 L560 840 C640 860 740 840 760 760 C780 660 720 560 640 500 C580 450 480 420 400 440 C360 450 340 470 330 500 Z"/>
    <ellipse cx="650" cy="735" rx="122" ry="106"/>
  </clipPath>
</defs>
<g stroke="#2a170a" stroke-width="8" stroke-linejoin="round" stroke-linecap="round">
  <!-- tail -->
  <path d="M745 690 C800 650 832 600 846 540 C850 522 832 516 824 534 C808 586 782 626 732 662 Z" fill="url(#furDark)"/>
  <!-- far front leg and paw -->
  <path d="M432 600 C446 586 478 586 488 600 L486 852 L434 852 Z" fill="url(#furDark)" stroke="none"/>
  <path d="M434 700 L434 852 M487 680 L486 852" fill="none"/>
  <ellipse cx="468" cy="866" rx="46" ry="20" fill="#a8693a"/>
  <!-- body -->
  <path d="M330 500 C300 600 300 720 330 820 L560 840 C640 860 740 840 760 760 C780 660 720 560 640 500 C580 450 480 420 400 440 C360 450 340 470 330 500 Z" fill="url(#fur)"/>
  <!-- haunch -->
  <ellipse cx="650" cy="735" rx="122" ry="106" fill="url(#fur)"/>
  <ellipse cx="604" cy="852" rx="74" ry="26" fill="#b57843"/>
</g>
<!-- light chest -->
<ellipse cx="352" cy="620" rx="50" ry="135" fill="#f0cf9c" opacity="0.85" clip-path="url(#skin)"/>
<!-- tattoos: gold ink with dark linework, on the skin -->
<g stroke="#3d2405" stroke-width="7" stroke-linejoin="round" opacity="0.96">
  <g transform="rotate(-38 532 650)">
    <rect x="519" y="600" width="26" height="190" rx="12" fill="url(#gold)"/>
    <rect x="456" y="548" width="152" height="62" rx="16" fill="url(#gold)"/>
    <path d="M608 556 L640 568 L640 590 L608 602 Z" fill="url(#gold)"/>
    <line x1="470" y1="579" x2="594" y2="579" stroke="#fff6c8" stroke-width="5" opacity="0.7"/>
  </g>
  <g fill="url(#gold)">
    <circle cx="622" cy="548" r="38"/><circle cx="420" cy="548" r="30"/><circle cx="566" cy="776" r="32"/>
  </g>
  <g fill="none" stroke="#7a4c0c" stroke-width="4">
    <circle cx="622" cy="548" r="25"/><circle cx="420" cy="548" r="19"/><circle cx="566" cy="776" r="20"/>
  </g>
  <g fill="#fff6c8" stroke="none" opacity="0.8">
    <ellipse cx="612" cy="536" rx="10" ry="6"/><ellipse cx="413" cy="539" rx="8" ry="5"/><ellipse cx="558" cy="766" rx="8" ry="5"/>
  </g>
</g>
<g stroke="#2a170a" stroke-width="8" stroke-linejoin="round" stroke-linecap="round">
  <!-- thigh line -->
  <path d="M560 690 C600 640 690 630 740 680" fill="none" stroke-width="6" opacity="0.6"/>
  <!-- near front leg and paw -->
  <path d="M350 560 C360 540 408 540 416 560 L412 852 L354 852 Z" fill="url(#fur)" stroke="none"/>
  <path d="M354 852 L352 690 M412 852 L414 720" fill="none"/>
  <ellipse cx="372" cy="868" rx="54" ry="22" fill="#c48a52"/>
  <path d="M352 868 L352 884 M372 870 L372 888 M392 868 L392 884" stroke-width="5"/>
  <!-- neck -->
  <path d="M338 500 C326 410 346 330 400 296 L486 300 C504 360 496 430 476 474 Z" fill="url(#fur)"/>
  <!-- gold collar with a coin tag -->
  <path d="M336 456 C380 474 432 480 482 466" fill="none" stroke="#3d2405" stroke-width="30"/>
  <path d="M336 456 C380 474 432 480 482 466" fill="none" stroke="url(#gold)" stroke-width="20"/>
  <circle cx="404" cy="500" r="20" fill="url(#gold)" stroke-width="6"/>
  <!-- head -->
  <ellipse cx="422" cy="298" rx="104" ry="94" fill="url(#fur)"/>
  <path d="M362 252 C300 246 232 262 206 298 C194 330 210 360 242 368 C292 378 352 372 402 360 Z" fill="url(#fur)"/>
  <path d="M258 366 C282 398 332 398 362 368" fill="#c58c55"/>
  <path d="M236 350 C272 360 312 360 348 350" fill="none" stroke-width="6"/>
  <!-- ear -->
  <path d="M446 244 C514 260 524 362 508 452 C498 504 456 508 440 470 C424 400 420 318 446 244 Z" fill="url(#ear)"/>
  <!-- nose -->
  <ellipse cx="214" cy="300" rx="27" ry="23" fill="#1d120a"/>
</g>
<ellipse cx="206" cy="292" rx="9" ry="6" fill="#ffffff" opacity="0.55"/>
<!-- eye and brow -->
<ellipse cx="378" cy="280" rx="17" ry="14" fill="#2a170a"/>
<circle cx="372" cy="275" r="5" fill="#ffffff"/>
<path d="M352 258 C368 248 392 248 406 258" fill="none" stroke="#2a170a" stroke-width="7" stroke-linecap="round"/>
</svg>"""
with tempfile.TemporaryDirectory() as td:
    svg_path, png_path = os.path.join(td, "dog.svg"), os.path.join(td, "dog.png")
    open(svg_path, "w").write(DOG_SVG)
    subprocess.run(["rsvg-convert", "-w", str(S), "-h", str(S), "-o", png_path, svg_path], check=True)
    dog = Image.open(png_path).convert("RGBA")
dog = ImageChops.offset(dog, -20, -10)          # nudge left and up, clear of the badge
dshadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
dshadow.putalpha(dog.split()[3].point(lambda v: int(v * 0.6)))
dshadow = ImageChops.offset(dshadow, 10, 16).filter(ImageFilter.GaussianBlur(14))
layer = Image.new("RGBA", (S, S))
layer.alpha_composite(dshadow)
layer.alpha_composite(dog)
paste_masked(img, layer, circle_mask(R_RING - 6))
d = ImageDraw.Draw(img)
CX, CY = 540, 690   # sparkle spot on the hammer tattoo (see section 8)

# 7. Green profit arrow badge, lower right 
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

# 8. Sparkles on the tattoo and the field
def sparkle(draw, x, y, r, w):
    draw.polygon([(x, y - r), (x + w, y - w), (x + r, y), (x + w, y + w), (x, y + r), (x - w, y + w), (x - r, y), (x - w, y - w)],
                 fill=(255, 255, 235, 255))
sp = Image.new("RGBA", (S, S))
sparkle(ImageDraw.Draw(sp), CX + 40, CY - 120, 70, 14)
img.alpha_composite(sp.filter(ImageFilter.GaussianBlur(2)))
sp2 = Image.new("RGBA", (S, S))
sparkle(ImageDraw.Draw(sp2), C + 250, C - 270, 34, 8)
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
