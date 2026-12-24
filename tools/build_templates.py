"""Writes Resources/templates.json: 22 categories x 5 original designs.

16 page constructions below are combined with per-category copy, colour and stickers.
To add a template by hand, append an object with the same shape to templates.json.
"""
import json, os, re, itertools
P = lambda x, y, w, h, s="bloom", **k: dict(kind="photo", x=x, y=y, w=w, h=h, sample=s, **k)
S = lambda x, y, w, h, cols, shape="rect", **k: dict(kind="shape", x=x, y=y, w=w, h=h, colours=cols if isinstance(cols, list) else [cols], shape=shape, **k)
K = lambda x, y, w, i, W, H, rot=0, **k: dict(kind="sticker", x=x, y=y, w=w, h=w * W / H, sticker="stk_" + i, rotation=rot, **k)
def T(x, y, w, h, s, size, col, font="SF Rounded", **k):
    base = {f: k.pop(f) for f in list(k) if f in ("rotation", "opacity")}
    return dict(kind="text", x=x, y=y, w=w, h=h, text=dict(string=s, size=size, colours=col if isinstance(col, list) else [col], font=font, **k), **base)

PO, SQ, ST, WI = (1080, 1350), (1080, 1080), (1080, 1920), (1280, 720)
# c: bg, bg2, accent, ink, soft   t: headline, sub, small   f: display font, text font   p: samples   k: stickers
def arch_hero(c, t, f, p, k):
    W, H = PO
    return W, H, [c[0]], [P(.5, .40, .86, .68, p[0], corner=.10), T(.5, .82, .86, .11, t[0], .098, c[3], f[0], bold=True), T(.5, .905, .8, .05, t[1], .036, c[2], f[1], tracking=.06), K(.87, .10, .17, k[0], W, H, 12)]
def full_bleed(c, t, f, p, k):
    W, H = ST
    return W, H, [c[0]], [P(.5, .5, 1, 1, p[0]), S(.5, .81, 1, .38, ["00000000", c[0]], "rect"), S(.5, .955, 1, .10, c[0]), T(.5, .77, .88, .16, t[0], .125, "FFFFFF", f[0], bold=True, shadow=.4), S(.5, .865, .14, .004, c[2]), T(.5, .90, .82, .05, t[1], .042, "FFFFFF", f[1], tracking=.04)]
def arch_top(c, t, f, p, k):
    W, H = ST
    return W, H, [c[0], c[1]], [P(.5, .37, .76, .56, p[0], shape="arch", borderWidth=.012, borderColour=c[4]), T(.5, .735, .88, .13, t[0], .115, c[3], f[0]), T(.5, .825, .78, .05, t[1], .04, c[2], f[1], tracking=.12), T(.5, .905, .78, .04, t[2], .032, c[3], f[1], opacity=.7), K(.84, .63, .2, k[0], W, H, 14), K(.16, .12, .15, k[1], W, H, -14)]
def polaroids(c, t, f, p, k):
    W, H = PO; e = []
    for x, y, r, s in ((.30, .34, -8, p[0]), (.70, .38, 7, p[1]), (.47, .60, -2, p[2])):
        e += [S(x, y + .018, .46, .40, "FFFFFF", rotation=r), P(x, y - .012, .41, .315, s, rotation=r)]
    return W, H, [c[0], c[1]], e + [T(.5, .88, .9, .1, t[0], .092, c[3], f[0]), T(.5, .955, .8, .04, t[1], .032, c[3], f[1], opacity=.75), K(.88, .12, .16, k[0], W, H, 15), K(.10, .76, .14, k[1], W, H, -12)]
def split_v(c, t, f, p, k):
    W, H = SQ
    return W, H, [c[0]], [P(.27, .5, .54, 1, p[0]), T(.775, .30, .38, .24, t[0], .088, c[3], f[0], bold=True, align="left"), S(.62, .47, .07, .008, c[2]), T(.775, .58, .38, .16, t[1], .036, c[3], f[1], align="left", lineSpacing=.18), T(.775, .86, .38, .05, t[2], .028, c[2], f[1], align="left", bold=True), K(.55, .13, .17, k[0], W, H, 10)]
def circle_focus(c, t, f, p, k):
    W, H = SQ
    return W, H, [c[0], c[1]], [S(.5, .43, .70, .70, c[2], "circle", opacity=.28), S(.5, .43, .63, .63, c[4], "circle"), P(.5, .43, .59, .59, p[0], shape="circle"), T(.5, .855, .92, .11, t[0], .096, c[3], f[0], bold=True), T(.5, .94, .8, .05, t[1], .034, c[3], f[1], opacity=.8), K(.80, .68, .19, k[0], W, H, 12), K(.17, .19, .15, k[1], W, H, -12)]
