#import "ALSValuePicker.h"

static ALSValuePicker *gPicker = nil;

@interface ALSValuePicker () <UIPickerViewDataSource, UIPickerViewDelegate>
@property (nonatomic, copy) NSString *headerTitle;
@property (nonatomic, copy) NSArray<NSString *> *titles;
@property (nonatomic, copy) void (^onPick)(NSInteger index);
@property (nonatomic, assign) NSInteger currentRow;
@property (nonatomic, strong) UIView *host;
@property (nonatomic, strong) UIView *dim;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIPickerView *picker;
@property (nonatomic, assign) CGFloat cardHeight;
@end

@implementation ALSValuePicker

+ (BOOL)isPresenting {
    return gPicker != nil;
}

+ (void)presentWithTitle:(NSString *)title
                  titles:(NSArray<NSString *> *)titles
              currentRow:(NSInteger)currentRow
                  onPick:(void (^)(NSInteger))onPick {
    if (!titles.count) {
        return;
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
    p.titles = titles;
    p.onPick = onPick;
    if (currentRow < 0 || currentRow >= (NSInteger)titles.count) {
        currentRow = 0;
    }
    p.currentRow = currentRow;
    [p showInWindow:win];
    gPicker = p;
}

+ (void)dismiss {
    [gPicker dismissSelf];
}

#pragma mark - 视图

- (void)showInWindow:(UIWindow *)win {
    CGRect bounds = win.bounds;
    CGFloat safeBottom = 0;
    if (@available(iOS 11.0, *)) {
        safeBottom = win.safeAreaInsets.bottom;
    }
    self.cardHeight = 48 + 216 + 52 + safeBottom;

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

    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, bounds.size.height, bounds.size.width, self.cardHeight)];
    card.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
    card.layer.cornerRadius = 16;
    card.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    card.layer.masksToBounds = YES;
    self.card = card;

    UILabel *header = [[UILabel alloc] initWithFrame:CGRectMake(20, 0, bounds.size.width - 120, 48)];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    header.text = self.headerTitle;
    header.font = [UIFont boldSystemFontOfSize:17];
    header.textColor = [UIColor labelColor];
    [card addSubview:header];

    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    done.frame = CGRectMake(bounds.size.width - 96, 0, 76, 48);
    done.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [done setTitle:@"完成" forState:UIControlStateNormal];
    done.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    [done addTarget:self action:@selector(dismissSelf) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:done];

    UIView *hairline = [[UIView alloc] initWithFrame:CGRectMake(0, 48, bounds.size.width, 0.5)];
    hairline.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    hairline.backgroundColor = [UIColor separatorColor];
    [card addSubview:hairline];

    UIPickerView *picker = [[UIPickerView alloc] initWithFrame:CGRectMake(0, 48, bounds.size.width, 216)];
    picker.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    picker.dataSource = self;
    picker.delegate = self;
    [picker selectRow:self.currentRow inComponent:0 animated:NO];
    [card addSubview:picker];
    self.picker = picker;

    [self.host addSubview:card];
    [win addSubview:self.host];

    [UIView animateWithDuration:0.25
                          delay:0
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{
                         self.dim.alpha = 1;
                         CGRect f = card.frame;
                         f.origin.y = bounds.size.height - self.cardHeight;
                         card.frame = f;
                     }
                     completion:nil];
}

- (void)dismissSelf {
    UIView *hostView = self.host;
    UIView *cardView = self.card;
    [UIView animateWithDuration:0.22
                          delay:0
                        options:UIViewAnimationOptionCurveEaseIn
                     animations:^{
                         self.dim.alpha = 0;
                         if (cardView) {
                             CGRect f = cardView.frame;
                             f.origin.y = hostView ? hostView.bounds.size.height : f.origin.y + f.size.height;
                             cardView.frame = f;
                         }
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
    return 1;
}

- (NSInteger)pickerView:(UIPickerView *)pickerView numberOfRowsInComponent:(NSInteger)component {
    return (NSInteger)self.titles.count;
}

- (NSString *)pickerView:(UIPickerView *)pickerView titleForRow:(NSInteger)row forComponent:(NSInteger)component {
    if (row < 0 || row >= (NSInteger)self.titles.count) {
        return @"";
    }
    return self.titles[row];
}

- (NSAttributedString *)pickerView:(UIPickerView *)pickerView attributedTitleForRow:(NSInteger)row forComponent:(NSInteger)component {
    NSString *text = [self pickerView:pickerView titleForRow:row forComponent:component];
    return [[NSAttributedString alloc] initWithString:text
                                           attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:21],
                                                        NSForegroundColorAttributeName: [UIColor labelColor]}];
}

- (void)pickerView:(UIPickerView *)pickerView didSelectRow:(NSInteger)row inComponent:(NSInteger)component {
    self.currentRow = row;
    if (self.onPick) {
        self.onPick(row);
    }
}

@end
