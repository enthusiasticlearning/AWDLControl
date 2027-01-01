# AWDL Control Custom

This personal fork of [AWDL Control 1.0.6 by James Howard](https://github.com/james-howard/AWDLControl) adds **Custom App Mode** for Nightjar and other apps. See [setup, signing, testing and recovery](SETUP.md) before building. The upstream release does not include these changes.

Nightjar defaults to **Whenever Running**, including when minimized. Select **Manage Apps** in the menu bar to add or remove apps and choose **Whenever Running** or **Foreground Only** for each. Rules match bundle identifiers. AWDL returns when the last match ends. Custom mode applies over any network. Game Mode retains the Wi-Fi check. Manual AWDL On and Off remain available.

App selection stays in the user process. The bundled helper retains the original route monitor, and both XPC peers require the expected identifier and the same Apple signing team. The fork uses separate service identifiers. The upstream Sparkle updater is disconnected. The vendored files remain in Git history and are excluded from the built app.

## Requirements and installation

macOS 13 or later and an Apple signing identity. Follow [SETUP.md](SETUP.md). Use the source from this branch for local builds.

## Pro Tips

### Hide the menu bar item but leave the app running

By default, if you remove the AWDL Control menu bar item, either by holding the Command key
and dragging it out of the menu bar or using the macOS System Settings "Menu Bar" panel,
AWDL Control will quit. This is by design so that the software is not inadvertently left
suppressing AWDL without any visible indication.

If you're a pro and won't forget that you have it running, hold the Option key and
click the AWDL Control menu bar item and you will see the normally hidden 
"Hide AWDL Control" menu item. This hides AWDL Control, but leaves it running in whatever
mode it is in. To bring it back to the menu bar, double click the AWDL Control app
from the Finder.

## Attribution

Copyright © 2026 James Howard. See [LICENSE.txt](LICENSE.txt) for the MIT license. The following notes describe the original implementation.

## Technical Notes

In older versions of macOS, running the following command in the Terminal could reliably disable AWDL:

```
sudo ifconfig awdl0 down
```

In recent macOS, the system will automatically bring the `awdl0` interface back up, which limits the effectiveness of that command.

AWDL Control efficiently automates keeping the `awdl0` interface down by monitoring network route changes and immediately bringing the interface back down if some other system component tries to bring it back up. Hat tip to [awdlkiller](https://github.com/jamestut/awdlkiller) by James Nugraha, which is a command line tool that originally implemented this idea!

### Helper Service

The AWDL Control Helper is a new style bundled LaunchDaemon, registered with [SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice/daemon(plistname:)?language=objc). The big advantage of this compared to old style LaunchDaemons is the daemon and its launchd plist are part of the app bundle. This means the app can be relocated without issue, and uninstallation is as simple as dragging the app to the Trash without worrying about any orphaned plists or programs cluttering up the filesystem or, worse, still running in the background.

The helper daemon is necessary because elevated privileges are required to bring network interfaces up or down.

The helper only runs when the main AWDL Control application with the user interface is also running. When you quit AWDL Control, the daemon brings `awdl0` back up, and exits itself. This means there is never any hidden background software running on your computer that you can't see. We just need the daemon for the elevated privileges.

The helper is intentionally as simple as possible to limit the risk of running code with elevated privileges. All it can do is bring `awdl0` up or hold it down. The rest of the app logic runs in the UI process.

### Game Mode

AWDL Control uses approximately the same mechanism as macOS does to determine when to activate Game Mode. This means when the active application's Info.plist contains either:

* `LSApplicationCategoryType = "public.app-category.games"`
* `LSSupportsGameMode = true`
