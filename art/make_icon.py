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

# 4-6. The Profit Hound: a sitting pitbull with a gold hammer and gold coins tattooed
# on its shoulder and side, drawn as SVG and rendered with rsvg-convert.
import subprocess, tempfile
DOG_SVG = """<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs>
  <linearGradient id="fur" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="#9aa6b3"/><stop offset="1" stop-color="#4c5561"/></linearGradient>
  <linearGradient id="furDark" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="#76818e"/><stop offset="1" stop-color="#394049"/></linearGradient>
  <linearGradient id="gold" x1="0" y1="0" x2="1" y2="1">
    <stop offset="0" stop-color="#fff0a8"/><stop offset="0.5" stop-color="#f3c548"/><stop offset="1" stop-color="#b9780f"/></linearGradient>
  <radialGradient id="cheek" cx="0.4" cy="0.35" r="0.7">
    <stop offset="0" stop-color="#a9b4c0"/><stop offset="1" stop-color="#596370"/></radialGradient>
</defs>
<g stroke="#1b1f25" stroke-width="8" stroke-linejoin="round" stroke-linecap="round">
  <!-- short thin tail -->
  <path d="M748 700 C800 690 838 660 858 612 C864 598 850 590 842 604 C824 640 792 664 740 676 Z" fill="url(#furDark)"/>
  <!-- far front leg and paw (stocky) -->
  <path d="M436 590 C452 574 494 574 506 590 L504 850 L438 850 Z" fill="url(#furDark)" stroke="none"/>
  <path d="M438 700 L438 850 M505 680 L504 850" fill="none"/>
  <ellipse cx="474" cy="866" rx="52" ry="21" fill="#e9e4dc"/>
  <!-- muscular body with a deep chest -->
  <path d="M322 480 C278 560 276 700 316 822 L560 846 C650 864 748 844 768 760 C788 656 730 556 640 504 C584 470 470 446 392 454 C360 458 338 466 322 480 Z" fill="url(#fur)"/>
  <!-- haunch -->
  <ellipse cx="652" cy="738" rx="126" ry="110" fill="url(#fur)"/>
  <ellipse cx="606" cy="854" rx="78" ry="26" fill="#e9e4dc"/>
</g>
<!-- white chest blaze -->
<path d="M300 520 C286 600 290 720 318 818 L372 822 C356 720 352 610 372 520 Z" fill="#efeae2"/>
<!-- shoulder muscle -->
<path d="M420 520 C470 500 540 520 566 580" fill="none" stroke="#1b1f25" stroke-width="6" opacity="0.5"/>
<!-- tattoos: gold ink with dark linework -->
<g stroke="#2a1a04" stroke-width="7" stroke-linejoin="round" opacity="0.97">
  <g transform="rotate(-38 540 660)">
    <rect x="527" y="610" width="26" height="190" rx="12" fill="url(#gold)"/>
    <rect x="464" y="558" width="152" height="62" rx="16" fill="url(#gold)"/>
    <path d="M616 566 L648 578 L648 600 L616 612 Z" fill="url(#gold)"/>
    <line x1="478" y1="589" x2="602" y2="589" stroke="#fff6c8" stroke-width="5" opacity="0.7"/>
  </g>
  <g fill="url(#gold)">
    <circle cx="632" cy="556" r="38"/><circle cx="440" cy="590" r="28"/><circle cx="574" cy="784" r="32"/>
  </g>
  <g fill="none" stroke="#7a4c0c" stroke-width="4">
    <circle cx="632" cy="556" r="25"/><circle cx="440" cy="590" r="18"/><circle cx="574" cy="784" r="20"/>
  </g>
  <g fill="#fff6c8" stroke="none" opacity="0.8">
    <ellipse cx="622" cy="544" rx="10" ry="6"/><ellipse cx="434" cy="582" rx="7" ry="5"/><ellipse cx="566" cy="774" rx="8" ry="5"/>
  </g>
</g>
<g stroke="#1b1f25" stroke-width="8" stroke-linejoin="round" stroke-linecap="round">
  <path d="M562 694 C602 644 694 634 746 684" fill="none" stroke-width="6" opacity="0.55"/>
  <!-- near front leg (stocky) and white paw -->
  <path d="M336 560 C348 540 412 540 424 560 L420 850 L342 850 Z" fill="url(#fur)" stroke="none"/>
  <path d="M342 850 L338 680 M420 850 L424 700" fill="none"/>
  <ellipse cx="376" cy="868" rx="60" ry="23" fill="#efeae2"/>
  <path d="M354 870 L354 886 M376 872 L376 890 M398 870 L398 886" stroke-width="5"/>
  <!-- thick neck -->
  <path d="M330 500 C312 420 336 350 396 318 L510 324 C532 390 522 452 500 494 Z" fill="url(#fur)"/>
  <!-- studded gold collar with a coin tag -->
  <path d="M328 462 C380 486 448 490 508 470" fill="none" stroke="#2a1a04" stroke-width="40"/>
  <path d="M328 462 C380 486 448 490 508 470" fill="none" stroke="url(#gold)" stroke-width="28"/>
  <g fill="#fff3c0" stroke-width="4">
    <circle cx="352" cy="472" r="7"/><circle cx="388" cy="481" r="7"/><circle cx="426" cy="484" r="7"/>
    <circle cx="464" cy="480" r="7"/><circle cx="496" cy="473" r="7"/>
  </g>
  <circle cx="420" cy="520" r="22" fill="url(#gold)" stroke-width="6"/>
  <!-- small, high-set rose ears -->
  <path d="M334 212 L280 172 C266 194 274 228 302 240 Z" fill="url(#furDark)"/>
  <path d="M496 212 L550 172 C564 194 556 228 528 240 Z" fill="url(#furDark)"/>
  <!-- flat-topped, very wide head with big cheeks -->
  <path d="M310 206 C340 184 490 184 520 206 C570 232 600 300 590 362 C582 424 532 456 415 460 C298 456 248 424 240 362 C230 300 260 232 310 206 Z" fill="url(#cheek)"/>
  <path d="M262 348 C268 396 296 424 334 440 M568 348 C562 396 534 424 496 440" fill="none" stroke-width="5" opacity="0.5"/>
  <!-- square, blocky muzzle -->
  <path d="M330 322 C330 304 362 296 415 296 C468 296 500 304 500 322 L502 394 C502 434 470 450 415 450 C360 450 328 434 328 394 Z" fill="#efeae2"/>
  <path d="M398 298 C394 258 404 216 415 198 C426 216 436 258 432 298 Z" fill="#efeae2" stroke="none"/>
  <!-- furrows between the eyes -->
  <path d="M402 246 C406 258 406 270 403 280 M428 246 C424 258 424 270 427 280" fill="none" stroke-width="4" opacity="0.55"/>
  <!-- big wide nose -->
  <path d="M364 326 C366 302 464 302 466 326 C468 350 438 366 415 366 C392 366 362 350 364 326 Z" fill="#1b1f25"/>
  <!-- jowls and the wide pitbull grin -->
  <path d="M415 366 L415 388" fill="none" stroke-width="5"/>
  <path d="M336 384 C366 420 398 416 415 392 C432 416 464 420 494 384" fill="none" stroke-width="7"/>
  <path d="M330 396 C338 424 360 436 384 434 M500 396 C492 424 470 436 446 434" fill="none" stroke-width="5" opacity="0.7"/>
  <path d="M394 404 C398 434 432 434 436 404 C424 411 406 411 394 404 Z" fill="#e2687a" stroke-width="5"/>
  <!-- almond eyes -->
  <path d="M332 284 C344 268 372 266 388 282 C374 296 346 298 332 284 Z" fill="#f3efe6" stroke-width="5"/>
  <path d="M498 284 C486 268 458 266 442 282 C456 296 484 298 498 284 Z" fill="#f3efe6" stroke-width="5"/>
</g>
<circle cx="362" cy="282" r="11" fill="#3a2a1a"/><circle cx="362" cy="282" r="6" fill="#0d0d0d"/><circle cx="358" cy="278" r="3.5" fill="#ffffff"/>
<circle cx="468" cy="282" r="11" fill="#3a2a1a"/><circle cx="468" cy="282" r="6" fill="#0d0d0d"/><circle cx="464" cy="278" r="3.5" fill="#ffffff"/>
<ellipse cx="396" cy="318" rx="13" ry="5" fill="#ffffff" opacity="0.5"/>
<!-- heavy brows angled toward the middle -->
<path d="M326 262 C346 248 374 250 394 270 M504 262 C484 248 456 250 436 270" fill="none" stroke="#1b1f25" stroke-width="10" stroke-linecap="round"/>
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
