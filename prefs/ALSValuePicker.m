#import "ALSValuePicker.h"

static ALSValuePicker *gPicker = nil;

@interface ALSValuePicker () <UIPickerViewDataSource, UIPickerViewDelegate>
@property (nonatomic, copy) NSString *headerTitle;
@property (nonatomic, copy) NSArray<NSArray<NSString *> *> *components;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *currentRows;
@property (nonatomic, copy) void (^onPick)(NSInteger component, NSInteger row);
@property (nonatomic, assign) CGFloat cardWidth;
@property (nonatomic, strong) UIView *host;
@property (nonatomic, strong) UIView *dim;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIPickerView *picker;
@end

@implementation ALSValuePicker

+ (BOOL)isPresenting {
    return gPicker != nil;
}

+ (void)presentWithTitle:(NSString *)title
                  titles:(NSArray<NSString *> *)titles
              currentRow:(NSInteger)currentRow
                  onPick:(void (^)(NSInteger))onPick {
    [self presentWithTitle:title
                components:@[titles ?: @[]]
               currentRows:@[@(currentRow)]
                    onPick:^(NSInteger component, NSInteger row) {
        if (onPick) {
            onPick(row);
        }
    }];
}

+ (void)presentWithTitle:(NSString *)title
              components:(NSArray<NSArray<NSString *> *> *)components
             currentRows:(NSArray<NSNumber *> *)currentRows
                  onPick:(void (^)(NSInteger, NSInteger))onPick {
    if (!components.count) {
        return;
    }
    for (NSArray<NSString *> *titles in components) {
        if (!titles.count) {
            return;
        }
    }
    if (gPicker) {
        [gPicker dismissSelf];
    }

    UIWindow *win = nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) {
            win = w;
            break;
        }
    }
    if (!win) {
        win = [UIApplication sharedApplication].keyWindow;
    }
    if (!win) {
        return;
    }

    ALSValuePicker *p = [[ALSValuePicker alloc] init];
    p.headerTitle = title.length ? title : @"选择";
    p.components = components;
    p.onPick = onPick;
    p.currentRows = [NSMutableArray arrayWithCapacity:components.count];
    for (NSUInteger i = 0; i < components.count; i++) {
        NSInteger row = (i < currentRows.count) ? currentRows[i].integerValue : 0;
        if (row < 0 || row >= (NSInteger)components[i].count) {
            row = 0;
        }
        [p.currentRows addObject:@(row)];
    }
    [p showInWindow:win];
    gPicker = p;
}

+ (void)dismiss {
    [gPicker dismissSelf];
}

#pragma mark - 视图

- (void)showInWindow:(UIWindow *)win {
    CGRect bounds = win.bounds;
    // 小弹窗：宽不超过 320、高 264，屏幕正中间居中（不再底部全宽滑出）。
    CGFloat cardWidth = MIN(320.0, bounds.size.width - 48.0);
    CGFloat cardHeight = 264.0;
    self.cardWidth = cardWidth;

    self.host = [[UIView alloc] initWithFrame:bounds];
    self.host.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.host.backgroundColor = [UIColor clearColor];

    self.dim = [[UIView alloc] initWithFrame:bounds];
    self.dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    self.dim.alpha = 0;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissSelf)];
    [self.dim addGestureRecognizer:tap];
    [self.host addSubview:self.dim];

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake((bounds.size.width - cardWidth) / 2.0,
                                                              (bounds.size.height - cardHeight) / 2.0,
                                                              cardWidth, cardHeight)];
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 20;
    card.layer.masksToBounds = YES;
    self.card = card;

    UILabel *header = [[UILabel alloc] initWithFrame:CGRectMake(20, 0, cardWidth - 120, 48)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    header.text = self.headerTitle;
    header.font = [UIFont boldSystemFontOfSize:17];
    header.textColor = [UIColor labelColor];
    [card addSubview:header];

    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    done.frame = CGRectMake(cardWidth - 96, 0, 76, 48);
    done.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [done setTitle:@"完成" forState:UIControlStateNormal];
    done.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    [done addTarget:self action:@selector(dismissSelf) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:done];

    UIView *hairline = [[UIView alloc] initWithFrame:CGRectMake(0, 48, cardWidth, 0.5)];
    hairline.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    hairline.backgroundColor = [UIColor separatorColor];
    [card addSubview:hairline];

    // 滚轮区 216 高：多列并排（如小时 0-23 时 / 分钟 00-59 分 / 自动锁定），
    // 同一菜单里同时滑动调整，均可上下滑到首尾。
    UIPickerView *picker = [[UIPickerView alloc] initWithFrame:CGRectMake(0, 48, cardWidth, 216)];
    picker.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    picker.dataSource = self;
    picker.delegate = self;
    for (NSUInteger i = 0; i < self.components.count; i++) {
        [picker selectRow:self.currentRows[i].integerValue inComponent:(NSInteger)i animated:NO];
    }
    [card addSubview:picker];
    self.picker = picker;

    [self.host addSubview:card];
    // 约束居中：旋转/尺寸变化后仍在正中间。
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:self.host.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.host.centerYAnchor],
        [card.widthAnchor constraintEqualToConstant:cardWidth],
        [card.heightAnchor constraintEqualToConstant:cardHeight],
    ]];
    [win addSubview:self.host];

    card.alpha = 0;
    card.transform = CGAffineTransformMakeScale(0.92, 0.92);
    [UIView animateWithDuration:0.22
                          delay:0
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
                         self.dim.alpha = 1;
                         card.alpha = 1;
                         card.transform = CGAffineTransformIdentity;
                     }
                     completion:nil];
}

