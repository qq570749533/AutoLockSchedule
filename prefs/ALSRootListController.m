#import <UIKit/UIKit.h>
#import "ALSValuePicker.h"

// 每时段只占一行：开始时间（小时+分钟）与自动锁定合并在同一行、同一菜单里调整。
// 底层偏好键不变（dayHour/dayMinute/dayTimeout、nightHour/nightMinute/nightTimeout），
// Tweak.m 无需改动，默认值也不变。

static NSString *const kALSDomain = @"com.autolockschedule";

@interface PSSpecifier : NSObject
- (id)propertyForKey:(NSString *)key;
- (void)setProperty:(id)value forKey:(NSString *)key;
@end

@interface PSTableCell : UITableViewCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier;
- (PSSpecifier *)specifier;
- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier;
@end

@interface PSListController : UIViewController {
    NSArray *_specifiers;
}
- (id)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)reloadSpecifier:(PSSpecifier *)specifier animated:(BOOL)animated;
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath;
@end

/// 合并行 cell：左侧标签，右侧灰字显示「9:01 · 5分钟」+ 箭头。
@interface ALSTimeCell : PSTableCell
@end

@implementation ALSTimeCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    // 强制 Value1 样式，保证右侧有 detailTextLabel 显示合并值。
    return [super initWithStyle:UITableViewCellStyleValue1
                reuseIdentifier:reuseIdentifier
                      specifier:specifier];
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    id label = [specifier propertyForKey:@"label"];
    if ([label isKindOfClass:[NSString class]]) {
        self.textLabel.text = label;
    }
    id value = [specifier propertyForKey:@"value"];
    self.detailTextLabel.text = [value isKindOfClass:[NSString class]] ? value : @"";
    self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
}

@end

@interface ALSRootListController : PSListController
@end

@implementation ALSRootListController

- (id)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
        [self als_refreshTimeValues];
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.title = @"定时自动锁定"; // 顶部中间标题
    [self als_refreshTimeValues];
    // PSListController 没有 tableView 方法（1.0.9 直接调用进设置即闪退，
    // unrecognized selector）。按 tableView -> table -> _table 顺序安全取表，
    // 都没有就跳过刷新，绝不抛异常。
    UITableView *table = nil;
    if ([self respondsToSelector:@selector(tableView)]) {
        id v = [self performSelector:@selector(tableView)];
        if ([v isKindOfClass:[UITableView class]]) table = v;
    }
    if (!table && [self respondsToSelector:@selector(table)]) {
        id v = [self performSelector:@selector(table)];
        if ([v isKindOfClass:[UITableView class]]) table = v;
    }
    if (!table) {
        @try {
            id v = [self valueForKey:@"_table"];
            if ([v isKindOfClass:[UITableView class]]) table = v;
        } @catch (__unused NSException *e) {}
    }
    [table reloadData];
}

#pragma mark - 偏好读写（键与 Tweak.m 一致）

- (long long)als_intForKey:(NSString *)key default:(long long)def {
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key,
                                                     (__bridge CFStringRef)kALSDomain);
    id value = CFBridgingRelease(v);
    return value ? [value longLongValue] : def;
}

- (void)als_setInt:(long long)value forKey:(NSString *)key {
    CFPreferencesSetAppValue((__bridge CFStringRef)key,
                             (__bridge CFPropertyListRef)@(value),
                             (__bridge CFStringRef)kALSDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kALSDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.autolockschedule/prefsChanged"),
                                         NULL, NULL, YES);
}

- (NSArray<NSString *> *)als_timeoutTitles {
    static NSArray *titles = nil;
    if (!titles) titles = @[@"30秒", @"1分钟", @"2分钟", @"3分钟", @"4分钟", @"5分钟", @"永不"];
    return titles;
}

- (NSArray<NSNumber *> *)als_timeoutValues {
    static NSArray *values = nil;
    if (!values) values = @[@30, @60, @120, @180, @240, @300, @2147483647];
    return values;
}

- (BOOL)als_isNightPrefix:(NSString *)prefix {
    return [prefix isEqualToString:@"night"];
}

- (NSString *)als_displayForPrefix:(NSString *)prefix {
    BOOL night = [self als_isNightPrefix:prefix];
    long long hour = [self als_intForKey:[prefix stringByAppendingString:@"Hour"]
                                 default:(night ? 23 : 7)];
    long long minute = [self als_intForKey:[prefix stringByAppendingString:@"Minute"] default:0];
    long long timeout = [self als_intForKey:[prefix stringByAppendingString:@"Timeout"]
                                    default:(night ? 300 : 2147483647)];
    NSUInteger idx = [[self als_timeoutValues] indexOfObject:@(timeout)];
    NSString *timeoutTitle = (idx != NSNotFound) ? [self als_timeoutTitles][idx] : @"永不";
    return [NSString stringWithFormat:@"%lld:%02lld · %@", hour, minute, timeoutTitle];
}

