#import <Cocoa/Cocoa.h>

extern NSString *const AWDLRulesKey;
extern NSString *const NightjarID;

// Dictionary keyed by bundle ID. Each value stores name and foregroundOnly.
NSDictionary *AWDLDefaultRules(void);
NSRunningApplication *AWDLMatch(NSDictionary *rules, NSRunningApplication *frontmost,
                                NSArray<NSRunningApplication *> *running);
