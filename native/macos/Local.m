#import "Desktop.h"

static NSPanel *panel(NSSize size) {
    NSPanel *window = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, size.width, size.height)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    window.title = @"GXDE · Computer Use";
    window.level = NSFloatingWindowLevel;
    window.hidesOnDeactivate = NO;
    window.releasedWhenClosed = NO;
    return window;
}

@interface Local : NSObject <DesktopOwner>
@property(nonatomic, strong) NSRunningApplication *application;
@property(nonatomic, strong) NSPanel *stopPanel;
@property(nonatomic) BOOL stopRequested;
@property(nonatomic) NSInteger answer;
@end

@implementation Local
- (void)stop:(id)sender { self.stopRequested = YES; }
- (void)answer:(NSButton *)sender { self.answer = sender.tag; }
- (void)showStop:(BOOL)visible {
    if (!visible) { [self.stopPanel orderOut:nil]; return; }
    if (!self.stopPanel) {
        NSPanel *window = panel(NSMakeSize(290, 52));
        NSButton *button = [NSButton buttonWithTitle:@"Stop desktop access" target:self action:@selector(stop:)];
        button.frame = NSMakeRect(12, 8, 266, 36);
        [window.contentView addSubview:button];
        NSRect screen = NSScreen.mainScreen.visibleFrame;
        [window setFrameTopLeftPoint:NSMakePoint(NSMaxX(screen)-310, NSMaxY(screen)-20)];
        self.stopPanel = window;
    }
    [self.stopPanel orderFrontRegardless];
}
- (BOOL)approveWindow:(NSString *)title level:(NSString *)level milliseconds:(NSInteger)ttl
                press:(NSString *)button whileValid:(BOOL (^)(void))valid {
    NSString *name = self.application.localizedName;
    if (!name.length || !valid()) return NO;
    for (NSString *s in @[name, title, button ?: @""]) {
        if ([s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
            [s rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location != NSNotFound) return NO;
    }
    NSString *action = button ? [NSString stringWithFormat:@"Press once: %@", button] :
        [NSString stringWithFormat:@"Allow %@ access for %ld ms? Each press requires approval.",
            [level isEqual:@"control"] ? @"control" : @"read-only", (long)ttl];
    NSString *message = [NSString stringWithFormat:@"Application: %@ (PID %d)\nWindow: %@\n\n%@",
                         name, self.application.processIdentifier, title, action];
    NSPanel *window = panel(NSMakeSize(480, 255));
    NSTextField *label = [NSTextField wrappingLabelWithString:message];
    label.frame = NSMakeRect(20, 60, 440, 175);
    if ([label.cell cellSizeForBounds:label.bounds].height > NSHeight(label.bounds)) return NO;
    [window.contentView addSubview:label];
    NSButton *deny = [NSButton buttonWithTitle:@"Deny" target:self action:@selector(answer:)];
    NSButton *allow = [NSButton buttonWithTitle:@"Allow once" target:self action:@selector(answer:)];
    deny.tag = -1; allow.tag = 1;
    deny.frame = NSMakeRect(200, 12, 120, 36);
    allow.frame = NSMakeRect(325, 12, 135, 36);
    [window.contentView addSubview:deny]; [window.contentView addSubview:allow];
    self.answer = 0;
    [window center]; [window orderFrontRegardless];
    NSTimeInterval limit = NSProcessInfo.processInfo.systemUptime + 60;
    while (!self.answer && valid() && NSProcessInfo.processInfo.systemUptime < limit) @autoreleasepool {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.025]
                                             inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event) [NSApp sendEvent:event];
        [NSApp updateWindows];
    }
    [window orderOut:nil];
    return self.answer == 1 && valid();
}
@end

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        if (!strcmp(argv[1], "--stop")) return stopDesktop();
        BOOL safety = !strcmp(argv[1], "--safety");
        if (!safety && strcmp(argv[1], "--supervised")) return 2;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        if (safety) {
            NSAlert *alert = [NSAlert new];
            alert.messageText = @"Reset the local GXDE desktop stop?";
            alert.informativeText = @"Close all desktop sessions first. Reset does not grant access to a window.";
            [alert addButtonWithTitle:@"Cancel"];
            [alert addButtonWithTitle:@"Reset stop"];
            return [alert runModal] == NSAlertSecondButtonReturn ? resetFromLocalUI() : 1;
        }
        // The trusted local launcher narrows discovery to one process. This is not consent.
        NSString *pid = NSProcessInfo.processInfo.environment[@"GXDE_CUA_MACOS_PID"];
        if (pid.intValue <= 0 || ![pid isEqual:@(pid.intValue).stringValue] || pid.intValue == getpid()) {
            fputs("Set GXDE_CUA_MACOS_PID to one local target process before launching DSH.\n", stderr);
            return 2;
        }
        Local *owner = [Local new];
        owner.application = [NSRunningApplication runningApplicationWithProcessIdentifier:pid.intValue];
        return supervise(owner.application, owner);
    }
}