def grid4(c, t, f, p, k):
    W, H = PO; g = [(.265, .215), (.735, .215), (.265, .785), (.735, .785)]
    return W, H, [c[0]], [P(x, y, .45, .37, p[i % 3], corner=.08) for i, (x, y) in enumerate(g)] + [T(.5, .475, .92, .10, t[0], .09, c[3], f[0], bold=True), T(.5, .55, .84, .045, t[1], .034, c[2], f[1], tracking=.06)]
def film(c, t, f, p, k):
    W, H = ST; e = [S(.5, .43, .64, .78, "111116")]
    for i in range(11): e += [S(.215, .075 + i * .071, .035, .022, "F4F1EA", corner=.4), S(.785, .075 + i * .071, .035, .022, "F4F1EA", corner=.4)]
    e += [P(.5, .175 + i * .255, .47, .235, p[i]) for i in range(3)]
    return W, H, [c[0], c[1]], e + [T(.5, .88, .9, .08, t[0], .10, c[3], f[0]), T(.5, .945, .8, .035, t[1], .034, c[3], f[1], opacity=.75), K(.86, .80, .18, k[0], W, H, 14)]
def banner(c, t, f, p, k):
    W, H = WI
    return W, H, [c[0], c[1]], [P(.71, .5, .58, 1, p[0]), S(.40, .5, .16, 1.3, c[0], rotation=9), T(.225, .40, .42, .46, t[0], .078, c[3], f[0], bold=True, align="left"), T(.225, .72, .42, .12, t[1], .026, c[3], f[1], align="left"), S(.105, .87, .15, .10, c[2], corner=1), T(.105, .87, .14, .07, t[2], .018, "FFFFFF", f[1], bold=True), K(.92, .20, .11, k[0], W, H, 10)]
def quote_card(c, t, f, p, k):
    W, H = SQ
    return W, H, [c[0], c[1]], [S(.5, .5, .86, .86, c[4], borderWidth=.006), T(.5, .235, .3, .22, "\u201c", .26, c[2], "Georgia", bold=True), T(.5, .50, .74, .34, t[0], .076, c[3], f[0], lineSpacing=.1), S(.5, .73, .1, .006, c[2]), T(.5, .80, .7, .05, t[1], .032, c[3], f[1], tracking=.08), K(.86, .15, .15, k[0], W, H, 12)]
def before_after(c, t, f, p, k):
    W, H = SQ
    return W, H, [c[0]], [P(.265, .43, .45, .70, p[0], corner=.06), P(.735, .43, .45, .70, p[0], corner=.06, filterID=p[3]), T(.265, .735, .24, .055, "BEFORE", .028, "FFFFFF", f[1], bold=True, background="000000"), T(.735, .735, .24, .055, "AFTER", .028, "FFFFFF", f[1], bold=True, background=c[2]), T(.5, .87, .92, .09, t[0], .076, c[3], f[0], bold=True), T(.5, .945, .8, .04, t[1], .03, c[3], f[1], opacity=.75)]
def magazine(c, t, f, p, k):
    W, H = PO
    return W, H, [c[0]], [P(.5, .5, 1, 1, p[0]), T(.5, .10, .96, .15, t[0].upper(), .165, "FFFFFF", f[0], bold=True, tracking=.02), T(.27, .70, .42, .12, t[1], .046, "FFFFFF", f[1], align="left", bold=True, shadow=.5), S(.165, .795, .2, .005, c[2]), T(.27, .85, .42, .07, t[2], .03, "FFFFFF", f[1], align="left", shadow=.5), S(.86, .90, .17, .055, c[2], corner=1), T(.86, .90, .17, .035, "NO. 01", .024, "FFFFFF", f[1], bold=True)]
def ticket(c, t, f, p, k):
    W, H = PO
    return W, H, [c[0], c[1]], [S(.5, .5, .84, .86, c[4], corner=.09), S(.08, .655, .09, .072, c[0], "circle"), S(.92, .655, .09, .072, c[1], "circle"), P(.5, .335, .74, .47, p[0], corner=.08)] + [S(.16 + i * .0523, .655, .025, .004, c[2]) for i in range(14)] + [T(.5, .745, .74, .09, t[0], .082, c[3], f[0], bold=True), T(.5, .825, .7, .045, t[1], .034, c[3], f[1]), T(.5, .88, .7, .04, t[2], .03, c[2], f[1], bold=True), K(.84, .115, .17, k[0], W, H, 12)]
