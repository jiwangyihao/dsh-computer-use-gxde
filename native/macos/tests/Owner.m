#import "Desktop.h"
#import <poll.h>

// This test executable is the local owner of one child, not a general approval service.
// No PID, app name, permission or action is taken from DSH or the environment.
@interface Owner : NSObject <DesktopOwner>
@property(nonatomic, strong) NSTask *child;
@property(nonatomic) NSUInteger presses;
@end
@implementation Owner
- (BOOL)stopRequested { return NO; }
- (void)showStop:(BOOL)visible {
    fprintf(stderr, "owned window: %s\n", visible ? "lease opened" : "lease closed");
}
- (BOOL)approveWindow:(NSString *)title level:(NSString *)level milliseconds:(NSInteger)ttl
                press:(NSString *)button whileValid:(BOOL (^)(void))valid {
    if (!self.child.running || !valid() || ![title isEqual:@"GXDE AX sample"]) return NO;
    if (!button) return ttl > 0 && ttl <= 30000;
    if (![level isEqual:@"control"] || self.presses >= 2) return NO;
    NSString *expected = self.presses ? @"Sample flag [checked]" : @"Sample flag [unchecked]";
    if (![button isEqual:expected]) return NO;
    self.presses++;
    return YES;
}
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        if (!strcmp(argv[1], "--stop")) return stopDesktop();
        if (strcmp(argv[1], "--supervised")) return 2;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        Owner *owner = [Owner new];
        NSTask *task = owner.child = [NSTask new];
        NSURL *dir = NSBundle.mainBundle.executableURL.URLByDeletingLastPathComponent;
        task.executableURL = [dir URLByAppendingPathComponent:@"Sample.app/Contents/MacOS/Sample"];
        NSPipe *lifetime = [NSPipe pipe], *reports = [NSPipe pipe];
        task.standardInput = lifetime; task.standardOutput = reports;
        if (![task launchAndReturnError:nil]) return 1;
        FILE *stream = fdopen(dup(reports.fileHandleForReading.fileDescriptor), "r");
        char line[80];
        int result = 1;
        if (stream && fgets(line, sizeof(line), stream) && !strncmp(line, "ready ", 6)) {
            NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:task.processIdentifier];
            if (app && task.running) result = supervise(app, owner);
        }
        [lifetime.fileHandleForWriting closeFile];
        [task waitUntilExit];
        if (task.terminationStatus || task.terminationReason != NSTaskTerminationReasonExit) result = 1;
        if (stream) {
            NSUInteger count = 0;
            while (fgets(line, sizeof(line), stream)) {
                if (strcmp(line, count ? "changed 0\n" : "changed 1\n")) result = 1;
                count++;
            }
            fclose(stream);
            if (count != owner.presses) result = 1;
            fprintf(stderr, "AppKit: %lu native checkbox callbacks, cleanup=%d\n", (unsigned long)count, result);
        }
        return result;
    }
}
