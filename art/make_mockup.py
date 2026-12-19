import math, os, random, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter
HERE = os.path.dirname(os.path.abspath(__file__))
MEDIA = os.path.join(HERE, "..", "ProfitHound", "Media") + "/"
winter = sys.argv[1] == "winter"
QUESTS = len(sys.argv) > 2 and sys.argv[2] == "quests"
K = 2
W, H = 680 * K, 560 * K
def tex(name, size=None):
    im = Image.open(MEDIA + name + ".tga").convert("RGBA")
    return im.resize(size, Image.LANCZOS) if size else im
SER = "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf"
SANS = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
SANSB = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
def F(p, s): return ImageFont.truetype(p, s * K)
img = Image.new("RGBA", (W + 60 * K, H + 60 * K), (0, 0, 0, 0))
ox, oy = 30 * K, 40 * K
win = Image.new("RGBA", (W, H))
win.alpha_composite(tex("BackgroundWinter" if winter else "Background", (W - 8 * K, H - 8 * K)), (4 * K, 4 * K))
d = ImageDraw.Draw(win)
border = (215, 232, 255, 255) if winter else (255, 200, 80, 255)
d.rounded_rectangle((1, 1, W - 2, H - 2), radius=8 * K, outline=border, width=3 * K)
# snow
if winter:
    flake = tex("Snowflake")
    rnd = random.Random(5)
    for _ in range(34):
        s = rnd.randint(6, 14) * K
        fl = flake.resize((s, s), Image.LANCZOS)
        a = fl.split()[3].point(lambda v, f=0.25 + rnd.random() * 0.5: int(v * f))
        fl.putalpha(a)
        win.alpha_composite(fl, (rnd.randint(8, 660) * K, rnd.randint(10, 540) * K))
# banner
bx, by = (W - 560 * K) // 2 + 6 * K, 8 * K
win.alpha_composite(tex("BannerWinter" if winter else "Banner", (560 * K, 60 * K)), (bx, by))
d = ImageDraw.Draw(win)
tf = F(SER, 26)
t = "Profit Hound"
tw = d.textlength(t, font=tf)
cx = bx + 280 * K + 10 * K
for dx, dy in ((-2, 0), (2, 0), (0, -2), (0, 2), (2, 2)):
    d.text((cx - tw / 2 + dx, by + 6 * K + dy), t, font=tf, fill=(0, 0, 0, 255))
d.text((cx - tw / 2, by + 6 * K), t, font=tf, fill=(255, 247, 235, 255) if winter else (255, 214, 77, 255))
qf = F(SANS, 10)
q = ("Greatfather Winter has a list. Yours is ranked by gold." if QUESTS else "Greatfather Winter checks his list. Then he checks your margins.") if winter else "A good hound sniffs out every copper."
qw = d.textlength(q, font=qf)
d.text((cx - qw / 2, by + 38 * K), q, font=qf, fill=(255, 230, 166, 255))
icon = tex("Icon", (70 * K, 70 * K))
win.alpha_composite(icon, (bx + 8 * K - 35 * K, by + 29 * K - 35 * K))
sp = tex("Sparkle", (18 * K, 18 * K))
for x, y in ((bx - 50 * K, by - 2 * K), (bx + 26 * K, by + 2 * K), (cx + 120 * K, by + 4 * K), (cx - 150 * K, by + 6 * K)):
    win.alpha_composite(sp, (x, y))
if winter:
    win.alpha_composite(tex("Ribbon", (W - 20 * K, 6 * K)), (10 * K, 70 * K))
    holly = tex("Holly", (56 * K, 56 * K))
    win.alpha_composite(holly, (-14 * K, -16 * K))
    win.alpha_composite(holly.transpose(Image.FLIP_LEFT_RIGHT), (W - 42 * K, -16 * K))
d = ImageDraw.Draw(win)
# close button
d.rounded_rectangle((W - 30 * K, 8 * K, W - 10 * K, 28 * K), radius=4 * K, fill=(140, 20, 20, 255), outline=(230, 180, 80, 255), width=K)
d.text((W - 24 * K, 9 * K), "x", font=F(SANSB, 13), fill=(255, 220, 200, 255))
def btn(x, y, w, h, label, sel=False):
    d.rounded_rectangle((x, y, x + w, y + h), radius=4 * K, fill=(150, 18, 18, 255) if not sel else (190, 40, 30, 255),
                        outline=(230, 190, 90, 255) if sel else (100, 60, 30, 255), width=2 * K if sel else K)
    f = F(SANSB, 10)
    tw = d.textlength(label, font=f)
    d.text((x + (w - tw) / 2, y + (h - 12 * K) / 2), label, font=f, fill=(255, 210, 60, 255) if not sel else (255, 255, 255, 255))
