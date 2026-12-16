// Launcher for the squat stage. It is a .app so macOS asks for camera permission on behalf of
// "Upright Squats" (a stable identity) instead of a loose ffmpeg/python binary.
// Usage: open -n -W UprightSquats.app --args RESULT.json [args for squats.py...]
// Env: UPRIGHT_PYTHON, UPRIGHT_SQUATS_PY (default: <repo>/.venv/bin/python and <repo>/squats.py,
//      where <repo> is two levels above the .app), UPRIGHT_T_PERMISSION (seconds, default 90).
// Writes RESULT.json (code 4 = permission denied / not answered) and RESULT.json.pid
// --status-only: only report the camera permission (code 0 authorized, 4 otherwise) without asking for it.
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#include <spawn.h>
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>
extern char **environ;
static volatile pid_t child = 0;
static void on_term(int s) { if (child > 0) kill(-child, SIGKILL); _exit(5); }

static void write_result(NSString *path, int code, NSString *reason) {
  NSDictionary *d = @{@"code": @(code), @"reason": reason, @"reps": @0};
  NSData *j = [NSJSONSerialization dataWithJSONObject:d options:0 error:nil];
  NSString *tmp = [path stringByAppendingString:@".tmp"];
  [j writeToFile:tmp atomically:NO];
  rename(tmp.fileSystemRepresentation, path.fileSystemRepresentation);
}

static NSString *status_name(AVAuthorizationStatus s) {
  switch (s) {
    case AVAuthorizationStatusAuthorized: return @"authorized";
    case AVAuthorizationStatusDenied: return @"denied";
    case AVAuthorizationStatusRestricted: return @"restricted";
    default: return @"not-determined";
  }
}

static NSString *env_or(const char *k, NSString *fallback) {
  char *v = getenv(k);
  return (v && *v) ? [NSString stringWithUTF8String:v] : fallback;
}

int main(int argc, char **argv) {
  @autoreleasepool {
    signal(SIGTERM, on_term); signal(SIGINT, on_term); signal(SIGHUP, on_term);
    if (argc < 2) return 64;
    NSString *res = [NSString stringWithUTF8String:argv[1]];
    [[NSString stringWithFormat:@"%d\n", getpid()] writeToFile:[res stringByAppendingString:@".pid"]
                                                    atomically:NO encoding:NSUTF8StringEncoding error:nil];
    int wait_s = 90;  // seconds to answer the permission prompt
    char *e = getenv("UPRIGHT_T_PERMISSION"); if (e) wait_s = atoi(e);
    AVAuthorizationStatus st = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    NSString *state = status_name(st);
    BOOL uses_video = NO, status_only = NO;
    for (int i = 2; i < argc; i++) {
      if (strcmp(argv[i], "--video") == 0) uses_video = YES;
      if (strcmp(argv[i], "--status-only") == 0) status_only = YES;
    }
    if (status_only) {
      fprintf(stderr, "camera permission: %s\n", state.UTF8String);
      write_result(res, st == AVAuthorizationStatusAuthorized ? 0 : 4,
                   [NSString stringWithFormat:@"camera permission: %@", state]);
      return st == AVAuthorizationStatusAuthorized ? 0 : 4;
    }
    if (!uses_video && st == AVAuthorizationStatusNotDetermined) {
      dispatch_semaphore_t sem = dispatch_semaphore_create(0);
      [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL ok) {
        dispatch_semaphore_signal(sem);
      }];
      dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)wait_s * NSEC_PER_SEC));
      st = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
      state = [NSString stringWithFormat:@"asked->%@", status_name(st)];
    }
    fprintf(stderr, "camera permission: %s\n", state.UTF8String);
    if (!uses_video && st != AVAuthorizationStatusAuthorized) {
      write_result(res, 4, [NSString stringWithFormat:@"camera permission: %@", state]);
      return 4;
    }
    NSString *repo = [[[[NSBundle mainBundle] bundlePath] stringByDeletingLastPathComponent]
                      stringByDeletingLastPathComponent];
    NSString *py = env_or("UPRIGHT_PYTHON", [repo stringByAppendingPathComponent:@".venv/bin/python"]);
    NSString *script = env_or("UPRIGHT_SQUATS_PY", [repo stringByAppendingPathComponent:@"squats.py"]);
    int n = argc - 2;
    char **av = calloc(n + 6, sizeof(char *));
    int k = 0;
    av[k++] = (char *)py.fileSystemRepresentation;
    av[k++] = (char *)script.fileSystemRepresentation;
    av[k++] = "--result"; av[k++] = argv[1];
    for (int i = 2; i < argc; i++) av[k++] = argv[i];
    av[k] = NULL;
    posix_spawnattr_t at; posix_spawnattr_init(&at);
    posix_spawnattr_setflags(&at, POSIX_SPAWN_SETPGROUP); posix_spawnattr_setpgroup(&at, 0);
    pid_t p;
    int r = posix_spawn(&p, av[0], NULL, &at, av, environ);
    if (r != 0) { write_result(res, 3, [NSString stringWithFormat:@"could not start python (%d)", r]); return 3; }
    child = p;
    int status = 0;
    while (waitpid(p, &status, 0) < 0) {}
    int code = WIFEXITED(status) ? WEXITSTATUS(status) : 3;
    if (![[NSFileManager defaultManager] fileExistsAtPath:res])
      write_result(res, 3, [NSString stringWithFormat:@"python ended without a result (status %d)", status]);
    return code;
  }
}
