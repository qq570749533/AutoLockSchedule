#import <Foundation/Foundation.h>
#import <dlfcn.h>

// 1.0.8：改在 SpringBoard 进程内直接调用 ManagedConfiguration（与原版
// CCLightTime 相同路径）。1.0.7 是 posix_spawn 外部 autolocktool：
// 路径推导/spawn 权限/profiled 对 ad-hoc 工具的 entitlement 校验任一失败
// 都静默无声，且 gLastApplied 在 spawn 前就置位，失败后永不重试，
// 表现为「到点仍是永不」。进程内调用用 SpringBoard 自身权限，无此问题；
// 同时改为回读校验成功才记已应用，失败自动重试。

static NSString *const kDomain = @"com.autolockschedule";
static const long long kNever = 2147483647LL;
static long long gLastApplied = -2;
static BOOL gApplying = NO;
static long long gGeneration = 0;
static int gFailCount = 0;
static id gConn = nil;
static NSString *gSetting = nil;
static NSNumber *gVal = nil;

static void Check(void);
static long long CurrentTarget(void);

static id Pref(NSString *key) {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain);
    return CFBridgingRelease(v);
}
static BOOL PrefBool(NSString *key, BOOL def) { id v = Pref(key); return v ? [v boolValue] : def; }
static long long PrefInt(NSString *key, long long def) { id v = Pref(key); return v ? [v longLongValue] : def; }

static void SetDontLockEver(BOOL on) {
    CFPreferencesSetValue(CFSTR("SBDontLockEver"),
        on ? kCFBooleanTrue : NULL,
        CFSTR("com.apple.springboard"),
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(CFSTR("com.apple.springboard"),
        kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
}

static id MCConnection(NSString **settingOut) {
    static id conn = nil;
    static NSString *setting = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *h = dlopen("/System/Library/PrivateFrameworks/ManagedConfiguration.framework/ManagedConfiguration", RTLD_NOW);
        if (!h) return;
        Class cls = NSClassFromString(@"MCProfileConnection");
        if (!cls) return;
        conn = [cls performSelector:@selector(sharedConnection)];
        setting = @"maxInactivity";
        NSString * __unsafe_unretained *sym =
            (NSString * __unsafe_unretained *)dlsym(h, "MCFeatureAutoLockTime");
        if (sym && *sym) setting = *sym;
    });
    if (settingOut) *settingOut = setting;
    return conn;
}

static long long EffectiveSeconds(id conn, NSString *setting) {
    if (!conn || !setting) return -1;
    id cur = nil;
    @try {
        cur = [conn performSelector:@selector(effectiveValueForSetting:) withObject:setting];
    } @catch (NSException *e) {
        return -1;
    }
    if ([cur isKindOfClass:[NSNumber class]]) return [cur longLongValue];
    if ([cur isKindOfClass:[NSDictionary class]]) {
        id v = cur[@"value"];
        if ([v isKindOfClass:[NSNumber class]]) return [v longLongValue];
    }
    return -1;
}

static void FinishApply(long long seconds, long long generation, BOOL timedOut) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (generation != gGeneration || !gApplying) return;
        gApplying = NO;
        long long eff = EffectiveSeconds(gConn, gSetting);
        BOOL ok = (eff == seconds);
        if (!ok && seconds == kNever) {
            SetDontLockEver(YES);
            ok = YES;
            NSLog(@"[AutoLockSchedule] Never MC failed (eff=%lld timeout=%d), SBDontLockEver fallback", eff, timedOut);
        }
        gConn = nil; gSetting = nil; gVal = nil;
        if (ok) {
            gLastApplied = seconds;
            gFailCount = 0;
        } else {
            gLastApplied = -2;
            gFailCount++;
            NSLog(@"[AutoLockSchedule] apply %lld failed (eff=%lld timeout=%d) retry %d",
                  seconds, eff, timedOut, gFailCount);
            if (gFailCount <= 3) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC),
                               dispatch_get_main_queue(), ^{ Check(); });
            }
        }
        // 应用期间时段目标已变化（短时段连续切换）时立即补查，
        // 否则要等下一次定时检查，1 分钟的时段会被整个错过。
        long long nowTarget = CurrentTarget();
        if (nowTarget >= 0 && nowTarget != seconds) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC),
                           dispatch_get_main_queue(), ^{ Check(); });
        }
    });
}

