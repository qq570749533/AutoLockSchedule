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

/// 合并行 cell：左侧标签，右侧灰字「14:03 · 永不」+ 箭头。
/// 右侧拆成时间 / 圆点 / 自动锁定三段固定列宽（不再整串右对齐），
/// 否则「永不」比「5分钟」窄，会把圆点和时间顶偏、两行对不齐。
@interface ALSTimeCell : PSTableCell {
    UILabel *_alsTimeLabel;
    UILabel *_alsDotLabel;
    UILabel *_alsTimeoutLabel;
}
@end

@implementation ALSTimeCell

- (UILabel *)als_makeDetailLabel {
    UILabel *label = [[UILabel alloc] init];
    label.backgroundColor = [UIColor clearColor];
    label.opaque = NO;
    label.textColor = self.detailTextLabel.textColor ?: [UIColor secondaryLabelColor];
    [self.contentView addSubview:label];
    return label;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style
              reuseIdentifier:(NSString *)reuseIdentifier
                    specifier:(PSSpecifier *)specifier {
    self = [super initWithStyle:UITableViewCellStyleValue1
                reuseIdentifier:reuseIdentifier
                      specifier:specifier];
    if (self) {
        CGFloat size = self.detailTextLabel.font.pointSize ?: 17.0;
        _alsTimeLabel = [self als_makeDetailLabel];
        _alsTimeLabel.font = [UIFont monospacedDigitSystemFontOfSize:size
                                                              weight:UIFontWeightRegular];
        _alsTimeLabel.textAlignment = NSTextAlignmentRight;
        _alsDotLabel = [self als_makeDetailLabel];
        _alsDotLabel.font = [UIFont systemFontOfSize:size];
        _alsDotLabel.textAlignment = NSTextAlignmentCenter;
        _alsDotLabel.text = @"·";
        _alsTimeoutLabel = [self als_makeDetailLabel];
        _alsTimeoutLabel.font = [UIFont systemFontOfSize:size];
        _alsTimeoutLabel.textAlignment = NSTextAlignmentRight;
        self.detailTextLabel.hidden = YES;
    }
    return self;
}

- (void)refreshCellContentsWithSpecifier:(PSSpecifier *)specifier {
    [super refreshCellContentsWithSpecifier:specifier];
    id label = [specifier propertyForKey:@"label"];
    if ([label isKindOfClass:[NSString class]]) {
        self.textLabel.text = label;
    }
    id time = [specifier propertyForKey:@"alsTime"];
    id timeout = [specifier propertyForKey:@"alsTimeout"];
    if (![time isKindOfClass:[NSString class]] || ![timeout isKindOfClass:[NSString class]]) {
        // 兜底：从整串 value 按「 · 」拆开。
        id value = [specifier propertyForKey:@"value"];
        NSArray *parts = [value isKindOfClass:[NSString class]]
            ? [value componentsSeparatedByString:@" · "] : @[];
        time = parts.count > 0 ? parts[0] : @"";
        timeout = parts.count > 1 ? parts[1] : @"";
    }
    _alsTimeLabel.text = time;
    _alsTimeoutLabel.text = timeout;
    self.detailTextLabel.text = @"";
    self.detailTextLabel.hidden = YES;
    self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    [self setNeedsLayout];
}

- (CGFloat)als_widthForText:(NSString *)text font:(UIFont *)font {
    return ceil([text sizeWithAttributes:@{NSFontAttributeName: font}].width);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.detailTextLabel.hidden = YES;
    CGRect bounds = self.contentView.bounds;
    // 三段列宽固定：时间按「23:59」、自动锁定按最宽的「5分钟」预留，
    // 两行的时间、圆点、自动锁定右边缘因此严格对齐。
    // 列宽只与字号有关，缓存测量结果，layout 不再反复量字符串。
    static CGFloat cachedSize = 0, cachedTimeoutWidth = 0, cachedTimeWidth = 0;
    CGFloat fontSize = _alsTimeoutLabel.font.pointSize;
    if (fontSize != cachedSize) {
        cachedSize = fontSize;
        cachedTimeoutWidth = [self als_widthForText:@"5分钟" font:_alsTimeoutLabel.font];
        cachedTimeWidth = [self als_widthForText:@"23:59" font:_alsTimeLabel.font];
    }
    CGFloat timeoutWidth = cachedTimeoutWidth;
    CGFloat dotWidth = 20.0;
    CGFloat timeWidth = cachedTimeWidth;
    CGFloat x = CGRectGetMaxX(bounds);
    CGRect timeoutFrame = CGRectMake(x - timeoutWidth, 0, timeoutWidth, bounds.size.height);
    if (!CGRectEqualToRect(_alsTimeoutLabel.frame, timeoutFrame)) {
        _alsTimeoutLabel.frame = timeoutFrame;
    }
    x -= timeoutWidth;
    CGRect dotFrame = CGRectMake(x - dotWidth, 0, dotWidth, bounds.size.height);
    if (!CGRectEqualToRect(_alsDotLabel.frame, dotFrame)) {
        _alsDotLabel.frame = dotFrame;
    }
    x -= dotWidth;
    CGRect timeFrame = CGRectMake(x - timeWidth, 0, timeWidth, bounds.size.height);
    if (!CGRectEqualToRect(_alsTimeLabel.frame, timeFrame)) {
        _alsTimeLabel.frame = timeFrame;
    }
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

// 超时值到滚轮行号：switch 代替 indexOfObject:@(timeout) 的 NSNumber 分配与线性查找；
// 无效值落到最后一行「永不」，与原 indexOfObject 未命中时的兜底一致。
- (NSUInteger)als_timeoutRowForValue:(long long)timeout {
    switch (timeout) {
        case 30: return 0;
        case 60: return 1;
        case 120: return 2;
        case 180: return 3;
        case 240: return 4;
        case 300: return 5;
        default: return 6;
    }
}

- (BOOL)als_isNightPrefix:(NSString *)prefix {
    return [prefix isEqualToString:@"night"];
}

- (NSString *)als_timeForPrefix:(NSString *)prefix {
    BOOL night = [self als_isNightPrefix:prefix];
    long long hour = [self als_intForKey:[prefix stringByAppendingString:@"Hour"]
                                 default:(night ? 23 : 7)];
    long long minute = [self als_intForKey:[prefix stringByAppendingString:@"Minute"] default:0];
    // 小时补零（07:00 与 23:00 冒号对齐），配合等宽数字两行时间严格对齐。
    return [NSString stringWithFormat:@"%02lld:%02lld", hour, minute];
}

- (NSString *)als_timeoutTitleForPrefix:(NSString *)prefix {
    BOOL night = [self als_isNightPrefix:prefix];
    long long timeout = [self als_intForKey:[prefix stringByAppendingString:@"Timeout"]
                                    default:(night ? 300 : 2147483647)];
    return [self als_timeoutTitles][[self als_timeoutRowForValue:timeout]];
}

/// 把一行的整串值与分段值（时间 / 自动锁定）一起写入 specifier，供 cell 固定列宽排版。
- (void)als_updateSpecifier:(PSSpecifier *)spec prefix:(NSString *)prefix {
    // 时间/自动锁定只算一次（原先整串与分段各读一遍偏好，共 6 次）。
    NSString *time = [self als_timeForPrefix:prefix];
    NSString *timeout = [self als_timeoutTitleForPrefix:prefix];
    [spec setProperty:[NSString stringWithFormat:@"%@ · %@", time, timeout] forKey:@"value"];
    [spec setProperty:time forKey:@"alsTime"];
    [spec setProperty:timeout forKey:@"alsTimeout"];
}

/// 把两个合并行的右侧显示刷新为当前偏好值。
- (void)als_refreshTimeValues {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kALSDomain);
    for (PSSpecifier *spec in _specifiers) {
        if ([[spec propertyForKey:@"alsPicker"] isEqualToString:@"timeTimeout"]) {
            NSString *prefix = [spec propertyForKey:@"alsPrefix"];
            if ([prefix isKindOfClass:[NSString class]]) {
                [self als_updateSpecifier:spec prefix:prefix];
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
    NSUInteger timeoutRow = [self als_timeoutRowForValue:timeout];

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
        [strongSelf als_updateSpecifier:spec prefix:prefix];
        [strongSelf reloadSpecifier:spec animated:YES];
    }];
}

@end
