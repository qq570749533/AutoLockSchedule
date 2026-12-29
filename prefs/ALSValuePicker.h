#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 底部滑出的滚轮菜单。点开不跳页，直接滑动选择，滑动即生效。
@interface ALSValuePicker : NSObject

/// 弹出选择器。滑动到某一行时回调 index（即 titles/values 的下标），点「完成」或点空白处关闭。
+ (void)presentWithTitle:(NSString *)title
                  titles:(NSArray<NSString *> *)titles
              currentRow:(NSInteger)currentRow
                  onPick:(void (^)(NSInteger index))onPick;

+ (BOOL)isPresenting;
+ (void)dismiss;

@end

NS_ASSUME_NONNULL_END
