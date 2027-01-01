//
//  main.m
//  AWDLControl
//
//  Created by James Howard on 12/31/25.
//

#import "AppDelegate.h"

int main(int argc, const char * argv[]) {
    @autoreleasepool {
#ifdef AWDL_NO_NIB
        NSApplication *app = NSApplication.sharedApplication;
        __attribute__((objc_precise_lifetime)) AppDelegate *delegate = [AppDelegate new];
        app.delegate = delegate;
        [app run];
        return 0;
#endif
    }
    return NSApplicationMain(argc, argv);
}
