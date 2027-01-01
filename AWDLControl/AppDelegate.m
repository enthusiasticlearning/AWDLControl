//
//  AppDelegate.m
//  AWDLControl
//
//  Created by James Howard on 12/31/25.
//

#import "AppDelegate.h"

#import "../Common/HelperProtocol.h"
#import "Reachability.h"
#import "AppRules.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import <os/log.h>
#import <ServiceManagement/ServiceManagement.h>
#import <UserNotifications/UserNotifications.h>

#define LOG OS_LOG_DEFAULT

typedef NS_ENUM(NSInteger, AWDLMode) {
    AWDLModeGame,
    AWDLModeUp,
    AWDLModeDown,
    AWDLModeCustom,
};

NSString *const DefaultsAWDLMode = @"AWDLMode";
NSString *const DefaultsHideWithoutTerminating = @"HideWithoutTerminating";
NSString *const DefaultsSendNotifications = @"SendNotifications";

@interface NSImage (MenuExtras)

- (NSImage *)menuItemImage;

@end

@interface AppDelegate () <NSWindowDelegate, NSMenuDelegate> {
    AWDLMode _awdlMode;
    BOOL _needsRegisterAtLogin;
    NSInteger _awdlEnabled;
}

@property (strong) IBOutlet NSWindow *window;
@property (strong) IBOutlet NSMenu *statusMenu;
@property (strong) IBOutlet NSMenuItem *activeMenuItem;
@property (strong) IBOutlet NSMenuItem *activeMenuSeparator;
@property (strong) IBOutlet NSMenuItem *gameModeMenuItem;
@property (strong) IBOutlet NSMenuItem *downMenuItem;
@property (strong) IBOutlet NSMenuItem *upMenuItem;
@property (strong) IBOutlet NSMenuItem *hideMenuItem;
@property (strong) NSStatusItem *statusItem;

@property (strong) IBOutlet NSButton *registerButton;
@property (strong) IBOutlet NSButton *openAtLoginCheckbox;

@property BOOL userClosedWindow;
@property BOOL hideStatusItemWithoutTerminating;

@property SMAppService *helperService;
@property NSXPCConnection *helperConnection;
@property NSMenuItem *customMenuItem;
@property NSMenuItem *loginItem;
@property NSMenuItem *notificationsItem;
@property NSMenu *rulesMenu;
@property NSDictionary *rules;
@property NSRunningApplication *matchedApp;
@property NSTimer *helperConnectionTimer;
@property BOOL receivedHelperCheckinReply;
@property NSInteger reregisterCount;

@property Reachability *reachability;
@property NSRunningApplication *lastGameApp;

@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
#ifdef AWDL_NO_NIB
    [self buildInterface];
#endif
    self.window.delegate = self;
    _awdlEnabled = -1;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults registerDefaults:@{DefaultsAWDLMode: @(AWDLModeCustom), AWDLRulesKey: AWDLDefaultRules()}];
    _awdlMode = [defaults integerForKey:DefaultsAWDLMode];
    if (_awdlMode < AWDLModeGame || _awdlMode > AWDLModeCustom) _awdlMode = AWDLModeUp;
    self.rules = [defaults dictionaryForKey:AWDLRulesKey];
    _hideStatusItemWithoutTerminating = [defaults boolForKey:DefaultsHideWithoutTerminating];
    [self installCustomMenu];

    NSNotificationCenter *workspace = NSWorkspace.sharedWorkspace.notificationCenter;
    for (NSString *event in @[NSWorkspaceDidActivateApplicationNotification,
                             NSWorkspaceDidLaunchApplicationNotification,
                             NSWorkspaceDidTerminateApplicationNotification,
                             NSWorkspaceDidWakeNotification,
                             NSWorkspaceSessionDidBecomeActiveNotification]) {
        [workspace addObserver:self selector:@selector(workspaceChanged:) name:event object:nil];
    }
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(workspaceChanged:)
                                             name:ReachabilityDidChangeNotification object:nil];
    self.reachability = [Reachability new];
    self.helperService = [SMAppService daemonServiceWithPlistName:AWDLServiceName @".plist"];
    [self updateHelperStatus];
}

