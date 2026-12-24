"""Copy named test screenshots out of xcresulttool's export, plus small copies for quick viewing.
usage: collect_screenshots.py <exported> <destination>"""
import json, os, re, subprocess, sys
src, dst = sys.argv[1:]
os.makedirs(os.path.join(dst, "small"), exist_ok=True)
for suite in sorted(os.listdir(src)):
    manifest = os.path.join(src, suite, "manifest.json")
    if not os.path.exists(manifest):
        continue
    for test in json.load(open(manifest)):
        for a in test.get("attachments", []):
            name = re.sub(r"_\d+_[0-9A-F-]{36}(?=\.)", "", a.get("suggestedHumanReadableName", ""))
            if not re.match(r"(\d\d-|video-|upscaled|ipad-|failure)", name) or not name.endswith(".png"):
                continue
            name = name.replace(" ", "-")
            out = os.path.join(dst, name)
            os.replace(os.path.join(src, suite, a["exportedFileName"]), out)
            subprocess.run(["sips", "-Z", "900", "-s", "format", "jpeg", out, "--out", os.path.join(dst, "small", name[:-4] + ".jpg")], capture_output=True)
open(os.path.join(dst, "README.md"), "w").write("Screenshots taken by the interface tests in an iOS simulator. Rebuilt on every push to main.\n")
print(len(os.listdir(dst)) - 2, "screenshots")
