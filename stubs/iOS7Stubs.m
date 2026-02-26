// iOS7Stubs - v10: Multi-version support, SDK neutralization, IMA/BCOV hooks
// Provides stub implementations of iOS 7+ classes for iOS 6.1.3
#include <objc/runtime.h>
#include <objc/message.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <mach-o/dyld.h>
#include <dlfcn.h>
#include <pthread.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <dirent.h>
#include <dispatch/dispatch.h>

#ifndef NS_ROOT_CLASS
#define NS_ROOT_CLASS __attribute__((objc_root_class))
#endif

static void debugLog(const char *msg) {
    FILE *f = fopen("/tmp/ios7stubs_debug.log", "a");
    if (f) { fprintf(f, "%s\n", msg); fclose(f); }
}

// ============================================
// Version spoofing hooks
// ============================================

static id g_fakeVersion = nil;
static IMP g_original_systemVersion = nil;

static void createFakeVersion(void) {
    if (g_fakeVersion) return;
    Class NSString = objc_getClass("NSString");
    if (NSString) {
        SEL allocSel = sel_registerName("alloc");
        SEL initSel = sel_registerName("initWithUTF8String:");
        id str = ((id(*)(Class,SEL))objc_msgSend)(NSString, allocSel);
        g_fakeVersion = ((id(*)(id,SEL,const char*))objc_msgSend)(str, initSel, "7.1.2");
        ((id(*)(id,SEL))objc_msgSend)(g_fakeVersion, sel_registerName("retain"));
        ((id(*)(id,SEL))objc_msgSend)(g_fakeVersion, sel_registerName("retain"));
        ((id(*)(id,SEL))objc_msgSend)(g_fakeVersion, sel_registerName("retain"));
    }
}

static id hooked_systemVersion(id self, SEL _cmd) {
    if (g_fakeVersion) return g_fakeVersion;
    if (g_original_systemVersion)
        return ((id(*)(id,SEL))g_original_systemVersion)(self, _cmd);
    return nil;
}

static BOOL hooked_verifyRuntimeVersion(id self, SEL _cmd) {
    debugLog(">>> verifyRuntimeVersion returning YES <<<");
    return YES;
}

static id hooked_iOSVersion(id self, SEL _cmd) { return g_fakeVersion; }

static id hooked_minimalRuntimeVersion(id self, SEL _cmd) { return g_fakeVersion; }

static void hooked_processVersionTooOldError(id self, SEL _cmd) {}

static BOOL hooked_isPreiOS7Environment(id self, SEL _cmd) { return NO; }

// Hook +[NSException raise:format:] class method
static IMP g_original_NSException_class_raise = nil;

static void hooked_NSException_class_raise(id self, SEL _cmd, id name, id format, ...) {
    debugLog(">>> +[NSException raise:format:] HOOK CALLED <<<");

    // Get the format string to check if IMA SDK
    SEL utf8Sel = sel_registerName("UTF8String");
    const char *nameStr = name ? ((const char*(*)(id,SEL))objc_msgSend)(name, utf8Sel) : "";

    // Format the string to check the content
    va_list args;
    va_start(args, format);
    Class NSString = objc_getClass("NSString");
    SEL allocSel = sel_registerName("alloc");
    SEL initFmtSel = sel_registerName("initWithFormat:arguments:");
    id str = ((id(*)(Class,SEL))objc_msgSend)(NSString, allocSel);
    str = ((id(*)(id,SEL,id,va_list))objc_msgSend)(str, initFmtSel, format, args);
    va_end(args);

    const char *reasonStr = str ? ((const char*(*)(id,SEL))objc_msgSend)(str, utf8Sel) : "";

    if ((reasonStr && strstr(reasonStr, "IMA SDK")) ||
        (nameStr && strstr(nameStr, "IMA"))) {
        debugLog(">>> SUPPRESSED IMA SDK exception via +[NSException raise:format:] <<<");
        return; // Suppress the exception
    }

    // Log what exception we're seeing
    char buf[256];
    snprintf(buf, sizeof(buf), "NSException raise: name=%s reason=%s", nameStr, reasonStr);
    debugLog(buf);

    // For non-IMA exceptions, raise with the already-formatted string
    if (g_original_NSException_class_raise) {
        // Call raise:format: with the pre-formatted string (no extra args)
        ((void(*)(id,SEL,id,id))g_original_NSException_class_raise)(self, _cmd, name, str);
    }
}

// Hook -[NSException raise] to catch and suppress IMA SDK exceptions
static IMP g_original_NSException_instance_raise = nil;

static void hooked_NSException_instance_raise(id self, SEL _cmd) {
    // Check if this is an IMA SDK exception by inspecting the reason
    SEL reasonSel = sel_registerName("reason");
    SEL utf8Sel = sel_registerName("UTF8String");

    id reason = ((id(*)(id,SEL))objc_msgSend)(self, reasonSel);
    const char *reasonStr = reason ? ((const char*(*)(id,SEL))objc_msgSend)(reason, utf8Sel) : "";

    if (reasonStr && strstr(reasonStr, "IMA SDK")) {
        debugLog(">>> SUPPRESSED IMA SDK exception via -[NSException raise] <<<");
        return; // Don't raise - just return to caller
    }

    // For non-IMA exceptions, raise normally
    if (g_original_NSException_instance_raise) {
        ((void(*)(id,SEL))g_original_NSException_instance_raise)(self, _cmd);
    }
}

// ============================================
// C-level hook for objc_exception_throw
// This catches @throw statements which bypass ObjC method dispatch
// ============================================

typedef void (*objc_exception_throw_t)(id exception);
static objc_exception_throw_t orig_objc_exception_throw = NULL;

static void my_objc_exception_throw(id exception) {
    // Raw write() to verify hook is actually called (survives crashes)
    const char rawmsg[] = ">>> EXCEPTION THROW HOOK CALLED <<<\n";
    int logfd = open("/tmp/ios7stubs_debug.log", O_WRONLY|O_APPEND|O_CREAT, 0644);
    if (logfd >= 0) { write(logfd, rawmsg, sizeof(rawmsg)-1); fsync(logfd); close(logfd); }

    // Check if this is an IMA SDK exception
    SEL reasonSel = sel_registerName("reason");
    SEL nameSel = sel_registerName("name");
    SEL utf8Sel = sel_registerName("UTF8String");

    id reason = exception ? ((id(*)(id,SEL))objc_msgSend)(exception, reasonSel) : nil;
    id name = exception ? ((id(*)(id,SEL))objc_msgSend)(exception, nameSel) : nil;
    const char *reasonStr = reason ? ((const char*(*)(id,SEL))objc_msgSend)(reason, utf8Sel) : "(nil)";
    const char *nameStr = name ? ((const char*(*)(id,SEL))objc_msgSend)(name, utf8Sel) : "(nil)";

    char buf[512];
    snprintf(buf, sizeof(buf), ">>> objc_exception_throw: name=%s reason=%s <<<", nameStr, reasonStr);
    debugLog(buf);

    // Suppress IMA SDK exceptions
    if ((reasonStr && strstr(reasonStr, "IMA SDK")) ||
        (reasonStr && strstr(reasonStr, "IMA sdk")) ||
        (nameStr && strstr(nameStr, "IMA"))) {
        debugLog(">>> SUPPRESSED IMA SDK exception - killing thread <<<");
        pthread_exit(NULL);
        __builtin_unreachable();
    }

    // Suppress unrecognized selector exceptions on background threads
    // On the main thread, we can't kill it without crashing the app,
    // so we only suppress on background/dispatch threads
    if (reasonStr && strstr(reasonStr, "unrecognized selector")) {
        if (!pthread_main_np()) {
            debugLog(">>> SUPPRESSED unrecognized selector on background thread <<<");
            pthread_exit(NULL);
            __builtin_unreachable();
        } else {
            debugLog(">>> WARNING: unrecognized selector on MAIN thread - will crash <<<");
        }
    }

    // For non-IMA exceptions, throw normally
    if (orig_objc_exception_throw) {
        orig_objc_exception_throw(exception);
    }
    // Should never reach here since objc_exception_throw is noreturn
    __builtin_unreachable();
}

// ============================================
// IMA/Brightcove ad loading — neutralize entirely
// The IMA SDK creates a WKWebView JS bridge that hangs on iOS 6.
// The bridge initialization is async: it loads JS into WKWebView and waits
// for a "ready" callback that never comes (our WKWebView stub doesn't work).
// The SDK waits for bridge ready BEFORE calling requestAdsWithRequest:,
// so hooking that method alone is insufficient.
// Fix: hook IMAAdsLoader initWithSettings: to skip bridge creation and
//      schedule an immediate failure notification to the delegate.
// ============================================

