#import "ALSValuePicker.h"

static ALSValuePicker *gPicker = nil;

// 弹窗背景固定纯白，不用原生动态色：用户的设置页背景主题会给原生
// 背景/UIPickerView 内部视图染色（滚轮区出现设置页壁纸），所以卡片、
// 滚轮及其内部子视图全部强制白底、清掉 layer.contents 图片，并锁定
// 浅色外观，文字固定黑色，不跟随系统/主题。
@interface ALSWhitePickerView : UIPickerView
@end

@implementation ALSWhitePickerView

// 只强制文字黑色，不再把所有内部子视图刷成不透明白底：
// UIPickerView 内部有盖在文字上层的渐隐/遮罩视图，刷白会把
// 滚轮文字整片盖住（1.0.15 白底白字看不见）。背景图片由
// viewForRow 的自带白底黑字 label 盖住即可。
- (void)als_forceBlackText:(UIView *)view {
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *label = (UILabel *)view;
        label.textColor = [UIColor blackColor];
        label.backgroundColor = [UIColor whiteColor];
        label.opaque = YES;
        label.layer.contents = nil;
    }
    for (UIView *sub in view.subviews) {
        [self als_forceBlackText:sub];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.backgroundColor = [UIColor whiteColor];
    self.opaque = YES;
    self.layer.contents = nil;
    for (UIView *sub in self.subviews) {
        [self als_forceBlackText:sub];
    }
}

@end

// 循环列把标题重复这么多轮，初始停在正中间一轮，上下都能一直滑、
// 首尾相接（如 0点 上滑到 23点、59分 下滑到 0分）；滑到接近两端时
// 无动画跳回中间轮的等价行，用户无感知。回调行号始终取余为真实下标。
static const NSInteger kALSLoopRepeat = 200;

@interface ALSValuePicker () <UIPickerViewDataSource, UIPickerViewDelegate>
@property (nonatomic, copy) NSString *headerTitle;
@property (nonatomic, copy) NSArray<NSArray<NSString *> *> *components;
@property (nonatomic, strong) NSIndexSet *loopingComponents;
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
    [self presentWithTitle:title
                components:components
               currentRows:currentRows
         loopingComponents:[NSIndexSet indexSet]
                    onPick:onPick];
}

