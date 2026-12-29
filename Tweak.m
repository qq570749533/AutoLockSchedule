#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <spawn.h>
#import <sys/wait.h>
#include <mach-o/dyld.h>

static NSString *const kDomain = @"com.autolockschedule";
static long long gLastApplied = -2;

static id Pref(NSString *key) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain);
    return CFBridgingRelease(v);
}
static BOOL PrefBool(NSString *key, BOOL def) { id v = Pref(key); return v ? [v boolValue] : def; }
static long long PrefInt(NSString *key, long long def) { id v = Pref(key); return v ? [v longLongValue] : def; }

static NSString *ToolPath(void) {
    Dl_info info;
    if (dladdr((void *)ToolPath, &info) && info.dli_fname) {
        NSString *p = @(info.dli_fname);
        NSRange r = [p rangeOfString:@"/Library/MobileSubstrate/"];
        if (r.location != NSNotFound) {
            NSString *root = [p substringToIndex:r.location];
            return [root stringByAppendingPathComponent:@"usr/local/bin/autolocktool"];
        }
    }
    return @"/var/jb/usr/local/bin/autolocktool";
}

static void Apply(long long seconds) {
    if (seconds == gLastApplied) return;
    gLastApplied = seconds;
    NSString *tool = ToolPath();
    NSString *arg = [NSString stringWithFormat:@"%lld", seconds];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        pid_t pid;
        const char *argv[] = {tool.fileSystemRepresentation, arg.UTF8String, NULL};
        if (posix_spawn(&pid, tool.fileSystemRepresentation, NULL, NULL, (char *const *)argv, NULL) == 0) {
            int st; waitpid(pid, &st, 0);
        }
    });
}

static void Check(void) {
    if (!PrefBool(@"enabled", YES)) { gLastApplied = -2; return; }
    long long dayStart = PrefInt(@"dayHour", 7) * 60 + PrefInt(@"dayMinute", 0);
    long long nightStart = PrefInt(@"nightHour", 23) * 60 + PrefInt(@"nightMinute", 0);
    NSDateComponents *c = [[NSCalendar currentCalendar] components:(NSCalendarUnitHour | NSCalendarUnitMinute) fromDate:[NSDate date]];
    long long now = c.hour * 60 + c.minute;
    BOOL isDay;
    if (dayStart <= nightStart) isDay = (now >= dayStart && now < nightStart);
    else isDay = (now >= dayStart || now < nightStart);
    long long target = isDay ? PrefInt(@"dayTimeout", 2147483647LL) : PrefInt(@"nightTimeout", 300);
    Apply(target);
}

static void PrefsChanged(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    gLastApplied = -2;
    dispatch_async(dispatch_get_main_queue(), ^{ Check(); });
}

__attribute__((constructor)) static void Init(void) {
    @autoreleasepool {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, PrefsChanged,
            CFSTR("com.autolockschedule/prefsChanged"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        dispatch_async(dispatch_get_main_queue(), ^{
            Check();
            [NSTimer scheduledTimerWithTimeInterval:30.0 repeats:YES block:^(NSTimer *t) { Check(); }];
        });
    }
}