x = 16 * K
for i, (l, w) in enumerate((("Profits", 112), ("Vendor Flips", 112), ("Cooldowns", 112), ("Gold Quests", 112), ("Settings", 100))):
    btn(x, 78 * K, w * K, 24 * K, l, i == (3 if QUESTS else 0)); x += (w + 6) * K
x = 16 * K
if QUESTS:
    for i, l in enumerate(("This zone only", "Hide too-high level", "Hide completed")):
        cx0 = 14 * K + i * 150 * K
        d.rectangle((cx0, 108 * K, cx0 + 20 * K, 128 * K), outline=(200, 160, 80, 255), width=K)
        d.line((cx0 + 4 * K, 118 * K, cx0 + 9 * K, 124 * K, cx0 + 17 * K, 111 * K), fill=(255, 210, 60, 255), width=2 * K)
        d.text((cx0 + 26 * K, 112 * K), l, font=F(SANS, 10), fill=(255, 210, 60, 255))
else:
    for i, l in enumerate(["All", "Leatherworking", "Tailoring"]):
        btn(x, 108 * K, 100 * K, 20 * K, l, i == 1); x += 104 * K
# header strip
d.rectangle((12 * K, 134 * K, W - 12 * K, 154 * K), fill=(0, 0, 0, 115))
d.line((12 * K, 154 * K, W - 12 * K, 154 * K), fill=(255, 200, 76, 180), width=K)
if QUESTS:
    hf = F(SANSB, 10)
    d.text((16 * K + 40 * K, 138 * K), "Quest", font=hf, fill=(255, 210, 60, 255))
    d.text((16 * K + 236 * K, 138 * K), "Where to find it", font=hf, fill=(255, 210, 60, 255))
    t_ = "Gold paid v"; d.text((W - 16 * K - 6 * K - d.textlength(t_, font=hf), 138 * K), t_, font=hf, fill=(255, 210, 60, 255))
    qrows = [
        ("The Sunken Ledger [24]", False, "Harbormaster Doyle - Westfall 56.2, 31.4", "Pick up", "4g 75s"),
        ("Bounty: Gnoll Warlord [22]", True, "Marshal Hale - Redridge Mountains 30.1, 44.7", "Turn in", "3g 20s"),
        ("Crates for the Coast [21]", False, "Quartermaster Reed - Duskwood 73.9, 46.0", "Pick up", "2g 85s"),
        ("Lost Shipment [20]", False, "Foreman Tilda - Loch Modan 35.5, 48.2", "Pick up", "1g 90s"),
        ("Spider Silk Run [19]", True, "Duskwood 44.8, 70.3", "Next step", "1g 45s"),
        ("A Letter to Lakeshire [18]", False, "Courier Benn - Elwynn Forest 41.7, 65.5", "Pick up", "1g 10s"),
        ("Wolf Pelts for Winter [18]", False, "Tanner Orla - Westfall 52.4, 53.0", "Pick up", "95s"),
        ("Kobold Candles [17]", False, "Miner Fenn - Elwynn Forest 39.5, 80.2", "Pick up", "72s"),
        ("Murloc Menace [16]", False, None, None, "60s"),
    ]
    glow_col = {1: (255, 199, 51), 2: (204, 217, 242), 3: (217, 128, 64)}
    glow = tex("Glow", (W - 20 * K, 28 * K))
    rf, rfs = F(SANS, 10), F(SANS, 9)
    for i, (name, inlog, where, kind, gold) in enumerate(qrows):
        y = 154 * K + i * 20 * K
        d.rectangle((16 * K, y, W - 16 * K, y + 20 * K), fill=(0, 0, 0, 90 if i % 2 else 50))
        if i < 3:
            g = glow.copy(); c = glow_col[i + 1]; px = g.load()
            for yy in range(g.height):
                for xx2 in range(g.width):
                    px[xx2, yy] = (c[0], c[1], c[2], int(px[xx2, yy][3] * 0.32))
            win.alpha_composite(g, (10 * K, y - 4 * K))
            win.alpha_composite(tex("Medal%d" % (i + 1), (19 * K, 19 * K)), (16 * K, y))
            d = ImageDraw.Draw(win)
        # quest giver icon: yellow "!" (available) or "?" (in log)
        d.text((40 * K, y + 1 * K), "?" if inlog else "!", font=F(SANSB, 13), fill=(255, 210, 0, 255))
        nm, lv = name.rsplit(" ", 1)
        d.text((56 * K, y + 3 * K), nm, font=rf, fill=(255, 255, 255, 255))
        x2 = 56 * K + d.textlength(nm + " ", font=rf)
        d.text((x2, y + 3 * K), lv, font=rf, fill=(150, 150, 150, 255))
        if inlog:
            d.text((x2 + d.textlength(lv + "  ", font=rf), y + 3 * K), "(in log)", font=rf, fill=(255, 255, 102, 255))
        wx = 16 * K + 236 * K
        if where:
            d.text((wx, y + 4 * K), kind + ":", font=rfs, fill=(128, 255, 128, 255))
            d.text((wx + d.textlength(kind + ": ", font=rfs), y + 4 * K), where, font=rfs, fill=(230, 230, 230, 255))
        else:
            d.text((wx, y + 4 * K), "location not recorded yet", font=rfs, fill=(255, 128, 64, 255))
        gf = F(SANS, 10)
        d.text((W - 22 * K - d.textlength(gold, font=gf), y + 3 * K), gold, font=gf, fill=(255, 215, 0, 255))
