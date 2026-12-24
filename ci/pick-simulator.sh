#!/bin/bash
# Prints the id of an iPhone simulator on the newest iOS: a Pro by default, or the kind given as $1 ("Pro Max").
xcrun simctl list devices available -j | KIND="${1:-Pro}" python3 -c '
import json, os, re, sys
kind = os.environ["KIND"]
data = json.load(sys.stdin)["devices"]
def version(k): return [int(x) for x in re.findall(r"\d+", k.split("iOS")[-1])]
for runtime in sorted((k for k in data if "iOS" in k), key=version, reverse=True):
    phones = [d for d in data[runtime] if d["name"].startswith("iPhone")]
    for d in [p for p in phones if p["name"].endswith(kind)] or phones:
        print(d["udid"]); sys.exit()
sys.exit("no simulator")
'