- (void)workspaceChanged:(NSNotification *)notification {
    if ([notification.name isEqual:ReachabilityDidChangeNotification] && _awdlMode != AWDLModeGame) return;
    // Read NSWorkspace's updated snapshot after the notification has finished.
    dispatch_async(dispatch_get_main_queue(), ^{ [self updateAutoAWDLMode]; });
}

- (void)applicationDidBecomeActive:(NSNotification *)note {
    if (self.helperService && !self.helperConnection && self.window.isVisible) [self updateHelperStatus];
}

- (void)applicationWillTerminate:(NSNotification *)note {
    self.receivedHelperCheckinReply = NO;
    [self.helperConnection invalidate]; // The helper restores AWDL even on client death.
}

- (BOOL)applicationSupportsSecureRestorableState:(NSApplication *)app {
    return YES;
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    self.userClosedWindow = YES;
    return YES;
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return self.userClosedWindow || self.helperService.status != SMAppServiceStatusEnabled;
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)hasVisibleWindows {
    if (!self.statusItem) {
        [self updateHelperStatus];
        if (!self.statusItem) [self.window makeKeyAndOrderFront:nil];
        return NO;
    }
    self.hideStatusItemWithoutTerminating = NO;
    [[NSUserDefaults standardUserDefaults] setBool:NO forKey:DefaultsHideWithoutTerminating];
    self.statusItem.visible = YES;
    self.statusItem.behavior = NSStatusItemBehaviorTerminationOnRemoval;
    return NO;
}

- (void)menuWillOpen:(NSMenu *)menu {
    self.loginItem.state = SMAppService.mainAppService.status == SMAppServiceStatusEnabled;
    self.notificationsItem.state = [NSUserDefaults.standardUserDefaults boolForKey:DefaultsSendNotifications];
    self.hideMenuItem.hidden = !([NSEvent modifierFlags] & NSEventModifierFlagOption);
}

// MARK: IBActions

- (IBAction)registerHelper:(id)sender {
    _needsRegisterAtLogin = _openAtLoginCheckbox.state == NSControlStateValueOn;
    if (self.helperService.status == SMAppServiceStatusNotRegistered ||
        self.helperService.status == SMAppServiceStatusNotFound) {
        NSError *error = nil;
        if (![self.helperService registerAndReturnError:&error] &&
            self.helperService.status != SMAppServiceStatusRequiresApproval && error) {
            [NSApp presentError:error];
        }
    }
    [self updateHelperStatus];
    if (self.helperService.status == SMAppServiceStatusRequiresApproval)
        [SMAppService openSystemSettingsLoginItems];
}

- (IBAction)goCustom:(id)sender {
    [self setAWDLMode:AWDLModeCustom];
}

- (IBAction)goAuto:(id)sender {
    [self setAWDLMode:AWDLModeGame];
}

- (IBAction)goDown:(id)sender {
    [self setAWDLMode:AWDLModeDown];
}

- (IBAction)goUp:(id)sender {
    [self setAWDLMode:AWDLModeUp];
}

- (IBAction)showAbout:(id)sender {
    [NSApp activateIgnoringOtherApps:YES];
    [NSApp orderFrontStandardAboutPanel:nil];
}

- (IBAction)hideWithoutTerminating:(id)sender {
    NSAlert *alert = [NSAlert new];
    alert.alertStyle = NSAlertStyleInformational;
    NSString *appName = [[NSBundle mainBundle] infoDictionary][(__bridge NSString *)kCFBundleNameKey];
    alert.messageText = @"Hide Menu Bar Item";
    alert.informativeText = [NSString stringWithFormat:@"%@ will stay running in the background in its current mode. Double click %@ from the Finder to re-show its menu bar item.", appName, appName];

    NSButton *notificationsButton = nil;
    if (_awdlMode == AWDLModeGame || _awdlMode == AWDLModeCustom) {
        notificationsButton = [NSButton checkboxWithTitle:@"Show notifications when AWDL changes" target:nil action:nil];
        notificationsButton.state = [[NSUserDefaults standardUserDefaults] boolForKey:DefaultsSendNotifications] ? NSControlStateValueOn : NSControlStateValueOff;
        alert.accessoryView = notificationsButton;
    }

    [alert addButtonWithTitle:@"Hide"];
    [alert addButtonWithTitle:@"Cancel"];

    [NSApp activateIgnoringOtherApps:YES];
    if (NSAlertFirstButtonReturn == [alert runModal]) {
        self.hideStatusItemWithoutTerminating = YES;
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:DefaultsHideWithoutTerminating];
        if (notificationsButton) {
            [self setNotificationsEnabled:notificationsButton.state == NSControlStateValueOn];
        }
        self.statusItem.behavior = NSStatusItemBehaviorRemovalAllowed;
        self.statusItem.visible = NO;
    }
}