- (void)dismissSelf {
    UIView *hostView = self.host;
    UIView *cardView = self.card;
    [UIView animateWithDuration:0.18
                          delay:0
                        options:UIViewAnimationOptionCurveEaseIn
                     animations:^{
                         self.dim.alpha = 0;
                         cardView.alpha = 0;
                         cardView.transform = CGAffineTransformMakeScale(0.94, 0.94);
                     }
                     completion:^(BOOL finished) {
                         [hostView removeFromSuperview];
                     }];
    if (gPicker == self) {
        gPicker = nil;
    }
}

#pragma mark - UIPickerViewDataSource / Delegate

- (NSInteger)numberOfComponentsInPickerView:(UIPickerView *)pickerView {
    return (NSInteger)self.components.count;
}

- (NSInteger)pickerView:(UIPickerView *)pickerView numberOfRowsInComponent:(NSInteger)component {
    if (component < 0 || component >= (NSInteger)self.components.count) {
        return 0;
    }
    return (NSInteger)self.components[component].count;
}

- (CGFloat)pickerView:(UIPickerView *)pickerView widthForComponent:(NSInteger)component {
    CGFloat available = self.cardWidth - 16.0;
    if (self.components.count == 3) {
        // 小时 / 分钟窄些，自动锁定（30秒…永不）宽些。
        CGFloat ratios[3] = {0.28, 0.28, 0.44};
        if (component >= 0 && component < 3) {
            return available * ratios[component];
        }
    }
    return available / MAX(1, (NSInteger)self.components.count);
}

- (CGFloat)pickerView:(UIPickerView *)pickerView rowHeightForComponent:(NSInteger)component {
    return 36;
}

- (NSString *)pickerView:(UIPickerView *)pickerView titleForRow:(NSInteger)row forComponent:(NSInteger)component {
    if (component < 0 || component >= (NSInteger)self.components.count) {
        return @"";
    }
    NSArray<NSString *> *titles = self.components[component];
    if (row < 0 || row >= (NSInteger)titles.count) {
        return @"";
    }
    return titles[row];
}

- (NSAttributedString *)pickerView:(UIPickerView *)pickerView attributedTitleForRow:(NSInteger)row forComponent:(NSInteger)component {
    NSString *text = [self pickerView:pickerView titleForRow:row forComponent:component];
    return [[NSAttributedString alloc] initWithString:text
                                           attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:21],
                                                        NSForegroundColorAttributeName: [UIColor labelColor]}];
}

- (void)pickerView:(UIPickerView *)pickerView didSelectRow:(NSInteger)row inComponent:(NSInteger)component {
    if (component < 0 || component >= (NSInteger)self.components.count) {
        return;
    }
    self.currentRows[component] = @(row);
    if (self.onPick) {
        self.onPick(component, row);
    }
}

@end