else:
    cols = [("Item", 270), ("Sell (each)", 90), ("Mat cost", 90), ("Profit v", 90), ("Margin", 60)]
    hf = F(SANSB, 10)
    xx = 16 * K
    for i, (name, w) in enumerate(cols):
        if i == 0:
            d.text((xx + 40 * K, 138 * K), name, font=hf, fill=(255, 210, 60, 255))
        else:
            tw = d.textlength(name, font=hf)
            d.text((xx + w * K - tw - 6 * K, 138 * K), name, font=hf, fill=(255, 210, 60, 255))
        xx += w * K
    rowsd = [
        ("Barbaric Bracers", "18g 40s", "6g 12s", "11g 36s", "185%", 1, (30, 255, 0)),
        ("Guardian Cloak", "9g 75s", "4g 10s", "5g 16s", "126%", 2, (30, 255, 0)),
        ("Dusky Leather Armor", "6g 20s", "2g 85s", "3g 04s", "107%", 3, (30, 255, 0)),
        ("Heavy Armor Kit", "1g 10s", "52s 40c", "52s 10c", "99%", None, (255, 255, 255)),
        ("Hillman's Shoulders", "3g 90s", "2g 41s", "1g 29s", "54%", None, (30, 255, 0)),
        ("Toughened Leather Gloves", "1g 95s", "1g 32s", "53s 25c", "40%", None, (30, 255, 0)),
        ("Dark Leather Belt", "1g 15s", "88s 20c", "21s 05c", "24%", None, (30, 255, 0)),
        ("Medium Armor Kit", "22s", "19s 60c", "1s 30c", "7%", None, (255, 255, 255)),
        ("Embossed Leather Vest", "35s", "44s", "-10s 75c", "-24%", None, (30, 255, 0)),
        ("Fine Leather Gloves", "--", "38s 10c", "--", "", None, (255, 255, 255)),
    ]
    glow_col = {1: (255, 199, 51), 2: (204, 217, 242), 3: (217, 128, 64)}
    glow = tex("Glow", (W - 20 * K, 28 * K))
    rf = F(SANS, 10)
    names_col = {1: (163, 53, 238), 2: (0, 112, 221), 3: (0, 112, 221)}
    for i, r in enumerate(rowsd):
        y = 154 * K + i * 20 * K
        d.rectangle((16 * K, y, W - 16 * K, y + 20 * K), fill=(0, 0, 0, 90 if i % 2 else 50))
        if r[5]:
            g = glow.copy()
            c = glow_col[r[5]]
            px = g.load()
            for yy in range(g.height):
                for xx2 in range(g.width):
                    a = px[xx2, yy][3]
                    px[xx2, yy] = (c[0], c[1], c[2], int(a * 0.32))
            win.alpha_composite(g, (10 * K, y - 4 * K))
            d = ImageDraw.Draw(win)
            win.alpha_composite(tex("Medal%d" % r[5], (19 * K, 19 * K)), (16 * K, y))
            d = ImageDraw.Draw(win)
        # item icon placeholder
        d.rounded_rectangle((36 * K, y + 2 * K, 52 * K, y + 18 * K), radius=2 * K, fill=(90, 70, 40, 255), outline=(30, 20, 10, 255), width=K)
        nc = names_col.get(r[5], (30, 255, 0) if i < 7 else (255, 255, 255))
        d.text((56 * K, y + 3 * K), "[" + r[0] + "]", font=rf, fill=nc)
        xx = 16 * K + 270 * K
        vals = [(r[1], (255, 215, 0)), (r[2], (255, 215, 0)), (r[3], (255, 64, 64) if r[3].startswith("-") else (255, 215, 0)),
                (r[4], (64, 255, 64) if r[4] and not r[4].startswith("-") else (255, 64, 64))]
        for (v, col), w in zip(vals, (90, 90, 90, 60)):
            tw = d.textlength(v, font=rf)
            d.text((xx + w * K - tw - 6 * K, y + 3 * K), v, font=rf, fill=col)
            xx += w * K
