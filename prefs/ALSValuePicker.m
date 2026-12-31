#import "ALSValuePicker.h"
#import <AudioToolbox/AudioToolbox.h>

static ALSValuePicker *gPicker = nil;

// 自绘滚轮，不用 UIPickerView：用户的设置页背景主题会给 UIPickerView
// 内部列视图染上壁纸并盖住文字（1.0.15 白底挡字、1.0.16 壁纸盖字）。
// 这里每列是普通 UIScrollView + UILabel，背景固定纯白、文字固定黑色
// 且在最上层，主题无从下手。卡片同样纯白、锁定浅色外观。

static const CGFloat kALSRowHeight = 36.0;
static const CGFloat kALSWheelHeight = 216.0;
// 循环列把标题重复这么多轮，初始停在正中间一轮，滑到接近两端时
// 无动画跳回中间轮等价行，首尾相接一直滑。回调行号取余为真实下标。
// 8 轮足够首尾循环（初始停正中间轮，接近两端自动跳回），
// 原 20 轮要建 1688 个 label，点开弹窗明显慢一拍。
static const NSInteger kALSLoopRepeat = 8;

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
@property (nonatomic, strong) NSMutableArray<NSArray<UILabel *> *> *columnLabels;
// 滑动热路径每帧读写中心行，用 C 数组避免 NSNumber 分配/拆箱。
@property (nonatomic, assign) NSInteger *lastStyledCenters;
@property (nonatomic, assign) NSInteger *lastTickRows;
@property (nonatomic, strong) UISelectionFeedbackGenerator *feedback;
@property (nonatomic, assign) BOOL tickArmed;
@property (nonatomic, assign) BOOL tickSuppressed;
- (void)als_refreshAllStyles;
- (void)als_updateStylesForColumn:(UIScrollView *)col;
- (void)als_updateStylesForColumn:(UIScrollView *)col forceRedraw:(BOOL)forceRedraw;
@end

