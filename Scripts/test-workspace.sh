#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
fixture="$tmp/Fixture.app"
mkdir -p "$fixture/Contents/MacOS"
cat > "$fixture/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.enthusiasticlearning.AWDLFixture.$(uuidgen)</string>
<key>CFBundleExecutable</key><string>Fixture</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
xcrun clang -x objective-c -framework Cocoa -o "$fixture/Contents/MacOS/Fixture" - <<'APP'
#import <Cocoa/Cocoa.h>
int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12*NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(0); });
        [NSApp run];
    }
}
APP
codesign -s - --force "$fixture"
xcrun clang -fobjc-arc -mmacosx-version-min=13.0 -DAWDL_TEAM_ID=TESTTEAM00 -DAWDL_NO_NIB=1 \
    -framework Cocoa -framework ServiceManagement -framework Network -framework UniformTypeIdentifiers \
    -framework UserNotifications Tests/Workspace.m AWDLControl/{Reachability,AppRules}.m -o "$tmp/WorkspaceTest-$$"
"$tmp/WorkspaceTest-$$" "$fixture"
rm -f "$fixture/Contents/MacOS/Fixture" "$fixture/Contents/Info.plist" "$fixture/Contents/_CodeSignature/CodeResources" "$tmp/WorkspaceTest-$$"
rmdir "$fixture/Contents/MacOS" "$fixture/Contents/_CodeSignature" "$fixture/Contents" "$fixture" "$tmp"
