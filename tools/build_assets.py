"""Builds Lumivexa's bundled artwork.

usage: build_assets.py <fluent.json>
  fluent.json – icons.json from the npm package @iconify-json/fluent-emoji
                (Microsoft Fluent Emoji, MIT licence)
Everything else is drawn here from scratch with cairo.
"""
import io, json, math, os, random, sys
import cairocffi as cairo
import resvg_py
from PIL import Image, ImageFilter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Lumivexa")
RES = os.path.join(ROOT, "Resources")
CAT = os.path.join(ROOT, "Assets.xcassets")
hexc = lambda h: tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def surface(w, h):
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, w, h)
    return s, cairo.Context(s)


def to_pil(s):
    b = io.BytesIO(); s.write_to_png(b); b.seek(0)
    return Image.open(b).convert("RGBA")


def lin(c, x0, y0, x1, y1, stops):
    g = cairo.LinearGradient(x0, y0, x1, y1)
    for i, st in enumerate(stops):
        col, a = (st if isinstance(st, tuple) else (st, 1))
        g.add_color_stop_rgba(i / (len(stops) - 1), *hexc(col), a)
    c.set_source(g)


def rad(c, x, y, r, stops):
    g = cairo.RadialGradient(x, y, 0, x, y, r)
    for i, (col, a) in enumerate(stops):
        g.add_color_stop_rgba(i / (len(stops) - 1), *hexc(col), a)
    c.set_source(g)


def sparkle(c, x, y, r, pinch=0.16):
    c.move_to(x, y - r)
    for a, b in (((r, 0)), ((0, r))), (((0, r)), ((-r, 0))), (((-r, 0)), ((0, -r))), (((0, -r)), ((r, 0))):
        pass
    pts = [(0, -r), (r, 0), (0, r), (-r, 0)]
    for i in range(4):
        p, q = pts[i], pts[(i + 1) % 4]
        k = pinch
        c.curve_to(x + p[0] * k + q[0] * .02, y + p[1] * k, x + q[0] * k, y + q[1] * k, x + q[0], y + q[1])
    c.close_path()


# ---------------------------------------------------------------- icon + logo
def lens(c, S, cx, cy, R):
    """Aperture lens: six gradient blades around a dark glass pupil."""
    cols = ["A78BFA", "8B5CF6", "C94FD0", "EC4899", "7C6BF0", "22C3E6"]
    n = 6
    for i in range(n):
        a = i * 2 * math.pi / n - math.pi / 2
        c.save(); c.arc(cx, cy, R, 0, 2 * math.pi); c.clip()
        c.new_path(); c.move_to(cx + R * .46 * math.cos(a), cy + R * .46 * math.sin(a))
        c.line_to(cx + R * 1.5 * math.cos(a + .55), cy + R * 1.5 * math.sin(a + .55))
        c.line_to(cx + R * 1.6 * math.cos(a + 1.3), cy + R * 1.6 * math.sin(a + 1.3))
        c.line_to(cx + R * 1.5 * math.cos(a + 2 * math.pi / n + .55), cy + R * 1.5 * math.sin(a + 2 * math.pi / n + .55))
        c.line_to(cx + R * .46 * math.cos(a + 2 * math.pi / n), cy + R * .46 * math.sin(a + 2 * math.pi / n))
        c.close_path()
        m = a + math.pi / n
        lin(c, cx + R * math.cos(m), cy + R * math.sin(m), cx, cy, [cols[i], (cols[(i + 1) % n], 1)])
        c.fill_preserve(); c.set_source_rgba(1, 1, 1, .28); c.set_line_width(S * .004); c.stroke()
        c.restore()
    c.new_path()
    for i in range(n):
        a = i * 2 * math.pi / n - math.pi / 2
        c.line_to(cx + R * .47 * math.cos(a), cy + R * .47 * math.sin(a))
    c.close_path(); rad(c, cx - R * .12, cy - R * .14, R * .62, [("3B2A7A", 1), ("17122E", 1), ("0B0A16", 1)]); c.fill()


