#import "Desktop.h"
#import "Gate.h"
#import <sys/file.h>
#import <sys/stat.h>
#import <unistd.h>

@implementation StopGate {
    int directory, session;
}
- (instancetype)init {
    if (!(self = [super init])) return nil;
    directory = session = -1;
    NSString *root = NSProcessInfo.processInfo.environment[@"XDG_STATE_HOME"];
    if (!root.length) root = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support"];
    if (!root.isAbsolutePath) return nil;
    const char *path = [root stringByAppendingPathComponent:@"gxde-computer-use-macos"].fileSystemRepresentation;
    if (mkdir(path, 0700) && errno != EEXIST) return nil;
    directory = open(path, O_DIRECTORY | O_RDONLY | O_NOFOLLOW | O_CLOEXEC);
    struct stat st;
    if (directory < 0 || fstat(directory, &st) || st.st_uid != getuid() || (st.st_mode & 077)) return nil;
    return self;
}
- (void)dealloc {
    if (session >= 0) close(session);
    if (directory >= 0) close(directory);
}
- (BOOL)claim {
    session = openat(directory, "session", O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0600);
    return session >= 0 && !flock(session, LOCK_EX | LOCK_NB);
}
- (BOOL)stopped {
    struct stat st;
    return !fstatat(directory, "stopped", &st, AT_SYMLINK_NOFOLLOW) || errno != ENOENT;
}
- (BOOL)trip {
    if (flock(directory, LOCK_EX)) return NO;
    int fd = openat(directory, "stopped", O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC | O_NOFOLLOW, 0600);
    BOOL ok = fd >= 0 ? fsync(fd) == 0 : errno == EEXIST;
    if (fd >= 0) close(fd);
    flock(directory, LOCK_UN);
    return ok;
}
- (BOOL)reset {
    return [self claim] && (!unlinkat(directory, "stopped", 0) || errno == ENOENT);
}
- (BOOL)performIfRunning:(void (^)(void))action {
    if (flock(directory, LOCK_SH)) return NO;
    BOOL running = !self.stopped;
    if (running) action();
    flock(directory, LOCK_UN);
    return running;
}
@end

int stopDesktop(void) { return [[StopGate new] trip] ? 0 : 1; }
int resetFromLocalUI(void) { return [[StopGate new] reset] ? 0 : 1; }