+ (void)presentWithTitle:(NSString *)title
              components:(NSArray<NSArray<NSString *> *> *)components
             currentRows:(NSArray<NSNumber *> *)currentRows
       loopingComponents:(NSIndexSet *)loopingComponents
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
    p.loopingComponents = loopingComponents ?: [NSIndexSet indexSet];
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
    card.backgroundColor = [UIColor whiteColor];
    card.opaque = YES;
    card.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    card.layer.cornerRadius = 20;
    card.layer.masksToBounds = YES;
    self.card = card;

    // 无「完成」按钮：滑动即生效，点弹窗外空白处关闭；标题居中。
    UILabel *header = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, cardWidth, 48)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    header.text = self.headerTitle;
    header.textAlignment = NSTextAlignmentCenter;
    header.font = [UIFont boldSystemFontOfSize:17];
    header.textColor = [UIColor blackColor];
    [card addSubview:header];

    UIView *hairline = [[UIView alloc] initWithFrame:CGRectMake(0, 48, cardWidth, 0.5)];
    hairline.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    hairline.backgroundColor = [UIColor colorWithWhite:0.85 alpha:1];
    [card addSubview:hairline];

    // 滚轮区 216 高：多列并排（如小时 0-23 点 / 分钟 00-59 分 / 自动锁定），
    // 同一菜单里同时滑动调整；循环列首尾相接，一直上下滑。
    ALSWhitePickerView *picker = [[ALSWhitePickerView alloc] initWithFrame:CGRectMake(0, 48, cardWidth, 216)];
    picker.backgroundColor = [UIColor whiteColor];
    picker.opaque = YES;
    picker.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    picker.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    picker.dataSource = self;
    picker.delegate = self;
    for (NSUInteger i = 0; i < self.components.count; i++) {
        [picker selectRow:[self displayRowForActualRow:self.currentRows[i].integerValue
                                           inComponent:(NSInteger)i]
              inComponent:(NSInteger)i animated:NO];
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

#pragma mark - 循环列换算

- (BOOL)isLoopingComponent:(NSInteger)component {
    return component >= 0 && [self.loopingComponents containsIndex:(NSUInteger)component];
}

/// 真实下标 -> 滚轮显示行（循环列停在正中间一轮）。
- (NSInteger)displayRowForActualRow:(NSInteger)row inComponent:(NSInteger)component {
    if (![self isLoopingComponent:component]) {
        return row;
    }
    NSInteger count = (NSInteger)self.components[component].count;
    return count * (kALSLoopRepeat / 2) + row;
}

/// 滚轮显示行 -> 真实下标。
- (NSInteger)actualRowForDisplayRow:(NSInteger)row inComponent:(NSInteger)component {
    NSInteger count = (NSInteger)self.components[component].count;
    if (count <= 0) {
        return 0;
    }
    NSInteger actual = row % count;
    return actual < 0 ? actual + count : actual;
}

#pragma mark - UIPickerViewDataSource / Delegate

- (NSInteger)numberOfComponentsInPickerView:(UIPickerView *)pickerView {
    return (NSInteger)self.components.count;
}

- (NSInteger)pickerView:(UIPickerView *)pickerView numberOfRowsInComponent:(NSInteger)component {
    if (component < 0 || component >= (NSInteger)self.components.count) {
        return 0;
    }
    NSInteger count = (NSInteger)self.components[component].count;
    return [self isLoopingComponent:component] ? count * kALSLoopRepeat : count;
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
    if (!titles.count) {
        return @"";
    }
    return titles[[self actualRowForDisplayRow:row inComponent:component]];
}

- (NSAttributedString *)pickerView:(UIPickerView *)pickerView attributedTitleForRow:(NSInteger)row forComponent:(NSInteger)component {
    NSString *text = [self pickerView:pickerView titleForRow:row forComponent:component];
    return [[NSAttributedString alloc] initWithString:text
                                           attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:21],
                                                        NSForegroundColorAttributeName: [UIColor blackColor]}];
}

// 自带白底黑字 label：盖住设置页背景主题给滚轮行染的壁纸，
// 文字颜色也不被主题改成白色。
- (UIView *)pickerView:(UIPickerView *)pickerView viewForRow:(NSInteger)row forComponent:(NSInteger)component reusingView:(UIView *)view {
    UILabel *label = [view isKindOfClass:[UILabel class]] ? (UILabel *)view : [[UILabel alloc] init];
    label.text = [self pickerView:pickerView titleForRow:row forComponent:component];
    label.font = [UIFont systemFontOfSize:21];
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = [UIColor blackColor];
    label.backgroundColor = [UIColor whiteColor];
    label.opaque = YES;
    label.layer.contents = nil;
    label.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.7;
    return label;
}

- (void)pickerView:(UIPickerView *)pickerView didSelectRow:(NSInteger)row inComponent:(NSInteger)component {
    if (component < 0 || component >= (NSInteger)self.components.count) {
        return;
    }
    NSInteger actual = [self actualRowForDisplayRow:row inComponent:component];
    self.currentRows[component] = @(actual);
    if ([self isLoopingComponent:component]) {
        // 滑到接近重复区两端时，无动画跳回中间轮的等价行（标题与邻行
        // 完全相同，用户无感知），保证能一直循环滑下去。
        NSInteger count = (NSInteger)self.components[component].count;
        if (row < count * 2 || row >= count * (kALSLoopRepeat - 2)) {
            [pickerView selectRow:[self displayRowForActualRow:actual inComponent:component]
                      inComponent:component animated:NO];
        }
    }
    if (self.onPick) {
        self.onPick(component, actual);
    }
}

@end