def icon(S=1024):
    s, c = surface(S, S)
    lin(c, 0, 0, S, S, ["2A1B5E", "1A1236", "101018"]); c.paint()
    rad(c, S * .2, S * .12, S * .8, [("8B5CF6", .75), ("8B5CF6", 0)]); c.paint()
    rad(c, S * .95, S * .95, S * .75, [("EC4899", .7), ("EC4899", 0)]); c.paint()
    cx, cy, R = S * .48, S * .52, S * .315
    c.arc(cx, cy, R * 1.17, 0, 7); c.set_source_rgba(1, 1, 1, .96); c.fill()
    lens(c, S, cx, cy, R * 1.03)
    c.arc(cx - R * .16, cy - R * .18, R * .09, 0, 7); c.set_source_rgba(1, 1, 1, .85); c.fill()
    x, y = S * .775, S * .235
    rad(c, x, y, S * .24, [("FFFFFF", .75), ("22D3EE", .35), ("06B6D4", 0)]); c.paint()
    sparkle(c, x, y, S * .165); c.set_source_rgb(1, 1, 1); c.fill()
    sparkle(c, S * .9, S * .4, S * .05); c.set_source_rgba(1, 1, 1, .9); c.fill()
    return to_pil(s).convert("RGB")


def logo(S=480):
    s, c = surface(S, S)
    cx, cy, R = S * .46, S * .54, S * .36
    c.arc(cx, cy, R * 1.12, 0, 7); c.set_source_rgba(1, 1, 1, .97); c.fill()
    lens(c, S, cx, cy, R)
    c.arc(cx - R * .16, cy - R * .18, R * .09, 0, 7); c.set_source_rgba(1, 1, 1, .85); c.fill()
    x, y = S * .82, S * .17
    rad(c, x, y, S * .2, [("67E8F9", .7), ("06B6D4", 0)]); c.paint()
    sparkle(c, x, y, S * .15); c.set_source_rgb(1, 1, 1); c.fill()
    return to_pil(s)


