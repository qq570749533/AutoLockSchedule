#import <UIKit/UIKit.h>
@interface PSListController : UIViewController {
    NSArray *_specifiers;
}
- (id)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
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
@end