static id hooked_IMAAdsLoader_initWithSettings(id self, SEL _cmd, id settings) {
    debugLog("IMAAdsLoader initWithSettings: -> neutered (no JS bridge)");
    // Don't call original — skip JS bridge creation entirely.
    // Store settings so property access doesn't crash.
    SEL setSettingsSel = sel_registerName("setSettings:");
    ((void(*)(id,SEL,id))objc_msgSend)(self, setSettingsSel, settings);
    // Schedule failure notification on next run loop iteration.
    // The delegate is set after init, so we need to defer.
    typedef void (^dispatch_block_t2)(void);
    dispatch_block_t2 block = ^{
        debugLog("IMAAdsLoader: firing deferred failure notification");
        SEL delegateSel = sel_registerName("delegate");
        id delegate = ((id(*)(id,SEL))objc_msgSend)(self, delegateSel);
        if (delegate) {
            SEL failSel = sel_registerName("adsLoader:failedWithErrorData:");
            if (((signed char(*)(id,SEL,SEL))objc_msgSend)(delegate, sel_registerName("respondsToSelector:"), failSel)) {
                ((void(*)(id,SEL,id,id))objc_msgSend)(delegate, failSel, self, nil);
                debugLog("IMAAdsLoader: notified delegate of failure");
            } else {
                debugLog("IMAAdsLoader: delegate doesn't respond to failure selector");
            }
        } else {
            debugLog("IMAAdsLoader: no delegate set yet");
        }
    };
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * 1000000000ull)),
                   dispatch_get_main_queue(), block);
    return self;
}

static void hooked_BCOVIMASession_requestAdsCuePoint(id self, SEL _cmd, id cuePoint) {
    debugLog("BCOVIMASession requestAdsCuePoint: -> skipped (no ads on iOS 6)");
    SEL failSel = sel_registerName("adsLoader:failedWithErrorData:");
    if (((signed char(*)(id,SEL,SEL))objc_msgSend)(self, sel_registerName("respondsToSelector:"), failSel)) {
        ((void(*)(id,SEL,id,id))objc_msgSend)(self, failSel, nil, nil);
        debugLog("BCOVIMASession: triggered failure on self");
    }
}

static void hooked_IMAAdsLoader_requestAds(id self, SEL _cmd, id request) {
    debugLog("IMAAdsLoader requestAdsWithRequest: -> immediate failure");
    SEL delegateSel = sel_registerName("delegate");
    id delegate = ((id(*)(id,SEL))objc_msgSend)(self, delegateSel);
    if (delegate) {
        SEL failSel = sel_registerName("adsLoader:failedWithErrorData:");
        if (((signed char(*)(id,SEL,SEL))objc_msgSend)(delegate, sel_registerName("respondsToSelector:"), failSel)) {
            ((void(*)(id,SEL,id,id))objc_msgSend)(delegate, failSel, self, nil);
            debugLog("IMAAdsLoader: notified delegate of failure");
        }
    }
}

// ============================================
// Branch SDK + OneSignal neutralization
// These SDKs use iOS 7+/8+ APIs that crash on iOS 6 (CoreFoundation SIGTRAP)
// Crash chain: ThirdPartyHelper -> OneSignal init -> OneSignalTrackIAP canTrack -> CF crash
// ============================================

// Branch: hook class methods
static id hooked_Branch_getInstance(id self, SEL _cmd) {
    debugLog("Branch getInstance -> nil (neutralized)");
    return nil;
}

static id hooked_Branch_getInstanceWithKey(id self, SEL _cmd, id key) {
    debugLog("Branch getInstance: -> nil (neutralized)");
    return nil;
}

// OneSignal: hook instance init methods (these are instance methods, NOT class methods)
static id hooked_OneSignal_init_instance(id self, SEL _cmd, id launchOptions, id appId,
                                          id handler, signed char autoRegister) {
    debugLog("OneSignal initWithLaunchOptions:appId:handleNotification:autoRegister: -> no-op");
    return self;
}

static id hooked_OneSignal_init_short(id self, SEL _cmd, id launchOptions) {
    debugLog("OneSignal initWithLaunchOptions: -> no-op");
    return self;
}

static id hooked_OneSignal_init_appId(id self, SEL _cmd, id launchOptions, id appId) {
    debugLog("OneSignal initWithLaunchOptions:appId: -> no-op");
    return self;
}

// OneSignalTrackIAP: the specific method that crashes into CoreFoundation
static signed char hooked_OneSignalTrackIAP_canTrack(id self, SEL _cmd) {
    debugLog("OneSignalTrackIAP canTrack -> NO (neutralized)");
    return 0;
}

// OneSignal defaultClient class method
static id hooked_OneSignal_defaultClient(id self, SEL _cmd) {
    debugLog("OneSignal defaultClient -> nil (neutralized)");
    return nil;
}

static int sdkHooksInstalled = 0;

static void installSDKHooks(void) {
    if (sdkHooksInstalled) return;

    // --- Branch SDK ---
    Class branchClass = objc_getClass("Branch");
    if (branchClass) {
        Class branchMeta = object_getClass(branchClass);
        Method m;
        m = class_getInstanceMethod(branchMeta, sel_registerName("getInstance"));
        if (m) { method_setImplementation(m, (IMP)hooked_Branch_getInstance); debugLog("Hooked +[Branch getInstance]"); }
        m = class_getInstanceMethod(branchMeta, sel_registerName("getInstance:"));
        if (m) { method_setImplementation(m, (IMP)hooked_Branch_getInstanceWithKey); debugLog("Hooked +[Branch getInstance:]"); }
    }

    // --- OneSignal SDK ---
    Class oneSignalClass = objc_getClass("OneSignal");
    if (oneSignalClass) {
        Class oneSignalMeta = object_getClass(oneSignalClass);
        Method m;

        // Class methods
        m = class_getInstanceMethod(oneSignalMeta, sel_registerName("defaultClient"));
        if (m) { method_setImplementation(m, (IMP)hooked_OneSignal_defaultClient); debugLog("Hooked +[OneSignal defaultClient]"); }

        // Instance methods (the actual init chain)
        m = class_getInstanceMethod(oneSignalClass, sel_registerName("initWithLaunchOptions:appId:handleNotification:autoRegister:"));
        if (m) { method_setImplementation(m, (IMP)hooked_OneSignal_init_instance); debugLog("Hooked -[OneSignal initWithLaunchOptions:appId:handleNotification:autoRegister:]"); }
        m = class_getInstanceMethod(oneSignalClass, sel_registerName("initWithLaunchOptions:appId:"));
        if (m) { method_setImplementation(m, (IMP)hooked_OneSignal_init_appId); debugLog("Hooked -[OneSignal initWithLaunchOptions:appId:]"); }
        m = class_getInstanceMethod(oneSignalClass, sel_registerName("initWithLaunchOptions:"));
        if (m) { method_setImplementation(m, (IMP)hooked_OneSignal_init_short); debugLog("Hooked -[OneSignal initWithLaunchOptions:]"); }

        sdkHooksInstalled = 1;
    }

    // --- OneSignalTrackIAP --- the specific crash point
    Class trackIAPClass = objc_getClass("OneSignalTrackIAP");
    if (trackIAPClass) {
        Class trackIAPMeta = object_getClass(trackIAPClass);
        Method m = class_getInstanceMethod(trackIAPMeta, sel_registerName("canTrack"));
        if (m) { method_setImplementation(m, (IMP)hooked_OneSignalTrackIAP_canTrack); debugLog("Hooked +[OneSignalTrackIAP canTrack]"); }
    }
}

// DDLog hooks - CocoaLumberjack crashes in DDLogMessage init on iOS 6
// because dispatch_queue_get_label or other APIs return unexpected values
static IMP g_original_DDLog_log = nil;

static void hooked_DDLog_log(id self, SEL _cmd, BOOL async, int level, int flag,
                              int context, id file, id function, int line,
                              id tag, id format, ...) {
    // No-op: suppress all DDLog messages to prevent crash in DDLogMessage init
}

static id hooked_DDLogMessage_init(id self, SEL _cmd, id msg, int level, int flag,
                                    int context, id file, id function, int line,
                                    id tag, int options, id timestamp) {
    // Return self without initialization - prevents crash in string formatting
    debugLog("DDLogMessage init BYPASSED");
    return self;
}

// Stub for -[NSBundle appStoreReceiptURL] (iOS 7+)
// Returns nil - no App Store receipt available on iOS 6
static id stub_appStoreReceiptURL(id self, SEL _cmd) {
    debugLog("NSBundle appStoreReceiptURL -> nil");
    return nil;
}

// Stub for -[UIApplication beginBackgroundTaskWithName:expirationHandler:] (iOS 7+)
// Calls the iOS 6 equivalent without the name parameter
static unsigned int stub_beginBackgroundTaskWithName(id self, SEL _cmd, id name, id handler) {
    debugLog("UIApplication beginBackgroundTaskWithName -> forwarding to iOS 6 API");
    SEL ios6Sel = sel_registerName("beginBackgroundTaskWithExpirationHandler:");
    return ((unsigned int(*)(id,SEL,id))objc_msgSend)(self, ios6Sel, handler);
}

static int hooksInstalled = 0;