// MARK: Menu and application rules

- (NSMenuItem *)item:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
    item.target = self;
    if (symbol) item.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    return item;
}

#ifdef AWDL_NO_NIB
// Command Line Tools have no ibtool. Use the same outlets, actions and assets as MainMenu.xib.
- (void)buildInterface {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 376, 282)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    self.window.title = @"AWDL Control Custom";
    self.window.releasedWhenClosed = NO;
    [self.window center];
    NSTextField *intro = [NSTextField wrappingLabelWithString:
        @"Apple Wireless Direct Link (AWDL) supports AirDrop and Continuity. Turning it off can reduce lag while streaming games.\n\n"
        @"AWDL Control will turn AWDL off while Nightjar is running and restore it when Nightjar quits. Change apps or modes from the menu bar.\n\n"
        @"Register the helper, approve it in System Settings, then return to this window."];
    intro.frame = NSMakeRect(20, 84, 336, 182);
    [self.window.contentView addSubview:intro];
    self.openAtLoginCheckbox = [NSButton checkboxWithTitle:@"Start AWDL Control at Login" target:nil action:NULL];
    self.openAtLoginCheckbox.frame = NSMakeRect(20, 58, 336, 20);
    self.openAtLoginCheckbox.state = NSControlStateValueOn;
    [self.window.contentView addSubview:self.openAtLoginCheckbox];
    self.registerButton = [NSButton buttonWithTitle:@"Register Helper" target:self action:@selector(registerHelper:)];
    self.registerButton.frame = NSMakeRect(98, 14, 180, 32);
    self.registerButton.keyEquivalent = @"\r";
    [self.window.contentView addSubview:self.registerButton];

    self.statusMenu = [NSMenu new];
    self.statusMenu.delegate = self;
    self.activeMenuItem = [self item:@"Helper Inactive" symbol:nil action:NULL];
    self.activeMenuSeparator = NSMenuItem.separatorItem;
    self.gameModeMenuItem = [self item:@"Game Mode" symbol:@"gamecontroller" action:@selector(goAuto:)];
    self.upMenuItem = [self item:@"AWDL On" symbol:@"wifi" action:@selector(goUp:)];
    self.downMenuItem = [self item:@"AWDL Off" symbol:@"wifi.slash" action:@selector(goDown:)];
    self.hideMenuItem = [self item:@"Hide AWDL Control" symbol:@"app.dashed" action:@selector(hideWithoutTerminating:)];
    NSMenuItem *quit = [self item:@"Quit AWDL Control" symbol:@"xmark.app" action:@selector(terminate:)];
    quit.target = NSApp;
    for (NSMenuItem *entry in @[self.activeMenuItem, self.activeMenuSeparator, self.gameModeMenuItem,
            self.upMenuItem, self.downMenuItem, NSMenuItem.separatorItem,
            [self item:@"About AWDL Control" symbol:@"info.circle" action:@selector(showAbout:)],
            NSMenuItem.separatorItem, self.hideMenuItem, quit])
        [self.statusMenu addItem:entry];
}
#endif

- (void)installCustomMenu {
    self.customMenuItem = [self item:@"Custom App Mode" symbol:@"app.badge.checkmark" action:@selector(goCustom:)];
    [self.statusMenu insertItem:self.customMenuItem atIndex:[self.statusMenu indexOfItem:self.gameModeMenuItem] + 1];
    NSMenuItem *manage = [self item:@"Manage Apps" symbol:@"square.stack" action:NULL];
    self.rulesMenu = [[NSMenu alloc] initWithTitle:manage.title];
    manage.submenu = self.rulesMenu;
    self.loginItem = [self item:@"Start at Login" symbol:nil action:@selector(toggleLogin:)];
    self.notificationsItem = [self item:@"Show Notifications" symbol:nil action:@selector(toggleNotifications:)];
    NSInteger index = [self.statusMenu indexOfItem:self.downMenuItem] + 2;
    for (NSMenuItem *item in @[manage, self.loginItem, self.notificationsItem, NSMenuItem.separatorItem])
        [self.statusMenu insertItem:item atIndex:index++];
    [self rebuildRulesMenu];
}

