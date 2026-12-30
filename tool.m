#import <Foundation/Foundation.h>
#import <dlfcn.h>

// 1.0.5 本地版修复同步：四参接口 + 清除 SBDontLockEver 残留 + 回读校验
static void setDontLockEver(BOOL on) {
    CFPreferencesSetAppValue(CFSTR("SBDontLockEver"),
        on ? kCFBooleanTrue : NULL, CFSTR("com.apple.springboard"));
    CFPreferencesAppSynchronize(CFSTR("com.apple.springboard"));
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) return 2;
        long long seconds = atoll(argv[1]);
        void *h = dlopen("/System/Library/PrivateFrameworks/ManagedConfiguration.framework/ManagedConfiguration", RTLD_NOW);
        if (!h) { fprintf(stderr, "dlopen failed\n"); return 1; }
        Class cls = NSClassFromString(@"MCProfileConnection");
        if (!cls) return 1;
        id conn = [cls performSelector:@selector(sharedConnection)];
        NSString *setting = @"maxInactivity";
        NSString * __unsafe_unretained *sym = (NSString * __unsafe_unretained *)dlsym(h, "MCFeatureAutoLockTime");
        if (sym && *sym) setting = *sym;

        // 有限时长前先清「永不」残留，否则盖住有限时长（到点仍显示永不的主因）
        if (seconds > 0) setDontLockEver(NO);

        SEL sel = NSSelectorFromString(@"setValue:forSetting:passcode:completion:");
        if (![conn respondsToSelector:sel]) {
            if (seconds <= 0) setDontLockEver(YES);
            return 1;
        }
        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        void (^completion)(void) = ^{ dispatch_semaphore_signal(sem); };
        NSNumber *val = @(seconds);
        NSMethodSignature *sig = [conn methodSignatureForSelector:sel];
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
        inv.target = conn; inv.selector = sel;
        [inv setArgument:&val atIndex:2];
        [inv setArgument:&setting atIndex:3];
        id passcode = nil;
        [inv setArgument:&passcode atIndex:4];
        [inv setArgument:&completion atIndex:5];
        [inv retainArguments];
        [inv invoke];
        long timedOut = dispatch_semaphore_wait(sem,
            dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));

        id cur = [conn performSelector:@selector(effectiveValueForSetting:) withObject:setting];
        BOOL ok = cur && [cur longLongValue] == seconds;
        if (!ok && seconds <= 0) { setDontLockEver(YES); ok = YES; }
        if (timedOut && !ok) return 1;
        return ok ? 0 : 1;
    }
}
