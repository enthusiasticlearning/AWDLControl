#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/rules" "$tmp/monitor"; rmdir "$tmp"' EXIT
flags=(-fobjc-arc -mmacosx-version-min=13.0 -Werror)
xcrun clang "${flags[@]}" -framework Cocoa Tests/Rules.m AWDLControl/AppRules.m -o "$tmp/rules"
"$tmp/rules"
xcrun clang "${flags[@]}" -framework Foundation Tests/Monitor.m -o "$tmp/monitor"
"$tmp/monitor"
for flavor in -DAWDL_NO_NIB=1 -UAWDL_NO_NIB; do
    xcrun clang "${flags[@]}" -DAWDL_TEAM_ID=TESTTEAM00 "$flavor" -fsyntax-only AWDLControl/*.m AWDLControlHelper/*.m
done
plutil -lint AWDLControl.xcodeproj/project.pbxproj AWDLControl/Info.plist AWDLControlHelper/*.plist
xmllint --noout AWDLControl/Base.lproj/MainMenu.xib
