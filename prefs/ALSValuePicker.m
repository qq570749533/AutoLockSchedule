#import "ALSValuePicker.h"

static ALSValuePicker *gPicker = nil;

// 自绘滚轮，不用 UIPickerView：用户的设置页背景主题会给 UIPickerView
// 内部列视图染上壁纸并盖住文字（1.0.15 白底挡字、1.0.16 壁纸盖字）。
// 这里每列是普通 UIScrollView + UILabel，背景固定纯白、文字固定黑色
// 且在最上层，主题无从下手。卡片同样纯白、锁定浅色外观。

static const CGFloat kALSRowHeight = 36.0;
static const CGFloat kALSWheelHeight = 216.0;
// 循环列把标题重复这么多轮，初始停在正中间一轮，滑到接近两端时
// 无动画跳回中间轮等价行，首尾相接一直滑。回调行号取余为真实下标。
static const NSInteger kALSLoopRepeat = 20;

@interface ALSValuePicker () <UIScrollViewDelegate>
@property (nonatomic, copy) NSString *headerTitle;
@property (nonatomic, copy) NSArray<NSArray<NSString *> *> *components;
@property (nonatomic, strong) NSIndexSet *loopingComponents;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *currentRows;
@property (nonatomic, copy) void (^onPick)(NSInteger component, NSInteger row);
@property (nonatomic, strong) UIView *host;
@property (nonatomic, strong) UIView *dim;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) NSMutableArray<UIScrollView *> *columns;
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

- (BOOL)isLoopingComponent:(NSInteger)component {
    return component >= 0 && [self.loopingComponents containsIndex:(NSUInteger)component];
}

- (NSInteger)displayRowForActualRow:(NSInteger)row inComponent:(NSInteger)component {
    if (![self isLoopingComponent:component]) {
        return row;
    }
    NSInteger count = (NSInteger)self.components[component].count;
    return count * (kALSLoopRepeat / 2) + row;
}

- (NSInteger)actualRowForDisplayRow:(NSInteger)row inComponent:(NSInteger)component {
    NSInteger count = (NSInteger)self.components[component].count;
    if (count <= 0) {
        return 0;
    }
    NSInteger actual = row % count;
    return actual < 0 ? actual + count : actual;
}

- (NSInteger)totalRowsInComponent:(NSInteger)component {
    NSInteger count = (NSInteger)self.components[component].count;
    return [self isLoopingComponent:component] ? count * kALSLoopRepeat : count;
}

- (void)showInWindow:(UIWindow *)win {
    CGRect bounds = win.bounds;
    CGFloat cardWidth = MIN(320.0, bounds.size.width - 48.0);
    CGFloat cardHeight = 48.0 + kALSWheelHeight;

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

    UILabel *header = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, cardWidth, 48)];
    header.text = self.headerTitle;
    header.textAlignment = NSTextAlignmentCenter;
    header.font = [UIFont boldSystemFontOfSize:17];
    header.textColor = [UIColor blackColor];
    header.backgroundColor = [UIColor whiteColor];
    header.opaque = YES;
    [card addSubview:header];

    UIView *hairline = [[UIView alloc] initWithFrame:CGRectMake(0, 48, cardWidth, 0.5)];
    hairline.backgroundColor = [UIColor colorWithWhite:0.85 alpha:1];
    [card addSubview:hairline];

    // 每列一个自绘滚轮：白底、黑字 label 在最上层。
    self.columns = [NSMutableArray array];
    CGFloat ratios3[3] = {0.28, 0.28, 0.44};
    CGFloat x = 8.0;
    CGFloat available = cardWidth - 16.0;
    CGFloat pad = (kALSWheelHeight - kALSRowHeight) / 2.0;
    for (NSUInteger i = 0; i < self.components.count; i++) {
        CGFloat w = (self.components.count == 3)
            ? available * ratios3[i]
            : available / MAX(1, (NSInteger)self.components.count);
        UIScrollView *col = [[UIScrollView alloc] initWithFrame:CGRectMake(x, 48, w, kALSWheelHeight)];
        col.backgroundColor = [UIColor whiteColor];
        col.opaque = YES;
        col.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        col.showsVerticalScrollIndicator = NO;
        col.showsHorizontalScrollIndicator = NO;
        col.decelerationRate = UIScrollViewDecelerationRateFast;
        col.delegate = self;
        col.tag = (NSInteger)i;
        NSInteger total = [self totalRowsInComponent:(NSInteger)i];
        col.contentSize = CGSizeMake(w, total * kALSRowHeight + pad * 2);
        for (NSInteger r = 0; r < total; r++) {
            UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, pad + r * kALSRowHeight, w, kALSRowHeight)];
            label.text = self.components[i][[self actualRowForDisplayRow:r inComponent:(NSInteger)i]];
            label.font = [UIFont systemFontOfSize:21];
            label.textAlignment = NSTextAlignmentCenter;
            label.textColor = [UIColor blackColor];
            label.backgroundColor = [UIColor whiteColor];
            label.opaque = YES;
            label.layer.contents = nil;
            label.layer.zPosition = 10;
            label.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
            label.adjustsFontSizeToFitWidth = YES;
            label.minimumScaleFactor = 0.7;
            [col addSubview:label];
        }
        NSInteger display = [self displayRowForActualRow:self.currentRows[i].integerValue
                                             inComponent:(NSInteger)i];
        col.contentOffset = CGPointMake(0, display * kALSRowHeight);
        UITapGestureRecognizer *colTap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                                 action:@selector(columnTapped:)];
        [col addGestureRecognizer:colTap];
        [card addSubview:col];
        [self.columns addObject:col];
        x += w;
    }

    // 中间选中行上下两条浅灰线，压在滚轮背景上、文字之下不遮字。
    CGFloat centerY = 48 + pad;
    for (NSNumber *dy in @[@0, @(kALSRowHeight)]) {
        UIView *line = [[UIView alloc] initWithFrame:CGRectMake(8, centerY + dy.doubleValue, cardWidth - 16, 0.5)];
        line.backgroundColor = [UIColor colorWithWhite:0.8 alpha:1];
        line.userInteractionEnabled = NO;
        [card addSubview:line];
    }

    [self.host addSubview:card];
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

