# AWDL Control Custom for Nightjar

This personal fork of [James Howard’s AWDL Control](https://github.com/james-howard/AWDLControl) targets macOS 13 or later. The prepared app is for Apple silicon. The original MIT license and credits are included. No Hammerspoon, Homebrew, or Nightjar changes are needed.

## Set up on the MacBook Pro

1. Transfer the ZIP privately and extract it. Quit any other AWDL automation. If you are using AirDrop for the transfer, let it finish before starting setup.
2. Move **AWDL Control Custom.app** to **Applications** before opening it. Keep it there. The app is signed for development and has not been notarized. If macOS blocks it, use the local build instructions below. Leave Gatekeeper and System Integrity Protection enabled.
3. Leave **Start AWDL Control at Login** checked and click **Register Helper**. Approve the matching background item in **System Settings → General → Login Items & Extensions** (Login Items on older systems). The entry may show your signing name. Approve only the item you just registered. Return to the setup window. If necessary, click **Enable Helper** again.
4. In the menu bar, check **Custom App Mode**, **Start at Login**, and **Manage Apps → Nightjar → Whenever Running**. Notifications are optional. If you quit before setup finished, turn on Start at Login from the menu after approval.

The helper runs with elevated privileges to control only `awdl0`. macOS requires administrator approval for the daemon. Routine app launches and quits use XPC, with no password requests in the code. Signing changes or OS policy can require fresh approval.

## Check that it works

Open Terminal and run this read-only check at each step. Check the **UP** flag inside the angle brackets. **RUNNING** alone does not indicate that AWDL is enabled.

```sh
/sbin/ifconfig awdl0 | head -1
```

| Action | Expected result |
| --- | --- |
| Start the controller with Nightjar closed | UP present |
| Open Nightjar | Menu shows Active for Nightjar, UP absent |
| Minimize Nightjar, switch apps, or try opening AirDrop | UP stays absent while Nightjar runs |
| Quit Nightjar with Command-Q | UP returns if no other rule matches. Try an AirDrop transfer and a Continuity feature. |
| Open Nightjar first, then relaunch the controller | UP disappears again |
| Quit the controller while Nightjar is running | UP returns |
| Log out and in when convenient | The menu item returns automatically |

The status menu reports what the controller requested. The flag check verifies the interface itself. Use Activity Monitor to inspect AWDLControl and AWDLControlHelper during a session. A brief test cannot establish long-term battery use.

If Nightjar does not match, compare its ID with the one shown under **Manage Apps → Nightjar**. The default comes from [Nightjar's macOS packaging source](https://github.com/RamazanKara/nightjar/blob/main/protocol/desktop/package-macos.py).

```sh
/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' /Applications/Nightjar.app/Contents/Info.plist
```

If the ID differs, remove the preset and choose **Manage Apps → Add Application…** to select the installed app. Each app can use **Whenever Running** or **Foreground Only**. Closing a window may leave an app running. Custom App Mode works on every network. Game Mode retains the original foreground-game and Wi-Fi checks. AWDL On and AWDL Off override all automatic rules.

## Recovery and removal

Select **AWDL On** or quit the controller to restore AWDL. If a crash leaves it down, quit all suppressors first, then run `sudo /sbin/ifconfig awdl0 up` once. For removal, turn off **Start at Login**, quit, disable the matching background item in System Settings, and move the app to Trash. Preferences can remain. Sparkle is disconnected. Updates require a manual rebuild.

## Build locally if needed

Apple offers [Personal Team development in Xcode](https://developer.apple.com/help/account/basics/about-your-developer-account/). Local signing and daemon approval are separate. This project uses no restricted entitlements. Free Personal Team registration of this exact daemon still needs verification on your Mac. There is no reason to buy a membership before trying the following steps.

1. Install Xcode if you need a signing certificate. In Xcode → Settings → Accounts, sign in with your Apple Account, select your team and use Manage Certificates to create an Apple Development certificate if needed. Do not revoke an existing certificate. Keep the private key on that Mac.
2. In the included Source folder, open **AWDLControl.xcodeproj** in Xcode 26.2 or later. Select the same team for both **AWDLControl** and **AWDLControlHelper** in Signing & Capabilities. Use automatic signing and the Release configuration. Select My Mac and choose Product → Build. In the Products group, reveal AWDLControl.app in Finder. Quit the old copy and move the new build to Applications before registration. Run only one copy.
3. Alternatively, with an existing valid Apple Development identity, use the tested Command Line Tools build below. Open Terminal in the Source folder. Select the 40-character identity hash without a revoked or expired warning. Use the certificate's ten-character **Organizational Unit (OU)** in Keychain Access as TEAM_ID. The string at the end of the certificate name can differ.

```sh
security find-identity -v -p codesigning
SIGN_IDENTITY=REPLACE_WITH_HASH TEAM_ID=REPLACE_WITH_OU ./Scripts/build-local.sh
./Scripts/verify.sh "build/AWDL Control Custom.app"
```

Use a fresh output directory on repeat builds, for example `./Scripts/build-local.sh build2` with the same environment variables. The script signs the helper first and validates both signatures. It refuses ad hoc signing. If approval fails, check that the app is in Applications, both targets use the same team and the system permits background items. Avoid disabling security settings or adding passwordless sudo rules.

## What has been tested

Run `./Scripts/test.sh` for rule and simulated interface tests. Run `./Scripts/test-workspace.sh` in a logged-in graphical session for a temporary windowless test app. Neither test registers a daemon or changes AWDL. The second test measures its own AppKit process, with a simulated helper. The original route monitor waits for kernel events with an infinite timeout. App detection uses workspace notifications. A one-shot timeout guards the initial helper connection.

Further reading includes [Apple’s daemon approval rules](https://developer.apple.com/documentation/servicemanagement/smappservice/register%28%29), [macOS app security](https://support.apple.com/en-ca/102445), and [XPC listener checks](https://developer.apple.com/documentation/foundation/nsxpclistener/setconnectioncodesigningrequirement%28_%3A%29).
