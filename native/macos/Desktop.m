#import "Desktop.h"
#import "Gate.h"
#import <ApplicationServices/ApplicationServices.h>
#import <poll.h>
#import <sys/stat.h>
#import <unistd.h>

static int64_t now(void) { return (int64_t)(NSDate.date.timeIntervalSince1970 * 1000); }
static NSString *token(void) { return NSUUID.UUID.UUIDString; }
static NSInteger integer(id n) {
    if (![n isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)n) == CFBooleanGetTypeID()) return -1;
    NSInteger i = [n integerValue];
    return [n doubleValue] == i ? i : -1;
}
static BOOL unlocked(void) {
    NSDictionary *s = CFBridgingRelease(CGSessionCopyCurrentDictionary());
    return [s[@"kCGSSessionOnConsoleKey"] boolValue] && [s[@"kCGSessionLoginDoneKey"] boolValue] &&
           ![s[@"CGSSessionScreenIsLocked"] boolValue];
}
static AXUIElementRef ax(id element) { return (__bridge AXUIElementRef)element; }
static id attr(id element, CFStringRef key) {
    CFTypeRef result = NULL;
    if (!element || AXUIElementCopyAttributeValue(ax(element), key, &result) != kAXErrorSuccess) return nil;
    return CFBridgingRelease(result);
}
static NSArray *children(id element, CFStringRef key, NSUInteger limit) {
    CFArrayRef array = NULL;
    if (AXUIElementCopyAttributeValues(ax(element), key, 0, limit, &array) != kAXErrorSuccess) return nil;
    return CFBridgingRelease(array);
}
static NSString *text(id value) {
    if (![value isKindOfClass:NSString.class]) return @"";
    if ([value length] > 256) return @"";
    return value;
}
static NSString *label(id element, NSString *role) {
    NSString *name = text(attr(element, kAXTitleAttribute));
    if (!name.length) name = text(attr(element, kAXDescriptionAttribute));
    if (!name.length && [role isEqual:@"AXStaticText"]) name = text(attr(element, kAXValueAttribute));
    if (name.length && [role isEqual:@"AXCheckBox"]) {
        id state = attr(element, kAXValueAttribute);
        if ([state isEqual:@0]) return [name stringByAppendingString:@" [unchecked]"];
        if ([state isEqual:@1]) return [name stringByAppendingString:@" [checked]"];
    }
    return name;
}
static NSArray *bounds(id element) {
    CGPoint point = CGPointZero;
    CGSize size = CGSizeZero;
    id p = attr(element, kAXPositionAttribute), s = attr(element, kAXSizeAttribute);
    if (p && CFGetTypeID((__bridge CFTypeRef)p) == AXValueGetTypeID())
        AXValueGetValue((__bridge AXValueRef)p, kAXValueCGPointType, &point);
    if (s && CFGetTypeID((__bridge CFTypeRef)s) == AXValueGetTypeID())
        AXValueGetValue((__bridge AXValueRef)s, kAXValueCGSizeType, &size);
    return @[@(point.x), @(point.y), @(size.width), @(size.height)];
}
static BOOL pressable(id element, NSString *role) {
    if (!([role isEqual:@"AXButton"] || [role isEqual:@"AXCheckBox"]) ||
        ![attr(element, kAXEnabledAttribute) isEqual:@YES]) return NO;
    CFArrayRef actions = NULL;
    if (AXUIElementCopyActionNames(ax(element), &actions) != kAXErrorSuccess) return NO;
    return [CFBridgingRelease(actions) containsObject:(__bridge NSString *)kAXPressAction];
}

@interface Desktop : NSObject {
@public
    id<DesktopOwner> owner;
    NSRunningApplication *target;
    StopGate *gate;
    id application, window;
    NSMutableDictionary *choices, *buttons;
    NSString *title, *level, *lease;
    int64_t expiry;
    NSTimeInterval deadline;
    NSDictionary *published, *failure;
    BOOL done, stopped;
}
@end