static void installHooks(void) {
    if (hooksInstalled) return;
    hooksInstalled = 1;
    debugLog("=== Installing hooks ===");

    createFakeVersion();
    if (g_fakeVersion) debugLog("Created fake version 7.1.2");

    Class uiDeviceClass = objc_getClass("UIDevice");
    if (uiDeviceClass) {
        Method m = class_getInstanceMethod(uiDeviceClass, sel_registerName("systemVersion"));
        if (m) {
            g_original_systemVersion = method_setImplementation(m, (IMP)hooked_systemVersion);
            debugLog("Hooked systemVersion");
        }
    }

    Class imaEnvClass = objc_getClass("IMAEnvironmentUtils");
    if (imaEnvClass) {
        Class metaClass = object_getClass(imaEnvClass);
        Method m;
        m = class_getInstanceMethod(metaClass, sel_registerName("verifyRuntimeVersion"));
        if (m) method_setImplementation(m, (IMP)hooked_verifyRuntimeVersion);
        m = class_getInstanceMethod(metaClass, sel_registerName("iOSVersion"));
        if (m) method_setImplementation(m, (IMP)hooked_iOSVersion);
        m = class_getInstanceMethod(metaClass, sel_registerName("minimalRuntimeVersion"));
        if (m) method_setImplementation(m, (IMP)hooked_minimalRuntimeVersion);
    }

    Class imaLoaderClass = objc_getClass("IMAAdsLoader");
    if (imaLoaderClass) {
        Method m = class_getInstanceMethod(imaLoaderClass, sel_registerName("processVersionTooOldError"));
        if (m) method_setImplementation(m, (IMP)hooked_processVersionTooOldError);
    }

    Class bitClass = objc_getClass("BITHockeyBaseManager");
    if (bitClass) {
        Method m = class_getInstanceMethod(bitClass, sel_registerName("isPreiOS7Environment"));
        if (m) method_setImplementation(m, (IMP)hooked_isPreiOS7Environment);
    }

    // Hook both -[NSException raise] and +[NSException raise:format:]
    Class nsExceptionClass = objc_getClass("NSException");
    if (nsExceptionClass) {
        // Instance method hook
        Method m = class_getInstanceMethod(nsExceptionClass, sel_registerName("raise"));
        if (m) {
            IMP orig = method_setImplementation(m, (IMP)hooked_NSException_instance_raise);
            g_original_NSException_instance_raise = orig;
            debugLog("Hooked -[NSException raise]");
        }
        // Class method hook - need metaclass
        Class metaClass = object_getClass((id)nsExceptionClass);
        m = class_getInstanceMethod(metaClass, sel_registerName("raise:format:"));
        if (m) {
            g_original_NSException_class_raise = method_setImplementation(m, (IMP)hooked_NSException_class_raise);
            debugLog("Hooked +[NSException raise:format:]");
        } else {
            debugLog("WARNING: +[NSException raise:format:] not found!");
        }
    }

    // Add/replace -[NSBundle appStoreReceiptURL] (iOS 7+)
    // The app binary may register this selector but the implementation doesn't work on iOS 6
    Class nsBundleClass = objc_getClass("NSBundle");
    if (nsBundleClass) {
        SEL receiptSel = sel_registerName("appStoreReceiptURL");
        Method existing = class_getInstanceMethod(nsBundleClass, receiptSel);
        if (existing) {
            // Replace existing (broken) implementation
            method_setImplementation(existing, (IMP)stub_appStoreReceiptURL);
            debugLog("Replaced -[NSBundle appStoreReceiptURL]");
        } else {
            class_addMethod(nsBundleClass, receiptSel,
                          (IMP)stub_appStoreReceiptURL, "@@:");
            debugLog("Added -[NSBundle appStoreReceiptURL]");
        }
    }

    // Add -[UIApplication beginBackgroundTaskWithName:expirationHandler:] (iOS 7+)
    Class uiAppClass = objc_getClass("UIApplication");
    if (uiAppClass) {
        SEL bgTaskSel = sel_registerName("beginBackgroundTaskWithName:expirationHandler:");
        Method existing = class_getInstanceMethod(uiAppClass, bgTaskSel);
        if (existing) {
            method_setImplementation(existing, (IMP)stub_beginBackgroundTaskWithName);
            debugLog("Replaced -[UIApplication beginBackgroundTaskWithName:expirationHandler:]");
        } else {
            class_addMethod(uiAppClass, bgTaskSel,
                          (IMP)stub_beginBackgroundTaskWithName, "I@:@@?");
            debugLog("Added -[UIApplication beginBackgroundTaskWithName:expirationHandler:]");
        }
    }

    // Neutralize Branch SDK + OneSignal (crash on iOS 6 due to iOS 7+ CF APIs)
    installSDKHooks();

    // Hook BCOVCuePoint compare: — crashes when argument is nil/invalid type
    Class bcovCuePointClass = objc_getClass("BCOVCuePoint");
    if (bcovCuePointClass) {
        SEL compareSel = sel_registerName("compare:");
        Method m = class_getInstanceMethod(bcovCuePointClass, compareSel);
        if (m) {
            IMP safeCompare = imp_implementationWithBlock(^int(id self2, id other) {
                if (!other) return 0; // NSOrderedSame
                // Try to compare positions safely
                SEL posSel = sel_registerName("position");
                // Both respond to position? If not, return same
                if (!((signed char(*)(id,SEL,SEL))objc_msgSend)(self2, sel_registerName("respondsToSelector:"), posSel) ||
                    !((signed char(*)(id,SEL,SEL))objc_msgSend)(other, sel_registerName("respondsToSelector:"), posSel)) {
                    return 0;
                }
                // Just return NSOrderedSame — safe fallback
                return 0;
            });
            method_setImplementation(m, safeCompare);
            debugLog("Hooked -[BCOVCuePoint compare:] (safe wrapper)");
        }
    }

    // Neutralize IMA SDK — hook initWithSettings: to prevent JS bridge creation
    Class imaLoaderClass2 = objc_getClass("IMAAdsLoader");
    if (imaLoaderClass2) {
        Method m = class_getInstanceMethod(imaLoaderClass2, sel_registerName("initWithSettings:"));
        if (m) { method_setImplementation(m, (IMP)hooked_IMAAdsLoader_initWithSettings); debugLog("Hooked -[IMAAdsLoader initWithSettings:]"); }
        m = class_getInstanceMethod(imaLoaderClass2, sel_registerName("requestAdsWithRequest:"));
        if (m) { method_setImplementation(m, (IMP)hooked_IMAAdsLoader_requestAds); debugLog("Hooked -[IMAAdsLoader requestAdsWithRequest:]"); }
    }

    // Also hook BCOVIMASession requestAdsCuePoint: as additional safety
    Class bcovIMASessionClass = objc_getClass("BCOVIMASession");
    if (bcovIMASessionClass) {
        Method m = class_getInstanceMethod(bcovIMASessionClass, sel_registerName("requestAdsCuePoint:"));
        if (m) { method_setImplementation(m, (IMP)hooked_BCOVIMASession_requestAdsCuePoint); debugLog("Hooked -[BCOVIMASession requestAdsCuePoint:]"); }
    }

    // Add missing methods to MPMoviePlayerControllerOld (iOS 6 internal variant
    // lacks MPMediaPlayback protocol and newer MPMoviePlayerController API)
    Class mpOldClass = objc_getClass("MPMoviePlayerControllerOld");
    if (mpOldClass) {
        struct { const char *name; const char *types; IMP impl; } mpMethods[] = {
            {"prepareToPlay",                "v@:",   imp_implementationWithBlock(^(id s){})},
            {"setControlStyle:",             "v@:i",  imp_implementationWithBlock(^(id s, int v){})},
            {"controlStyle",                 "i@:",   imp_implementationWithBlock(^int(id s){ return 0; })},
            {"setShouldAutoplay:",           "v@:c",  imp_implementationWithBlock(^(id s, signed char v){})},
            {"shouldAutoplay",               "c@:",   imp_implementationWithBlock(^signed char(id s){ return 1; })},
            {"setScalingMode:",              "v@:i",  imp_implementationWithBlock(^(id s, int v){})},
            {"scalingMode",                  "i@:",   imp_implementationWithBlock(^int(id s){ return 0; })},
            {"setFullscreen:animated:",      "v@:cc", imp_implementationWithBlock(^(id s, signed char f, signed char a){})},
            {"setFullscreen:",               "v@:c",  imp_implementationWithBlock(^(id s, signed char v){})},
            {"isFullscreen",                 "c@:",   imp_implementationWithBlock(^signed char(id s){ return 0; })},
            {"setMovieSourceType:",          "v@:i",  imp_implementationWithBlock(^(id s, int v){})},
            {"movieSourceType",              "i@:",   imp_implementationWithBlock(^int(id s){ return 0; })},
            {"setAllowsAirPlay:",            "v@:c",  imp_implementationWithBlock(^(id s, signed char v){})},
            {"allowsAirPlay",                "c@:",   imp_implementationWithBlock(^signed char(id s){ return 0; })},
            {"isPreparedToPlay",             "c@:",   imp_implementationWithBlock(^signed char(id s){ return 0; })},
            {"currentPlaybackTime",          "d@:",   imp_implementationWithBlock(^double(id s){ return 0; })},
            {"setCurrentPlaybackTime:",      "v@:d",  imp_implementationWithBlock(^(id s, double v){})},
            {"currentPlaybackRate",          "f@:",   imp_implementationWithBlock(^float(id s){ return 1.0f; })},
            {"setCurrentPlaybackRate:",      "v@:f",  imp_implementationWithBlock(^(id s, float v){})},
            {"setRepeatMode:",               "v@:i",  imp_implementationWithBlock(^(id s, int v){})},
            {"repeatMode",                   "i@:",   imp_implementationWithBlock(^int(id s){ return 0; })},
            {"readyForDisplay",              "c@:",   imp_implementationWithBlock(^signed char(id s){ return 0; })},
            {"setEndPlaybackTime:",          "v@:d",  imp_implementationWithBlock(^(id s, double v){})},
            {"endPlaybackTime",              "d@:",   imp_implementationWithBlock(^double(id s){ return -1; })},
            {"setInitialPlaybackTime:",      "v@:d",  imp_implementationWithBlock(^(id s, double v){})},
            {"initialPlaybackTime",          "d@:",   imp_implementationWithBlock(^double(id s){ return -1; })},
            // view: return an empty UIView (for ad player view hierarchy)
            {"view",                         "@@:",   imp_implementationWithBlock(^id(id s){
                Class UIView = objc_getClass("UIView");
                id v = ((id(*)(Class,SEL))objc_msgSend)(UIView, sel_registerName("alloc"));
                return ((id(*)(id,SEL))objc_msgSend)(v, sel_registerName("init"));
            })},
            {"backgroundView",               "@@:",  imp_implementationWithBlock(^id(id s){ return nil; })},
            {"play",                         "v@:",   imp_implementationWithBlock(^(id s){
                debugLog("MPMoviePlayerControllerOld: play called -> posting finish notification");
                // Post finish notification so app knows "video" ended
                Class NSNotificationCenter = objc_getClass("NSNotificationCenter");
                id center = ((id(*)(Class,SEL))objc_msgSend)(NSNotificationCenter, sel_registerName("defaultCenter"));
                Class NSString = objc_getClass("NSString");
                id notifName = ((id(*)(Class,SEL,const char*))objc_msgSend)(NSString,
                    sel_registerName("stringWithUTF8String:"), "MPMoviePlayerPlaybackDidFinishNotification");
                // Post after a brief delay to let the caller finish setup
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(100000000ull)), // 0.1s
                    dispatch_get_main_queue(), ^{
                        ((void(*)(id,SEL,id,id))objc_msgSend)(center,
                            sel_registerName("postNotificationName:object:"), notifName, s);
                        debugLog("MPMoviePlayerControllerOld: finish notification posted");
                    });
            })},
            {"pause",                        "v@:",   imp_implementationWithBlock(^(id s){})},
            {"stop",                         "v@:",   imp_implementationWithBlock(^(id s){})},
            {"playbackState",                "i@:",   imp_implementationWithBlock(^int(id s){ return 0; })},
            {"loadState",                    "I@:",   imp_implementationWithBlock(^unsigned(id s){ return 0; })},
            {"duration",                     "d@:",   imp_implementationWithBlock(^double(id s){ return 0; })},
            {"timedMetadata",                "@@:",   imp_implementationWithBlock(^id(id s){ return nil; })},
            {"accessLog",                    "@@:",   imp_implementationWithBlock(^id(id s){ return nil; })},
            {"errorLog",                     "@@:",   imp_implementationWithBlock(^id(id s){ return nil; })},
            {"setUseApplicationAudioSession:", "v@:c", imp_implementationWithBlock(^(id s, signed char v){})},
            {"useApplicationAudioSession",   "c@:",   imp_implementationWithBlock(^signed char(id s){ return 1; })},
        };
        int added = 0;
        for (unsigned i = 0; i < sizeof(mpMethods)/sizeof(mpMethods[0]); i++) {
            SEL sel = sel_registerName(mpMethods[i].name);
            if (!class_getInstanceMethod(mpOldClass, sel)) {
                class_addMethod(mpOldClass, sel, mpMethods[i].impl, mpMethods[i].types);
                added++;
            }
        }
        char buf[64];
        snprintf(buf, sizeof(buf), "Added %d methods to MPMoviePlayerControllerOld", added);
        debugLog(buf);
    }

    // Hook DDLog to prevent crash in CocoaLumberjack
    // The crash is in DDLogMessage initWithMessage: which accesses nil pointers
    // on iOS 6 due to missing dispatch queue label APIs
    Class ddLogClass = objc_getClass("DDLog");
    if (ddLogClass) {
        Class metaClass = object_getClass(ddLogClass);
        Method m = class_getInstanceMethod(metaClass, sel_registerName("log:level:flag:context:file:function:line:tag:format:"));
        if (m) {
            g_original_DDLog_log = method_setImplementation(m, (IMP)hooked_DDLog_log);
            debugLog("Hooked DDLog log");
        }
    }

    Class ddLogMessageClass = objc_getClass("DDLogMessage");
    if (ddLogMessageClass) {
        Method m = class_getInstanceMethod(ddLogMessageClass,
            sel_registerName("initWithMessage:level:flag:context:file:function:line:tag:options:timestamp:"));
        if (m) {
            method_setImplementation(m, (IMP)hooked_DDLogMessage_init);
            debugLog("Hooked DDLogMessage init");
        }
    }

    // Hook objc_exception_throw at C level via MobileSubstrate's MSHookFunction
    // This catches @throw statements which don't go through ObjC message dispatch
    typedef void (*MSHookFunction_t)(void *symbol, void *replacement, void **original);
    MSHookFunction_t MSHookFunction_ptr = NULL;

    // First try RTLD_DEFAULT (already loaded)
    MSHookFunction_ptr = (MSHookFunction_t)dlsym(RTLD_DEFAULT, "MSHookFunction");
    if (MSHookFunction_ptr) {
        debugLog("Found MSHookFunction via RTLD_DEFAULT");
    } else {
        // Try loading libsubstrate directly (the actual lib, not bootstrap)
        void *ms = dlopen("/usr/lib/libsubstrate.dylib", RTLD_NOW);
        if (ms) {
            MSHookFunction_ptr = (MSHookFunction_t)dlsym(ms, "MSHookFunction");
            if (MSHookFunction_ptr) {
                debugLog("Found MSHookFunction via libsubstrate.dylib");
            } else {
                debugLog("WARNING: libsubstrate loaded but MSHookFunction not found");
                // List what IS there
                void *msh = dlsym(ms, "MSHookMessageEx");
                if (msh) debugLog("  (MSHookMessageEx IS available)");
                void *msf = dlsym(ms, "SubHookFunction");
                if (msf) debugLog("  (SubHookFunction IS available)");
            }
        } else {
            char buf[256];
            snprintf(buf, sizeof(buf), "WARNING: dlopen libsubstrate failed: %s", dlerror());
            debugLog(buf);
        }
    }

    if (MSHookFunction_ptr) {
        void *oet = dlsym(RTLD_DEFAULT, "objc_exception_throw");
        if (oet) {
            MSHookFunction_ptr(oet, (void*)my_objc_exception_throw,
                              (void**)&orig_objc_exception_throw);
            debugLog("Hooked objc_exception_throw via MSHookFunction");
        } else {
            debugLog("WARNING: objc_exception_throw not found via dlsym");
        }
    } else {
        debugLog("WARNING: MSHookFunction not available - cannot hook objc_exception_throw");
    }

    debugLog("=== Hooks complete ===");
}