- (void)rebuildRulesMenu {
    [self.rulesMenu removeAllItems];
    [self.rulesMenu addItem:[self item:@"Add Application…" symbol:@"plus" action:@selector(addApplication:)]];
    if (!self.rules.count) return;
    [self.rulesMenu addItem:NSMenuItem.separatorItem];
    NSArray *identifiers = [self.rules keysSortedByValueUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];
    for (NSString *identifier in identifiers) {
        NSDictionary *rule = self.rules[identifier];
        NSMenuItem *entry = [self item:rule[@"name"] symbol:nil action:NULL];
        NSURL *url = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:identifier];
        if (url) entry.image = [[NSWorkspace.sharedWorkspace iconForFile:url.path] menuItemImage];
        NSMenu *choices = [[NSMenu alloc] initWithTitle:entry.title];
        [choices addItem:[self item:identifier symbol:nil action:NULL]];
        [choices addItem:NSMenuItem.separatorItem];
        NSArray *policies = @[@"Whenever Running", @"Foreground Only"];
        for (NSString *title in policies) {
            NSMenuItem *option = [self item:title symbol:nil action:@selector(changeRule:)];
            option.tag = [policies indexOfObject:title];
            option.state = [rule[@"foregroundOnly"] boolValue] == option.tag;
            option.representedObject = identifier;
            [choices addItem:option];
        }
        [choices addItem:NSMenuItem.separatorItem];
        NSMenuItem *remove = [self item:@"Remove Application" symbol:nil action:@selector(removeRule:)];
        remove.representedObject = identifier;
        [choices addItem:remove];
        entry.submenu = choices;
        [self.rulesMenu addItem:entry];
    }
}

- (void)saveRules:(NSDictionary *)rules {
    self.rules = rules.copy;
    [NSUserDefaults.standardUserDefaults setObject:self.rules forKey:AWDLRulesKey];
    [self rebuildRulesMenu];
    [self updateAutoAWDLMode];
}

- (void)addApplication:(id)sender {
    NSOpenPanel *panel = NSOpenPanel.openPanel;
    panel.allowedContentTypes = @[UTTypeApplicationBundle];
    panel.directoryURL = [NSURL fileURLWithPath:@"/Applications" isDirectory:YES];
    panel.allowsMultipleSelection = YES;
    panel.prompt = @"Add";
    panel.message = @"Custom App Mode disables AWDL while these apps run. Change each app’s setting under Manage Apps.";
    [NSApp activateIgnoringOtherApps:YES];
    if ([panel runModal] != NSModalResponseOK) return;
    NSMutableDictionary *rules = self.rules.mutableCopy;
    for (NSURL *url in panel.URLs) {
        NSString *identifier = [NSBundle bundleWithURL:url].bundleIdentifier;
        if (!identifier.length || [identifier isEqualToString:NSBundle.mainBundle.bundleIdentifier]) {
            NSAlert *alert = [NSAlert new];
            alert.messageText = [NSString stringWithFormat:@"Can’t add %@", url.lastPathComponent];
            alert.informativeText = @"Choose another application that has a bundle identifier.";
            [alert runModal];
            continue;
        }
        if (!rules[identifier])
            rules[identifier] = @{@"name":url.URLByDeletingPathExtension.lastPathComponent, @"foregroundOnly":@NO};
    }
    [self saveRules:rules];
}

- (void)changeRule:(NSMenuItem *)sender {
    NSString *identifier = sender.representedObject;
    NSMutableDictionary *rules = self.rules.mutableCopy;
    rules[identifier] = @{@"name":rules[identifier][@"name"], @"foregroundOnly":@(sender.tag != 0)};
    [self saveRules:rules];
}

- (void)removeRule:(NSMenuItem *)sender {
    NSMutableDictionary *rules = self.rules.mutableCopy;
    [rules removeObjectForKey:sender.representedObject];
    [self saveRules:rules];
}