/// 把两个合并行的右侧显示刷新为当前偏好值。
- (void)als_refreshTimeValues {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kALSDomain);
    for (PSSpecifier *spec in _specifiers) {
        if ([[spec propertyForKey:@"alsPicker"] isEqualToString:@"timeTimeout"]) {
            NSString *prefix = [spec propertyForKey:@"alsPrefix"];
            if ([prefix isKindOfClass:[NSString class]]) {
                [spec setProperty:[self als_displayForPrefix:prefix] forKey:@"value"];
            }
        }
    }
}

#pragma mark - 点开合并菜单

/// 带 alsPicker 标记的行：点开直接弹滚轮菜单，不跳子页。
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *spec = nil;
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    if ([cell isKindOfClass:[PSTableCell class]]) {
        spec = [(PSTableCell *)cell specifier];
    }
    id kind = [spec propertyForKey:@"alsPicker"];
    if (!spec || ![kind isEqualToString:@"timeTimeout"]) {
        // 其它行交回父类默认处理；父类未实现该 delegate 时直接忽略，避免 unrecognized selector 崩溃。
        if ([PSListController instancesRespondToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) {
            [super tableView:tableView didSelectRowAtIndexPath:indexPath];
        }
        return;
    }
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self als_presentTimePickerForSpecifier:spec];
}

/// 同一菜单三列滚轮：小时（0点–23点，循环滚动）/ 分钟（00分–59分）/ 自动锁定，可同时调整，滑动即生效。
- (void)als_presentTimePickerForSpecifier:(PSSpecifier *)spec {
    NSString *prefix = [spec propertyForKey:@"alsPrefix"];
    if (![prefix isKindOfClass:[NSString class]]) {
        return;
    }
    BOOL night = [self als_isNightPrefix:prefix];

    static NSArray<NSString *> *hourTitles = nil;
    static NSArray<NSString *> *minuteTitles = nil;
    if (!hourTitles) {
        NSMutableArray *h = [NSMutableArray arrayWithCapacity:24];
        for (NSInteger i = 0; i < 24; i++) [h addObject:[NSString stringWithFormat:@"%ld点", (long)i]];
        hourTitles = [h copy];
        NSMutableArray *m = [NSMutableArray arrayWithCapacity:60];
        for (NSInteger i = 0; i < 60; i++) [m addObject:[NSString stringWithFormat:@"%02ld分", (long)i]];
        minuteTitles = [m copy];
    }
    NSArray<NSString *> *timeoutTitles = [self als_timeoutTitles];
    NSArray<NSNumber *> *timeoutValues = [self als_timeoutValues];

    long long hour = [self als_intForKey:[prefix stringByAppendingString:@"Hour"]
                                 default:(night ? 23 : 7)];
    long long minute = [self als_intForKey:[prefix stringByAppendingString:@"Minute"] default:0];
    long long timeout = [self als_intForKey:[prefix stringByAppendingString:@"Timeout"]
                                    default:(night ? 300 : 2147483647)];
    NSUInteger timeoutRow = [timeoutValues indexOfObject:@(timeout)];
    if (timeoutRow == NSNotFound) {
        timeoutRow = timeoutTitles.count - 1;
    }

    __weak typeof(self) weakSelf = self;
    [ALSValuePicker presentWithTitle:@"开始时间 / 自动锁定"
                          components:@[hourTitles, minuteTitles, timeoutTitles]
                         currentRows:@[@(hour), @(minute), @(timeoutRow)]
                   loopingComponents:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)]
                              onPick:^(NSInteger component, NSInteger row) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        if (component == 0) {
            [strongSelf als_setInt:row forKey:[prefix stringByAppendingString:@"Hour"]];
        } else if (component == 1) {
            [strongSelf als_setInt:row forKey:[prefix stringByAppendingString:@"Minute"]];
        } else if (component == 2 && row >= 0 && row < (NSInteger)timeoutValues.count) {
            [strongSelf als_setInt:timeoutValues[row].longLongValue
                            forKey:[prefix stringByAppendingString:@"Timeout"]];
        } else {
            return;
        }
        [spec setProperty:[strongSelf als_displayForPrefix:prefix] forKey:@"value"];
        [strongSelf reloadSpecifier:spec animated:YES];
    }];
}

@end
