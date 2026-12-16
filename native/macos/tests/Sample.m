#import <AppKit/AppKit.h>

// AppKit owns the checkbox state. The action observes it and never sets it.
@interface Sample : NSObject
@end
@implementation Sample
- (void)changed:(NSButton *)box {
    printf("changed %ld\n", (long)box.state); fflush(stdout);
}
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp finishLaunching];
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(20, 20, 260, 88)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        window.title = @"GXDE AX sample";
        window.ignoresMouseEvents = YES;
        __attribute__((objc_precise_lifetime)) Sample *owner = [Sample new];
        NSButton *box = [NSButton checkboxWithTitle:@"Sample flag" target:owner action:@selector(changed:)];
        box.frame = NSMakeRect(20, 28, 210, 32);
        [window.contentView addSubview:box];
        [window orderBack:nil]; [window display];
        printf("ready %ld\n", (long)window.windowNumber); fflush(stdout);
        dispatch_source_t eof = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(eof, ^{
            [window orderOut:nil];
            [NSApp terminate:nil];
        });
        dispatch_resume(eof);
        [NSApp run];
    }
    return 0;
}
