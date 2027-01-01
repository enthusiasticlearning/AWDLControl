#import "AppRules.h"

NSString *const AWDLRulesKey = @"CustomApps";
NSString *const NightjarID = @"io.github.ramazankara.nightjar.macos";

NSDictionary *AWDLDefaultRules(void) {
    return @{NightjarID: @{@"name": @"Nightjar", @"foregroundOnly": @NO}};
}

NSRunningApplication *AWDLMatch(NSDictionary *rules, NSRunningApplication *frontmost,
                                NSArray<NSRunningApplication *> *running) {
    if (frontmost.bundleIdentifier && !frontmost.terminated && rules[frontmost.bundleIdentifier])
        return frontmost;

    for (NSRunningApplication *app in running) {
        if (!app.bundleIdentifier || app.terminated) continue;
        NSDictionary *rule = rules[app.bundleIdentifier];
        if (rule && ![rule[@"foregroundOnly"] boolValue]) return app;
    }
    return nil;
}
