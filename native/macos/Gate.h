#import <Foundation/Foundation.h>

// Keep the lifetime lock through teardown. A local reset cannot resurrect a lease.
@interface StopGate : NSObject
- (BOOL)claim;
- (BOOL)stopped;
- (BOOL)trip;
- (BOOL)performIfRunning:(void (^)(void))action;
@end