@implementation ALSValuePicker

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

    // 选中行整行浅灰圆角底（图二样式），压在卡片白底上、滚轮文字之下。
    CGFloat pad0 = (kALSWheelHeight - kALSRowHeight) / 2.0;
    UIView *selectionPill = [[UIView alloc] initWithFrame:CGRectMake(8, 48 + pad0 - 2,
                                                                       cardWidth - 16, kALSRowHeight + 4)];
    selectionPill.backgroundColor = [UIColor colorWithWhite:0.93 alpha:1];
    selectionPill.layer.cornerRadius = 10;
    selectionPill.layer.masksToBounds = YES;
    selectionPill.userInteractionEnabled = NO;
    [card addSubview:selectionPill];

    // 每列一个自绘滚轮：列与 label 透明，底色只来自卡片纯白 + 选中行浅灰，
    // 文字在最上层。选中行黑粗，非选中浅灰半透明、越远越淡并纵向压扁渐隐。
    self.columns = [NSMutableArray array];
    self.columnLabels = [NSMutableArray array];
    self.lastStyledCenters = calloc(self.components.count, sizeof(NSInteger));
    self.lastTickRows = calloc(self.components.count, sizeof(NSInteger));
    for (NSUInteger i = 0; i < self.components.count; i++) {
        self.lastStyledCenters[i] = NSIntegerMin / 2;
        self.lastTickRows[i] = NSIntegerMin / 2;
    }
    CGFloat ratios3[3] = {0.28, 0.28, 0.44};
    CGFloat x = 8.0;
    CGFloat available = cardWidth - 16.0;
    CGFloat pad = (kALSWheelHeight - kALSRowHeight) / 2.0;
    for (NSUInteger i = 0; i < self.components.count; i++) {
        CGFloat w = (self.components.count == 3)
            ? available * ratios3[i]
            : available / MAX(1, (NSInteger)self.components.count);
        UIScrollView *col = [[UIScrollView alloc] initWithFrame:CGRectMake(x, 48, w, kALSWheelHeight)];
        col.backgroundColor = [UIColor clearColor];
        col.opaque = NO;
        col.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        col.showsVerticalScrollIndicator = NO;
        col.showsHorizontalScrollIndicator = NO;
        col.decelerationRate = UIScrollViewDecelerationRateFast;
        col.delegate = self;
        col.tag = (NSInteger)i;
        NSInteger total = [self totalRowsInComponent:(NSInteger)i];
        col.contentSize = CGSizeMake(w, total * kALSRowHeight + pad * 2);
        NSMutableArray<UILabel *> *labels = [NSMutableArray arrayWithCapacity:(NSUInteger)total];
        static UIFont *rowFont = nil;
        static UIColor *rowColor = nil;
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            rowFont = [UIFont systemFontOfSize:21];
            rowColor = [UIColor colorWithWhite:0.45 alpha:1];
        });
        NSArray<NSString *> *titles = self.components[i];
        NSInteger titleCount = (NSInteger)titles.count;
        for (NSInteger r = 0; r < total; r++) {
            UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(0, pad + r * kALSRowHeight, w, kALSRowHeight)];
            label.text = titles[r % titleCount];
            label.font = rowFont;
            label.textAlignment = NSTextAlignmentCenter;
            // 默认远离选中行：浅灰半透明；靠近中心时由 als_updateStyles 逐行改。
            label.textColor = rowColor;
            label.alpha = 0.12;
            label.backgroundColor = [UIColor clearColor];
            label.opaque = NO;
            label.layer.contents = nil;
            label.layer.zPosition = 10;
            label.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
            [col addSubview:label];
            [labels addObject:label];
        }
        [self.columnLabels addObject:labels];
        NSInteger display = [self displayRowForActualRow:self.currentRows[i].integerValue
                                             inComponent:(NSInteger)i];
        col.contentOffset = CGPointMake(0, display * kALSRowHeight);
        UITapGestureRecognizer *colTap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                                 action:@selector(columnTapped:)];
        [col addGestureRecognizer:colTap];
        [card addSubview:col];
        [self.columns addObject:col];
        [self als_updateStylesForColumn:col];
        x += w;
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

    // 首次进入必须在进窗口并完成布局后再刷一次样式：建列时的那次刷样式
    // 发生在进窗口之前，之后布局/设置页背景主题会把文字颜色和 alpha
    // 覆盖掉，滚轮整片空白，要滑动一下才恢复（1.0.18 真机现象）。
    // 这里布局后、下一 runloop、展开动画完成时各重刷一次，确保首次
    // 打开就显示，且不被主题后手覆盖。
    [self.host layoutIfNeeded];
    [self als_refreshAllStyles];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf && gPicker == strongSelf) {
            [strongSelf als_refreshAllStyles];
        }
    });

    // 恢复原生 UIPickerView 的滑动 tick 声 + 震动（自绘滚轮时丢了）：
    // 记录各列当前行，之后中心行每变一格响一声、震一下。
    for (UIScrollView *col in self.columns) {
        self.lastTickRows[col.tag] = (NSInteger)llround(col.contentOffset.y / kALSRowHeight);
    }
    self.feedback = [[UISelectionFeedbackGenerator alloc] init];
    [self.feedback prepare];
    self.tickArmed = YES;

    card.alpha = 0;
    card.transform = CGAffineTransformMakeScale(0.96, 0.96);
    [UIView animateWithDuration:0.16
                          delay:0
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
                         self.dim.alpha = 1;
                         card.alpha = 1;
                         card.transform = CGAffineTransformIdentity;
                     }
                     completion:^(BOOL finished) {
                         __strong typeof(weakSelf) strongSelf = weakSelf;
                         if (strongSelf && gPicker == strongSelf) {
                             [strongSelf als_refreshAllStyles];
                         }
                     }];
}