// ============================================
// Late hook installer - watches for lazily-loaded classes
// Uses CFRunLoopObserver to check before each run loop iteration
// ============================================

static int lateHooksInstalled = 0;

static void installLateHooks(void) {
    if (lateHooksInstalled) return;

    Class imaEnvClass = objc_getClass("IMAEnvironmentUtils");
    Class imaLoaderClass = objc_getClass("IMAAdsLoader");
    Class bitClass = objc_getClass("BITHockeyBaseManager");

    if (!imaEnvClass && !imaLoaderClass && !bitClass) return;

    lateHooksInstalled = 1;
    debugLog("=== Installing late hooks ===");

    if (imaEnvClass) {
        Class metaClass = object_getClass(imaEnvClass);
        Method m;
        m = class_getInstanceMethod(metaClass, sel_registerName("verifyRuntimeVersion"));
        if (m) { method_setImplementation(m, (IMP)hooked_verifyRuntimeVersion); debugLog("Late: hooked verifyRuntimeVersion"); }
        m = class_getInstanceMethod(metaClass, sel_registerName("iOSVersion"));
        if (m) { method_setImplementation(m, (IMP)hooked_iOSVersion); debugLog("Late: hooked iOSVersion"); }
        m = class_getInstanceMethod(metaClass, sel_registerName("minimalRuntimeVersion"));
        if (m) { method_setImplementation(m, (IMP)hooked_minimalRuntimeVersion); debugLog("Late: hooked minimalRuntimeVersion"); }
    }

    if (imaLoaderClass) {
        Method m = class_getInstanceMethod(imaLoaderClass, sel_registerName("processVersionTooOldError"));
        if (m) { method_setImplementation(m, (IMP)hooked_processVersionTooOldError); debugLog("Late: hooked processVersionTooOldError"); }
    }

    if (bitClass) {
        Method m = class_getInstanceMethod(bitClass, sel_registerName("isPreiOS7Environment"));
        if (m) { method_setImplementation(m, (IMP)hooked_isPreiOS7Environment); debugLog("Late: hooked isPreiOS7Environment"); }
    }
    debugLog("=== Late hooks complete ===");
}

// NSTimer callback for late hooks
static void lateHookTimerFired(id self, SEL _cmd) {
    installLateHooks();
    if (lateHooksInstalled) {
        // Invalidate the timer
        ((void(*)(id,SEL))objc_msgSend)(self, sel_registerName("invalidate"));
        debugLog("Late hook timer invalidated");
    }
}

