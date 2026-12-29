#import <UIKit/UIKit.h>
#import "ALSValuePicker.h"

@interface PSSpecifier : NSObject
- (id)propertyForKey:(NSString *)key;
- (void)setProperty:(id)value forKey:(NSString *)key;
@end

@interface PSTableCell : UITableViewCell
- (PSSpecifier *)specifier;
@end

@interface PSListController : UIViewController {
    NSArray *_specifiers;
}
- (id)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (id)readPreferenceValue:(PSSpecifier *)specifier;
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier;
- (void)reloadSpecifier:(PSSpecifier *)specifier animated:(BOOL)animated;
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath;
@end

@interface ALSRootListController : PSListController
@end

@implementation ALSRootListController

- (id)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

/// 带 alsPicker 标记的行：点开直接弹滚轮菜单，不跳子页。
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *spec = nil;
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    if ([cell isKindOfClass:[PSTableCell class]]) {
        spec = [(PSTableCell *)cell specifier];
    }
    id kind = [spec propertyForKey:@"alsPicker"];
    if (!spec || ![kind isKindOfClass:[NSString class]]) {
        // 其它行交回父类默认处理；父类未实现该 delegate 时直接忽略，避免 unrecognized selector 崩溃。
        if ([PSListController instancesRespondToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) {
            [super tableView:tableView didSelectRowAtIndexPath:indexPath];
        }
        return;
    }
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self als_presentPickerForSpecifier:spec kind:kind];
}

- (void)als_presentPickerForSpecifier:(PSSpecifier *)spec kind:(NSString *)kind {
    id titlesObj = [spec propertyForKey:@"validTitles"];
    id valuesObj = [spec propertyForKey:@"validValues"];
    if (![titlesObj isKindOfClass:[NSArray class]] || ![titlesObj count]) {
        return;
    }
    NSArray *titles = titlesObj;
    NSArray *values = [valuesObj isKindOfClass:[NSArray class]] ? valuesObj : @[];

    NSInteger row = [self als_rowForSpecifier:spec kind:kind titles:titles values:values];
    NSString *label = [spec propertyForKey:@"label"];

    __weak typeof(self) weakSelf = self;
    [ALSValuePicker presentWithTitle:([label isKindOfClass:[NSString class]] ? label : @"选择")
                              titles:titles
                          currentRow:row
                              onPick:^(NSInteger index) {
        [weakSelf als_applyIndex:index specifier:spec titles:titles values:values];
    }];
}

- (NSInteger)als_rowForSpecifier:(PSSpecifier *)spec
                            kind:(NSString *)kind
                          titles:(NSArray *)titles
                          values:(NSArray *)values {
    id current = [self readPreferenceValue:spec];
    if (!current) {
        current = [spec propertyForKey:@"default"];
    }
    NSInteger row = 0;
    if ([current isKindOfClass:[NSNumber class]] || [current isKindOfClass:[NSString class]]) {
        NSUInteger idx = [values indexOfObject:current];
        if (idx == NSNotFound) {
            idx = [values indexOfObject:@([current integerValue])];
        }
        if (idx == NSNotFound && [kind isEqualToString:@"minute"]) {
            NSInteger v = [current integerValue];
            if (v >= 0 && v < 60 && v < (NSInteger)[titles count]) {
                idx = (NSUInteger)v;
            }
        }
        if (idx != NSNotFound && idx < [titles count]) {
            row = (NSInteger)idx;
        }
    }
    return row;
}

- (void)als_applyIndex:(NSInteger)index
             specifier:(PSSpecifier *)spec
                titles:(NSArray *)titles
                values:(NSArray *)values {
    if (index < 0 || index >= (NSInteger)[titles count]) {
        return;
    }
    id value = (index < (NSInteger)[values count]) ? values[index] : @(index);
    [self setPreferenceValue:value specifier:spec];
    [spec setProperty:titles[index] forKey:@"value"];
    [self reloadSpecifier:spec animated:YES];
}

@end