- (void)toggleLogin:(id)sender {
    SMAppService *login = SMAppService.mainAppService;
    NSError *error = nil;
    if (login.status == SMAppServiceStatusEnabled)
        [login unregisterAndReturnError:&error];
    else if (login.status == SMAppServiceStatusRequiresApproval)
        [SMAppService openSystemSettingsLoginItems];
    else
        [login registerAndReturnError:&error];
    if (error) [NSApp presentError:error];
}

- (void)toggleNotifications:(id)sender {
    [self setNotificationsEnabled:![NSUserDefaults.standardUserDefaults boolForKey:DefaultsSendNotifications]];
}

- (void)setNotificationsEnabled:(BOOL)enabled {
    if (!enabled) {
        [NSUserDefaults.standardUserDefaults setBool:NO forKey:DefaultsSendNotifications];
        return;
    }
    [UNUserNotificationCenter.currentNotificationCenter requestAuthorizationWithOptions:UNAuthorizationOptionAlert
        completionHandler:^(BOOL granted, NSError *error) {
            [NSUserDefaults.standardUserDefaults setBool:granted forKey:DefaultsSendNotifications];
            if (!granted) dispatch_async(dispatch_get_main_queue(), ^{
                NSAlert *alert = [NSAlert new];
                alert.messageText = @"Notifications are off";
                alert.informativeText = @"Allow AWDL Control in System Settings → Notifications, then try again.";
                [alert runModal];
            });
        }];
}

// MARK: Mode Set

/// Returns the active game, or nil if the active app isn't a game.
- (NSRunningApplication *)activeGame {
    NSRunningApplication *app = [[NSWorkspace sharedWorkspace] frontmostApplication];

    NSURL *bundleURL = [app bundleURL];
    if (!bundleURL) {
        return nil; // Games are in bundles
    }

    NSURL *infoURL = [[bundleURL URLByAppendingPathComponent:@"Contents"] URLByAppendingPathComponent:@"Info.plist"];
    NSData *infoData = [NSData dataWithContentsOfURL:infoURL];
    if (!infoData) {
        return nil;
    }

    @try {
        NSDictionary *plistData = [NSPropertyListSerialization propertyListWithData:infoData options:0 format:NULL error:NULL];
        if (![plistData isKindOfClass:[NSDictionary class]]) {
            return nil;
        }

        if ([plistData[@"LSApplicationCategoryType"] isEqualToString:@"public.app-category.games"]
            || [plistData[@"LSSupportsGameMode"] boolValue]) {
            return app;
        }
    } @catch (id exc) { }

    return nil;
}

- (void)updateAutoAWDLMode {
    if (!self.receivedHelperCheckinReply) return;
    NSRunningApplication *gameApp = nil;
    if (_awdlMode == AWDLModeCustom) {
        NSWorkspace *ws = NSWorkspace.sharedWorkspace;
        self.matchedApp = AWDLMatch(self.rules, ws.frontmostApplication, ws.runningApplications);
        gameApp = self.matchedApp;
    } else if (_awdlMode == AWDLModeGame) {
        gameApp = [self activeGame];
        if (gameApp) self.lastGameApp = gameApp;
        if (self.reachability.interfaceType != nw_interface_type_wifi) gameApp = nil;
    } else {
        return;
    }

    NSInteger lastEnabled = _awdlEnabled;
    [self setAWDLEnabled:gameApp == nil];
    NSInteger enabled = _awdlEnabled;

    if (lastEnabled != enabled && (lastEnabled != -1 || enabled == 0) && [[NSUserDefaults standardUserDefaults] boolForKey:DefaultsSendNotifications]) {
        UNMutableNotificationContent *noteContent = [UNMutableNotificationContent new];
        noteContent.title = @"AWDL Control";
        if (enabled == 1) {
            noteContent.subtitle = @"AirDrop & Continuity are now available";
        } else {
            noteContent.subtitle = [NSString stringWithFormat:@"AWDL is disabled while using %@. AirDrop & Continuity are unavailable.", gameApp.localizedName];
        }
        UNNotificationRequest *note = [UNNotificationRequest requestWithIdentifier:@"AWDLChange" content:noteContent trigger:nil];
        [[UNUserNotificationCenter currentNotificationCenter] addNotificationRequest:note withCompletionHandler:nil];
    }
}