// Callback for objc class load notification
static void classLoadedCallback(Class cls, void *context) {
    const char *name = class_getName(cls);
    if (name && (
        strcmp(name, "IMAEnvironmentUtils") == 0 ||
        strcmp(name, "IMAAdsLoader") == 0 ||
        strcmp(name, "BITHockeyBaseManager") == 0)) {
        debugLog("Detected late class load, installing hooks");
        installLateHooks();
    }
}

// dyld callback for when new images are loaded
static void imageLoadedCallback(const struct mach_header *mh, intptr_t slide) {
    // Try to install late hooks every time a new image is loaded
    if (!lateHooksInstalled) {
        installLateHooks();
    }
    // Also try to install SDK hooks if not yet done
    if (!sdkHooksInstalled) {
        installSDKHooks();
    }
}

NS_ROOT_CLASS @interface _iOS7StubsHooker { Class isa; } + (void)load; @end
@implementation _iOS7StubsHooker
+ (void)load {
    const char *prog = getprogname();
    if (prog && strstr(prog, "SpringBoard")) {
        debugLog("+load (SpringBoard — skipping hooks)");
        return;
    }
    debugLog("+load");
    installHooks();
}
@end

// ============================================
// Stub base macro with correct instance sizes
// Instance sizes from iOS 8.4.1 class dump trace
// ============================================

#define SAFE_STUB_SIZED(name, size) \
NS_ROOT_CLASS @interface name { Class isa; } @end \
@implementation name \
+ (id)alloc { id obj = calloc(1, size); if(obj) object_setClass(obj, self); return obj; } \
+ (id)allocWithZone:(void*)z { return [self alloc]; } \
- (id)init { return self; } \
- (id)retain { return self; } \
- (oneway void)release {} \
- (id)autorelease { return self; } \
- (unsigned long)retainCount { return 1; } \
- (BOOL)respondsToSelector:(SEL)sel { return class_respondsToSelector(object_getClass(self), sel); } \
- (void)dealloc {} \
- (id)description { \
    Class NSString = objc_getClass("NSString"); \
    SEL fmtSel = sel_registerName("stringWithFormat:"); \
    id fmt = ((id(*)(Class,SEL,const char*))objc_msgSend)(NSString, sel_registerName("stringWithUTF8String:"), "<%s: %p>"); \
    return ((id(*)(Class,SEL,id,id))objc_msgSend)(NSString, fmtSel, fmt, self); \
} \
@end

// StoreKit classes
SAFE_STUB_SIZED(SKReceiptRefreshRequest, 16)   // real: 12, pad to 16
SAFE_STUB_SIZED(SKPayment, 8)
SAFE_STUB_SIZED(SKPaymentQueue, 8)
SAFE_STUB_SIZED(SKProductsRequest, 16)          // real: 12, pad to 16
SAFE_STUB_SIZED(SKStoreProductViewController, 448) // real: 420, pad up
SAFE_STUB_SIZED(SKStoreReviewController, 8)         // iOS 10.3+
SAFE_STUB_SIZED(SKProductStorePromotionController, 8) // iOS 11+

// AdSupport
SAFE_STUB_SIZED(ASIdentifierManager, 8)

// Social
SAFE_STUB_SIZED(SLComposeViewController, 448)

// Foundation/NSURLSession classes
SAFE_STUB_SIZED(NSURLSessionConfiguration, 192)
SAFE_STUB_SIZED(NSURLSessionTask, 232)
SAFE_STUB_SIZED(NSURLSessionDataTask, 232)
SAFE_STUB_SIZED(NSURLSessionUploadTask, 232)
SAFE_STUB_SIZED(NSURLSession, 36)

// UIKit
SAFE_STUB_SIZED(UIUserNotificationSettings, 16) // real: 12, pad to 16

// WebKit
SAFE_STUB_SIZED(WKWebViewConfiguration, 80)     // real: 76, pad to 80
SAFE_STUB_SIZED(WKWebView, 448)                 // real: 444, pad to 448

// ============================================
// SKReceiptRefreshRequest methods
// ============================================
@implementation SKReceiptRefreshRequest (M)
- (id)initWithReceiptProperties:(id)p { return self; }
- (void)start {} - (void)cancel {}
- (void)setDelegate:(id)d {} - (id)delegate { return nil; }
- (id)receiptProperties { return nil; }
@end

// ============================================
// SKPayment methods
// ============================================
@implementation SKPayment (M)
+ (id)paymentWithProduct:(id)p { return [[self alloc] init]; }
+ (id)paymentWithProductIdentifier:(id)i { return [[self alloc] init]; }
- (id)productIdentifier { return nil; }
- (long)quantity { return 1; }
- (id)applicationUsername { return nil; }
- (id)requestData { return nil; }
@end

// ============================================
// SKPaymentQueue methods
// Real: instanceSize=8, returns singleton, canMakePayments=YES
// ============================================
static id _queue = nil;
@implementation SKPaymentQueue (M)
+ (id)defaultQueue {
    if (!_queue) _queue = [[self alloc] init];
    return _queue;
}
+ (signed char)canMakePayments { return 1; } // App checks this - return YES
- (void)addPayment:(id)p {}
- (void)restoreCompletedTransactions {}
- (void)restoreCompletedTransactionsWithApplicationUsername:(id)u {}
- (void)finishTransaction:(id)t {}
- (void)addTransactionObserver:(id)o {
    debugLog("SKPaymentQueue: addTransactionObserver called");
}
- (void)removeTransactionObserver:(id)o {}
- (id)transactions {
    // Return empty NSArray
    Class NSArray = objc_getClass("NSArray");
    return ((id(*)(Class,SEL))objc_msgSend)(NSArray, sel_registerName("array"));
}
@end

// ============================================
// SKProductsRequest methods
// Real: instanceSize=12 (superclass SKRequest)
// App calls initWithProductIdentifiers: then start
// ============================================
@implementation SKProductsRequest (M)
- (id)initWithProductIdentifiers:(id)ids {
    debugLog("SKProductsRequest: initWithProductIdentifiers:");
    return self;
}
- (void)start {
    debugLog("SKProductsRequest: start (no-op on iOS 6)");
    // On real iOS, this triggers delegate callback. We just no-op.
}
- (void)cancel {}
- (void)setDelegate:(id)d {} - (id)delegate { return nil; }
@end

// ============================================
// SKStoreProductViewController methods
// ============================================
@implementation SKStoreProductViewController (M)
- (void)loadProductWithParameters:(id)p completionBlock:(void(^)(signed char, id))b {
    if (b) b(0, nil); // Report failure - store not available
}
- (void)setDelegate:(id)d {} - (id)delegate { return nil; }
@end

// ============================================
// SKStoreReviewController methods (iOS 10.3+)
// ============================================
@implementation SKStoreReviewController (M)
+ (void)requestReview {}
@end

// ============================================
// SKProductStorePromotionController methods (iOS 11+)
// ============================================
@implementation SKProductStorePromotionController (M)
+ (id)defaultController { return [[self alloc] init]; }
@end

// ============================================
// ASIdentifierManager methods (AdSupport)
// ============================================
@implementation ASIdentifierManager (M)
+ (id)sharedManager {
    static id _mgr = nil;
    if (!_mgr) _mgr = [[self alloc] init];
    return _mgr;
}
- (id)advertisingIdentifier {
    // Return a zeroed NSUUID
    Class NSUUID = objc_getClass("NSUUID");
    if (NSUUID) {
        SEL initSel = sel_registerName("initWithUUIDString:");
        id str = ((id(*)(Class,SEL,const char*))objc_msgSend)(
            objc_getClass("NSString"), sel_registerName("stringWithUTF8String:"),
            "00000000-0000-0000-0000-000000000000");
        id uuid = ((id(*)(Class,SEL))objc_msgSend)(NSUUID, sel_registerName("alloc"));
        return ((id(*)(id,SEL,id))objc_msgSend)(uuid, initSel, str);
    }
    return nil;
}
- (signed char)isAdvertisingTrackingEnabled { return 0; }
@end

// ============================================
// SLComposeViewController methods (Social)
// ============================================
@implementation SLComposeViewController (M)
+ (id)composeViewControllerForServiceType:(id)serviceType {
    return [[self alloc] init];
}
+ (signed char)isAvailableForServiceType:(id)serviceType { return 0; }
- (void)setInitialText:(id)text {}
- (void)addImage:(id)image {}
- (void)addURL:(id)url {}
- (void)setCompletionHandler:(id)handler {}
@end

// ============================================
// NSUserActivity methods (iOS 8+)
// Used by Branch SDK for Universal Links / Spotlight
// ============================================
SAFE_STUB_SIZED(NSUserActivity, 64)
@implementation NSUserActivity (M)
- (id)initWithActivityType:(id)type { return self; }
- (id)activityType { return nil; }
- (id)title { return nil; }
- (void)setTitle:(id)t {}
- (id)userInfo { return nil; }
- (void)setUserInfo:(id)d {}
- (id)webpageURL { return nil; }
- (void)setWebpageURL:(id)u {}
- (signed char)isEligibleForSearch { return 0; }
- (void)setEligibleForSearch:(signed char)v {}
- (signed char)isEligibleForHandoff { return 0; }
- (void)setEligibleForHandoff:(signed char)v {}
- (signed char)isEligibleForPublicIndexing { return 0; }
- (void)setEligibleForPublicIndexing:(signed char)v {}
- (void)becomeCurrent {}
- (void)resignCurrent {}
- (void)invalidate {}
- (void)setDelegate:(id)d {}
- (id)delegate { return nil; }
- (void)setNeedsSave:(signed char)v {}
- (void)addUserInfoEntriesFromDictionary:(id)d {}
- (id)requiredUserInfoKeys { return nil; }
- (void)setRequiredUserInfoKeys:(id)k {}
- (id)keywords { return nil; }
- (void)setKeywords:(id)k {}
- (id)contentAttributeSet { return nil; }
- (void)setContentAttributeSet:(id)a {}
@end

