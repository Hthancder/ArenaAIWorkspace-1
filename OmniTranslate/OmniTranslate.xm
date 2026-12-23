%config(generator=internal);

#import <HBLog.h>

@import UIKit;

@interface NSObject (OmniTranslateBridge)
+ (instancetype)shared;
- (void)attachToWindow:(UIWindow *)window;
- (void)handleShakeInWindow:(UIWindow *)window;
@end

static id OT_Bridge(void) {
    Class cls = NSClassFromString(@"OmniTranslateBridge");
    if (cls && [cls respondsToSelector:@selector(shared)]) {
        return [cls shared];
    }
    return nil;
}

%group OmniTranslateUniversal

%hook UIWindow

- (void)becomeKeyWindow {
    %orig;
    if (self.windowLevel == UIWindowLevelNormal) {
        NSString *clsName = NSStringFromClass([self class]);
        if (![clsName containsString:@"TextEffects"] &&
            ![clsName containsString:@"WriteNow"] &&
            ![clsName containsString:@"OmniTranslate"] &&
            ![clsName containsString:@"RealtimeGame"] &&
            ![clsName containsString:@"InteractiveHighlight"]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [OT_Bridge() attachToWindow:self];
            });
        }
    }
}

- (void)makeKeyAndVisible {
    %orig;
    if (self.windowLevel == UIWindowLevelNormal) {
        NSString *clsName = NSStringFromClass([self class]);
        if (![clsName containsString:@"TextEffects"] &&
            ![clsName containsString:@"WriteNow"] &&
            ![clsName containsString:@"OmniTranslate"] &&
            ![clsName containsString:@"RealtimeGame"] &&
            ![clsName containsString:@"InteractiveHighlight"]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [OT_Bridge() attachToWindow:self];
            });
        }
    }
}

- (void)motionEnded:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    %orig;
    if (motion == UIEventSubtypeMotionShake && self.windowLevel == UIWindowLevelNormal) {
        NSString *clsName = NSStringFromClass([self class]);
        if (![clsName containsString:@"TextEffects"] &&
            ![clsName containsString:@"WriteNow"] &&
            ![clsName containsString:@"OmniTranslate"] &&
            ![clsName containsString:@"RealtimeGame"]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [OT_Bridge() handleShakeInWindow:self];
            });
        }
    }
}

%end

%end

%ctor {
    HBLogDebug(@"OmniTranslate loaded!");
    %init(OmniTranslateUniversal);
}