- (void)setAWDLMode:(AWDLMode)mode {
    _awdlMode = mode;
    [[NSUserDefaults standardUserDefaults] setInteger:_awdlMode forKey:@"AWDLMode"];
    self.gameModeMenuItem.state = mode == AWDLModeGame;
    self.customMenuItem.state = mode == AWDLModeCustom;
    self.downMenuItem.state = mode == AWDLModeDown;
    self.upMenuItem.state = mode == AWDLModeUp;
    if (mode != AWDLModeCustom) self.matchedApp = nil;
    if (mode != AWDLModeGame) self.lastGameApp = nil;
    if (mode == AWDLModeDown || mode == AWDLModeUp)
        [self setAWDLEnabled:mode == AWDLModeUp];
    else
        [self updateAutoAWDLMode];
}

- (void)updateAWDLMode {
    [self setAWDLMode:_awdlMode];
}

- (void)setAWDLEnabled:(BOOL)enabled {
    if (self.receivedHelperCheckinReply) {
        if (_awdlEnabled < 0 || enabled != _awdlEnabled)
        {
            _awdlEnabled = enabled;
            [self.helperConnection.remoteObjectProxy setAWDLEnabled:enabled];
        }
    }
    [self updateActiveMenuItem];
}

- (void)updateActiveMenuItem {
    if (!self.receivedHelperCheckinReply) {
        _activeMenuItem.image = nil;
        _activeMenuItem.title = @"Helper Inactive";
        _activeMenuItem.hidden = NO;
        _activeMenuSeparator.hidden = NO;
    } else if (_awdlMode == AWDLModeCustom) {
        _activeMenuItem.image = [self.matchedApp.icon menuItemImage];
        _activeMenuItem.title = self.matchedApp ?
            [NSString stringWithFormat:@"Active for %@", self.matchedApp.localizedName ?: self.matchedApp.bundleIdentifier] :
            (self.rules.count ? @"No Matching Apps" : @"No Apps Selected");
        _activeMenuItem.hidden = NO;
        _activeMenuSeparator.hidden = NO;
    } else if (_awdlMode == AWDLModeGame) {
        if (self.reachability.interfaceType == nw_interface_type_wired) {
            _activeMenuItem.image = nil;
            _activeMenuItem.title = @"Connected via Ethernet";
        } else if (self.reachability.interfaceType != nw_interface_type_wifi) {
            _activeMenuItem.image = nil;
            _activeMenuItem.title = @"Not Connected via Wi-Fi";
        } else if (self.lastGameApp.active) {
            _activeMenuItem.image = [self.lastGameApp.icon menuItemImage];
            _activeMenuItem.title = [NSString stringWithFormat:@"Active for %@", self.lastGameApp.localizedName];
        } else if (self.lastGameApp && !self.lastGameApp.terminated) {
            _activeMenuItem.image = [self.lastGameApp.icon menuItemImage];
            _activeMenuItem.title = [NSString stringWithFormat:@"Previously Active for %@", self.lastGameApp.localizedName];
        } else {
            _activeMenuItem.image = nil;
            _activeMenuItem.title = @"No Active Games";
        }
        _activeMenuItem.hidden = NO;
        _activeMenuSeparator.hidden = NO;
    } else {
        self.lastGameApp = nil;
        _activeMenuItem.hidden = YES;
        _activeMenuSeparator.hidden = YES;
    }
}

// MARK: Helper Registration

- (void)updateHelperStatusUI {
    BOOL showWindow = NO;
    switch (self.helperService.status) {
        case SMAppServiceStatusNotFound:
        case SMAppServiceStatusNotRegistered:
            self.registerButton.title = @"Register Helper";
            showWindow = YES;
            break;
        case SMAppServiceStatusRequiresApproval:
            self.registerButton.title = @"Enable Helper";
            showWindow = YES;
            break;
        default:
            break;
    }

    if (showWindow && ![self.window isVisible]) {
        [NSApp activateIgnoringOtherApps:YES];
        [self.window makeKeyAndOrderFront:nil];
        self.statusItem = nil;
    }

    if (!showWindow && !self.statusItem) {
        NSImage *statusIcon = [NSImage imageNamed:@"MenuIcon"];
        statusIcon.template = YES;
        _statusItem = [[NSStatusBar systemStatusBar] statusItemWithLength:28.0];
        _statusItem.button.image = statusIcon;
        _statusItem.menu = _statusMenu;
        _statusItem.visible = !_hideStatusItemWithoutTerminating;
        _statusItem.behavior = _hideStatusItemWithoutTerminating ? NSStatusItemBehaviorRemovalAllowed : NSStatusItemBehaviorTerminationOnRemoval;
        [self.window close];
    }
}

