// Upright Guard: a tiny app that refuses to quit while the alarm is armed or ringing, so choosing
// Shut Down, Restart or Log Out from the Apple menu is cancelled instead of silencing the alarm.
// macOS asks every running app to quit before a shut down / restart / log out; an app that answers
// NSTerminateCancel stops it. This can NOT stop: holding the power button (a hardware power-off),
// Force Quit / kill -9, `sudo shutdown`, or pulling the power on a desktop. See README "Limitations".
//
// Usage: UprightGuard --pid PID --log FILE
//   PID: the upright.sh process it protects. When PID is gone, the guard quits by itself (it never
//   outlives the alarm, so it can never keep your Mac from shutting down on a normal day).
//   FILE: upright's log; every blocked attempt is written there.
// It is a separate app from "Upright Squats" on purpose: rebuilding it never touches the camera permission.
#import <AppKit/AppKit.h>
#include <signal.h>
#include <sys/sysctl.h>

static pid_t watched = 0;
static NSString *logPath = nil;

static void log_line(NSString *msg) {
  if (!logPath) return;
  NSDateFormatter *f = [NSDateFormatter new];
  f.dateFormat = @"yyyy-MM-dd HH:mm:ss";
  NSString *line = [NSString stringWithFormat:@"%@ guard: %@\n", [f stringFromDate:[NSDate date]], msg];
  NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:logPath];
  if (!h) { [line writeToFile:logPath atomically:NO encoding:NSUTF8StringEncoding error:nil]; return; }
  [h seekToEndOfFile];
  [h writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
  [h closeFile];
}

// alive AND still upright.sh (a pid reused by another process after a kill -9 does not count)
static BOOL watched_alive(void) {
  if (watched <= 0 || kill(watched, 0) != 0) return NO;
  int mib[3] = {CTL_KERN, KERN_PROCARGS2, watched};
  size_t sz = 0;
  if (sysctl(mib, 3, NULL, &sz, NULL, 0) != 0 || sz == 0) return YES;  // cannot read: assume alive
  char *buf = malloc(sz);
  BOOL ok = YES;
  if (sysctl(mib, 3, buf, &sz, NULL, 0) == 0) {
    ok = memmem(buf, sz, "upright.sh", 10) != NULL;
  }
  free(buf);
  return ok;
}

static NSString *quit_reason(void) {
  NSAppleEventDescriptor *ev = [[NSAppleEventManager sharedAppleEventManager] currentAppleEvent];
  NSAppleEventDescriptor *why = [ev attributeDescriptorForKeyword:'why?'];
  switch (why.enumCodeValue) {
    case 'shut': return @"shut down";
    case 'rest': return @"restart";
    case 'logo': case 'rlgo': return @"log out";
    default: return ev ? @"quit request" : @"quit";
  }
}

@interface Guard : NSObject <NSApplicationDelegate>
@end
@implementation Guard
- (void)applicationDidFinishLaunching:(NSNotification *)n {
  // macOS may skip the quit request for apps that opted into automatic / sudden termination
  [[NSProcessInfo processInfo] disableSuddenTermination];
  [[NSProcessInfo processInfo] disableAutomaticTermination:@"upright alarm"];
  log_line([NSString stringWithFormat:@"on (pid %d): shut down, restart and log out are blocked while the alarm is on", getpid()]);
  [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *t) {
    if (!watched_alive()) { log_line(@"off (the alarm ended)"); exit(0); }
  }];
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
  if (!watched_alive()) return NSTerminateNow;
  log_line([NSString stringWithFormat:@"blocked a %@ (the alarm is still on)", quit_reason()]);
  return NSTerminateCancel;
}
@end

int main(int argc, char **argv) {
  @autoreleasepool {
    for (int i = 1; i + 1 < argc; i++) {
      if (strcmp(argv[i], "--pid") == 0) watched = atoi(argv[i + 1]);
      if (strcmp(argv[i], "--log") == 0) logPath = [NSString stringWithUTF8String:argv[i + 1]];
    }
    if (watched <= 0) { fprintf(stderr, "usage: UprightGuard --pid PID [--log FILE]\n"); return 64; }
    signal(SIGTERM, SIG_DFL);  // upright.sh stops the guard with a plain kill when the alarm ends
    NSApplication *app = [NSApplication sharedApplication];
    // a regular app (Dock icon while the alarm is on): there are reports of accessory apps being
    // terminated at shut down without being asked
    [app setActivationPolicy:NSApplicationActivationPolicyRegular];
    Guard *g = [Guard new];
    app.delegate = g;
    [app run];
  }
  return 0;
}
