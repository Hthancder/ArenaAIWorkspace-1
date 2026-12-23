#import "NSBundle+OmniTranslatePrefs.h"

#import <libroot.h>

@implementation NSBundle (OmniTranslatePrefs)

+ (NSBundle *)ot_supportBundle {
    static NSBundle *bundle = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
      Class rootClass = NSClassFromString(@"OmniTranslateRootListController");
      if (rootClass) {
          bundle = [NSBundle bundleForClass:rootClass];
      }
      if (!bundle) {
          NSString *aliasBundlePath = JBROOT_PATH_NSSTRING(@"/Library/PreferenceBundles/OmniTranslatePrefs.bundle");
          if (aliasBundlePath) {
              bundle = [NSBundle bundleWithPath:aliasBundlePath];
          }
      }
      if (!bundle) {
          bundle = [NSBundle mainBundle];
      }
    });
    return bundle;
}

+ (NSString *)ot_packageVersion {
    return @PACKAGE_VERSION;
}

@end
