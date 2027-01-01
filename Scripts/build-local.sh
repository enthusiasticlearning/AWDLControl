#!/bin/bash
# Build a local, hardened macOS app without Xcode, ibtool, or third-party packages.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SIGN_IDENTITY:?Set SIGN_IDENTITY to the SHA-1 from security find-identity -v -p codesigning}"
: "${TEAM_ID:?Set TEAM_ID to the ten-character team ID (certificate subject OU)}"
[[ "$TEAM_ID" =~ ^[A-Z0-9]{10}$ && "$SIGN_IDENTITY" =~ ^[a-fA-F0-9]{40}$ ]] || exit 2
out=${1:-build}
mkdir -p "$out"
app="$out/AWDL Control Custom.app"
if [[ -e "$app" ]]; then echo "Choose a fresh build directory." >&2; exit 1; fi
c="$app/Contents"
id=io.github.enthusiasticlearning.AWDLControl
helper="$c/MacOS/AWDLControlHelper"
mkdir -p "$c"/{MacOS,Resources,Library/LaunchDaemons} "$out/AppIcon.iconset"
cp "AWDLControlHelper/$id.Helper.plist" "$c/Library/LaunchDaemons/"
cp LICENSE.txt AWDLControl/Credits.rtf AWDLControl/Assets.xcassets/MenuIcon.imageset/*.png "$c/Resources/"
/usr/bin/python3 - "$out" "$c" "$id" <<'PY'
import sys, plistlib, json, shutil
from pathlib import Path
out, contents, identifier = sys.argv[1:]
icons = Path("AWDLControl/Assets.xcassets/AppIcon.appiconset")
for item in json.loads((icons / "Contents.json").read_text())["images"]:
    scale = "@2x" if item["scale"] == "2x" else ""
    shutil.copyfile(icons / item["filename"], Path(out)/"AppIcon.iconset"/f"icon_{item['size']}{scale}.png")
common = dict(CFBundleInfoDictionaryVersion="6.0", CFBundleVersion="7",
              CFBundleShortVersionString="1.0.6", LSMinimumSystemVersion="13.0")
app = dict(common, CFBundleIdentifier=identifier, CFBundleExecutable="AWDLControl",
           CFBundleName="AWDL Control Custom", CFBundlePackageType="APPL", CFBundleIconFile="AppIcon",
           LSApplicationCategoryType="public.app-category.utilities", LSUIElement=True,
           NSPrincipalClass="NSApplication", NSHumanReadableCopyright="Original © 2026 James Howard. MIT License.")
helper = dict(common, CFBundleIdentifier=identifier+".Helper", CFBundleExecutable="AWDLControlHelper")
(Path(contents)/"Info.plist").write_bytes(plistlib.dumps(app))
(Path(out)/"HelperInfo.plist").write_bytes(plistlib.dumps(helper))
PY
iconutil -c icns "$out/AppIcon.iconset" -o "$c/Resources/AppIcon.icns"
flags=(-fobjc-arc -O2 -mmacosx-version-min=13.0 "-DAWDL_TEAM_ID=$TEAM_ID" -framework Foundation)
xcrun clang "${flags[@]}" AWDLControlHelper/*.m -Wl,-sectcreate,__TEXT,__info_plist,"$out/HelperInfo.plist" -o "$helper"
xcrun clang "${flags[@]}" -DAWDL_NO_NIB=1 AWDLControl/*.m -framework Cocoa -framework ServiceManagement \
    -framework UserNotifications -framework UniformTypeIdentifiers -framework Network -o "$c/MacOS/AWDLControl"
sign_and_check() {
    codesign --force --timestamp=none --options runtime --sign "$SIGN_IDENTITY" --identifier "$2" "$1"
    codesign --verify --strict --verbose=2 -R="anchor apple generic and identifier \"$2\" and certificate leaf[subject.OU] = \"$TEAM_ID\"" "$1"
}
sign_and_check "$helper" "$id.Helper"
sign_and_check "$app" "$id"
codesign --verify --deep --strict --verbose=2 "$app"
echo "$app"
