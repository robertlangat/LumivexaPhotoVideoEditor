"""Print IPHONE_ID / IPAD_ID of the newest available simulators."""
import json, re, subprocess
data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
runtimes = sorted((r for r in data if "iOS" in r and data[r]),
                  key=lambda r: [int(x) for x in re.findall(r"\d+", r)])
devices = data[runtimes[-1]]
def pick(prefs, family):
    pool = [d for d in devices if family in d["name"]]
    for p in prefs:
        for d in pool:
            if d["name"] == p:
                return d["udid"]
    return pool[0]["udid"] if pool else ""
print("IPHONE_ID=" + pick(["iPhone 17 Pro", "iPhone 16 Pro", "iPhone 16"], "iPhone"))
print("IPAD_ID=" + pick([], "iPad"))