def trio(c, t, f, p, k):
    W, H = SQ
    return W, H, [c[0]], [T(.5, .115, .92, .11, t[0], .092, c[3], f[0], bold=True), T(.5, .20, .84, .045, t[1], .032, c[2], f[1], tracking=.06), P(.19, .58, .29, .62, p[0], corner=1), P(.5, .62, .29, .62, p[1], corner=1), P(.81, .58, .29, .62, p[2], corner=1), K(.86, .22, .13, k[0], W, H, 14)]
def heart(c, t, f, p, k):
    W, H = SQ
    return W, H, [c[0], c[1]], [S(.52, .44, .72, .66, c[2], "heart", opacity=.45), P(.5, .42, .72, .66, p[0], shape="heart"), T(.5, .86, .92, .11, t[0], .098, c[3], f[0]), T(.5, .945, .8, .04, t[1], .032, c[3], f[1], opacity=.8), K(.84, .72, .17, k[0], W, H, 12), K(.15, .17, .14, k[1], W, H, -12)]
def diagonal(c, t, f, p, k):
    W, H = ST
    return W, H, [c[0], c[1]], [S(.5, .30, 1.3, .30, c[2], rotation=-8, opacity=.9), P(.5, .33, .80, .40, p[0], rotation=-4, corner=.05, borderWidth=.014, borderColour="FFFFFF"), P(.36, .64, .46, .24, p[1], rotation=5, corner=.05, borderWidth=.012, borderColour="FFFFFF"), T(.5, .83, .92, .10, t[0], .115, c[3], f[0], bold=True), T(.5, .905, .82, .045, t[1], .04, c[3], f[1], opacity=.85), K(.76, .64, .25, k[0], W, H, 12)]

