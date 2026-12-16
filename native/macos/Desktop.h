#import <AppKit/AppKit.h>

// Local authority is linked by the application, never selected by the RPC peer.
@protocol DesktopOwner <NSObject>
- (BOOL)approveWindow:(NSString *)title level:(NSString *)level milliseconds:(NSInteger)ttl
                press:(NSString *)button whileValid:(BOOL (^)(void))valid;
- (void)showStop:(BOOL)visible;
- (BOOL)stopRequested;
@end

int supervise(NSRunningApplication *target, id<DesktopOwner> owner);
int stopDesktop(void);
int resetFromLocalUI(void);
