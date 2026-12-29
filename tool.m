#import <Foundation/Foundation.h>
#import <dlfcn.h>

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
        id cur = [conn performSelector:@selector(effectiveValueForSetting:) withObject:setting];
        if (cur && [cur longLongValue] == seconds) return 0;
        SEL sel = @selector(setValue:forSetting:);
        NSMethodSignature *sig = [conn methodSignatureForSelector:sel];
        if (!sig) return 1;
        NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
        inv.target = conn; inv.selector = sel;
        NSNumber *val = @(seconds);
        [inv setArgument:&val atIndex:2];
        [inv setArgument:&setting atIndex:3];
        [inv invoke];
        return 0;
    }
}