// ============================================
// NSURLSessionConfiguration methods
// Real: instanceSize=192
// ============================================
@implementation NSURLSessionConfiguration (M)
+ (id)defaultSessionConfiguration {
    debugLog("NSURLSessionConfiguration: defaultSessionConfiguration");
    return [[self alloc] init];
}
+ (id)ephemeralSessionConfiguration { return [[self alloc] init]; }
+ (id)backgroundSessionConfiguration:(id)i { return [[self alloc] init]; }
+ (id)backgroundSessionConfigurationWithIdentifier:(id)i { return [[self alloc] init]; }
@end

// ============================================
// NSURLSessionTask methods
// Real: instanceSize=232
// ============================================
@implementation NSURLSessionTask (M)
- (void)resume {
    debugLog("NSURLSessionTask: resume (no-op)");
}
- (void)suspend {}
- (void)cancel {}
- (unsigned int)taskIdentifier { return 0; }
- (id)originalRequest { return nil; }
- (id)currentRequest { return nil; }
- (id)response { return nil; }
- (id)error { return nil; }
- (int)state { return 3; } // NSURLSessionTaskStateCompleted
- (long long)countOfBytesReceived { return 0; }
- (long long)countOfBytesSent { return 0; }
- (long long)countOfBytesExpectedToSend { return -1; }
- (long long)countOfBytesExpectedToReceive { return -1; }
- (id)taskDescription { return nil; }
- (void)setTaskDescription:(id)d {}
@end

@implementation NSURLSessionDataTask (M)
- (void)resume {
    debugLog("NSURLSessionDataTask: resume (no-op)");
}
- (void)suspend {} - (void)cancel {}
@end

@implementation NSURLSessionUploadTask (M)
- (void)resume {
    debugLog("NSURLSessionUploadTask: resume (no-op)");
}
- (void)suspend {} - (void)cancel {}
@end

// ============================================
// NSURLSession methods
// Real: instanceSize=36
// App calls: sharedSession, sessionWithConfiguration:,
//            sessionWithConfiguration:delegate:delegateQueue:
//            then creates data/upload tasks and calls resume
// ============================================
static id _session = nil;
@implementation NSURLSession (M)
+ (id)sharedSession {
    if (!_session) _session = [[self alloc] init];
    return _session;
}
+ (id)sessionWithConfiguration:(id)c {
    return [[self alloc] init];
}
+ (id)sessionWithConfiguration:(id)c delegate:(id)d delegateQueue:(id)q {
    return [[self alloc] init];
}
- (id)configuration {
    return ((id(*)(Class,SEL))objc_msgSend)(
        objc_getClass("NSURLSessionConfiguration"),
        sel_registerName("defaultSessionConfiguration"));
}
- (id)dataTaskWithRequest:(id)r {
    return [[objc_getClass("NSURLSessionDataTask") alloc] init];
}
- (id)dataTaskWithURL:(id)u {
    return [[objc_getClass("NSURLSessionDataTask") alloc] init];
}
- (id)dataTaskWithRequest:(id)r completionHandler:(void(^)(id,id,id))h {
    id task = [self dataTaskWithRequest:r];
    // Call handler with nil data, nil response, nil error
    // Do it asynchronously to avoid blocking
    if (h) {
        debugLog("NSURLSession: dataTaskWithRequest:completionHandler: - calling handler with nil");
        h(nil, nil, nil);
    }
    return task;
}
- (id)dataTaskWithURL:(id)u completionHandler:(void(^)(id,id,id))h {
    id task = [self dataTaskWithURL:u];
    if (h) h(nil, nil, nil);
    return task;
}
- (id)uploadTaskWithRequest:(id)r fromData:(id)d {
    return [[objc_getClass("NSURLSessionUploadTask") alloc] init];
}
- (id)uploadTaskWithRequest:(id)r fromFile:(id)f {
    return [[objc_getClass("NSURLSessionUploadTask") alloc] init];
}
- (id)uploadTaskWithRequest:(id)r fromData:(id)d completionHandler:(void(^)(id,id,id))h {
    id task = [self uploadTaskWithRequest:r fromData:d];
    if (h) h(nil, nil, nil);
    return task;
}
- (id)uploadTaskWithRequest:(id)r fromFile:(id)f completionHandler:(void(^)(id,id,id))h {
    id task = [self uploadTaskWithRequest:r fromFile:f];
    if (h) h(nil, nil, nil);
    return task;
}
- (void)invalidateAndCancel {}
- (void)finishTasksAndInvalidate {}
- (id)delegate { return nil; }
- (id)delegateQueue { return nil; }
@end

// ============================================
// UIUserNotificationSettings methods
// ============================================
@implementation UIUserNotificationSettings (M)
+ (id)settingsForTypes:(unsigned long)types categories:(id)cats {
    return [[self alloc] init];
}
- (unsigned long)types { return 0; }
- (id)categories { return nil; }
@end

// ============================================
// WKWebViewConfiguration methods
// ============================================
@implementation WKWebViewConfiguration (M)
- (id)preferences { return nil; }
- (void)setPreferences:(id)p {}
- (id)userContentController { return nil; }
- (void)setUserContentController:(id)c {}
- (id)processPool { return nil; }
- (void)setProcessPool:(id)p {}
@end

// ============================================
// WKWebView methods
// ============================================
@implementation WKWebView (M)
- (id)initWithFrame:(struct{float x,y,w,h;})frame configuration:(id)config { return self; }
- (id)loadRequest:(id)req { return nil; }
- (id)loadHTMLString:(id)str baseURL:(id)url { return nil; }
- (id)title { return nil; }
- (id)URL { return nil; }
- (signed char)isLoading { return 0; }
- (signed char)canGoBack { return 0; }
- (signed char)canGoForward { return 0; }
- (void)stopLoading {}
- (void)setNavigationDelegate:(id)d {}
- (void)setUIDelegate:(id)d {}
@end

// ============================================
// Missing math functions (added in later iOS versions)
// __sincosf_stret and __sincos_stret compute sin+cos simultaneously
// These are compiler-generated calls that don't exist in iOS 6 libSystem
// ============================================

#include <math.h>

struct __sincosf_stret_result { float __sinval; float __cosval; };
struct __sincos_stret_result { double __sinval; double __cosval; };

__attribute__((visibility("default")))
struct __sincosf_stret_result __sincosf_stret(float x) {
    struct __sincosf_stret_result r;
    r.__sinval = sinf(x);
    r.__cosval = cosf(x);
    return r;
}

__attribute__((visibility("default")))
struct __sincos_stret_result __sincos_stret(double x) {
    struct __sincos_stret_result r;
    r.__sinval = sin(x);
    r.__cosval = cos(x);
    return r;
}

// ============================================
// Exported symbols
// ============================================
const char *SKErrorDomain = "SKErrorDomain";
const char *SKStoreProductParameterITunesItemIdentifier = "SKStoreProductParameterITunesItemIdentifier";

// ============================================
// iOS 7+ constants missing on iOS 6
// Our dylib re-exports UIKit/CoreTelephony, so dyld finds these at the
// correct library ordinal without needing flat namespace.
// ============================================

// UIKit activity types (iOS 7+)
__attribute__((visibility("default"))) id UIActivityTypeAddToReadingList = @"com.apple.UIKit.activity.AddToReadingList";
__attribute__((visibility("default"))) id UIActivityTypePostToFlickr    = @"com.apple.UIKit.activity.PostToFlickr";
__attribute__((visibility("default"))) id UIActivityTypePostToVimeo     = @"com.apple.UIKit.activity.PostToVimeo";
__attribute__((visibility("default"))) id UIActivityTypePostToTencentWeibo = @"com.apple.UIKit.activity.TencentWeibo";
__attribute__((visibility("default"))) id UIActivityTypeAirDrop         = @"com.apple.UIKit.activity.AirDrop";
// iOS 9+
__attribute__((visibility("default"))) id UIActivityTypeOpenInIBooks    = @"com.apple.UIKit.activity.OpenInIBooks";

// UIKit launch options (iOS 8+)
__attribute__((visibility("default"))) id UIApplicationLaunchOptionsUserActivityDictionaryKey = @"UIApplicationLaunchOptionsUserActivityDictionaryKey";
__attribute__((visibility("default"))) id UIApplicationLaunchOptionsUserActivityTypeKey = @"UIApplicationLaunchOptionsUserActivityTypeKey";

// Foundation user activity (iOS 8+)
__attribute__((visibility("default"))) id NSUserActivityTypeBrowsingWeb = @"NSUserActivityTypeBrowsingWeb";

