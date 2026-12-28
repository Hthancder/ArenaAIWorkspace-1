%config(generator=internal);

#import <HBLog.h>
#import <libroot.h>

@import UIKit;

@interface NSObject (OmniTranslateBridge)
+ (instancetype)shared;
- (void)attachToWindow:(UIWindow *)window;
- (void)attachToActiveWindows;
- (void)handleShakeInWindow:(UIWindow *)window;
- (void)registerSharedJSONPath:(NSString *)path;
@end

static id OT_Bridge(void) {
    Class cls = NSClassFromString(@"OmniTranslateBridge");
    if (cls && [cls respondsToSelector:@selector(shared)]) {
        return [cls shared];
    }
    return nil;
}

static BOOL OT_IsAttachableWindow(UIWindow *win) {
    if (!win || win.windowLevel != UIWindowLevelNormal) return NO;
    NSString *clsName = NSStringFromClass([win class]);
    if ([clsName containsString:@"TextEffects"] ||
        [clsName containsString:@"WriteNow"] ||
        [clsName containsString:@"OmniTranslate"] ||
        [clsName containsString:@"RealtimeGame"] ||
        [clsName containsString:@"InteractiveHighlight"]) {
        return NO;
    }
    return YES;
}

%group OmniTranslateUniversal

%hook UIWindow

- (void)becomeKeyWindow {
    %orig;
    if (OT_IsAttachableWindow(self)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [OT_Bridge() attachToWindow:self];
        });
    }
}

- (void)makeKeyAndVisible {
    %orig;
    if (OT_IsAttachableWindow(self)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [OT_Bridge() attachToWindow:self];
        });
    }
}

- (void)motionEnded:(UIEventSubtype)motion withEvent:(UIEvent *)event {
    %orig;
    if (motion == UIEventSubtypeMotionShake && OT_IsAttachableWindow(self)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [OT_Bridge() handleShakeInWindow:self];
        });
    }
}

%end

%end

%ctor {
    HBLogDebug(@"OmniTranslate loaded!");
    %init(OmniTranslateUniversal);

    NSString *jbShared = JBROOT_PATH_NSSTRING(@"/var/mobile/Library/Preferences/wiki.qaq.omnitranslate.json");
    if (jbShared.length > 0) {
        [OT_Bridge() registerSharedJSONPath:jbShared];
    }

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(__unused NSNotification *note) {
        [OT_Bridge() attachToActiveWindows];
    }];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [OT_Bridge() attachToActiveWindows];
    });
}
