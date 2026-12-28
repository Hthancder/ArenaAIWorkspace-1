#import "NSBundle+OmniTranslatePrefs.h"

#import <libroot.h>
#import <signal.h>
#import <spawn.h>
#import <stdlib.h>
#import <string.h>
#import <sys/sysctl.h>
#import <sys/wait.h>
#import <unistd.h>

extern char **environ;

static BOOL OT_SpawnAndWaitBriefly(const char *path, char *const argv[]) {
    if (!path || access(path, X_OK) != 0) {
        return NO;
    }
    pid_t pid = 0;
    int err = posix_spawn(&pid, path, NULL, NULL, argv, environ);
    if (err != 0 || pid <= 0) {
        return NO;
    }
    int status = 0;
    for (int i = 0; i < 15; i++) {
        pid_t w = waitpid(pid, &status, WNOHANG);
        if (w == pid) {
            return WIFEXITED(status) ? (WEXITSTATUS(status) == 0) : NO;
        }
        if (w < 0) {
            break;
        }
        usleep(100000);
    }
    // Still running (or SpringBoard already restarting)
    return YES;
}

static BOOL OT_KillSpringBoardBySysctl(void) {
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0 };
    size_t size = 0;
    if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0 || size == 0) {
        return NO;
    }
    struct kinfo_proc *procs = (struct kinfo_proc *)malloc(size);
    if (!procs) {
        return NO;
    }
    BOOL killed = NO;
    if (sysctl(mib, 4, procs, &size, NULL, 0) == 0) {
        size_t count = size / sizeof(struct kinfo_proc);
        for (size_t i = 0; i < count; i++) {
            pid_t pid = procs[i].kp_proc.p_pid;
            const char *name = procs[i].kp_proc.p_comm;
            if (pid > 1 && name && strcmp(name, "SpringBoard") == 0) {
                if (kill(pid, SIGTERM) == 0 || kill(pid, SIGKILL) == 0) {
                    killed = YES;
                }
            }
        }
    }
    free(procs);
    return killed;
}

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

+ (NSString *)ot_jbrootSharedJSONPath {
    NSString *path = JBROOT_PATH_NSSTRING(@"/var/mobile/Library/Preferences/wiki.qaq.omnitranslate.json");
    if (path.length > 0) {
        return path;
    }
    return @"/var/mobile/Library/Preferences/wiki.qaq.omnitranslate.json";
}

+ (nullable NSString *)ot_performRespring {
    CFPreferencesSynchronize(CFSTR("wiki.qaq.omnitranslate"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);

    NSMutableArray<NSString *> *sbreloadCandidates = [NSMutableArray array];
    NSArray<NSString *> *rawSB = @[
        JBROOT_PATH_NSSTRING(@"/usr/bin/sbreload") ?: @"",
        JBROOT_PATH_NSSTRING(@"/bin/sbreload") ?: @"",
        @"/var/jb/usr/bin/sbreload",
        @"/usr/bin/sbreload",
        @"/usr/libexec/sbreload",
    ];
    for (NSString *p in rawSB) {
        if (p.length > 0 && ![sbreloadCandidates containsObject:p]) {
            [sbreloadCandidates addObject:p];
        }
    }
    for (NSString *candidate in sbreloadCandidates) {
        const char *cPath = candidate.fileSystemRepresentation;
        char *argv[] = { (char *)cPath, NULL };
        if (OT_SpawnAndWaitBriefly(cPath, argv)) {
            return nil;
        }
    }

    NSMutableArray<NSString *> *killallCandidates = [NSMutableArray array];
    NSArray<NSString *> *rawKA = @[
        JBROOT_PATH_NSSTRING(@"/usr/bin/killall") ?: @"",
        JBROOT_PATH_NSSTRING(@"/bin/killall") ?: @"",
        @"/var/jb/usr/bin/killall",
        @"/usr/bin/killall",
        @"/bin/killall",
    ];
    for (NSString *p in rawKA) {
        if (p.length > 0 && ![killallCandidates containsObject:p]) {
            [killallCandidates addObject:p];
        }
    }
    for (NSString *candidate in killallCandidates) {
        const char *cPath = candidate.fileSystemRepresentation;
        char *argv[] = { (char *)cPath, (char *)"-9", (char *)"SpringBoard", NULL };
        if (OT_SpawnAndWaitBriefly(cPath, argv)) {
            return nil;
        }
    }

    if (OT_KillSpringBoardBySysctl()) {
        return nil;
    }

    return @"Could not locate sbreload/killall or signal SpringBoard from Preferences.";
}

@end