def imageset(name, im, scales=(1, 2, 3)):
    d = os.path.join(CAT, name + ".imageset"); os.makedirs(d, exist_ok=True)
    imgs = []
    for k in scales:
        w = im.width * k // max(scales)
        f = f"{name}@{k}x.png"; im.resize((w, im.height * k // max(scales)), Image.LANCZOS).save(os.path.join(d, f))
        imgs.append({"idiom": "universal", "scale": f"{k}x", "filename": f})
    json.dump({"images": imgs, "info": {"author": "xcode", "version": 1}}, open(os.path.join(d, "Contents.json"), "w"), indent=1)


# ---------------------------------------------------------------- stickers
FLUENT = {
 "Love": "love-letter kiss-mark heart-with-arrow couple smiling-face-with-heart-eyes smiling-face-with-hearts face-blowing-a-kiss rose heart-hands ring heart-with-ribbon wedding",
 "Birthday": "birthday-cake balloon party-popper wrapped-gift partying-face cupcake confetti-ball candle shortcake piata lollipop",
 "Travel": "airplane world-map luggage compass camera globe-showing-europe-africa beach-with-umbrella passenger-ship camping mountain hot-springs statue-of-liberty",
 "Celebration": "fireworks sparkler clinking-glasses bottle-with-popping-cork trophy 1st-place-medal glowing-star mirror-ball firecracker drum rosette",
 "Funny": "zany-face clown-face face-with-tears-of-joy rolling-on-the-floor-laughing winking-face-with-tongue exploding-head pile-of-poo ghost alien upside-down-face melting-face disguised-face",
 "Fashion": "dress handbag high-heeled-shoe lipstick crown sunglasses womans-hat kimono necktie running-shoe purse nail-polish",
 "Nature": "rainbow sun crescent-moon evergreen-tree palm-tree water-wave high-voltage cloud herb maple-leaf mushroom four-leaf-clover",
 "Flowers": "cherry-blossom hibiscus sunflower tulip blossom hyacinth lotus bouquet white-flower potted-plant wilted-flower",
 "Animals": "lion elephant giraffe zebra panda fox butterfly dog-face cat-face unicorn dolphin flamingo parrot koala",
 "Emojis": "smiling-face-with-sunglasses star-struck smiling-face-with-halo hugging-face thinking-face winking-face grinning-face-with-smiling-eyes loudly-crying-face face-with-open-eyes-and-hand-over-mouth nerd-face cowboy-hat-face pleading-face",
 "Hearts": "red-heart orange-heart yellow-heart green-heart blue-heart purple-heart pink-heart light-blue-heart two-hearts sparkling-heart growing-heart heart-on-fire revolving-hearts",
 "Accessories": "gem-stone glasses watch top-hat billed-cap scarf gloves headphone backpack umbrella ribbon goggles",
 "Christmas": "christmas-tree santa-claus snowman deer red-envelope sled bell snowflake socks star cookie",
 "New Year": "hourglass-done sparkles alarm-clock tear-off-calendar carp-streamer shooting-star clinking-beer-mugs red-paper-lantern night-with-stars top-arrow",
 "Wedding": "church dove love-hotel person-with-veil person-in-tuxedo chains white-heart cocktail-glass musical-notes candy",
 "Graduation": "graduation-cap school books scroll student hundred-points pencil open-book teacher sports-medal",
 "Friendship": "people-hugging handshake raising-hands clapping-hands folded-hands busts-in-silhouette victory-hand thumbs-up teddy-bear waving-hand call-me-hand",
 "Food": "pizza hamburger sushi doughnut ice-cream strawberry avocado watermelon french-fries taco pancakes bubble-tea hot-beverage",
 "Lifestyle": "bicycle guitar soccer-ball laptop artist-palette microphone video-game person-in-lotus-position skateboard house-with-garden light-bulb popcorn",
}
QUOTES = [
 ("Good Vibes", "Only"), ("Dream", "Big"), ("Stay", "Golden"), ("Hello", "Sunshine"), ("Be", "Kind"), ("Best Day", "Ever"),
 ("Made With", "Love"), ("Keep", "Shining"), ("Just", "Breathe"), ("Weekend", "Mode"), ("Choose", "Joy"), ("Oh", "Snap!"),
 ("Glow", "Up"), ("Wild &", "Free"), ("Karibu", "Nairobi"), ("Hakuna", "Stress"), ("New", "Chapter"), ("Coffee", "First"),
]
PAL = [("8B5CF6", "EC4899"), ("06B6D4", "8B5CF6"), ("F59E0B", "EF4444"), ("10B981", "06B6D4"), ("EC4899", "F59E0B"), ("1E1B4B", "7C3AED")]


def die_cut(im, pad=10):
    """White sticker outline so stickers stay legible on any photo."""
    a = im.getchannel("A").filter(ImageFilter.MaxFilter(pad * 2 - 5)).filter(ImageFilter.GaussianBlur(1.4))
    out = Image.new("RGBA", im.size, (255, 255, 255, 0)); out.putalpha(a)
    return Image.alpha_composite(out, im)


def quote(i, top, bottom, S=384):
    s, c = surface(S, S); a, b = PAL[i % len(PAL)]; k = i % 6; m = S / 2
    if k == 0: c.arc(m, m, S * .43, 0, 7)
    elif k == 1:
        for j in range(24):
            r = S * (.44 if j % 2 == 0 else .385); t = j * math.pi / 12
            c.line_to(m + r * math.cos(t), m + r * math.sin(t))
        c.close_path()
    elif k == 2:
        x, y, w, h, r = S * .07, S * .22, S * .86, S * .5, S * .12
        c.arc(x + r, y + r, r, math.pi, 1.5 * math.pi); c.arc(x + w - r, y + r, r, -math.pi / 2, 0); c.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
        c.line_to(S * .42, y + h); c.line_to(S * .3, y + h + S * .13); c.line_to(S * .28, y + h); c.arc(x + r, y + h - r, r, math.pi / 2, math.pi); c.close_path()
    elif k == 3:
        c.move_to(m, S * .86); c.curve_to(-S * .16, S * .5, S * .14, S * .02, m, S * .26); c.curve_to(S * .86, S * .02, S * 1.16, S * .5, m, S * .86)
    elif k == 4:
        for j in range(97):
            t = j / 96 * 2 * math.pi; r = S * (.405 + .03 * math.cos(9 * t)); c.line_to(m + r * math.cos(t), m + r * math.sin(t))
        c.close_path()
    else:
        for x, y in ((.05, .28), (.95, .22), (.95, .7), (.05, .78)): c.line_to(x * S, y * S)
        c.close_path()
    lin(c, 0, 0, S, S, [a, b]); c.fill()
    y0 = {2: .47, 3: .47, 5: .5}.get(k, .5)
    maxw = {3: .56, 1: .64, 0: .68}.get(k, .7) * S
    for txt, dy, wt, face in ((top, -.02, cairo.FONT_WEIGHT_NORMAL, "Liberation Sans"), (bottom, .165, cairo.FONT_WEIGHT_BOLD, "Liberation Sans")):
        c.select_font_face(face, cairo.FONT_SLANT_ITALIC if dy < 0 else cairo.FONT_SLANT_NORMAL, wt)
        sz = S * (.135 if dy < 0 else .19); c.set_font_size(sz)
        w = c.text_extents(txt)[2]
        if w > maxw: c.set_font_size(sz * maxw / w)
        e = c.text_extents(txt); c.move_to(m - e[2] / 2 - e[0], (y0 + dy) * S); c.set_source_rgb(1, 1, 1); c.show_text(txt)
    sparkle(c, S * .8, S * .2 if k != 3 else S * .3, S * .05); c.set_source_rgba(1, 1, 1, .95); c.fill()
    return to_pil(s)


def stickers(fluent):
    out = os.path.join(RES, "Stickers"); os.makedirs(out, exist_ok=True)
    man, seen = [], set()
    def body(n):
        if n in fluent["icons"]: return fluent["icons"][n]["body"]
        if n in fluent.get("aliases", {}): return body(fluent["aliases"][n]["parent"])
        return None
    def save(cat, name, title, im):
        fn = "stk_" + name.replace("-", "_").lower()
        die_cut(im).quantize(256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE).save(os.path.join(out, fn + ".png"))
        man.append({"id": fn, "name": title, "category": cat})
    for cat, names in FLUENT.items():
        for n in names.split():
            b = body(n)
            if b is None or n in seen: print("skip", n, "missing" if b is None else "dup"); continue
            seen.add(n)
            svg = f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="-1.6 -1.6 35.2 35.2" width="384" height="384">{b}</svg>'
            png = bytes(resvg_py.svg_to_bytes(svg_string=svg))
            save(cat, n, n.replace("-", " ").title(), Image.open(io.BytesIO(png)).convert("RGBA"))
        if cat == "Emojis":
            for i, (a, b) in enumerate(QUOTES): save("Quotes", f"quote-{i+1:02d}", f"{a} {b}", quote(i, a, b))
    json.dump(man, open(os.path.join(RES, "stickers.json"), "w"), indent=0)
    print(len(man), "stickers in", len({m["category"] for m in man}), "categories")


# ---------------------------------------------------------------- scenes
def ridge(c, W, H, y, amp, seed, col, col2=None):
    r = random.Random(seed); ph = [r.uniform(0, 6.28) for _ in range(6)]
    c.move_to(0, H)
    for x in range(0, W + 8, 8):
        t = x / W * 6.28
        c.line_to(x, H * y - H * amp * (math.sin(t * .9 + ph[0]) + .55 * math.sin(t * 2.1 + ph[1]) + .3 * math.sin(t * 4.7 + ph[2]) + .12 * math.sin(t * 11 + ph[3])))
    c.line_to(W, H); c.close_path()
    lin(c, 0, H * (y - amp * 1.5), 0, H, [col, col2 or col]); c.fill()


def scene(name, W=900, H=1125):
    s, c = surface(W, H); r = random.Random(name)
    if name == "sunset":
        lin(c, 0, 0, 0, H * .75, ["3B1D6E", "A4358F", "F2655B", "FFC36B"]); c.paint()
        rad(c, W * .62, H * .5, W * .55, [("FFF3C4", .95), ("FFB35C", .4), ("FF7A5C", 0)]); c.paint()
        c.arc(W * .62, H * .5, W * .1, 0, 7); c.set_source_rgb(*hexc("FFF6D8")); c.fill()
        for i, (y, a, k, k2) in enumerate([(.6, .035, "9A3F7F", "C5597A"), (.68, .04, "64286A", "8B3B73"), (.78, .035, "3A1950", "50245C"), (.9, .03, "1B0E30", "110820")]): ridge(c, W, H, y, a, i + 3, k, k2)
        # acacia tree
        x, y = W * .24, H * .86
        c.set_source_rgb(*hexc("140A24")); c.set_line_width(13); c.move_to(x, y); c.curve_to(x + 5, y - 90, x - 12, y - 130, x + 12, y - 210); c.stroke()
        for dx, dy in ((-85, -240), (95, -232), (10, -262)):
            c.set_line_width(6); c.move_to(x, y - 140); c.line_to(x + dx, y + dy + 12); c.stroke()
            c.save(); c.translate(x + dx, y + dy); c.scale(1, .24); c.arc(0, 0, 105, 0, 7); c.restore(); c.fill()
    elif name == "ocean":
        lin(c, 0, 0, 0, H * .5, ["5CC3F2", "A8E4F7", "E9FAFB"]); c.paint()
        for _ in range(9):
            x, y = r.uniform(0, W), r.uniform(H * .06, H * .3)
            for _ in range(7): c.arc(x + r.uniform(-80, 80), y + r.uniform(-14, 14), r.uniform(18, 46), 0, 7); c.set_source_rgba(1, 1, 1, .32); c.fill()
        lin(c, 0, H * .46, 0, H * .8, ["1583B5", "23B2C8", "7FE3DA"]); c.rectangle(0, H * .46, W, H); c.fill()
        for i in range(70):
            y = H * (.47 + .3 * (i / 70) ** 1.5); x = r.uniform(0, W); L = 20 + 90 * i / 70
            c.set_line_width(1.5 + i / 24); c.set_source_rgba(1, 1, 1, .22); c.move_to(x, y); c.curve_to(x + L / 3, y - 5, x + L * .6, y + 5, x + L, y); c.stroke()
        for y, k in ((.79, "FFFFFF"), (.805, "F6E3BE")):
            c.move_to(0, H)
            for x in range(0, W + 10, 10): c.line_to(x, H * y + 16 * math.sin(x / 130) + 7 * math.sin(x / 47))
            c.line_to(W, H); c.close_path(); c.set_source_rgb(*hexc(k)); c.fill()
        lin(c, 0, H * .82, 0, H, [("F6E3BE", 0), ("DDB97E", 1)]); c.rectangle(0, H * .82, W, H); c.fill()
        c.save(); c.translate(W * .7, H * .9)
        for i in range(10):
            c.move_to(0, 0); c.arc(0, 0, 92, i * math.pi / 5, (i + 1) * math.pi / 5); c.close_path(); c.set_source_rgb(*hexc("F0567A" if i % 2 else "FFFFFF")); c.fill()
        c.restore()
    elif name == "city":
        lin(c, 0, 0, 0, H, ["0B1033", "2B1C5A", "7A2F7F", "E0607E"]); c.paint()
        for _ in range(110): c.arc(r.uniform(0, W), r.uniform(0, H * .45), r.uniform(.6, 2), 0, 7); c.set_source_rgba(1, 1, 1, r.uniform(.3, .9)); c.fill()
        for layer, (k, lo, hi) in enumerate([("3A2468", .42, .6), ("1E1546", .5, .7), ("0D0A24", .6, .84)]):
            x = -20
            while x < W:
                w = r.uniform(55, 120); y = H * r.uniform(lo, hi); c.rectangle(x, y, w, H); c.set_source_rgb(*hexc(k)); c.fill()
                if layer:
                    for wx in range(int(x + 10), int(x + w - 12), 19):
                        for wy in range(int(y + 16), H - 60, 27):
                            if r.random() < .42: c.rectangle(wx, wy, 8, 13); c.set_source_rgba(*hexc(r.choice(["FFD27A", "FFB36B", "8BE3F5", "F6A6D8"])), r.uniform(.5, 1)); c.fill()
                x += w + r.uniform(-4, 14)
    elif name == "bloom":
        lin(c, 0, 0, W, H, ["DDF3DC", "A5D6A7", "4E9B78"]); c.paint()
        for _ in range(26): x, y, q = r.uniform(0, W), r.uniform(0, H), r.uniform(40, 110); rad(c, x, y, q, [("F4FFE8", .45), ("F4FFE8", .3), ("F4FFE8", 0)]); c.arc(x, y, q, 0, 7); c.fill()
        for _ in range(17):
            x, y, q = r.uniform(40, W - 40), r.uniform(H * .25, H), r.uniform(48, 104); p, d = r.choice([("FF8FB8", "E2447F"), ("FFC5D9", "F0709F"), ("FFD978", "F2993D"), ("D3B6FF", "8B5CF6")])
            c.set_source_rgb(*hexc("2F7A57")); c.set_line_width(8); c.move_to(x, y); c.curve_to(x + 10, y + 120, x - 24, y + 240, x, H + 40); c.stroke()
            for ring, n in ((1, 9), (.66, 7)):
                for i in range(n):
                    c.save(); c.translate(x, y); c.rotate(i * 6.283 / n + ring); c.scale(.4, 1); c.arc(0, -q * .56 * ring, q * .55 * ring, 0, 7); c.restore(); lin(c, x, y, x, y - q, [d, p]); c.fill()
            c.arc(x, y, q * .2, 0, 7); c.set_source_rgb(*hexc("FFE28A")); c.fill()
    elif name == "snow":
        lin(c, 0, 0, 0, H * .7, ["5B86C9", "A9C6EC", "F3E3EE"]); c.paint()
        for i, (y, a, k, k2) in enumerate([(.5, .06, "8FA9D6", "C9D8F0"), (.6, .05, "B5C7E8", "E4ECFA"), (.74, .03, "DCE7F8", "FFFFFF")]): ridge(c, W, H, y, a, i + 21, k, k2)
        for i in range(30):
            y = H * (.66 + .3 * r.random()); x = r.uniform(0, W); q = 40 + (y / H - .66) * 420
            for j in range(3):
                c.move_to(x, y - q * (2 - j * .45)); c.line_to(x - q * (.42 + j * .13), y - q * (1.05 - j * .5)); c.line_to(x + q * (.42 + j * .13), y - q * (1.05 - j * .5)); c.close_path(); c.set_source_rgb(*hexc(["3E6B78", "2F5966", "244B58"][j])); c.fill()
                c.move_to(x, y - q * (2 - j * .45)); c.line_to(x - q * .2, y - q * (1.55 - j * .48)); c.line_to(x + q * .16, y - q * (1.6 - j * .48)); c.close_path(); c.set_source_rgb(.96, .98, 1); c.fill()
        for _ in range(150): c.arc(r.uniform(0, W), r.uniform(0, H), r.uniform(1.5, 5), 0, 7); c.set_source_rgba(1, 1, 1, r.uniform(.4, .95)); c.fill()
    else:  # portrait – a stylised illustrated figure
        lin(c, 0, 0, W, H, ["FFD9C2", "F9A8B8", "C084DB"]); c.paint()
        c.arc(W * .5, H * .4, W * .4, 0, 7); c.set_source_rgba(1, .96, .86, .6); c.fill()
        sk, sk2, hr = "8D5A3C", "A86E4B", "24151C"
        c.set_source_rgb(*hexc(hr))
        for i in range(34): t = i / 34 * 6.283; c.arc(W * .5 + W * .215 * math.cos(t), H * .335 + W * .215 * math.sin(t), W * .1, 0, 7); c.fill()
        c.arc(W * .5, H * .335, W * .24, 0, 7); c.fill()
        c.move_to(W * .1, H); c.curve_to(W * .13, H * .72, W * .34, H * .69, W * .5, H * .69); c.curve_to(W * .66, H * .69, W * .87, H * .72, W * .9, H); c.close_path(); lin(c, 0, H * .7, W, H, ["06B6D4", "6D4BE0"]); c.fill()
        c.rectangle(W * .43, H * .5, W * .14, H * .17); c.set_source_rgb(*hexc("7A4B31")); c.fill(); c.save(); c.translate(W * .5, H * .675); c.scale(1, .5); c.arc(0, 0, W * .1, 0, 7); c.restore(); c.fill()
        c.save(); c.translate(W * .5, H * .405); c.scale(.8, 1.06); c.arc(0, 0, W * .2, 0, 7); c.restore(); lin(c, W * .32, 0, W * .68, 0, [sk2, sk]); c.fill()
        for sx in (-1, 1):
            c.set_source_rgb(*hexc(hr)); c.set_line_width(9); c.set_line_cap(1); c.move_to(W * .5 + sx * W * .035, H * .362); c.curve_to(W * .5 + sx * W * .06, H * .347, W * .5 + sx * W * .09, H * .347, W * .5 + sx * W * .115, H * .36); c.stroke()
            c.set_line_width(7); c.move_to(W * .5 + sx * W * .042, H * .392); c.curve_to(W * .5 + sx * W * .06, H * .405, W * .5 + sx * W * .09, H * .405, W * .5 + sx * W * .108, H * .39); c.stroke()
            rad(c, W * .5 + sx * W * .1, H * .45, W * .055, [("E8637E", .55), ("E8637E", 0)]); c.paint()
            c.arc(W * .5 + sx * W * .172, H * .47, 12, 0, 7); c.set_source_rgb(*hexc("FFD27A")); c.fill()
        c.set_source_rgb(*hexc("6E422B")); c.set_line_width(6); c.move_to(W * .485, H * .445); c.curve_to(W * .49, H * .453, W * .51, H * .453, W * .515, H * .445); c.stroke()
        c.move_to(W * .455, H * .485); c.curve_to(W * .48, H * .478, W * .52, H * .478, W * .545, H * .485); c.curve_to(W * .52, H * .515, W * .48, H * .515, W * .455, H * .485); c.set_source_rgb(*hexc("C23B5A")); c.fill()
    return to_pil(s).convert("RGB")


def samples():
    out = os.path.join(RES, "Samples"); os.makedirs(out, exist_ok=True)
    for n in ("sunset", "ocean", "city", "bloom", "snow", "portrait"):
        scene(n).save(os.path.join(out, f"sample_{n}.jpg"), quality=88)
    from skimage import data   # both CC0
    Image.fromarray(data.coffee()).save(os.path.join(out, "sample_coffee.jpg"), quality=90)
    Image.fromarray(data.chelsea()).save(os.path.join(out, "sample_cat.jpg"), quality=90)


if __name__ == "__main__":
    ic = icon(); d = os.path.join(CAT, "AppIcon.appiconset"); ic.save(os.path.join(d, "AppIcon-1024.png"))
    json.dump({"images": [{"idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": "AppIcon-1024.png"}], "info": {"author": "xcode", "version": 1}}, open(os.path.join(d, "Contents.json"), "w"), indent=1)
    imageset("LaunchLogo", logo())
    imageset("BrandMark", logo(384))
    samples()
    stickers(json.load(open(sys.argv[1])))