// CoreTelephony radio access technology constants (iOS 7+)
__attribute__((visibility("default"))) id CTRadioAccessTechnologyGPRS          = @"CTRadioAccessTechnologyGPRS";
__attribute__((visibility("default"))) id CTRadioAccessTechnologyEdge          = @"CTRadioAccessTechnologyEdge";
__attribute__((visibility("default"))) id CTRadioAccessTechnologyWCDMA         = @"CTRadioAccessTechnologyWCDMA";
__attribute__((visibility("default"))) id CTRadioAccessTechnologyHSDPA         = @"CTRadioAccessTechnologyHSDPA";
__attribute__((visibility("default"))) id CTRadioAccessTechnologyHSUPA         = @"CTRadioAccessTechnologyHSUPA";
__attribute__((visibility("default"))) id CTRadioAccessTechnologyCDMA1x        = @"CTRadioAccessTechnologyCDMA1x";
__attribute__((visibility("default"))) id CTRadioAccessTechnologyCDMAEVDORev0  = @"CTRadioAccessTechnologyCDMAEVDORev0";
__attribute__((visibility("default"))) id CTRadioAccessTechnologyCDMAEVDORevA  = @"CTRadioAccessTechnologyCDMAEVDORevA";
__attribute__((visibility("default"))) id CTRadioAccessTechnologyCDMAEVDORevB  = @"CTRadioAccessTechnologyCDMAEVDORevB";
__attribute__((visibility("default"))) id CTRadioAccessTechnologyeHRPD         = @"CTRadioAccessTechnologyeHRPD";
__attribute__((visibility("default"))) id CTRadioAccessTechnologyLTE           = @"CTRadioAccessTechnologyLTE";
__attribute__((visibility("default"))) id CTRadioAccessTechnologyDidChangeNotification = @"CTRadioAccessTechnologyDidChangeNotification";

// ============================================
// Mini-fishhook: Rebind lazy symbol pointers
// Patches the __DATA,__la_symbol_ptr section to redirect missing symbols
// ============================================
#include <mach-o/nlist.h>

static void rebindSymbolsInImage(const struct mach_header *header, intptr_t slide) {
    // Only patch the main binary (filetype MH_EXECUTE = 2)
    if (header->filetype != 2) return;

    debugLog("fishhook: scanning main binary");

    // Walk load commands to find: SYMTAB, DYSYMTAB, __LINKEDIT, __DATA
    const struct load_command *cmd = (const struct load_command *)((const uint8_t *)header + sizeof(struct mach_header));
    const struct symtab_command *symtab_cmd = NULL;
    const struct dysymtab_command *dysymtab_cmd = NULL;
    const struct segment_command *linkedit_seg = NULL;
    const struct segment_command *data_seg = NULL;

    for (uint32_t i = 0; i < header->ncmds; i++) {
        if (cmd->cmd == LC_SYMTAB) {
            symtab_cmd = (const struct symtab_command *)cmd;
        } else if (cmd->cmd == LC_DYSYMTAB) {
            dysymtab_cmd = (const struct dysymtab_command *)cmd;
        } else if (cmd->cmd == LC_SEGMENT) {
            const struct segment_command *seg = (const struct segment_command *)cmd;
            if (strcmp(seg->segname, "__DATA") == 0) {
                data_seg = seg;
            } else if (strcmp(seg->segname, "__LINKEDIT") == 0) {
                linkedit_seg = seg;
            }
        }
        cmd = (const struct load_command *)((const uint8_t *)cmd + cmd->cmdsize);
    }

    if (!symtab_cmd || !dysymtab_cmd || !data_seg || !linkedit_seg) {
        debugLog("fishhook: missing required load commands");
        return;
    }

    // Calculate linkedit base for in-memory access
    // File offsets in SYMTAB/DYSYMTAB are relative to the file start
    // In memory, __LINKEDIT is mapped at (slide + vmaddr)
    // So: linkedit_base = slide + linkedit_vmaddr - linkedit_fileoff
    uintptr_t linkedit_base = (uintptr_t)slide + linkedit_seg->vmaddr - linkedit_seg->fileoff;

    const struct nlist *symtab = (const struct nlist *)(linkedit_base + symtab_cmd->symoff);
    const char *strtab = (const char *)(linkedit_base + symtab_cmd->stroff);
    const uint32_t *indirect_symtab = (const uint32_t *)(linkedit_base + dysymtab_cmd->indirectsymoff);

    int rebound = 0;

    // Walk sections in __DATA segment
    const struct section *sections = (const struct section *)((const uint8_t *)data_seg + sizeof(struct segment_command));
    for (uint32_t i = 0; i < data_seg->nsects; i++) {
        const struct section *sect = &sections[i];
        uint32_t type = sect->flags & SECTION_TYPE;

        // Only patch lazy and non-lazy symbol pointer sections
        if (type != S_LAZY_SYMBOL_POINTERS && type != S_NON_LAZY_SYMBOL_POINTERS)
            continue;

        uint32_t npointers = sect->size / sizeof(void *);
        void **pointers = (void **)(sect->addr + slide);
        uint32_t indirect_offset = sect->reserved1;

        for (uint32_t j = 0; j < npointers; j++) {
            uint32_t symtab_index = indirect_symtab[indirect_offset + j];
            if (symtab_index == 0x80000000 || // INDIRECT_SYMBOL_ABS
                symtab_index == 0x40000000)   // INDIRECT_SYMBOL_LOCAL
                continue;
            if (symtab_index >= symtab_cmd->nsyms) continue; // bounds check

            uint32_t stroff = symtab[symtab_index].n_un.n_strx;
            if (stroff >= symtab_cmd->strsize) continue; // bounds check
            const char *sym_name = strtab + stroff;

            if (strcmp(sym_name, "___sincosf_stret") == 0) {
                char buf[128];
                snprintf(buf, sizeof(buf), "fishhook: rebinding ___sincosf_stret at %p -> %p",
                        (void*)&pointers[j], (void*)__sincosf_stret);
                debugLog(buf);
                pointers[j] = (void *)__sincosf_stret;
                rebound++;
            } else if (strcmp(sym_name, "___sincos_stret") == 0) {
                debugLog("fishhook: rebinding ___sincos_stret");
                pointers[j] = (void *)__sincos_stret;
                rebound++;
            }
        }
    }

    char buf[64];
    snprintf(buf, sizeof(buf), "fishhook: rebound %d symbols", rebound);
    debugLog(buf);
}

// ============================================
// SpringBoard patcher — patches CTRM binary on first launch
// ============================================

// Mach-O constants (matching patch_binary.c)
#define PB_MH_MAGIC      0xfeedface
#define PB_FAT_MAGIC     0xbebafeca
#define PB_CPU_TYPE_ARM   12
#define PB_CPU_SUBTYPE_ARM_V7  9
#define PB_LC_LOAD_DYLIB  0xc

static uint32_t pb_swap32(uint32_t v) {
    return ((v & 0xFF) << 24) | ((v & 0xFF00) << 8) |
           ((v & 0xFF0000) >> 8) | ((v & 0xFF000000) >> 24);
}

static const char *REPLACEMENT_DYLIB = "/usr/lib/iOS7Stubs.dylib";

static const char *CTRM_BUNDLE_NAMES[] = {
    "ctrm.premium", "ctrm.release", "ctrm"
};
#define NUM_BUNDLE_NAMES (sizeof(CTRM_BUNDLE_NAMES) / sizeof(CTRM_BUNDLE_NAMES[0]))

static char *findCTRMBinary(void) {
    static char path[512];
    DIR *d = opendir("/var/mobile/Applications");
    if (!d) { debugLog("SB: cannot open /var/mobile/Applications"); return NULL; }

    struct dirent *ent;
    while ((ent = readdir(d)) != NULL) {
        if (ent->d_name[0] == '.') continue;
        for (unsigned i = 0; i < NUM_BUNDLE_NAMES; i++) {
            snprintf(path, sizeof(path),
                     "/var/mobile/Applications/%s/%s.app/%s",
                     ent->d_name, CTRM_BUNDLE_NAMES[i], CTRM_BUNDLE_NAMES[i]);
            if (access(path, F_OK) == 0) {
                closedir(d);
                char buf[256];
                snprintf(buf, sizeof(buf), "SB: found binary (%s)", CTRM_BUNDLE_NAMES[i]);
                debugLog(buf);
                return path;
            }
        }
    }
    closedir(d);
    debugLog("SB: CTRM binary not found");
    return NULL;
}

// Frameworks to redirect through our stubs dylib.
// Category A: dylib missing from disk AND shared cache on iOS 6
// Category B: present on iOS 6 but missing iOS 7+ symbols — our dylib
//             re-exports the real framework and adds the missing symbols
// NOTE: Accounts, AdSupport, Social are in the iOS 6 dyld shared cache
//       and DO NOT need redirection. Redirecting them breaks ordinal binding.
static const char *REDIRECT_FRAMEWORKS[] = {
    // Category A: truly absent (StoreKit dylib not loadable; WebKit added in iOS 8)
    "StoreKit", "WebKit",
    // Category B: present but need iOS 7+ symbol additions (re-exported)
    "UIKit", "CoreTelephony"
};
#define NUM_REDIRECT_FRAMEWORKS (sizeof(REDIRECT_FRAMEWORKS) / sizeof(REDIRECT_FRAMEWORKS[0]))

static int isRedirectFramework(const char *dylib_path) {
    for (unsigned i = 0; i < NUM_REDIRECT_FRAMEWORKS; i++) {
        if (strstr(dylib_path, REDIRECT_FRAMEWORKS[i])) return 1;
    }
    return 0;
}