#pragma mark - 滚轮吸附与回调

- (void)columnTapped:(UITapGestureRecognizer *)tap {
    UIScrollView *col = (UIScrollView *)tap.view;
    CGFloat pad = (kALSWheelHeight - kALSRowHeight) / 2.0;
    CGPoint p = [tap locationInView:col];
    NSInteger row = (NSInteger)llround((p.y - pad - kALSRowHeight / 2.0) / kALSRowHeight);
    [self snapColumn:col toDisplayRow:row animated:YES];
}

- (void)snapColumn:(UIScrollView *)col toDisplayRow:(NSInteger)row animated:(BOOL)animated {
    NSInteger component = col.tag;
    NSInteger total = [self totalRowsInComponent:component];
    row = MAX(0, MIN(total - 1, row));
    [col setContentOffset:CGPointMake(0, row * kALSRowHeight) animated:animated];
    if (!animated) {
        [self commitColumn:col displayRow:row];
    }
}

- (void)commitColumn:(UIScrollView *)col displayRow:(NSInteger)row {
    NSInteger component = col.tag;
    if (component < 0 || component >= (NSInteger)self.components.count) {
        return;
    }
    NSInteger actual = [self actualRowForDisplayRow:row inComponent:component];
    if ([self isLoopingComponent:component]) {
        NSInteger count = (NSInteger)self.components[component].count;
        if (row < count * 2 || row >= count * (kALSLoopRepeat - 2)) {
            NSInteger mid = [self displayRowForActualRow:actual inComponent:component];
            col.contentOffset = CGPointMake(0, mid * kALSRowHeight);
        }
    }
    if (self.currentRows[component].integerValue != actual) {
        self.currentRows[component] = @(actual);
        if (self.onPick) {
            self.onPick(component, actual);
        }
    }
}

- (void)settleColumn:(UIScrollView *)col {
    NSInteger row = (NSInteger)llround(col.contentOffset.y / kALSRowHeight);
    [self snapColumn:col toDisplayRow:row animated:YES];
    // 吸附动画约 0.25s 后提交；若期间又滑动，commit 以最新位置为准。
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || col.isDragging || col.isDecelerating) {
            return;
        }
        NSInteger settled = (NSInteger)llround(col.contentOffset.y / kALSRowHeight);
        NSInteger total = [strongSelf totalRowsInComponent:col.tag];
        settled = MAX(0, MIN(total - 1, settled));
        if (fabs(col.contentOffset.y - settled * kALSRowHeight) > 0.5) {
            col.contentOffset = CGPointMake(0, settled * kALSRowHeight);
        }
        [strongSelf commitColumn:col displayRow:settled];
    });
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (!decelerate) {
        [self settleColumn:scrollView];
    }
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    [self settleColumn:scrollView];
}

@end
