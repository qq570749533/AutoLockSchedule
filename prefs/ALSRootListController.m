#import <UIKit/UIKit.h>
@interface PSListController : UIViewController
- (id)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)setSpecifiers:(id)specifiers;
@end
@interface ALSRootListController : PSListController
@end
@implementation ALSRootListController
- (id)specifiers {
    id s = [self loadSpecifiersFromPlistName:@"Root" target:self];
    [self setSpecifiers:s];
    return s;
}
@end
