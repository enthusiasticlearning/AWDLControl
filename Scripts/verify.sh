#!/bin/bash
# Check an existing app, including nested code, without opening it or registering anything.
set -euo pipefail
app=${1:-"/Applications/AWDL Control Custom.app"}
id=io.github.enthusiasticlearning.AWDLControl
helper="$app/Contents/MacOS/AWDLControlHelper"
plist="$app/Contents/Library/LaunchDaemons/$id.Helper.plist"
team=$(codesign -dv "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')
[[ "$team" =~ ^[A-Z0-9]{10}$ ]]
codesign --verify --deep --strict "$app"
check() {
    codesign --verify --strict -R="anchor apple generic and identifier \"$2\" and certificate leaf[subject.OU] = \"$team\"" "$1"
}
check "$app" "$id"
check "$helper" "$id.Helper"
if check "$helper" "$id" 2>/dev/null || check "$app" "$id.Helper" 2>/dev/null; then
    echo "Peer IDs were not distinct" >&2
    exit 1
fi
/usr/bin/python3 - "$plist" "$id" "$app/Contents/Info.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    daemon = plistlib.load(f)
service = sys.argv[2] + ".Helper"
assert daemon["MachServices"] == {service:True}
assert daemon["Label"] == service
assert daemon["AssociatedBundleIdentifiers"] == [sys.argv[2]]
assert daemon["BundleProgram"] == "Contents/MacOS/AWDLControlHelper"
with open(sys.argv[3], "rb") as f:
    assert not any(k.startswith("SU") for k in plistlib.load(f))
PY
[[ ! -e "$app/Contents/Frameworks/Sparkle.framework" ]]
echo "PASS: signed app and helper, distinct peer IDs, matching team $team, launchd configuration, no Sparkle"
