#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface NSBundle (OmniTranslatePrefs)

+ (NSBundle *)ot_supportBundle;
+ (NSString *)ot_packageVersion;
+ (NSString *)ot_jbrootSharedJSONPath;
+ (nullable NSString *)ot_performRespring;

@end

NS_ASSUME_NONNULL_END
