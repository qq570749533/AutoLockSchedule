#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 屏幕中间居中的小弹窗滚轮菜单。点开不跳页，直接滑动选择，滑动即生效。
@interface ALSValuePicker : NSObject

/// 单列选择器。滑动到某一行时回调 index（即 titles/values 的下标），点「完成」或点空白处关闭。
+ (void)presentWithTitle:(NSString *)title
                  titles:(NSArray<NSString *> *)titles
              currentRow:(NSInteger)currentRow
                  onPick:(void (^)(NSInteger index))onPick;

/// 多列选择器：同一菜单里多列滚轮同时调整（如小时 / 分钟 / 自动锁定）。
/// components 为每列的标题数组，currentRows 为每列当前行；
/// 任意一列滑动时回调该列下标与行号，点「完成」或点空白处关闭。
+ (void)presentWithTitle:(NSString *)title
              components:(NSArray<NSArray<NSString *> *> *)components
             currentRows:(NSArray<NSNumber *> *)currentRows
                  onPick:(void (^)(NSInteger component, NSInteger row))onPick;

+ (BOOL)isPresenting;
+ (void)dismiss;

@end

NS_ASSUME_NONNULL_END
