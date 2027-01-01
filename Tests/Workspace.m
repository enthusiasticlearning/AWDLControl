// Interactive-session smoke test. No SMAppService registration or privileged XPC calls.
#import "../AWDLControl/AppDelegate.m"
#import <assert.h>
#import <sys/resource.h>

@interface TestController : AppDelegate
@property NSMutableArray *states;
@property NSUInteger events;
@end
@implementation TestController
- (void)updateHelperStatus {} // No registration window or helper connection.
- (void)setAWDLEnabled:(BOOL)enabled {
    if (!self.states.lastObject || [self.states.lastObject boolValue] != enabled)
        [self.states addObject:@(enabled)];
    [self updateActiveMenuItem];
}
- (void)workspaceChanged:(NSNotification *)event {
    self.events++;
    [super workspaceChanged:event];
}
@end

static double cpu(void) {
    struct rusage usage;
    getrusage(RUSAGE_SELF, &usage);
    return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec +
        (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        assert(argc == 2);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSURL *url = [NSURL fileURLWithPath:@(argv[1])];
        NSString *identifier = [NSBundle bundleWithURL:url].bundleIdentifier;
        assert([identifier hasPrefix:@"io.github.enthusiasticlearning.AWDLFixture."]);
        TestController *controller = [TestController new];
        controller.states = [NSMutableArray array];
        [controller applicationDidFinishLaunching:[NSNotification notificationWithName:NSApplicationDidFinishLaunchingNotification object:NSApp]];
        controller.rules = @{identifier:@{@"name":@"Fixture", @"foregroundOnly":@NO}};
        [controller rebuildRulesMenu];
        [controller.statusMenu update];
        assert(controller.rulesMenu.itemArray.lastObject.submenu.numberOfItems == 6);
        assert([controller.statusMenu itemWithTitle:@"Custom App Mode"].enabled);
        assert([controller.statusMenu itemWithTitle:@"Manage Apps"].enabled);
        assert(controller.window.contentView.subviews.count == 3);
        NSTextField *intro = (NSTextField *)controller.window.contentView.subviews.firstObject;
        assert([intro.cell cellSizeForBounds:intro.bounds].height <= NSHeight(intro.bounds));
        [controller handleCheckinReply];
        assert([controller.states isEqual:@[@YES]]);
        NSWorkspaceOpenConfiguration *config = NSWorkspaceOpenConfiguration.configuration;
        config.activates = NO;
        config.addsToRecentItems = NO;
        [NSWorkspace.sharedWorkspace openApplicationAtURL:url configuration:config
            completionHandler:^(NSRunningApplication *app, NSError *error) {
                if (error) { NSLog(@"%@", error); exit(1); }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                    assert(!app.active);
                    assert([controller.states isEqual:(@[@YES, @NO])]);
                    assert(controller.matchedApp.processIdentifier == app.processIdentifier);
                    [controller goUp:nil];
                    [controller updateAutoAWDLMode];
                    assert([controller.states.lastObject boolValue]);
                    [controller goDown:nil];
                    assert(![controller.states.lastObject boolValue]);
                    [controller goCustom:nil];
                    [controller changeRule:[controller.rulesMenu.itemArray.lastObject.submenu itemWithTitle:@"Foreground Only"]];
                    assert([controller.states.lastObject boolValue]);
                    [controller changeRule:[controller.rulesMenu.itemArray.lastObject.submenu itemWithTitle:@"Whenever Running"]];
                    assert(![controller.states.lastObject boolValue]);
                    assert([app terminate]);
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                        assert(app.terminated);
                        assert([controller.states isEqual:(@[@YES,@NO,@YES,@NO,@YES,@NO,@YES])]);
                        [controller removeRule:controller.rulesMenu.itemArray.lastObject.submenu.itemArray.lastObject];
                        assert(!controller.rules.count);
                        assert(![NSUserDefaults.standardUserDefaults dictionaryForKey:AWDLRulesKey].count);
                        puts("PASS: native menu, background launch, manual modes, rule edits, quit and restoration request");
                        double start = cpu();
                        NSUInteger events = controller.events;
                        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                            struct rusage usage;
                            getrusage(RUSAGE_SELF, &usage);
                            printf("AppKit harness: %.3f%% of one CPU over 5 s, peak RSS %.1f MiB, %lu events\n",
                                   20*(cpu()-start), usage.ru_maxrss / 1048576., (unsigned long)(controller.events-events));
                            exit(0);
                        });
                    });
                });
            }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20*NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(2); });
        [NSApp run];
    }
}
