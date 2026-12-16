// Upright Listen: on-device speech recognition, so you can talk to upright during the squats
// ("can you see me?", "how many?"). 100% local: it refuses to run if macOS cannot recognize the
// language on this Mac (requiresOnDeviceRecognition). Nothing is recorded or sent anywhere.
// It is a separate app from "Upright Squats" on purpose: its microphone and speech permissions never
// touch the camera permission.
//
//   UprightListen --status            prints "mic=<state> speech=<state> ondevice=<yes|no>", exit 0 if usable
//   UprightListen --request [--lang L] asks macOS for both permissions (run it once, awake: scripts/voice_setup.sh)
//   UprightListen --out FILE --pid PID [--lang en-US]
//        appends one line per phrase you say to FILE; quits when PID (the squat counter) is gone.
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <Speech/Speech.h>
#include <signal.h>

static NSString *mic_state(void) {
  switch ([AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio]) {
    case AVAuthorizationStatusAuthorized: return @"authorized";
    case AVAuthorizationStatusDenied: return @"denied";
    case AVAuthorizationStatusRestricted: return @"restricted";
    default: return @"not-determined";
  }
}
static NSString *speech_state(void) {
  switch ([SFSpeechRecognizer authorizationStatus]) {
    case SFSpeechRecognizerAuthorizationStatusAuthorized: return @"authorized";
    case SFSpeechRecognizerAuthorizationStatusDenied: return @"denied";
    case SFSpeechRecognizerAuthorizationStatusRestricted: return @"restricted";
    default: return @"not-determined";
  }
}

@interface Listener : NSObject
@property(strong) AVAudioEngine *engine;
@property(strong) SFSpeechRecognizer *rec;
@property(strong) SFSpeechAudioBufferRecognitionRequest *req;
@property(strong) SFSpeechRecognitionTask *task;
@property(strong) NSString *out;
@property(strong) NSString *pending;
@property(strong) NSString *lastWritten;
@property(assign) NSTimeInterval pendingAt;
@property(assign) pid_t pid;
@end

@implementation Listener
- (void)write:(NSString *)text {
  text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if (text.length == 0 || [text isEqualToString:self.lastWritten]) return;
  self.lastWritten = text;
  NSString *line = [text stringByAppendingString:@"\n"];
  NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:self.out];
  if (!h) { [line writeToFile:self.out atomically:NO encoding:NSUTF8StringEncoding error:nil]; return; }
  [h seekToEndOfFile];
  [h writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
  [h closeFile];
}
- (void)startTask {
  [self.task cancel];
  self.req = [SFSpeechAudioBufferRecognitionRequest new];
  self.req.shouldReportPartialResults = YES;
  self.req.requiresOnDeviceRecognition = YES;  // never the network
  self.pending = nil;
  __weak Listener *w = self;
  self.task = [self.rec recognitionTaskWithRequest:self.req resultHandler:^(SFSpeechRecognitionResult *r, NSError *e) {
    Listener *s = w;
    if (!s) return;
    if (r) {
      NSString *t = r.bestTranscription.formattedString;
      if (r.isFinal) { [s write:t]; s.pending = nil; }
      else { s.pending = t; s.pendingAt = [NSDate timeIntervalSinceReferenceDate]; }
    }
    if (e || (r && r.isFinal)) {
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [w startTask];
      });
    }
  }];
}
- (BOOL)run {
  self.engine = [AVAudioEngine new];
  AVAudioInputNode *in = self.engine.inputNode;
  AVAudioFormat *fmt = [in outputFormatForBus:0];
  __weak Listener *w = self;
  [in installTapOnBus:0 bufferSize:1024 format:fmt block:^(AVAudioPCMBuffer *buf, AVAudioTime *when) {
    [w.req appendAudioPCMBuffer:buf];
  }];
  NSError *err = nil;
  [self.engine prepare];
  if (![self.engine startAndReturnError:&err]) {
    fprintf(stderr, "listen: cannot start the microphone: %s\n", err.localizedDescription.UTF8String);
    return NO;
  }
  [self startTask];
  // a phrase that stopped changing for 1 s counts as said (do not wait for the 1-minute task end)
  [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer *t) {
    Listener *s = w;
    if (s.pending && [NSDate timeIntervalSinceReferenceDate] - s.pendingAt > 1.0) {
      [s write:s.pending];
      s.pending = nil;
      [s startTask];  // start fresh so the next phrase is not glued to this one
    }
    if (s.pid > 0 && kill(s.pid, 0) != 0) exit(0);
  }];
  // recognition tasks end after ~1 minute: restart them
  [NSTimer scheduledTimerWithTimeInterval:50 repeats:YES block:^(NSTimer *t) { [w startTask]; }];
  return YES;
}
@end

int main(int argc, char **argv) {
  @autoreleasepool {
    NSString *lang = @"en-US", *out = nil;
    BOOL status = NO, request = NO;
    pid_t pid = 0;
    for (int i = 1; i < argc; i++) {
      if (!strcmp(argv[i], "--status")) status = YES;
      else if (!strcmp(argv[i], "--request")) request = YES;
      else if (!strcmp(argv[i], "--lang") && i + 1 < argc) lang = [NSString stringWithUTF8String:argv[++i]];
      else if (!strcmp(argv[i], "--out") && i + 1 < argc) out = [NSString stringWithUTF8String:argv[++i]];
      else if (!strcmp(argv[i], "--pid") && i + 1 < argc) pid = atoi(argv[++i]);
    }
    SFSpeechRecognizer *rec = [[SFSpeechRecognizer alloc] initWithLocale:[NSLocale localeWithLocaleIdentifier:lang]];
    BOOL ondevice = rec && rec.supportsOnDeviceRecognition;
    if (request) {
      dispatch_semaphore_t a = dispatch_semaphore_create(0), b = dispatch_semaphore_create(0);
      [AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL ok) { dispatch_semaphore_signal(a); }];
      dispatch_semaphore_wait(a, dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_SEC));
      [SFSpeechRecognizer requestAuthorization:^(SFSpeechRecognizerAuthorizationStatus s) { dispatch_semaphore_signal(b); }];
      dispatch_semaphore_wait(b, dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_SEC));
      status = YES;
    }
    BOOL usable = [mic_state() isEqualToString:@"authorized"] && [speech_state() isEqualToString:@"authorized"] && ondevice;
    if (status) {
      printf("mic=%s speech=%s ondevice=%s\n", mic_state().UTF8String, speech_state().UTF8String, ondevice ? "yes" : "no");
      return usable ? 0 : 4;
    }
    if (!out) { fprintf(stderr, "usage: UprightListen --status | --request | --out FILE --pid PID [--lang en-US]\n"); return 64; }
    if (!usable) {
      fprintf(stderr, "listen: off (mic=%s speech=%s ondevice=%s). Run scripts/voice_setup.sh once.\n",
              mic_state().UTF8String, speech_state().UTF8String, ondevice ? "yes" : "no");
      return 4;
    }
    Listener *l = [Listener new];
    l.rec = rec; l.out = out; l.pid = pid;
    if (![l run]) return 3;
    fprintf(stderr, "listen: on (%s, on-device)\n", lang.UTF8String);
    [[NSRunLoop mainRunLoop] run];
  }
  return 0;
}