- (void)dealloc {
    free(_lastStyledCenters);
    free(_lastTickRows);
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

#pragma mark - 图二样式：选中黑粗，非选中浅灰半透明渐隐

// 全部列按当前偏移重刷一遍样式（首次进入/布局后调用，防样式被覆盖）。
- (void)als_refreshAllStyles {
    for (UIScrollView *col in self.columns) {
        NSInteger component = col.tag;
        if (component >= 0 && component < (NSInteger)self.components.count) {
            self.lastStyledCenters[component] =
                (NSInteger)llround(col.contentOffset.y / kALSRowHeight);
        }
        // 首次显示必须强制重绘：主题可能已把 label 的 layer.contents
        // 清掉（文字位图没了），而颜色/alpha/字体与上次相同，UILabel
        // 不会自己标记重绘，非选中行就整片空白（选中行因换粗体字
        // 触发了重绘所以看得见，1.0.21 真机现象）。这里只在进窗口/
        // 动画完成时各刷一次，不进滑动热路径。
        [self als_updateStylesForColumn:col forceRedraw:YES];
    }
}

// 只改中心附近 ±6 行（循环列有上千 label，全量改会卡滑动）；
// 上一帧改过的行一并重算，滑远后自动回到浅灰半透明默认态。
- (void)als_updateStylesForColumn:(UIScrollView *)col {
    [self als_updateStylesForColumn:col forceRedraw:NO];
}

- (void)als_updateStylesForColumn:(UIScrollView *)col forceRedraw:(BOOL)forceRedraw {
    NSInteger component = col.tag;
    if (component < 0 || component >= (NSInteger)self.columnLabels.count) {
        return;
    }
    NSArray<UILabel *> *labels = self.columnLabels[component];
    CGFloat center = col.contentOffset.y / kALSRowHeight;
    NSInteger c = (NSInteger)llround(center);
    NSInteger prev = self.lastStyledCenters[component];
    NSInteger lo = MAX(0, MIN(prev, c) - 6);
    NSInteger hi = MIN((NSInteger)labels.count - 1, MAX(prev, c) + 6);
    if (col.layer.contents) {
        col.layer.contents = nil;
    }
    static UIFont *normalFont = nil;
    static UIFont *boldFont = nil;
    static UIColor *grayColor = nil;
    static dispatch_once_t fontOnce;
    dispatch_once(&fontOnce, ^{
        normalFont = [UIFont systemFontOfSize:21];
        boldFont = [UIFont boldSystemFontOfSize:22];
        grayColor = [UIColor colorWithWhite:0.45 alpha:1];
    });
    for (NSInteger r = lo; r <= hi; r++) {
        UILabel *label = labels[r];
        // 只在主题真给 label 染了壁纸（contents 非空）时才清并强制重绘：
        // 清掉 contents 后不重绘文字会空白；contents 本来为空时每帧
        // setNeedsDisplay 是纯浪费，滑动和开弹窗都会卡。
        if (label.layer.contents) {
            label.layer.contents = nil;
            [label setNeedsDisplay];
        } else if (forceRedraw) {
            [label setNeedsDisplay];
            [label.layer setNeedsDisplay];
        }
        CGFloat d = fabs((CGFloat)r - center);
        // 选中（d=0）纯黑；离开中心迅速变浅灰，之后只靠 alpha 继续渐隐。
        // d>=1 时颜色恒为浅灰，复用缓存色，滑动热路径少分配 UIColor；
        // 字体只在粗/细切换时赋值，避免每帧触发 label 重新排版。
        if (d >= 1.0) {
            if (label.textColor != grayColor) label.textColor = grayColor;
        } else {
            label.textColor = [UIColor colorWithWhite:0.45 * d alpha:1];
        }
        CGFloat alpha = MAX(0.12, exp(-0.65 * d));
        if (label.alpha != alpha) label.alpha = alpha;
        UIFont *font = (d < 0.5) ? boldFont : normalFont;
        if (label.font != font) {
            label.font = font;
        }
        // 越远纵向压得越扁（图二的滚轮透视感），选中行略放大。
        CGFloat sy = MAX(0.3, 1.0 - 0.07 * d - 0.06 * d * d);
        CGFloat sx = 1.0 + 0.1 * MAX(0.0, 1.0 - d);
        CGAffineTransform transform = CGAffineTransformMakeScale(sx, sy);
        if (!CGAffineTransformEqualToTransform(label.transform, transform)) {
            label.transform = transform;
        }
    }
    self.lastStyledCenters[component] = c;
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    [self als_updateStylesForColumn:scrollView];
    if (!self.tickArmed || self.tickSuppressed) {
        return;
    }
    NSInteger component = scrollView.tag;
    if (component < 0 || component >= (NSInteger)self.components.count) {
        return;
    }
    NSInteger row = (NSInteger)llround(scrollView.contentOffset.y / kALSRowHeight);
    if (row != self.lastTickRows[component]) {
        self.lastTickRows[component] = row;
        // 1157 = wheels_of_time.caf，原生滚轮每格的 tick 声。
        AudioServicesPlaySystemSound(1157);
        [self.feedback selectionChanged];
        [self.feedback prepare];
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
            self.tickSuppressed = YES;
            col.contentOffset = CGPointMake(0, mid * kALSRowHeight);
            self.tickSuppressed = NO;
            if (component < (NSInteger)self.components.count) {
                self.lastTickRows[component] = mid;
            }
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