static int ctrmBinaryNeedsPatching(const char *path) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return 0;

    struct stat st;
    if (fstat(fd, &st) < 0) { close(fd); return 0; }

    uint8_t *data = mmap(NULL, st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (data == MAP_FAILED) return 0;

    // Find the armv7 slice
    uint32_t magic = *(uint32_t *)data;
    uint8_t *slice = NULL;

    if (magic == PB_FAT_MAGIC) {
        uint32_t narch = pb_swap32(*(uint32_t *)(data + 4));
        uint8_t *arch_ptr = data + 8;
        for (uint32_t i = 0; i < narch; i++) {
            uint32_t cputype = pb_swap32(*(uint32_t *)(arch_ptr));
            uint32_t cpusubtype = pb_swap32(*(uint32_t *)(arch_ptr + 4));
            uint32_t offset = pb_swap32(*(uint32_t *)(arch_ptr + 8));
            if (cputype == PB_CPU_TYPE_ARM && (cpusubtype & 0xFF) == PB_CPU_SUBTYPE_ARM_V7) {
                slice = data + offset;
                break;
            }
            arch_ptr += 20; // sizeof(fat_arch)
        }
    } else if (magic == PB_MH_MAGIC) {
        slice = data;
    }

    int needs = 0;
    if (slice && *(uint32_t *)slice == PB_MH_MAGIC) {
        uint32_t ncmds = *(uint32_t *)(slice + 16); // mach_header.ncmds
        uint8_t *cmd = slice + 28; // sizeof(mach_header)
        for (uint32_t i = 0; i < ncmds; i++) {
            uint32_t cmd_type = *(uint32_t *)cmd;
            uint32_t cmdsize = *(uint32_t *)(cmd + 4);
            if (cmd_type == PB_LC_LOAD_DYLIB) {
                uint32_t name_off = *(uint32_t *)(cmd + 8);
                const char *name = (const char *)(cmd + name_off);
                if (isRedirectFramework(name)) { needs = 1; break; }
            }
            cmd += cmdsize;
        }
    }

    munmap(data, st.st_size);
    return needs;
}

static int patchCTRMBinaryOnDisk(const char *path) {
    debugLog("SB: patching binary...");

    // Back up original
    char bak[520];
    snprintf(bak, sizeof(bak), "%s.bak", path);
    if (access(bak, F_OK) != 0) {
        // No backup yet — create one by copying
        int src = open(path, O_RDONLY);
        if (src < 0) { debugLog("SB: cannot open binary for backup"); return -1; }
        int dst = open(bak, O_WRONLY | O_CREAT | O_TRUNC, 0755);
        if (dst < 0) { close(src); debugLog("SB: cannot create backup"); return -1; }
        char buf[4096];
        ssize_t n;
        while ((n = read(src, buf, sizeof(buf))) > 0) write(dst, buf, n);
        close(src);
        close(dst);
        debugLog("SB: backup created");
    }

    int fd = open(path, O_RDWR);
    if (fd < 0) { debugLog("SB: cannot open binary for patching"); return -1; }

    struct stat st;
    if (fstat(fd, &st) < 0) { close(fd); return -1; }

    uint8_t *data = mmap(NULL, st.st_size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (data == MAP_FAILED) { debugLog("SB: mmap failed"); return -1; }

    // Find armv7 slice
    uint32_t magic = *(uint32_t *)data;
    uint8_t *slice = NULL;

    if (magic == PB_FAT_MAGIC) {
        uint32_t narch = pb_swap32(*(uint32_t *)(data + 4));
        uint8_t *arch_ptr = data + 8;
        for (uint32_t i = 0; i < narch; i++) {
            uint32_t cputype = pb_swap32(*(uint32_t *)(arch_ptr));
            uint32_t cpusubtype = pb_swap32(*(uint32_t *)(arch_ptr + 4));
            uint32_t offset = pb_swap32(*(uint32_t *)(arch_ptr + 8));
            if (cputype == PB_CPU_TYPE_ARM && (cpusubtype & 0xFF) == PB_CPU_SUBTYPE_ARM_V7) {
                slice = data + offset;
                break;
            }
            arch_ptr += 20;
        }
    } else if (magic == PB_MH_MAGIC) {
        slice = data;
    }

    int patched = 0;
    if (slice && *(uint32_t *)slice == PB_MH_MAGIC) {
        uint32_t ncmds = *(uint32_t *)(slice + 16);
        uint8_t *cmd = slice + 28;
        for (uint32_t i = 0; i < ncmds; i++) {
            uint32_t cmd_type = *(uint32_t *)cmd;
            uint32_t cmdsize = *(uint32_t *)(cmd + 4);
            if (cmd_type == PB_LC_LOAD_DYLIB) {
                uint32_t name_off = *(uint32_t *)(cmd + 8);
                char *name = (char *)(cmd + name_off);
                if (isRedirectFramework(name)) {
                    uint32_t name_space = cmdsize - name_off;
                    uint32_t new_len = strlen(REPLACEMENT_DYLIB) + 1;
                    if (new_len <= name_space) {
                        char logbuf[256];
                        snprintf(logbuf, sizeof(logbuf), "SB: patching %s -> %s", name, REPLACEMENT_DYLIB);
                        debugLog(logbuf);
                        memset(name, 0, name_space);
                        memcpy(name, REPLACEMENT_DYLIB, new_len);
                        patched++;
                    } else {
                        debugLog("SB: replacement path too long!");
                    }
                }
            }
            cmd += cmdsize;
        }
    }
    int result = patched > 0 ? 0 : -1;
    if (patched > 0) {
        char logbuf[64];
        snprintf(logbuf, sizeof(logbuf), "SB: patched %d LC_LOAD_DYLIB entries", patched);
        debugLog(logbuf);
    }

    msync(data, st.st_size, MS_SYNC);
    munmap(data, st.st_size);

    if (result == 0) {
        // Re-sign with ldid
        char cmd_buf[600];
        snprintf(cmd_buf, sizeof(cmd_buf), "ldid -S '%s'", path);
        system(cmd_buf);
        debugLog("SB: binary re-signed");
    }
    return result;
}

// SpringBoard hook: intercept app launches
static IMP g_original_SB_launch = NULL;

static void hooked_SB_launch(id self, SEL _cmd) {
    // Get the app's bundle identifier
    SEL bundleIdSel = sel_registerName("leafIdentifier");
    id bundleId = ((id(*)(id,SEL))objc_msgSend)(self, bundleIdSel);
    if (!bundleId) bundleId = ((id(*)(id,SEL))objc_msgSend)(self, sel_registerName("applicationBundleID"));

    const char *bid = bundleId ? ((const char*(*)(id,SEL))objc_msgSend)(bundleId, sel_registerName("UTF8String")) : "";

    if (bid && strcmp(bid, "com.zeptolab.ctrm") == 0) {
        debugLog("SB: CTRM launch detected");
        char *binary = findCTRMBinary();
        if (binary && ctrmBinaryNeedsPatching(binary)) {
            debugLog("SB: binary needs patching — patching now");
            patchCTRMBinaryOnDisk(binary);
        } else if (binary) {
            debugLog("SB: binary already patched");
        }
    }

    // Call original
    if (g_original_SB_launch) {
        ((void(*)(id,SEL))g_original_SB_launch)(self, _cmd);
    }
}

static void installSpringBoardHook(void) {
    debugLog("SB: installing SpringBoard launch hook");
    Class iconClass = objc_getClass("SBApplicationIcon");
    if (!iconClass) iconClass = objc_getClass("SBIconView");
    if (iconClass) {
        SEL launchSel = sel_registerName("launch");
        Method m = class_getInstanceMethod(iconClass, launchSel);
        if (m) {
            g_original_SB_launch = method_setImplementation(m, (IMP)hooked_SB_launch);
            debugLog("SB: hooked launch on SBApplicationIcon/SBIconView");
        } else {
            // Try SBIconController
            Class ctrlClass = objc_getClass("SBIconController");
            if (ctrlClass) {
                SEL openSel = sel_registerName("_launchIcon:");
                m = class_getInstanceMethod(ctrlClass, openSel);
                if (m) {
                    g_original_SB_launch = method_setImplementation(m, (IMP)hooked_SB_launch);
                    debugLog("SB: hooked _launchIcon: on SBIconController");
                }
            }
        }
    }
    if (!g_original_SB_launch) {
        debugLog("SB: WARNING — could not hook any launch method");
    }
}

__attribute__((constructor(1))) static void earlyInit(void) {
    const char *prog = getprogname();
    int inSpringBoard = (prog && strstr(prog, "SpringBoard"));

    if (inSpringBoard) {
        debugLog("=== iOS7Stubs loaded into SpringBoard ===");
        installSpringBoardHook();
        return; // Do NOT install CTRM hooks in SpringBoard
    }

    debugLog("constructor");
    installHooks();

    // Rebind missing math symbols in main binary BEFORE they're lazily resolved
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const struct mach_header *mh = _dyld_get_image_header(i);
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        rebindSymbolsInImage(mh, slide);
    }

    // Register dyld callback for late-loading images (IMA SDK, etc.)
    _dyld_register_func_for_add_image(imageLoadedCallback);
    debugLog("Registered dyld image callback");
}