d.text((W - 120 * K, 456 * K), "9 rows" if QUESTS else "10 rows", font=F(SANS, 9), fill=(128, 128, 128, 255))
# trophy bar
ty = H - 64 * K
d.rectangle((12 * K, ty, W - 12 * K, ty + 20 * K), fill=(0, 0, 0, 115))
d.line((12 * K, ty, W - 12 * K, ty), fill=(255, 200, 76, 180), width=K)
win.alpha_composite(tex("Coin", (14 * K, 14 * K)), (18 * K, ty + 3 * K))
d = ImageDraw.Draw(win)
tfnt = F(SANSB, 9)
qsegs = [("Quest gold earned ", (255, 210, 60)), ("38g 40s", (255, 215, 0)), ("   ·   ", (138, 106, 58)),
         ("Turn-ins: 57", (255, 210, 60)), ("   ·   ", (138, 106, 58)),
         ("Best payday: The Sunken Ledger ", (255, 210, 60)), ("4g 75s", (255, 215, 0))]
segs = [("Lifetime flips ", (255, 210, 60)), ("+42g 15s", (255, 215, 0)), ("   ·   ", (138, 106, 58)),
        ("Best flip: Pattern: Runecloth Bag ", (255, 210, 60)), ("12g 30s", (255, 215, 0)), ("   ·   ", (138, 106, 58)),
        ("Top craft: Barbaric Bracers ", (255, 210, 60)), ("11g 36s", (255, 215, 0)), ("   ·   ", (138, 106, 58)),
        ("Scans: 14", (255, 210, 60))]
x = 38 * K
for t, c in (qsegs if QUESTS else segs):
    d.text((x, ty + 4 * K), t, font=tfnt, fill=c); x += d.textlength(t, font=tfnt)
if QUESTS:
    d.text((16 * K, H - 26 * K), "9 ranked / 41 quests recorded", font=F(SANS, 10), fill=(255, 255, 255, 255))
    btn(W - 114 * K, H - 34 * K, 100 * K, 22 * K, "Scan Zone")
    btn(W - 236 * K, H - 34 * K, 116 * K, 22 * K, "Copy /way List")
    btn(W - 382 * K, H - 34 * K, 140 * K, 22 * K, "Send to TomTom", True)
else:
    d.text((16 * K, H - 26 * K), "Prices: 1,284 items, updated 4m 10s ago", font=F(SANS, 10), fill=(255, 255, 255, 255))
    btn(W - 124 * K, H - 34 * K, 110 * K, 22 * K, "Full Scan")
    btn(W - 240 * K, H - 34 * K, 110 * K, 22 * K, "Scan Recipes")
# window shadow
sh = Image.new("RGBA", img.size)
ImageDraw.Draw(sh).rounded_rectangle((ox + 6 * K, oy + 10 * K, ox + W + 6 * K, oy + H + 10 * K), radius=12 * K, fill=(0, 0, 0, 180))
img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(10 * K)))
img.alpha_composite(win, (ox, oy))
bg = Image.new("RGBA", img.size, (58, 72, 60, 255) if winter else (70, 62, 48, 255))
bg.alpha_composite(img)
out = os.path.join(HERE, "screens", ("winter-veil" if winter else "gold-rush") + ("-quests" if QUESTS else "") + ".png")
bg.convert("RGB").save(out)
print(out)
