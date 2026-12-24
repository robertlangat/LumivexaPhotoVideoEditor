"""Print IPHONE_ID / IPAD_ID of the newest available simulators."""
import json, re, subprocess
data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
runtimes = sorted((r for r in data if "iOS" in r and data[r]),
                  key=lambda r: [int(x) for x in re.findall(r"\d+", r)])
sdk = [int(x) for x in subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"], text=True).strip().split(".")]
version = lambda r: [int(x) for x in re.findall(r"\d+", r)]
usable = [r for r in runtimes if version(r)[:1] <= sdk[:1]] or runtimes   # a runtime newer than the SDK is unreliable
devices = data[usable[-1]]
def pick(prefs, family):
    pool = [d for d in devices if family in d["name"]]
    for p in prefs:
        for d in pool:
            if d["name"] == p:
                return d["udid"]
    return pool[0]["udid"] if pool else ""
print("IPHONE_ID=" + pick(["iPhone 17 Pro", "iPhone 16 Pro", "iPhone 16"], "iPhone"))
print("IPAD_ID=" + pick([], "iPad"))
