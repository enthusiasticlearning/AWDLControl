//
//  HelperProtocol.h
//  AWDLControl
//
//  Created by James Howard on 12/31/25.
//

#import <Foundation/Foundation.h>

@protocol HelperProtocol <NSObject>

- (void)setAWDLEnabled:(BOOL)enable;
- (void)checkinWithReply:(void (^)(BOOL ok))reply;

@end

// Both executables require the same Apple signing team and the exact peer ID.
// Xcode passes DEVELOPMENT_TEAM. The local build script derives it from the signer.
#define AWDL_STRINGIFY_INNER(x) #x
#define AWDL_STRINGIFY(x) AWDL_STRINGIFY_INNER(x)
#ifndef AWDL_TEAM_ID
#error Set AWDL_TEAM_ID to the Apple signing team
#endif
_Static_assert(sizeof(AWDL_STRINGIFY(AWDL_TEAM_ID)) == 11, "Choose an Apple development team for both targets");
#define AWDLAppID @"io.github.enthusiasticlearning.AWDLControl"
#define AWDLServiceName AWDLAppID @".Helper"
static inline NSString *AWDLPeerRequirement(NSString *identifier) {
    return [NSString stringWithFormat:@"anchor apple generic and identifier \"%@\" and certificate leaf[subject.OU] = \"%s\"",
            identifier, AWDL_STRINGIFY(AWDL_TEAM_ID)];
}