@implementation Desktop
- (void)send:(NSDictionary *)frame {
    NSData *data = [NSJSONSerialization dataWithJSONObject:frame options:0 error:nil];
    if (!data || fwrite(data.bytes, 1, data.length, stdout) != data.length || fputc('\n', stdout) == EOF || fflush(stdout)) done = YES;
}
- (NSDictionary *)fail:(NSString *)code reason:(NSString *)reason {
    failure = @{@"code": code, @"message": reason};
    return nil;
}
- (void)releaseWindow {
    lease = level = title = nil;
    window = nil;
    [buttons removeAllObjects];
    [owner showStop:NO];
}
- (void)publish {
    NSDictionary *view = @{@"version": @1, @"state": stopped ? @"stopped" : lease ? @"active" : @"idle",
                           @"level": level ?: NSNull.null, @"expiresAt": lease ? @(expiry) : NSNull.null};
    if (![view isEqual:published]) {
        published = view;
        [self send:@{@"event": @"safety", @"value": view}];
    }
}
// fd 3 never accepts a grant or reset. EOF retires this instance without latching a user stop.
- (BOOL)live {
    if (done) return NO;
    struct pollfd monitor = {3, POLLIN, 0};
    int result = poll(&monitor, 1, 0);
    if (result < 0 && errno != EINTR) done = YES;
    BOOL emergency = owner.stopRequested;
    if (result > 0) {
        char byte;
        if (read(3, &byte, 1) == 1 && byte == '!') emergency = YES;
        done = YES;
    }
    if (emergency && ![gate trip]) fputs("Could not persist desktop stop\n", stderr);
    if (emergency || gate.stopped) stopped = done = YES;
    if (lease && (done || now() >= expiry || NSProcessInfo.processInfo.systemUptime >= deadline ||
                  target.terminated || !AXIsProcessTrusted() || !unlocked())) [self releaseWindow];
    return !done;
}
- (BOOL)owns:(id)element {
    pid_t pid = 0;
    return element && CFGetTypeID((__bridge CFTypeRef)element) == AXUIElementGetTypeID() &&
        AXUIElementGetPid(ax(element), &pid) == kAXErrorSuccess && pid == target.processIdentifier && !target.terminated;
}
- (BOOL)validWindow:(id)candidate title:(NSString *)name {
    return [self live] && AXIsProcessTrusted() && unlocked() && [self owns:candidate] &&
        [children(application, kAXWindowsAttribute, 128) containsObject:candidate] &&
        [attr(candidate, kAXTitleAttribute) isEqual:name] && [attr(candidate, kAXRoleAttribute) isEqual:@"AXWindow"];
}
- (NSDictionary *)list {
    [choices removeAllObjects];
    if (!application || target.terminated || !AXIsProcessTrusted() || !unlocked())
        return [self fail:@"denied" reason:@"A live local target, unlocked session and Accessibility permission are required"];
    NSArray *windows = children(application, kAXWindowsAttribute, 128);
    if (!windows) return [self fail:@"failed" reason:@"Cannot query target windows"];
    NSMutableArray *rows = [NSMutableArray array];
    for (id item in windows) {
        if (![self owns:item] || ![attr(item, kAXRoleAttribute) isEqual:@"AXWindow"]) continue;
        NSString *name = text(attr(item, kAXTitleAttribute));
        if (!name.length) continue;
        NSString *key = token();
        choices[key] = @[item, name];
        [rows addObject:@{@"id": key, @"title": name, @"application": target.localizedName ?: @"", @"channel": @"ax"}];
    }
    return @{@"windows": rows};
}
- (NSDictionary *)acquire:(NSDictionary *)params {
    if (lease) return [self fail:@"busy" reason:@"Release the previous window first"];
    NSInteger ttl = integer(params[@"ttlMs"]);
    NSString *requested = params[@"level"];
    if (ttl < 1 || ttl > 300000 || !([requested isEqual:@"observe"] || [requested isEqual:@"control"]))
        return [self fail:@"invalid" reason:@"Expected observe or control and a duration of 1–300000 ms"];
    NSArray *choice = choices[params[@"windowId"]];
    [choices removeAllObjects];
    if (!choice || ![self validWindow:choice[0] title:choice[1]])
        return [self fail:@"notFound" reason:@"List the intended window again"];
    if (![owner approveWindow:choice[1] level:requested milliseconds:ttl press:nil whileValid:^BOOL{
        return [self live] && !self->target.terminated && AXIsProcessTrusted() && unlocked();
    }] || ![self validWindow:choice[0] title:choice[1]]) return [self fail:@"denied" reason:@"Window not approved or changed"];
    window = choice[0]; title = choice[1]; level = requested; lease = token();
    expiry = now() + ttl;
    deadline = NSProcessInfo.processInfo.systemUptime + ttl / 1000.0;
    [owner showStop:YES];
    return @{@"lease": lease};
}
- (BOOL)walk:(id)item parent:(NSString *)parent depth:(int)depth nodes:(NSMutableArray *)nodes seen:(NSMutableSet *)seen {
    if (depth > 20 || nodes.count >= 256 || [seen containsObject:item]) return YES;
    if (![self live] || !lease) return NO;
    if (![self owns:item]) return YES;
    [seen addObject:item];
    if (![item isEqual:window] && ![attr(item, kAXWindowAttribute) isEqual:window]) return YES;
    NSString *role = text(attr(item, kAXRoleAttribute));
    if (!role.length || [role isEqual:@"AXSecureTextField"] || [attr(item, kAXSubroleAttribute) isEqual:@"AXSecureTextField"]) return YES;
    NSString *name = label(item, role), *key = token();
    BOOL action = name.length && pressable(item, role);
    if (action) buttons[key] = @[item, role, name];
    [nodes addObject:@{@"id": key, @"parent": parent, @"role": role, @"name": name, @"bounds": bounds(item),
                       @"actionable": @(action), @"editable": @NO}];
    if (nodes.count < 256) for (id child in children(item, kAXChildrenAttribute, 256 - nodes.count)) {
        if (![self walk:child parent:key depth:depth+1 nodes:nodes seen:seen]) return NO;
        if (nodes.count >= 256) break;
    }
    return YES;
}
- (BOOL)fresh:(NSArray *)button {
    if (!lease || !button || ![self validWindow:window title:title] || !lease) return NO;
    id item = button[0];
    return [self owns:item] && [attr(item, kAXWindowAttribute) isEqual:window] &&
        [attr(item, kAXRoleAttribute) isEqual:button[1]] && [label(item, button[1]) isEqual:button[2]] && pressable(item, button[1]);
}
- (NSDictionary *)press:(NSString *)key {
    NSArray *button = buttons[key];
    [buttons removeAllObjects];
    if (![level isEqual:@"control"] || ![self fresh:button]) return [self fail:@"denied" reason:@"Fresh control observation required"];
    if (![owner approveWindow:title level:level milliseconds:0 press:button[2] whileValid:^BOOL{
        return [self live] && self->lease != nil;
    }] || ![self fresh:button]) return [self fail:@"denied" reason:@"Input not approved or control changed"];
    __block AXError code = kAXErrorFailure;
    BOOL running = [gate performIfRunning:^{
        if ([self live] && self->lease) code = AXUIElementPerformAction(ax(button[0]), kAXPressAction);
    }];
    if (!running || code != kAXErrorSuccess) return [self fail:@"failed" reason:@"AXPress not confirmed; do not retry automatically"];
    return @{@"dispatched": @YES, @"verified": @NO};
}
- (NSDictionary *)request:(NSString *)method params:(NSDictionary *)p {
    if ([method isEqual:@"hello"] && !p.count)
        return @{@"version": @1, @"provider": @"gxde-computer-use-macos", @"reset": @"local-only"};
    if ([method isEqual:@"list"] && !p.count) return [self list];
    if ([method isEqual:@"acquire"] && p.count == 3 && [p[@"windowId"] isKindOfClass:NSString.class]) return [self acquire:p];
    if (!lease || ![lease isEqual:p[@"lease"]]) return [self fail:@"denied" reason:@"Missing, expired or foreign lease"];
    if ([method isEqual:@"release"] && p.count == 1) { [self releaseWindow]; return @{}; }
    if (![self validWindow:window title:title] || !lease) {
        [self releaseWindow];
        return [self fail:@"denied" reason:@"Window was closed or changed"];
    }
    if ([method isEqual:@"capabilities"] && p.count == 1)
        return @{@"channel": @"ax", @"level": level, @"expiresAt": @(expiry), @"observations": @[@"inspect"],
                 @"inputs": [level isEqual:@"control"] ? @[@"clickElement"] : @[]};
    if ([method isEqual:@"inspect"] && p.count == 1) {
        [buttons removeAllObjects];
        NSMutableArray *nodes = [NSMutableArray array];
        if (![self walk:window parent:@"" depth:0 nodes:nodes seen:[NSMutableSet set]] ||
            ![self validWindow:window title:title] || !lease || !nodes.count) {
            [self releaseWindow];
            return [self fail:@"denied" reason:@"Observation interrupted"];
        }
        return @{@"nodes": nodes};
    }
    if ([method isEqual:@"clickElement"] && p.count == 2 && [p[@"node"] isKindOfClass:NSString.class]) return [self press:p[@"node"]];
    return [self fail:@"unsupported" reason:@"Only inspect and confirmed AXPress are available"];
}
- (void)line:(NSData *)data {
    id frame = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![frame isKindOfClass:NSDictionary.class]) frame = nil;
    NSInteger seq = integer(frame[@"id"]);
    failure = nil;
    NSDictionary *reply = nil;
    if (seq > 0 && seq <= 9007199254740991 && [frame[@"method"] isKindOfClass:NSString.class] &&
        [frame[@"params"] isKindOfClass:NSDictionary.class] && [self live])
        reply = [self request:frame[@"method"] params:frame[@"params"]];
    BOOL hadLease = lease != nil;
    [self live];
    [self publish];
    if (done) return;
    if (hadLease && !lease) reply = [self fail:@"denied" reason:@"Lease expired"];
    if (!reply && !failure) [self fail:@"invalid" reason:@"Malformed desktop request"];
    [self send:reply ? @{@"id": @(seq), @"result": reply} : @{@"id": @(seq), @"error": failure}];
}
- (void)run {
    if (target && !target.terminated && AXIsProcessTrusted()) {
        application = CFBridgingRelease(AXUIElementCreateApplication(target.processIdentifier));
        AXUIElementSetMessagingTimeout(ax(application), 0.5);
    }
    choices = [NSMutableDictionary dictionary]; buttons = [NSMutableDictionary dictionary];
    NSMutableData *pending = [NSMutableData data];
    while (!done) @autoreleasepool {
        NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:NSDate.distantPast inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event) [NSApp sendEvent:event];
        [self live]; [self publish];
        if (done) break;
        struct pollfd input = {STDIN_FILENO, POLLIN, 0};
        int result = poll(&input, 1, event ? 0 : 25);
        if (!result || (result < 0 && errno == EINTR)) continue;
        if (result < 0) break;
        char buf[8192]; ssize_t n = read(STDIN_FILENO, buf, sizeof(buf));
        if (n <= 0) break;
        const char *p = buf, *end = buf + n;
        while (p < end && !done) {
            const char *eol = memchr(p, '\n', end-p);
            size_t length = (eol ?: end) - p;
            if (pending.length + length > 256*1024) { done = YES; break; }
            [pending appendBytes:p length:length];
            if (!eol) break;
            [self line:pending]; pending.length = 0; p = eol + 1;
        }
    }
    [self releaseWindow];
}
@end

int supervise(NSRunningApplication *target, id<DesktopOwner> owner) {
    struct stat st;
    if (fstat(3, &st) || !(S_ISFIFO(st.st_mode) || S_ISSOCK(st.st_mode))) return 2;
    signal(SIGPIPE, SIG_IGN);
    Desktop *server = [Desktop new];
    server->target = target; server->owner = owner; server->gate = [StopGate new];
    if (![server->gate claim]) return 1;
    [server run];
    return 0;
}
