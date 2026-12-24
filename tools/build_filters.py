"""Writes Resources/filters.json – every look is authored by hand below.
columns: name | exp con sat temp tint fade | shadowHex amt highHex amt | extras (k=v)
"""
import json, os, re
SRC = """
#Natural
Lumivexa Glow|.08 .10 .12 .12 .04 0|5A3E8C .10 FFD9C0 .22|glow=.35 lift=.1
Crystal Clear|.06 .22 .14 -.06 0 0|- 0 F2FAFF .10|rolloff=.1
Pure Elegance|.10 -.06 -.10 .05 .03 .15|8A7F92 .12 FFF3E6 .16|
True Tone|.02 .10 .06 0 0 0|- 0 - 0|lift=.2 rolloff=.15
Fresh Linen|.14 -.04 -.04 -.04 0 .10|- 0 FFFFFF .12|lift=.25
Daylight|.12 .06 .10 .03 -.03 0|- 0 FFFBE8 .14|lift=.3
#Selfie
Soft Petal|.12 -.05 .04 .08 .12 .08|A06A8C .12 FFE1E6 .20|glow=.25
Peach Skin|.10 0 .06 .18 .06 .04|8C5A5A .10 FFD8BE .22|lift=.2
Velvet Rose|.04 .12 .10 .06 .22 0|6E2F55 .22 FFC9D6 .18|
Porcelain|.18 -.02 -.14 -.05 .05 .12|- 0 F4F0FF .14|glow=.2
Honey Gold|.06 .08 .16 .30 .02 0|6B4520 .16 FFDFA0 .28|glow=.15
Cocoa Glow|.10 .12 .12 .16 .02 0|4A2A20 .18 FFCF9E .20|lift=.28 glow=.2
#Portrait
Studio Soft|.06 .06 -.06 .04 .02 .05|- 0 FFF1E4 .14|vignette=.18 lift=.12
Diamond Glow|.10 .16 .04 -.04 .04 0|5A5A8C .12 F5F5FF .22|glow=.4
Amber Portrait|0 .14 .06 .26 .02 0|3E3048 .18 FFD39A .26|vignette=.22
Classic Portrait|.02 .18 -.12 .10 0 0|4A4038 .14 FFEEDC .14|vignette=.28
Rose Studio|.05 .10 -.02 .04 .14 .06|6A4560 .16 FFDCE4 .20|vignette=.12
Deep Contrast|-.04 .42 .02 .04 0 0|2A2A3A .12 FFF6EC .08|vignette=.2
#Vintage
Vintage Soul|.02 -.08 -.24 .22 .04 .42|7A5A40 .28 F2D9A8 .30|grain=.25 vignette=.25
Old Letter|.04 -.04 -.50 .34 .02 .36|6E5230 .30 F0DDB4 .34|grain=.2 vignette=.3
Seventies|.04 .04 .04 .32 -.06 .30|8A4A20 .26 FFD27A .28|greens=-14 grain=.18
Faded Denim|0 -.10 -.26 -.14 0 .44|3A5478 .30 E8E4D0 .20|grain=.12
Attic Find|-.06 .10 -.34 .16 .10 .38|5A3A4A .30 E6D0A0 .30|grain=.4 vignette=.4
Postcard|.06 .02 -.08 .14 -.08 .28|2F6A6A .22 FFE2B0 .26|blues=-10
#Cinematic
Teal Drama|-.04 .24 .02 .04 0 .06|0E5A6E .42 FFB877 .34|vignette=.22
Midnight Blue|-.16 .22 -.14 -.30 .02 .06|14265E .44 BFD4F2 .22|vignette=.32
Blockbuster|0 .32 .06 .10 -.02 0|15506A .34 FFA860 .30|
Noir Gold|-.10 .34 -.36 .14 0 .04|1E1A24 .20 E8BE6A .40|vignette=.38
Desert Epic|.02 .24 -.04 .30 -.02 .06|5A3A28 .24 FFC98A .34|blues=-18
Neon Alley|-.06 .28 .22 -.12 .22 0|3A1470 .42 FF8AD0 .26|vignette=.2
#Black and White
Pure Mono|0 .12 0 0 0 0|- 0 - 0|mono=1
High Drama|-.04 .58 0 0 0 0|- 0 - 0|mono=1 vignette=.3
Silver Screen|.06 .08 0 0 0 .22|5A6070 .12 F4F6FA .10|mono=1 glow=.3
Charcoal|-.18 .30 0 0 0 .10|- 0 - 0|mono=1 grain=.45
Warm Mono|.02 .16 0 0 0 .08|5A4632 .22 F2E2C8 .20|mono=1
Cool Mono|.02 .18 0 0 0 .06|34486A .24 DCE8F6 .18|mono=1
#Travel
Nairobi Sunset|.02 .18 .22 .34 .10 0|4A2060 .28 FFA45C .36|
Tropical Dream|.10 .12 .34 .02 -.10 0|0E6A6A .16 FFF0B8 .16|greens=16 blues=-14
Passport|.06 .14 .10 .10 0 .14|3A5A6A .20 FFE3BC .20|
Coastline|.10 .10 .16 -.10 -.06 .04|1E5A7A .20 F2FBFF .16|blues=-12
Old Town|.02 .10 -.06 .24 .02 .18|5A4038 .22 FFD7A6 .24|
Safari|.02 .16 .02 .26 -.10 .06|4E4426 .26 F6D890 .26|greens=-20
#Food
Fresh Plate|.12 .16 .24 .06 -.02 0|- 0 FFFAEA .12|lift=.2
Golden Crust|.06 .18 .20 .26 .02 0|5A3216 .16 FFE0A0 .22|
Berry Pop|.06 .20 .32 0 .12 0|5A1E46 .12 FFE6EE .10|reds=-8
Cafe Table|-.02 .14 -.04 .22 .02 .14|4A3426 .24 F2DCB8 .22|vignette=.2
Green Garden|.10 .12 .22 -.02 -.14 0|- 0 F6FFE8 .14|greens=12
Spice Market|0 .22 .28 .24 .04 0|6A2418 .20 FFCE80 .20|reds=6
#Summer
Golden Sunset|.04 .14 .18 .40 .06 0|6A2C50 .22 FFC060 .38|glow=.2
Sunset Paradise|.04 .16 .26 .28 .20 0|5A1E6E .28 FF9E6E .34|
Pool Day|.14 .10 .24 -.12 -.10 0|0A6A8A .16 FFFFFF .10|blues=-20
Lemonade|.16 .04 .16 .16 -.12 .06|- 0 FFF6A8 .26|
Beach Haze|.16 -.12 -.02 .16 .02 .26|7A7A9A .16 FFEBCB .26|glow=.3
Festival|.06 .16 .30 .18 .10 .10|8A2A6A .22 FFD070 .24|grain=.1
#Winter
Arctic Breeze|.08 .12 -.10 -.32 0 .04|2A4E84 .24 EAF6FF .22|
First Snow|.20 -.02 -.18 -.16 .02 .08|5A6E96 .18 FFFFFF .12|glow=.25
Frozen Lake|-.02 .24 -.06 -.36 -.06 0|0E4A6E .30 D4F0FA .20|blues=-10
Fireside|-.02 .18 .08 .36 .04 .04|4A1E1E .28 FFB866 .34|vignette=.3
Pine Mist|0 .04 -.20 -.12 -.10 .26|2A4A48 .28 E4EEE8 .16|greens=18
Icicle|.10 .30 -.24 -.24 .06 0|3A4A8A .22 F2F4FF .18|
#Retro
Arcade|0 .22 .30 -.06 .18 .10|4A1484 .34 5AF0E6 .14|
Mixtape|.02 .06 .06 .16 .14 .32|6A3A7A .30 FFD08A .26|grain=.22
Roller Disco|.04 .14 .24 .06 .24 .12|7A1E7A .32 FFC2E0 .22|glow=.3
Polaroid Day|.08 -.02 -.10 .12 -.06 .34|2E5A5E .24 FFEFC4 .28|vignette=.2
Drive-In|-.08 .18 .10 .08 -.04 .20|1E4A5E .34 FF9A6A .30|grain=.2
Super Eight|0 .12 -.04 .30 .02 .26|5E3A1E .28 FFDB8E .32|grain=.5 vignette=.35
#Film
Urban Film|-.02 .16 -.12 -.02 -.04 .22|2E4650 .28 F2E4CC .20|grain=.3
Portrait 160|.08 -.04 -.06 .08 .04 .14|6A6A74 .14 FFEEDC .20|grain=.12 greens=-6
Slide 100|.02 .30 .30 .04 0 0|- 0 FFF8EE .08|grain=.06
Cine 500|-.04 .10 -.02 -.18 .06 .16|1E3A5E .30 FFC08A .26|glow=.35 grain=.28
Consumer 400|.04 .10 .10 .16 -.06 .16|3E5A46 .20 FFE0A8 .22|grain=.24
Expired Roll|.02 -.06 -.14 .06 .26 .36|6E3A6E .32 E8E0A0 .26|grain=.42
#Night
City Lights|.10 .18 .14 -.08 .08 0|1E1E5A .26 FFD49A .22|lift=.2 glow=.3
Moonlit|-.10 .14 -.32 -.28 0 .10|1A2A56 .38 D6E2F6 .22|
Electric Dusk|.04 .22 .28 -.10 .20 0|34107A .38 FF9ED6 .20|
Lantern|0 .16 .10 .34 0 .06|3A2020 .28 FFB454 .36|glow=.35
Clean Night|.20 .08 .04 -.10 -.02 0|2A2E4A .10 - 0|lift=.5
After Hours|-.14 .30 -.10 .04 .10 .12|2A1236 .36 F0B0C0 .22|vignette=.35
#Professional
Neutral Pro|0 .16 0 0 0 0|- 0 - 0|rolloff=.25 lift=.12
Product White|.18 .14 .04 -.02 0 0|- 0 FFFFFF .08|
Editorial|-.02 .24 -.20 .02 .02 .08|3A3E4C .18 F6EFE6 .14|
Matte Pro|.02 -.02 -.10 0 0 .32|4A4A58 .16 F2EEE8 .10|
Vivid Pro|.02 .24 .24 0 0 0|- 0 - 0|rolloff=.15
Magazine|.08 .26 -.06 .08 .04 0|3A3048 .14 FFF2E6 .18|
#Luxury
Champagne|.10 .04 -.10 .20 .04 .08|6A5444 .16 FFEBC4 .32|glow=.3
Black Label|-.12 .38 -.22 .06 0 0|16141E .20 E6CFA0 .24|vignette=.34
Emerald|-.02 .20 .06 -.04 -.18 .04|0E4A3A .34 F4E8C0 .22|
Royal Velvet|-.06 .22 .10 -.06 .20 .04|38146A .38 F2D2A0 .24|
Rose Quartz|.10 0 -.06 .04 .18 .12|8A6A9A .20 FFDDE4 .28|glow=.25
Pearl|.16 .02 -.22 .04 .04 .10|8A8A96 .12 FFF8F0 .22|glow=.35
#Moody
Storm|-.12 .20 -.30 -.16 -.02 .14|24344A .34 C8D2DA .20|vignette=.28
Forest Floor|-.10 .16 -.16 .08 -.14 .16|22382A .34 E0D8A8 .22|greens=-24
Overcast|-.04 -.04 -.34 -.10 0 .24|4A5668 .24 E2E6EA .14|
Ember|-.10 .28 -.02 .28 .04 .08|34141A .34 FF9A56 .34|vignette=.3
Ink|-.18 .34 -.40 -.18 .04 .10|10183A .36 D2D6E6 .18|
Dusty Plum|-.04 .08 -.16 .02 .22 .24|4E2A56 .34 E8CFC0 .24|
#Warm
Soft Amber|.06 .04 .04 .26 .02 .10|6A4A34 .18 FFDDA6 .28|glow=.15
African Sunrise|.06 .18 .20 .38 .02 0|6A2A1A .24 FFC65A .40|
Terracotta|0 .14 .02 .32 .10 .12|6E3426 .28 F6C6A0 .28|
Maple|.02 .14 .14 .28 -.02 .04|5A2E14 .22 FFCE84 .28|greens=-30
Candlelight|-.04 .12 .02 .42 .02 .08|3E2414 .26 FFC878 .38|glow=.3
Sandstone|.06 .06 -.18 .24 .02 .18|7A6450 .20 F6E2C2 .26|
#Cool
Ocean Mist|.08 .02 -.08 -.20 -.04 .18|3A6A84 .24 E6F6F6 .22|
Glacier|.06 .20 -.12 -.28 -.04 0|2A5A8E .24 E2F6FF .22|
Blue Hour|-.04 .14 .06 -.34 .06 .06|1E2E7A .34 FFD8C0 .18|
Mint|.10 .02 .04 -.10 -.20 .12|2E7A6A .20 EAFFF4 .20|
Steel|-.02 .24 -.36 -.14 0 .04|34404E .24 DEE6EC .16|
Lavender Sky|.08 .04 .06 -.12 .20 .12|5A4A9A .26 FFE0F0 .22|
#Aesthetic
Dreamy Pink|.12 -.06 .06 .06 .28 .14|9A4A8A .24 FFCFE0 .30|glow=.45
Vaporwave|.02 .12 .30 -.18 .30 .16|2A1E9A .36 FF9AE0 .30|
Cottage|.10 -.04 -.04 .16 -.08 .20|5A6A4A .20 FFF0CC .26|greens=-10
Cloud Nine|.20 -.14 -.10 -.04 .08 .22|8A8ABE .18 FFF4FA .22|glow=.5
Matcha|.06 0 -.08 .08 -.18 .18|4A5E3A .24 F2F2D0 .24|greens=-6
Y2K|.14 .20 .20 -.10 .12 .04|3A5AC0 .20 FFE4F6 .20|glow=.25
#Landscape
Alpine|.04 .24 .16 -.08 -.02 0|1E3E5E .18 FFF6E8 .12|greens=6 lift=.14
Golden Fields|.04 .16 .16 .28 -.04 0|4E4A20 .20 FFDC86 .30|greens=-16
Deep Forest|-.04 .20 .12 -.02 -.14 .04|143A2E .28 F0F0C8 .16|greens=10
Big Sky|.04 .20 .24 -.08 -.02 0|1E4A8A .20 FFFFFF .06|blues=8
Autumn Trail|0 .16 .16 .24 .04 .06|4A2A1A .22 FFCB80 .24|greens=-44
Misty Peaks|.08 -.10 -.18 -.08 .02 .28|5A6A8A .26 F2EEF2 .20|
"""
out, cat = [], None
for line in SRC.strip().splitlines():
    if line.startswith("#"): cat = line[1:]; continue
    name, a, b, c = line.split("|")
    v = [float(x) for x in a.split()]
    s, sa, h, ha = b.split()
    r = {"id": re.sub(r"[^a-z0-9]+", "_", name.lower()), "name": name, "category": cat}
    for k, x in zip(["exposure", "contrast", "saturation", "temperature", "tint", "fade"], v):
        if x: r[k] = x
    if float(sa): r["shadowTint"], r["shadowAmount"] = s, float(sa)
    if float(ha): r["highlightTint"], r["highlightAmount"] = h, float(ha)
    for kv in c.split(): k, x = kv.split("="); r[k] = float(x)
    out.append(r)
assert len({r["id"] for r in out}) == len(out)
json.dump(out, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../Lumivexa/Resources/filters.json"), "w"), indent=0)
print(len(out), "filters", len({r["category"] for r in out}), "categories")