SUN, OCE, CIT, BLO, SNO, POR, COF, CAT = "sunset ocean city bloom snow portrait coffee cat".split()
C = {  # category: [(arch, palette, texts, fonts, photos+filter, stickers) x5]
"Birthday": [(arch_hero, "FFF4E6 FFE1EC E8487F 4A1D3A FFFFFF", "Happy Birthday|make a wish, make it loud|", "Marker Felt/SF Rounded", (POR, BLO, SUN), "birthday_cake balloon"),
  (circle_focus, "7C3AED EC4899 FDE68A FFFFFF FFFFFF", "Best Day Ever|one more trip around the sun|", "SF Rounded/SF Rounded", (POR,), "party_popper balloon"),
  (polaroids, "FFE7A8 FFC3A0 E8487F 5B2333 FFFFFF", "Another year of you|cake first, photos later|", "Noteworthy/SF Rounded", (BLO, POR, COF), "cupcake wrapped_gift"),
  (ticket, "1E1B4B 5B21B6 EC4899 1E1B4B FFFFFF", "You're Invited|Birthday party at our place|SATURDAY 7 PM", "Futura/Avenir Next", (CIT,), "partying_face balloon"),
  (diagonal, "0E7490 7C3AED F9A8D4 FFFFFF FFFFFF", "Party Mode|bring your dancing shoes|", "Chalkboard SE/SF Rounded", (CIT, POR), "confetti_ball candle")],
"Wedding": [(arch_top, "F7F1E8 EADFCF B08D57 3F3428 FFFFFF", "Amara & David|SAVE THE DATE|14 June, by the water", "Snell Roundhand/Didot", (OCE,), "ring rose"),
  (ticket, "DCE5DA B9C9B8 7D8F69 33402F FBFAF5", "We're Getting Married|join us for dinner and dancing|RSVP BY 1 MAY", "Didot/Avenir Next", (BLO,), "bouquet dove"),
  (full_bleed, "2B1D2E 2B1D2E E9C7A5 FFFFFF FFFFFF", "Forever Starts Here|a day to remember|", "Snell Roundhand/Cochin", (SUN,), "ring"),
  (split_v, "FBF7F2 FBF7F2 C48A7A 3A2A28 FFFFFF", "Two hearts, one home|With love, we celebrate our families becoming one.|WITH GRATITUDE", "Bodoni 72/Avenir Next", (BLO,), "white_heart"),
  (grid4, "FFFFFF FFFFFF B08D57 2E2620 FFFFFF", "The Wedding Day|every small moment|", "Savoye LET/Didot", (OCE, BLO, SUN), "ring")],
"Anniversary": [(heart, "5B1230 A61E4D F9A8D4 FFFFFF FFFFFF", "Still My Favourite|ten years and counting|", "Snell Roundhand/Avenir Next", (SUN,), "heart_with_ribbon rose"),
  (polaroids, "F3E8FF E9D5FF 7C3AED 3B1D5E FFFFFF", "Then, now, always|our story so far|", "Bradley Hand/SF Rounded", (OCE, SUN, COF), "two_hearts growing_heart"),
  (film, "2A1A24 5A2A3E F9C6D0 FFFFFF FFFFFF", "Us, in frames|a love story in three acts|", "Didot/Avenir Next", (COF, CIT, SUN), "revolving_hearts"),
  (circle_focus, "FFF1E6 FFD7C2 C2410C 5A2110 FFFFFF", "Cheers to Us|here's to the next chapter|", "Copperplate/Avenir Next", (COF,), "clinking_glasses sparkles"),
  (full_bleed, "1F1235 1F1235 F0ABFC FFFFFF FFFFFF", "Golden Together|happy anniversary, my love|", "Savoye LET/Cochin", (SUN,), "ring")],
"Love": [(heart, "FFE4EC FFC2D4 E11D62 7A0F3A FFFFFF", "You + Me|my favourite place is next to you|", "Marker Felt/SF Rounded", (BLO,), "heart_with_arrow kiss_mark"),
  (quote_card, "BE185D F472B6 FFE4EC FFFFFF FFFFFF", "You feel like sunlight on a slow morning.|FOR YOU|", "Didot/Avenir Next", (), "love_letter"),
  (arch_top, "FCE7F3 FBCFE8 DB2777 6B1340 FFFFFF", "Love Notes|WRITTEN IN LIGHT|for the one who stays", "Snell Roundhand/Avenir Next", (POR,), "rose sparkling_heart"),
  (trio, "FFF5F7 FFF5F7 E11D62 5E1230 FFFFFF", "Three Little Words|said every day|", "Bodoni 72/Avenir Next", (BLO, SUN, OCE), "smiling_face_with_hearts"),
  (diagonal, "9D174D F43F5E FFD1DC FFFFFF FFFFFF", "Crazy About You|now and later|", "Noteworthy/SF Rounded", (SUN, POR), "heart_on_fire")],
"Travel": [(magazine, "0B2B3A 0B2B3A F59E0B FFFFFF FFFFFF", "Wander|48 hours by the sea|What to pack, eat and skip", "Futura/Avenir Next", (OCE,), "airplane"),
  (film, "FDE8C8 F6C28B B45309 4A2508 FFFFFF", "Road Trip|windows down, music up|", "Marker Felt/SF Rounded", (SUN, OCE, SNO), "compass"),
  (grid4, "ECFEFF ECFEFF 0891B2 0E3A47 FFFFFF", "Postcards Home|wish you were here|", "American Typewriter/Avenir Next", (OCE, SUN, CIT), "world_map"),
  (full_bleed, "2A1144 2A1144 FDBA74 FFFFFF FFFFFF", "Nairobi Nights|golden light, open skies|", "Futura/Avenir Next", (SUN,), "camera"),
  (diagonal, "0369A1 22D3EE FDE68A FFFFFF FFFFFF", "Out of Office|back when the tan fades|", "SF Rounded/SF Rounded", (OCE, SUN), "beach_with_umbrella")],
"Business": [(banner, "0F172A 1E293B 3B82F6 FFFFFF FFFFFF", "Grow your business|Practical advice every week|FOLLOW", "Avenir Next/Avenir Next", (CIT,), "light_bulb"),
  (split_v, "F8FAFC F8FAFC 2563EB 0F172A FFFFFF", "We're Hiring|Join a small team doing careful work.|APPLY TODAY", "Helvetica Neue/Avenir Next", (CIT,), "laptop"),
  (arch_hero, "EEF2FF EEF2FF 4F46E5 1E1B4B FFFFFF", "Meet the Team|the people behind the work|", "Avenir Next/Avenir Next", (COF,), "handshake"),
  (quote_card, "111827 1F2937 38BDF8 FFFFFF 475569", "Good work is quiet. Great work gets shared.|MONDAY NOTE|", "Avenir Next/Avenir Next", (), "sparkles"),
  (ticket, "0F766E 115E59 F59E0B 0F2E2B FFFFFF", "Open House|come see what we're building|THURSDAY 5 PM", "Optima/Avenir Next", (CIT,), "bubble_tea")],
"Fashion": [(magazine, "1A1A1A 1A1A1A EC4899 FFFFFF FFFFFF", "Muse|The colour issue|Bold prints, soft tailoring", "Didot/Avenir Next", (POR,), "dress"),
  (trio, "F5F0EA F5F0EA A16207 292018 FFFFFF", "The Edit|three looks, one weekend|", "Bodoni 72/Avenir Next", (POR, CIT, BLO), "handbag"),
  (split_v, "18181B 18181B F472B6 FFFFFF FFFFFF", "New Season|Layers made for warm days and late nights.|SHOP THE LOOK", "Didot/Avenir Next", (POR,), "sunglasses"),
  (diagonal, "DB2777 7C3AED FDE68A FFFFFF FFFFFF", "Street Style|seen this week|", "Futura/Avenir Next", (CIT, POR), "high_heeled_shoe"),
  (arch_top, "EFE7DD D9C7B3 7C5A3A 2E2118 FFFFFF", "Soft Neutrals|LOOKBOOK|pieces that stay with you", "Cochin/Avenir Next", (POR,), "womans_hat purse")],
"Beauty": [(arch_top, "FDEFF2 F9D5DD DB6A86 5C2436 FFFFFF", "Glow Ritual|SKIN FIRST|five minutes, morning and night", "Didot/Avenir Next", (POR,), "lipstick sparkles"),
  (before_after, "FFF7F5 FFF7F5 E8637E 4A2030 FFFFFF", "The Fresh Face|same light, softer finish|", "SF Serif/Avenir Next", (POR, "", "", "honey_gold"), ""),
  (circle_focus, "F9A8D4 C084FC FFFFFF FFFFFF FFFFFF", "Beauty Hour|book your seat today|", "SF Rounded/SF Rounded", (POR,), "nail_polish cherry_blossom"),
  (split_v, "FFF1EC FFF1EC EA580C 431407 FFFFFF", "Everyday Glow|Light layers, warm cheeks and a balm that lasts.|BEAUTY NOTES", "Bodoni 72/Avenir Next", (POR,), "hibiscus"),
  (quote_card, "FBCFE8 E9D5FF BE185D 4A154B FFFFFF", "Skin with stories is beautiful skin.|SELF CARE SUNDAY|", "Cochin/Avenir Next", (), "blossom")],
"Christmas": [(arch_hero, "14532D 14532D FCD34D FFFFFF FFFFFF", "Merry Christmas|from our family to yours|", "Snell Roundhand/Avenir Next", (SNO,), "christmas_tree star"),
  (polaroids, "991B1B 7F1D1D FCD34D FFFFFF FFFFFF", "Joy, wrapped up|the best bits of December|", "Noteworthy/SF Rounded", (SNO, COF, CAT), "santa_claus snowflake"),
  (ticket, "7F1D1D 14532D B91C1C 3F1010 FFFBF2", "Christmas Dinner|bring stories and stretchy trousers|25 DECEMBER, 1 PM", "Georgia/Avenir Next", (SNO,), "bell cookie"),
  (full_bleed, "0C2340 0C2340 E0F2FE FFFFFF FFFFFF", "Let It Glow|warm wishes on a cold night|", "Savoye LET/Avenir Next", (SNO,), "snowflake"),
  (circle_focus, "166534 DC2626 FDE68A FFFFFF FFFFFF", "Ho Ho Home|together again|", "Marker Felt/SF Rounded", (CAT,), "snowman sled")],
"New Year": [(full_bleed, "0B0B2B 0B0B2B FCD34D FFFFFF FFFFFF", "Hello, New Year|twelve blank pages|", "Didot/Avenir Next", (CIT,), "sparkles"),
  (ticket, "111827 312E81 F59E0B 111827 FFFFFF", "Countdown Party|dress code: anything that sparkles|31 DECEMBER, 9 PM", "Futura/Avenir Next", (CIT,), "clinking_glasses"),
  (grid4, "FFFBEB FFFBEB B45309 1C1917 FFFFFF", "Year in Review|four photos, one good year|", "Avenir Next/Avenir Next", (SUN, OCE, COF), "star"),
  (diagonal, "1E1B4B 6D28D9 FCD34D FFFFFF FFFFFF", "Cheers to Better|onwards and upwards|", "SF Rounded/SF Rounded", (CIT, SUN), "bottle_with_popping_cork"),
  (quote_card, "0F172A 4C1D95 FDE68A FFFFFF FDE68A", "Less rushing. More looking up.|MY ONE RESOLUTION|", "SF Serif/Avenir Next", (), "shooting_star")],
"Graduation": [(arch_hero, "1E3A8A 1E3A8A FCD34D FFFFFF FFFFFF", "She Did It!|class of the brave|", "Georgia/Avenir Next", (POR,), "graduation_cap"),
  (ticket, "0F172A 1D4ED8 1D4ED8 0F172A FFFFFF", "Graduation Party|four years, one big thank-you|SUNDAY 2 PM", "Baskerville/Avenir Next", (CIT,), "scroll"),
  (circle_focus, "7C2D12 EA580C FDE68A FFFFFF FFFFFF", "Cap. Gown. Done.|next stop, everywhere|", "Futura/Avenir Next", (POR,), "graduation_cap trophy"),
  (film, "E0E7FF C7D2FE 3730A3 1E1B4B FFFFFF", "From Day One|first class to last bow|", "American Typewriter/Avenir Next", (COF, CIT, POR), "books"),
  (split_v, "FFFBF0 FFFBF0 B45309 292524 FFFFFF", "The Tassel Was Worth It|Thank you to everyone who believed first.|WITH HONOURS", "Baskerville/Avenir Next", (POR,), "sports_medal")],
"Family": [(grid4, "FFF7ED FFF7ED EA580C 431407 FFFFFF", "Our Little Crew|loud, messy, perfect|", "Marker Felt/SF Rounded", (COF, CAT, OCE), "house_with_garden"),
  (polaroids, "D9F99D A7F3D0 15803D 14402A FFFFFF", "Sunday at Home|nowhere else to be|", "Noteworthy/SF Rounded", (CAT, COF, BLO), "teddy_bear potted_plant"),
  (trio, "F0F9FF F0F9FF 0284C7 0C3550 FFFFFF", "Growing Up Fast|blink and it's summer again|", "Chalkboard SE/SF Rounded", (OCE, BLO, CAT), "balloon"),
  (arch_top, "FEF3C7 FDE1B0 B45309 4A2A0A FFFFFF", "The Whole Family|TOGETHER AT LAST|same table, same jokes", "Georgia/Avenir Next", (SUN,), "people_hugging red_heart"),
  (film, "FCE7F3 DDD6FE 7C3AED 3B1D5E FFFFFF", "Home Movies|starring all of us|", "Bradley Hand/SF Rounded", (CAT, BLO, COF), "popcorn")],
"Social Media": [(diagonal, "8B5CF6 EC4899 06B6D4 FFFFFF FFFFFF", "New Post Up|tap in before it's gone|", "SF Rounded/SF Rounded", (POR, CIT), "waving_hand"),
  (banner, "4C1D95 BE185D 06B6D4 FFFFFF FFFFFF", "I tried it for 30 days|Here is what really changed|WATCH", "Futura/Avenir Next", (POR,), "exploding_head"),
  (circle_focus, "06B6D4 8B5CF6 FFFFFF FFFFFF FFFFFF", "Ask Me Anything|questions open all day|", "SF Rounded/SF Rounded", (POR,), "thinking_face sparkles"),
  (quote_card, "FDF2F8 EDE9FE EC4899 2E1065 C4B5FD", "Save this for the day you need it.|PINNED THOUGHT|", "Avenir Next/Avenir Next", (), "hundred_points"),
  (arch_hero, "ECFDF5 ECFDF5 059669 064E3B FFFFFF", "Giveaway Time|follow, share, cross your fingers|", "Marker Felt/SF Rounded", (COF,), "wrapped_gift")],
"Quotes": [(quote_card, "FDE68A FCA5A5 B91C1C 451A1A FFFFFF", "Start before you feel ready.|TODAY'S REMINDER|", "Didot/Avenir Next", (), "sun"),
  (quote_card, "CFFAFE A5F3FC 0E7490 083344 FFFFFF", "Breathe in. Let the tide do the rest.|SLOW DOWN|", "Cochin/Avenir Next", (), "water_wave"),
  (full_bleed, "10231B 10231B BBF7D0 FFFFFF FFFFFF", "Bloom where you stand|a note to self|", "Snell Roundhand/Avenir Next", (BLO,), "herb"),
  (split_v, "1C1917 1C1917 FDBA74 FFFFFF FFFFFF", "Keep going|Small steps still cross whole countries.|DAILY LINE", "Bodoni 72/Avenir Next", (SUN,), "sparkles"),
  (quote_card, "EDE9FE DDD6FE 6D28D9 2E1065 FFFFFF", "Be the calm you were looking for.|KEEP THIS ONE|", "American Typewriter/Avenir Next", (), "crescent_moon")],
"Before and After": [(before_after, "0F172A 0F172A EC4899 FFFFFF FFFFFF", "One Tap Later|edited in Lumivexa|", "SF Rounded/SF Rounded", (SUN, "", "", "teal_drama"), ""),
  (before_after, "FFFFFF FFFFFF 8B5CF6 1E1B4B FFFFFF", "Room to Glow|light changes everything|", "Futura/Avenir Next", (COF, "", "", "golden_crust"), ""),
  (before_after, "F0FDF4 F0FDF4 16A34A 14321F FFFFFF", "Garden Makeover|twelve weeks apart|", "Georgia/Avenir Next", (BLO, "", "", "green_garden"), ""),
  (before_after, "18181B 18181B F59E0B FFFFFF FFFFFF", "Colour Grade|flat file to final frame|", "Avenir Next/Avenir Next", (CIT, "", "", "neon_alley"), ""),
  (before_after, "FFF7ED FFF7ED DB2777 431407 FFFFFF", "Same Cat, New Mood|a very serious study|", "Marker Felt/SF Rounded", (CAT, "", "", "vintage_soul"), "")],
"Lifestyle": [(arch_hero, "F5F5F4 F5F5F4 A8763E 292524 FFFFFF", "Slow Mornings|coffee before conversation|", "Cochin/Avenir Next", (COF,), "hot_beverage"),
  (trio, "FEFCE8 FEFCE8 A16207 3B2F0B FFFFFF", "Weekend List|sleep, sun, something sweet|", "Noteworthy/SF Rounded", (COF, BLO, OCE), "doughnut"),
  (magazine, "3B2A1E 3B2A1E D97706 FFFFFF FFFFFF", "Habit|The quiet hour|Ten ideas for a softer start", "Didot/Avenir Next", (COF,), "light_bulb"),
  (split_v, "ECFCCB ECFCCB 4D7C0F 1F2E0B FFFFFF", "Plant Diary|Water on Tuesday. Talk to them daily.|WEEK 12", "American Typewriter/Avenir Next", (BLO,), "potted_plant"),
  (diagonal, "0891B2 34D399 FEF08A FFFFFF FFFFFF", "Move Your Body|then rest it well|", "SF Rounded/SF Rounded", (OCE, SNO), "bicycle")],
"Photography": [(full_bleed, "0A0A0A 0A0A0A F5F5F4 FFFFFF FFFFFF", "Chasing Light|a photo series|", "Helvetica Neue/Avenir Next", (SUN,), "camera"),
  (film, "0F0F12 27272A E5E5E5 FFFFFF FFFFFF", "Contact Sheet|roll 24, frames 1 to 3|", "Courier New/Courier New", (CIT, SNO, SUN), "camera"),
  (grid4, "FFFFFF FFFFFF 525252 0A0A0A FFFFFF", "Portfolio|selected work|", "Helvetica Neue/Avenir Next", (SNO, CIT, SUN), "camera"),
  (arch_hero, "1C1C1E 1C1C1E A1A1AA FFFFFF FFFFFF", "Blue Hour|24 mm, f/2, 1/60 s|", "Avenir Next/Menlo", (CIT,), "crescent_moon"),
  (magazine, "20303A 20303A 38BDF8 FFFFFF FFFFFF", "Frame|Winter in twelve pictures|Notes from a cold week", "Bodoni 72/Avenir Next", (SNO,), "snowflake")],
"Friendship": [(polaroids, "FED7AA FBCFE8 DB2777 4A1D3A FFFFFF", "My People|found family, kept forever|", "Marker Felt/SF Rounded", (OCE, SUN, COF), "raising_hands people_hugging"),
  (trio, "EEF2FF EEF2FF 4F46E5 1E1B4B FFFFFF", "The Group Chat|in real life|", "Chalkboard SE/SF Rounded", (CIT, OCE, COF), "victory_hand"),
  (heart, "FEF9C3 FDE68A F59E0B 5A3A06 FFFFFF", "Besties|since forever|", "Noteworthy/SF Rounded", (OCE,), "yellow_heart smiling_face_with_sunglasses"),
  (diagonal, "F97316 EC4899 FEF08A FFFFFF FFFFFF", "Same Energy|zero sleep, all laughs|", "SF Rounded/SF Rounded", (CIT, OCE), "zany_face"),
  (quote_card, "DBEAFE E0E7FF 2563EB 172554 FFFFFF", "Good friends save you the window seat.|THANK YOU|", "Bradley Hand/SF Rounded", (), "handshake")],
"Baby Shower": [(circle_focus, "BAE6FD DDD6FE FFFFFF 1E3A5F FFFFFF", "Oh Baby!|a little someone is on the way|", "Noteworthy/SF Rounded", (CAT,), "teddy_bear cloud"),
  (ticket, "FBCFE8 BAE6FD DB2777 4A2040 FFFFFF", "Baby Shower|tea, cake and tiny socks|SATURDAY 3 PM", "Bradley Hand/SF Rounded", (BLO,), "teddy_bear"),
  (arch_top, "FEF9C3 FDE8D7 D97706 5A3A1A FFFFFF", "Little Sunshine|COMING SOON|we can't wait to meet you", "Snell Roundhand/Avenir Next", (BLO,), "sun rainbow"),
  (quote_card, "DCFCE7 D1FAE5 059669 134E3A FFFFFF", "Ten tiny toes, one enormous love.|WELCOME, LITTLE ONE|", "Noteworthy/SF Rounded", (), "rainbow"),
  (arch_hero, "F0E7FF F0E7FF 8B5CF6 3B1D5E FFFFFF", "Hello, Little One|the newest member of the family|", "Marker Felt/SF Rounded", (BLO,), "teddy_bear")],
"Celebration": [(diagonal, "6D28D9 DB2777 FDE047 FFFFFF FFFFFF", "We Did It!|big news, bigger cake|", "Futura/Avenir Next", (CIT, BLO), "trophy"),
  (circle_focus, "F59E0B EF4444 FEF3C7 FFFFFF FFFFFF", "Hooray!|small wins count too|", "Marker Felt/SF Rounded", (CAT,), "fireworks 1st_place_medal"),
  (full_bleed, "1A0B2E 1A0B2E F0ABFC FFFFFF FFFFFF", "Tonight We Dance|lights up at nine|", "SF Rounded/SF Rounded", (CIT,), "mirror_ball"),
  (ticket, "BE123C 9F1239 E11D48 3F0A18 FFF1F2", "Come Celebrate|good company guaranteed|FRIDAY, 8 PM", "Rockwell/Avenir Next", (CIT,), "sparkler"),
  (trio, "FDF4FF FDF4FF C026D3 4A044E FFFFFF", "Highlights|the moments between the moments|", "Futura/Avenir Next", (SUN, CIT, BLO), "glowing_star")],
"Fashion Posters": [(magazine, "3A0F2E 3A0F2E FB7185 FFFFFF FFFFFF", "Velour|Night colours|Plum, rose and a little gold", "Bodoni 72/Avenir Next", (CIT,), "crown"),
  (full_bleed, "240A34 240A34 F9A8D4 FFFFFF FFFFFF", "Runway Ready|the evening collection|", "Didot/Avenir Next", (POR,), "dress"),
  (arch_hero, "FAF5EF FAF5EF 9A3412 1C1917 FFFFFF", "Linen Season|cut loose, worn well|", "Didot/Avenir Next", (OCE,), "womans_hat"),
  (diagonal, "111111 3F3F46 EC4899 FFFFFF FFFFFF", "Drop 01|limited pieces, no restock|", "Futura/Menlo", (POR, CIT), "running_shoe"),
  (split_v, "E7E0D8 E7E0D8 57534E 1C1917 FFFFFF", "Quiet Luxury|Fabric first. Logos never.|COLLECTION TWO", "Cochin/Avenir Next", (POR,), "watch")],
"Business Advertisements": [(ticket, "EA580C DC2626 EA580C 431407 FFFFFF", "Lunch Special|two plates, one happy price|WEEKDAYS 12 TO 3", "Rockwell/Avenir Next", (COF,), "hamburger"),
  (banner, "065F46 10B981 F59E0B FFFFFF FFFFFF", "Fresh this week|Local, seasonal, delivered|ORDER", "Avenir Next/Avenir Next", (BLO,), "avocado"),
  (arch_hero, "2E1065 2E1065 F0ABFC FFFFFF FFFFFF", "Grand Opening|first fifty guests get a treat|", "Copperplate/Avenir Next", (COF,), "sparkles"),
  (split_v, "FEF2F2 FEF2F2 DC2626 450A0A FFFFFF", "Weekend Sale|Everything on the rail, up to half off.|TWO DAYS ONLY", "Futura/Avenir Next", (CIT,), "purse"),
  (circle_focus, "422006 A16207 FDE68A FFFFFF FFFBEB", "Coffee's On|now open from six|", "American Typewriter/Avenir Next", (COF,), "hot_beverage cookie")],
}
out, usage = [], {}
stk = {s["id"] for s in json.load(open("Lumivexa/Resources/stickers.json"))}; flt = {f["id"] for f in json.load(open("Lumivexa/Resources/filters.json"))}
for cat, items in C.items():
    assert len(items) == 5, cat
    for i, (arch, pal, txt, fonts, photos, ks) in enumerate(items):
        t = txt.split("|"); ks = ks.split() or ["sparkles"]; ks = (ks * 2)[:2]; ph = tuple(photos) + tuple(photos) * 3 if photos else (BLO,)
        W, H, bg, els = arch(pal.split(), t, fonts.split("/"), ph if arch is before_after or len(photos) >= 3 else (ph * 3), ks)
        for e in els:
            if e.get("sticker"): assert e["sticker"] in stk, e["sticker"]
            if e.get("filterID"): assert e["filterID"] in flt, e["filterID"]
            for k, v in list(e.items()):
                if isinstance(v, float): e[k] = round(v, 4)
        slug = re.sub(r"[^a-z0-9]+", "_", cat.lower())
        name = t[0].replace("\n", " ") if arch is not quote_card else t[1].title().replace("'S", "'s")
        out.append(dict(id=f"{slug}_{i+1}", name=name, category=cat, document=dict(width=W, height=H, background=dict(colours=bg, angle=70), elements=els)))
json.dump(out, open("Lumivexa/Resources/templates.json", "w"), ensure_ascii=False, separators=(",", ":"))
print(len(out), "templates", len(C), "categories")
