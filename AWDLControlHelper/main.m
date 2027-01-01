//
//  main.m
//  AWDLControlHelper
//
//  Created by James Howard on 12/31/25.
//

#import <Foundation/Foundation.h>
#import <os/log.h>

#import "../Common/HelperProtocol.h"
#import "AWDLMonitor.h"

#define LOG OS_LOG_DEFAULT

@interface AWDLService : NSObject <HelperProtocol, NSXPCListenerDelegate>

@property AWDLMonitor *monitor;

@end

@implementation AWDLService

- (instancetype)init {
    if (self = [super init]) {
        self.monitor = [AWDLMonitor new];
    }
    return self;
}

- (void)setAWDLEnabled:(BOOL)enable { 
    self.monitor.awdlEnabled = enable;
}

- (void)checkinWithReply:(void (^)(BOOL))reply {
    os_log(LOG, "checkin received");
    reply(self.monitor != nil);
}

- (void)scheduleExit {
    [self.monitor setAwdlEnabled:YES];
    [self.monitor invalidate];
    exit(0);
}

- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)newConnection {
    NSLog(@"Received new connection: %@", newConnection);
    os_log(LOG, "Received new connection: %{public}@", newConnection);

    newConnection.interruptionHandler = ^{
        os_log(LOG, "Connection interrupted");
        [self scheduleExit];
    };

    newConnection.invalidationHandler = ^{
        os_log(LOG, "Connection invalidated");
        [self scheduleExit];
    };

    newConnection.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(HelperProtocol)];
    newConnection.exportedObject = self;
    [newConnection resume];

    return YES;
}

@end

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        os_log(LOG, "AWDLControlHelper starting up");

        // NSXPCListener holds its delegate weakly. Retain both for the lifetime of dispatch_main.
        static AWDLService *service;
        static NSXPCListener *listener;
        service = [AWDLService new];
        if (!service.monitor) return EXIT_FAILURE;
        listener = [[NSXPCListener alloc] initWithMachServiceName:AWDLServiceName];
        [listener setConnectionCodeSigningRequirement:AWDLPeerRequirement(AWDLAppID)];
        listener.delegate = service;

        [listener activate];

        dispatch_main();

        os_log(LOG, "AWDLControlHelper exiting");
    }
    return EXIT_SUCCESS;
}
