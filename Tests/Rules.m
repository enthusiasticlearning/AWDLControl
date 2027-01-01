#import "../AWDLControl/AppRules.h"
#import <assert.h>

@interface TestApp : NSObject
@property NSString *bundleIdentifier;
@property(getter=isTerminated) BOOL terminated;
@end
@implementation TestApp
@end

static id app(NSString *bundleID, BOOL terminated) {
    TestApp *app = [TestApp new];
    app.bundleIdentifier = bundleID;
    app.terminated = terminated;
    return app;
}

int main(void) {
    @autoreleasepool {
        NSMutableDictionary *rules = AWDLDefaultRules().mutableCopy;
        id nightjar = app(NightjarID, NO);
        id other = app(@"org.example.Other", NO);
        id second = app(@"org.example.Second", NO);
        id closed = app(NightjarID, YES);
        assert(!AWDLMatch(rules, other, @[other, app(nil, NO)]));
        assert(AWDLMatch(rules, nightjar, @[nightjar]) == nightjar);
        assert(AWDLMatch(rules, other, @[nightjar, other]) == nightjar);
        assert(AWDLMatch(rules, nil, @[nightjar]) == nightjar);
        assert(!AWDLMatch(rules, closed, @[closed, other]));
        assert(AWDLMatch(rules, closed, @[closed, nightjar]) == nightjar);
        rules[[second bundleIdentifier]] = @{@"foregroundOnly": @YES};
        assert(!AWDLMatch(rules, other, @[other, second]));
        assert(AWDLMatch(rules, second, @[second]) == second);
        assert(AWDLMatch(rules, other, @[other, second, nightjar]) == nightjar);
        rules[[second bundleIdentifier]] = @{@"foregroundOnly": @NO};
        assert(AWDLMatch(rules, other, @[other, second, closed]) == second);
        assert(!AWDLMatch(@{}, nightjar, @[nightjar]));
        assert(!AWDLMatch(rules, nil, @[app([NightjarID stringByAppendingString:@".Helper"], NO)]));
        puts("PASS: bundle ID, startup, foreground, background, multiple instances, last quit, empty rules");
    }
}