static void Apply(long long seconds) {
    if (seconds == gLastApplied || gApplying) return;
    NSString *setting = nil;
    id conn = MCConnection(&setting);
    SEL sel = NSSelectorFromString(@"setValue:forSetting:passcode:completion:");
    if (!conn || !setting || ![conn respondsToSelector:sel]) {
        NSLog(@"[AutoLockSchedule] MC API unavailable conn=%@ setting=%@", conn, setting);
        if (seconds == kNever) {
            SetDontLockEver(YES);
            gLastApplied = seconds;
        } else {
            gLastApplied = -2;
        }
        return;
    }
    if (seconds != kNever) SetDontLockEver(NO);

    gApplying = YES;
    long long generation = ++gGeneration;
    gConn = conn;
    gSetting = setting;
    gVal = @(seconds);
    NSNumber *val = gVal;
    void (^completion)(void) = [^{ FinishApply(seconds, generation, NO); } copy];
    NSMethodSignature *sig = [conn methodSignatureForSelector:sel];
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.target = conn;
    inv.selector = sel;
    [inv setArgument:&val atIndex:2];
    [inv setArgument:&setting atIndex:3];
    id passcode = nil;
    [inv setArgument:&passcode atIndex:4];
    [inv setArgument:&completion atIndex:5];
    [inv retainArguments];
    @try {
        [inv invoke];
    } @catch (NSException *e) {
        NSLog(@"[AutoLockSchedule] setValue exception %@", e);
        FinishApply(seconds, generation, YES);
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC),
                   dispatch_get_main_queue(), ^{
        FinishApply(seconds, generation, YES);
    });
}

static long long Clamp(long long v, long long lo, long long hi) { return v < lo ? lo : (v > hi ? hi : v); }
static long long ValidTimeout(long long v) {
    switch (v) { case 30: case 60: case 120: case 180: case 240: case 300: return v; default: return kNever; }
}

static long long CurrentTarget(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    if (!PrefBool(@"enabled", YES)) return -1;
    long long dayStart = Clamp(PrefInt(@"dayHour", 7), 0, 23) * 60 + Clamp(PrefInt(@"dayMinute", 0), 0, 59);
    long long nightStart = Clamp(PrefInt(@"nightHour", 23), 0, 23) * 60 + Clamp(PrefInt(@"nightMinute", 0), 0, 59);
    static NSCalendar *cal = nil;
    if (!cal) cal = [NSCalendar currentCalendar];
    NSDateComponents *c = [cal components:(NSCalendarUnitHour | NSCalendarUnitMinute) fromDate:[NSDate date]];
    long long now = c.hour * 60 + c.minute;
    BOOL isDay;
    if (dayStart <= nightStart) isDay = (now >= dayStart && now < nightStart);
    else isDay = (now >= dayStart || now < nightStart);
    return ValidTimeout(isDay ? PrefInt(@"dayTimeout", kNever) : PrefInt(@"nightTimeout", 300));
}

static void Check(void) {
    long long target = CurrentTarget();
    if (target < 0) { gLastApplied = -2; return; }
    Apply(target);
}

static void PrefsChanged(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    // 滚轮滑动每 tick 都发通知，合并防抖：只应用最终值，避免重复写 MC。
    static long long seq = 0;
    long long my = ++seq;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (my != seq) return;
        gLastApplied = -2;
        gFailCount = 0;
        Check();
    });
}

__attribute__((constructor)) static void Init(void) {
    @autoreleasepool {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, PrefsChanged,
            CFSTR("com.autolockschedule/prefsChanged"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        dispatch_async(dispatch_get_main_queue(), ^{
            // 5 秒检查一次且不设 tolerance：30 秒+tolerance 5 秒时到点
            // 最迟 35 秒才切换，1 分钟的短时段会被错过（1.0.13 失效反馈）。
            // Check 只读偏好算目标，目标没变时 Apply 直接跳过，开销可忽略。
            NSTimer *t = [NSTimer timerWithTimeInterval:5.0 repeats:YES
                                                  block:^(NSTimer *timer) { Check(); }];
            [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                           dispatch_get_main_queue(), ^{ Check(); });
        });
    }
}