- (void)updateHelperStatus {
    if (self.helperService.status == SMAppServiceStatusEnabled && !self.helperConnection) {
        [self connectXPC];
        if (_needsRegisterAtLogin) {
            _needsRegisterAtLogin = NO;
            if (SMAppService.mainAppService.status != SMAppServiceStatusEnabled)
                [self toggleLogin:nil];
        }
    }
    [self updateHelperStatusUI];
}

- (void)connectXPC {
    NSXPCConnection *connection = [[NSXPCConnection alloc] initWithMachServiceName:AWDLServiceName
                                                                          options:NSXPCConnectionPrivileged];
    self.helperConnection = connection;
    [connection setCodeSigningRequirement:AWDLPeerRequirement(AWDLServiceName)];
    connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(HelperProtocol)];
    __weak typeof(self) weakSelf = self;
    __weak NSXPCConnection *weakConnection = connection;
    void (^lost)(void) = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            AppDelegate *owner = weakSelf;
            if (!owner.receivedHelperCheckinReply || owner.helperConnection != weakConnection) return;
            owner.receivedHelperCheckinReply = NO;
            [owner.helperConnection invalidate];
            owner.helperConnection = nil;
            [owner updateActiveMenuItem];
            [owner updateHelperStatus];
        });
    };
    connection.interruptionHandler = lost;
    connection.invalidationHandler = lost;
    [connection activate];
    [self updateActiveMenuItem];
    self.helperConnectionTimer = [NSTimer scheduledTimerWithTimeInterval:15 target:self
        selector:@selector(helperConnectionTimerFired:) userInfo:nil repeats:NO];
    [connection.remoteObjectProxy checkinWithReply:^(BOOL ok) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok && weakConnection && weakConnection == weakSelf.helperConnection)
                [weakSelf handleCheckinReply];
        });
    }];
}

- (void)helperConnectionTimerFired:(NSTimer *)timer {
    self.helperConnectionTimer = nil;
    self.receivedHelperCheckinReply = NO;
    [self.helperConnection invalidate];
    self.helperConnection = nil;

    [self updateActiveMenuItem];
    self.reregisterCount++;

    // The helper never checked in. Allow one fresh registration.

    if (self.reregisterCount > 1) {
        NSAlert *alert = [NSAlert new];
        alert.alertStyle = NSAlertStyleCritical;
        alert.messageText = @"Unable to communicate with helper";
        NSString *appName = [[NSBundle mainBundle] infoDictionary][(__bridge NSString *)kCFBundleNameKey];
        alert.informativeText = [NSString stringWithFormat:
                                 @"Check the %@ background item in System Settings. Verify that the app and helper were both signed by the same Apple team, then relaunch %@.", appName, appName];
        [alert addButtonWithTitle:@"System Settings"];
        [NSApp activateIgnoringOtherApps:YES];
        [alert runModal];
        [SMAppService openSystemSettingsLoginItems];
        [NSApp terminate:nil];
    }

    os_log_error(LOG, "Helper connection timed out. Will try re-registering the helper.");
    [self.helperService unregisterWithCompletionHandler:^(NSError * _Nullable error) {
        if (error) {
            os_log_error(LOG, "Helper unregister error: %@", error);
        } else {
            os_log_info(LOG, "Re-presenting helper registration UI");
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [self updateHelperStatusUI];
        });
    }];
}

- (void)handleCheckinReply {
    [self.helperConnectionTimer invalidate];
    self.helperConnectionTimer = nil;
    self.receivedHelperCheckinReply = YES;
    self.reregisterCount = 0;
    _awdlEnabled = -1;
    [self updateAWDLMode];
}

@end

@implementation NSImage (MenuExtras)

- (NSImage *)menuItemImage {
    NSImage *img = [self copy];
    img.size = NSMakeSize(16, 16);
    return img;
}

@end
