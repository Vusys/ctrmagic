// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Vusys
//
// iOS7Stubs - v10: Multi-version support, SDK neutralization, IMA/BCOV hooks
//
// iOS 6 compatibility shim for Cut the Rope: Magic (CTRM).
// This single file serves THREE roles depending on who loads it:
//
// 1. SPRINGBOARD PATCHER (/Library/MobileSubstrate/DynamicLibraries/iOS7Stubs.dylib)
//    MobileSubstrate injects this into SpringBoard. When the user taps the CTRM
//    icon, we intercept the launch, rewrite the app binary's LC_LOAD_DYLIB entries
//    to point to our stubs dylib, back up the original, and re-sign with ldid —
//    all before the app process starts.
//
// 2. RUNTIME HOOKS (/Library/MobileSubstrate/DynamicLibraries/iOS7Stubs.dylib)
//    MobileSubstrate also injects this into the CTRM process itself. Here we
//    install method swizzles and C-level hooks that fix runtime crashes: version
//    spoofing, SDK neutralization, exception suppression, missing method stubs.
//
// 3. STUB LIBRARY (/usr/lib/iOS7Stubs.dylib)
//    dyld loads this as the replacement for patched framework references. It
//    provides stub classes (StoreKit, NSURLSession, WKWebView, etc.) and exports
//    missing symbols. Uses LC_REEXPORT_DYLIB to re-export UIKit and CoreTelephony
//    so their existing symbols still resolve while adding iOS 7+ constants.
//
// Both copies on disk are the same file — MobileSubstrate loads one for hooks,
// dyld loads the other for stub symbol resolution.
//
// Development history (see git log for full details):
//   v7  (6673bac) - Initial: version spoofing, StoreKit/NSURLSession/WKWebView stubs
//   v9  (acd2aaa) - Exception hooks, fishhook for __sincosf_stret, DDLog crash fix,
//                    NSBundle appStoreReceiptURL, beginBackgroundTaskWithName
//   v9+ (d15de36) - SpringBoard auto-patcher (patch-on-first-launch)
//   v9+ (dcae8ce) - Fix FAT magic endianness, dylib compatibility_version, SB guard
//   v9+ (71247c2) - Multi-version support (ctrm.premium/ctrm.release/ctrm),
//                    AdSupport/Social stubs, patch all missing frameworks
//   v10 (c4fc50d) - UIKit/CoreTelephony re-export, OneSignal/Branch neutralization,
//                    MPMoviePlayerControllerOld methods, NSUserActivity, iOS 7+ constants
//   v10 (b616ab2) - Remove Accounts/AdSupport/Social from redirect list (broke ordinal
//                    binding), IMA/BCOV ad hooks, BCOVCuePoint safe wrapper
//
// Tested on: iPad 2 (iOS 6.1.3), iPad 4 (iOS 6.1.3, tethered boot)
// Versions:  v1.0.0 fully playable, v1.1.0-v1.4.2 launch (menus work, gameplay
//            freezes), v1.5.0+ untested, v1.9.0+ not patchable (arm64 only)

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

// Debug log — appends to /tmp/ios7stubs_debug.log on the device.
// Read with: cat /tmp/ios7stubs_debug.log
// Clear with: rm /tmp/ios7stubs_debug.log
static void debugLog(const char *msg) {
    FILE *f = fopen("/tmp/ios7stubs_debug.log", "a");
    if (f) { fprintf(f, "%s\n", msg); fclose(f); }
}

// ============================================
// Version spoofing hooks
// ============================================
// CTRM and its embedded SDKs check [[UIDevice currentDevice] systemVersion]
// and refuse to run on anything below iOS 7. We return "7.1.2" to pass these
// checks. The string is retained 3 extra times to ensure it survives any
// autorelease pools — it's a global singleton returned on every call.
//
// Additional version checks hooked:
//   - IMAEnvironmentUtils: verifyRuntimeVersion, iOSVersion, minimalRuntimeVersion
//     (Google IMA ad SDK checks OS version before loading ads)
//   - IMAAdsLoader: processVersionTooOldError (IMA error handler we suppress)
//   - BITHockeyBaseManager: isPreiOS7Environment (HockeyApp crash reporter)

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
        // Retain multiple times — this string is a global singleton returned on
        // every systemVersion call, so it must never be deallocated.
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
// The IMA ad SDK throws NSExceptions when it detects an unsupported iOS version
// or when its WKWebView JS bridge fails. These exceptions are thrown via both
// ObjC method dispatch (+raise:format:, -raise) and C-level @throw.
// We intercept all three paths and suppress IMA-related exceptions while
// letting other exceptions through to preserve normal crash reporting.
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
// ============================================
// The ObjC method hooks above only catch exceptions raised via
// +[NSException raise:format:] or -[NSException raise]. But @throw
// statements compile to a direct call to objc_exception_throw(), which
// bypasses ObjC method dispatch entirely. The IMA SDK uses @throw in
// some code paths, so we need a C-level hook via MSHookFunction
// (MobileSubstrate's function-pointer-level hooking, similar to fishhook
// but works on non-lazy symbols in the dyld shared cache).
//
// When we suppress an exception, we can't just "return" because
// objc_exception_throw is __attribute__((noreturn)). Instead we call
// pthread_exit(NULL) to kill just the current thread. This is only safe
// on background threads — on the main thread it would terminate the app.

typedef void (*objc_exception_throw_t)(id exception);
static objc_exception_throw_t orig_objc_exception_throw = NULL;

static void my_objc_exception_throw(id exception) {
    // Raw write() instead of debugLog() — survives even if fopen crashes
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
// IMA/Brightcove ad loading — neutralize entirely (added in b616ab2)
// ============================================
// CTRM uses the Google IMA SDK + Brightcove player for video ads.
// The IMA SDK creates a WKWebView-based JavaScript bridge to communicate
// with ad servers. On iOS 6, our WKWebView stub is a no-op shell — it
// doesn't actually render or execute JS. The bridge initialization is
// async: IMA loads JS into WKWebView and waits for a "ready" callback
// that never fires. This causes the SDK to hang indefinitely.
//
// Critically, the SDK waits for bridge readiness BEFORE ever calling
// requestAdsWithRequest:, so hooking that method alone is insufficient —
// the app hangs before it gets there.
//
// Fix: hook IMAAdsLoader initWithSettings: to skip the original init
// entirely (no bridge creation), then schedule a deferred failure
// notification to the delegate via dispatch_after. The deferral is
// necessary because the delegate is set AFTER init returns.
//
// The BCOVIMASession requestAdsCuePoint: and IMAAdsLoader
// requestAdsWithRequest: hooks are additional safety nets — they
// immediately notify the delegate of failure if somehow reached.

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
// Branch SDK + OneSignal neutralization (added in c4fc50d)
// ============================================
// CTRM embeds the Branch.io deep linking SDK and OneSignal push notification
// SDK. Both use iOS 7+/8+ CoreFoundation APIs that don't exist on iOS 6.
//
// The crash chain on iOS 6 (from crash log analysis):
//   App launch → ThirdPartyHelper → OneSignal initWithLaunchOptions:
//   → OneSignalTrackIAP +[canTrack] → CoreFoundation SIGTRAP
//
// The SIGTRAP is a CoreFoundation trap instruction hit when calling an API
// that was added in iOS 7 (likely related to CF property list or notification
// internals). Since we can't patch CoreFoundation itself, we prevent the
// SDKs from initializing at all.
//
// Branch: +[Branch getInstance] → return nil (prevents all Branch activity)
// OneSignal: all init variants → no-op, +[OneSignalTrackIAP canTrack] → NO
//            +[OneSignal defaultClient] → nil
//
// These classes are loaded lazily (not at launch), so we also hook them via
// the dyld image-loaded callback (imageLoadedCallback) to catch late loading.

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

// DDLog hooks — CocoaLumberjack logging framework crash prevention
// CocoaLumberjack's DDLogMessage init calls dispatch_queue_get_label() or
// similar GCD APIs that return unexpected values on iOS 6 (the dispatch
// queue label API was enhanced in iOS 7). The crash manifests in
// DDLogMessage's initWithMessage: during string formatting with nil pointers.
// Fix: suppress all DDLog messages (no-op the class method) and bypass
// DDLogMessage init entirely. This disables in-app logging but prevents crashes.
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
// The app calls this to find the App Store purchase receipt for receipt
// validation. The method doesn't exist on iOS 6 — calling it would crash
// with "unrecognized selector". We return nil (no receipt available).
static id stub_appStoreReceiptURL(id self, SEL _cmd) {
    debugLog("NSBundle appStoreReceiptURL -> nil");
    return nil;
}

// Stub for -[UIApplication beginBackgroundTaskWithName:expirationHandler:] (iOS 7+)
// iOS 7 added a name parameter for debugging background tasks. iOS 6 only has
// beginBackgroundTaskWithExpirationHandler:. We forward to the iOS 6 variant,
// dropping the name parameter.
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

    // Hook BCOVCuePoint compare: — Brightcove video SDK crash fix (b616ab2)
    // When we removed Accounts/AdSupport/Social from the framework redirect list
    // (because they exist in the iOS 6 dyld shared cache and redirecting them broke
    // ordinal symbol binding), the Brightcove SDK started crashing in BCOVCuePoint
    // compare: with a nil or invalid-type argument. The original compare: doesn't
    // check for nil. Our safe wrapper returns NSOrderedSame (0) for any edge case.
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

    // Add missing methods to MPMoviePlayerControllerOld (added in c4fc50d)
    // iOS 6 has an internal class MPMoviePlayerControllerOld that lacks the
    // MPMediaPlayback protocol methods and modern MPMoviePlayerController API.
    // The Brightcove/IMA ad player tries to call methods like prepareToPlay,
    // setControlStyle:, play, view, etc. on this class, causing "unrecognized
    // selector" crashes. We dynamically add 33+ stub methods.
    //
    // The "play" method is special: instead of actually playing video (impossible
    // since the ad content can't load), it posts MPMoviePlayerPlaybackDidFinish-
    // Notification after a 0.1s delay so the app thinks the "ad" finished and
    // proceeds to gameplay. Without this, the app would wait forever for ad
    // completion. (Added in b616ab2)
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
    // This is the third and final layer of exception interception (after the
    // +raise:format: and -raise ObjC method hooks). @throw compiles to a direct
    // call to objc_exception_throw() which bypasses method dispatch.
    // MSHookFunction patches the function pointer in-place (like a trampoline).
    // We try two lookup paths because MobileSubstrate's symbol availability
    // varies between jailbreak versions.
    typedef void (*MSHookFunction_t)(void *symbol, void *replacement, void **original);
    MSHookFunction_t MSHookFunction_ptr = NULL;

    // First try RTLD_DEFAULT — symbol may already be in the global symbol table
    MSHookFunction_ptr = (MSHookFunction_t)dlsym(RTLD_DEFAULT, "MSHookFunction");
    if (MSHookFunction_ptr) {
        debugLog("Found MSHookFunction via RTLD_DEFAULT");
    } else {
        // Fallback: explicitly load libsubstrate.dylib (the real library, not
        // the bootstrap stub that MobileSubstrate uses for injection)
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
// Late hook installer — watches for lazily-loaded SDK classes
// ============================================
// The IMA SDK, HockeyApp, and other third-party frameworks are not loaded
// at app launch — they're loaded lazily when first accessed (e.g., when
// the ad system initializes). This means the classes we want to hook
// (IMAEnvironmentUtils, IMAAdsLoader, BITHockeyBaseManager) don't exist
// yet during installHooks(). We register a dyld image-loaded callback
// that fires every time a new dylib/framework is loaded into the process,
// and re-attempt hooking each time until all target classes are found.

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

// +load entry point — MobileSubstrate calls this when the dylib is injected.
// We check whether we're in SpringBoard or in the CTRM app process.
// In SpringBoard: skip runtime hooks (they'd break SpringBoard)
// In CTRM: install all hooks
// The guard was added in dcae8ce after discovering that installHooks() was
// running in SpringBoard and crashing it (version spoofing + exception hooks
// don't belong in the system UI process).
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
// ============================================
// Every iOS 7+ class referenced by CTRM needs a stub implementation so dyld
// can resolve the class symbol. The macro creates a minimal root class with
// manual memory management (alloc/retain/release/dealloc).
//
// Instance sizes come from class-dumping iOS 8.4.1 on a reference device
// (see tweaks/CTRMLogger.m for the tracing tweak used). The sizes must be
// at least as large as the real class to avoid heap corruption if any code
// writes to instance variable offsets. Sizes are padded up to 8-byte alignment.
//
// The original v7 used a flat 64 bytes for everything — the sized version was
// added in v9 (acd2aaa) to be more precise.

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

// StoreKit classes — StoreKit.framework's dylib is not loadable on iOS 6
// (it exists on disk but fails to load). CTRM uses in-app purchases so it
// references all of these classes. Our stubs are no-ops that silently fail.
SAFE_STUB_SIZED(SKReceiptRefreshRequest, 16)   // real: 12, pad to 16
SAFE_STUB_SIZED(SKPayment, 8)
SAFE_STUB_SIZED(SKPaymentQueue, 8)
SAFE_STUB_SIZED(SKProductsRequest, 16)          // real: 12, pad to 16
SAFE_STUB_SIZED(SKStoreProductViewController, 448) // real: 420, pad up
SAFE_STUB_SIZED(SKStoreReviewController, 8)         // iOS 10.3+ (v1.5.0+ links this)
SAFE_STUB_SIZED(SKProductStorePromotionController, 8) // iOS 11+ (v1.7.0+ links this)

// AdSupport — the framework IS in the iOS 6 shared cache, but the class
// ASIdentifierManager is referenced by SDKs that may try to instantiate it
// directly. We provide a stub that returns a zeroed advertising identifier.
SAFE_STUB_SIZED(ASIdentifierManager, 8)

// Social — similarly present on iOS 6, but the SLComposeViewController class
// is used for share sheets. Our stub reports "not available" for all services.
SAFE_STUB_SIZED(SLComposeViewController, 448)

// Foundation/NSURLSession classes — NSURLSession was added in iOS 7 as the
// replacement for NSURLConnection. CTRM's SDKs (Branch, OneSignal, analytics)
// use NSURLSession for network requests. Our stubs accept all calls but never
// actually make network requests — completion handlers receive nil data.
SAFE_STUB_SIZED(NSURLSessionConfiguration, 192)
SAFE_STUB_SIZED(NSURLSessionTask, 232)
SAFE_STUB_SIZED(NSURLSessionDataTask, 232)
SAFE_STUB_SIZED(NSURLSessionUploadTask, 232)
SAFE_STUB_SIZED(NSURLSession, 36)

// UIKit — UIUserNotificationSettings was added in iOS 8 for the new
// notification permission system. CTRM registers for push notifications
// using this class. Our stub returns "no permissions granted".
SAFE_STUB_SIZED(UIUserNotificationSettings, 16) // real: 12, pad to 16

// WebKit — WKWebView was added in iOS 8. The IMA ad SDK uses it for its
// JavaScript bridge to load and display video ads. Our stub is a no-op
// shell: it accepts all calls but doesn't render anything. This is why the
// IMA SDK hangs waiting for its JS bridge "ready" callback (see the
// IMAAdsLoader initWithSettings: hook above for the full fix).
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
// Real: instanceSize=8, returns singleton
// ============================================
// canMakePayments returns YES — the app checks this on startup and shows
// different UI if payments are unavailable. Returning YES lets it show the
// normal store UI (which just silently fails when purchases are attempted).
// The original v7 returned NO but this caused visual glitches in some versions.
static id _queue = nil;
@implementation SKPaymentQueue (M)
+ (id)defaultQueue {
    if (!_queue) _queue = [[self alloc] init];
    return _queue;
}
+ (signed char)canMakePayments { return 1; }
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
// NSUserActivity methods (iOS 8+, added in c4fc50d)
// ============================================
// NSUserActivity was added in iOS 8 for Handoff, Spotlight indexing, and
// Universal Links. The Branch SDK uses it for deep link attribution.
// Since we neutralize Branch entirely, this stub just needs to exist so
// the class symbol resolves and property access doesn't crash.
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
// Missing math functions (__sincosf_stret / __sincos_stret)
// ============================================
// When CTRM is compiled with a newer SDK, the compiler may emit calls to
// __sincosf_stret (float) and __sincos_stret (double) — optimized functions
// that compute sin and cos simultaneously and return both via a struct.
// These functions exist in iOS 7+ libSystem but not in iOS 6.
//
// Without this fix, the app crashes with "symbol not found: ___sincosf_stret"
// when any game code calls sinf/cosf in a pattern the compiler optimizes.
//
// The implementations here are simple wrappers around sinf/cosf and sin/cos.
// They're exported with default visibility so they can be found by the
// fishhook rebinder below.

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
// Exported symbols — string constants referenced by CTRM code
// ============================================
// These are NSString-like constants that CTRM's binary expects to find in
// StoreKit. Without them, dyld fails with "symbol not found".
const char *SKErrorDomain = "SKErrorDomain";
const char *SKStoreProductParameterITunesItemIdentifier = "SKStoreProductParameterITunesItemIdentifier";

// ============================================
// iOS 7+ constants missing on iOS 6 (added in c4fc50d)
// ============================================
// CTRM v1.2.0+ references these UIKit and CoreTelephony constants that were
// added in iOS 7/8. On iOS 6, they don't exist in the system frameworks.
//
// Key insight: these constants are bound by library ordinal, not by flat
// namespace. That means dyld expects to find UIActivityTypeAddToReadingList
// specifically in UIKit (ordinal N), not in any arbitrary library. Simply
// defining them here wouldn't work — dyld would still fail because our
// dylib isn't UIKit.
//
// Solution: our dylib is built with LC_REEXPORT_DYLIB for UIKit and
// CoreTelephony (via -Xlinker -reexport_library in the Makefile). This
// makes dyld treat our dylib as a UIKit/CoreTelephony replacement — all
// existing symbols resolve from the real frameworks (re-exported), and
// these new symbols are found in our dylib at the correct ordinal.
//
// This is why UIKit and CoreTelephony are in the redirect list even though
// they exist on iOS 6 — we need dyld to load our dylib instead, which
// then re-exports everything from the real framework plus adds these.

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
// Mini-fishhook: Rebind lazy symbol pointers (added in acd2aaa)
// ============================================
// Even though we provide __sincosf_stret/__sincos_stret implementations above,
// dyld may not find them via normal symbol resolution because the main binary's
// lazy symbol pointers were set up before our dylib was loaded. The lazy stubs
// point to dyld_stub_binder which will try to resolve from the original library
// ordinal (libSystem) and fail.
//
// This is a simplified version of Facebook's fishhook library. It walks the
// Mach-O __DATA segment's lazy and non-lazy symbol pointer sections, looks up
// each symbol name via the indirect symbol table, and replaces pointers to
// __sincosf_stret/__sincos_stret with our implementations.
//
// We only patch the main binary (filetype MH_EXECUTE) — framework dylibs
// don't call these functions directly.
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
// SpringBoard patcher — patches CTRM binary on first launch (d15de36)
// ============================================
// When loaded into SpringBoard via MobileSubstrate, this code hooks the
// app icon tap handler. When the user taps CTRM's icon, we:
//   1. Find the binary in /var/mobile/Applications/
//   2. Check if any LC_LOAD_DYLIB entries still reference redirect frameworks
//   3. If so: back up the original binary, rewrite the paths in-place to
//      point to /usr/lib/iOS7Stubs.dylib, and re-sign with ldid
//   4. Let the launch proceed — the patched binary loads our dylib via dyld
//
// This replaced the manual patch_binary tool (patch_binary.c) with an
// automatic, transparent patching flow. The user just taps the icon and
// the first launch takes a moment longer while patching happens.

// Mach-O constants (matching patch_binary.c)
#define PB_MH_MAGIC      0xfeedface
// FAT_MAGIC in little-endian (how it appears when read into a uint32_t on
// ARM). An earlier version used 0xcafebabe (big-endian on-disk value) which
// failed to detect FAT binaries. Fixed in dcae8ce.
#define PB_FAT_MAGIC     0xbebafeca
#define PB_CPU_TYPE_ARM   12
#define PB_CPU_SUBTYPE_ARM_V7  9
#define PB_LC_LOAD_DYLIB  0xc

static uint32_t pb_swap32(uint32_t v) {
    return ((v & 0xFF) << 24) | ((v & 0xFF00) << 8) |
           ((v & 0xFF0000) >> 8) | ((v & 0xFF000000) >> 24);
}

static const char *REPLACEMENT_DYLIB = "/usr/lib/iOS7Stubs.dylib";

// CTRM uses different binary names across versions (generalized in 71247c2):
//   v1.0.0:         ctrm.premium (FAT armv7+armv6, full iPad UI)
//   v1.1.0 – v1.6.0: ctrm.release (armv7 thin from v1.1.1+)
//   v1.7.0 – v1.8.1: ctrm
//   v1.9.0+:         ctrm (arm64 only — not patchable)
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
//
// Category A: dylib missing from disk AND shared cache on iOS 6
//   StoreKit — dylib exists on disk but fails to load (missing dependencies)
//   WebKit   — didn't exist until iOS 8
//
// Category B: present on iOS 6 but missing iOS 7+ symbols
//   UIKit         — missing UIActivityTypeAddToReadingList, UIFontDescriptor*, etc.
//   CoreTelephony — missing CTRadioAccessTechnology* constants
//   Our dylib uses LC_REEXPORT_DYLIB to re-export the real frameworks so all
//   existing symbols still resolve, while adding the missing ones.
//
// IMPORTANT: Accounts, AdSupport, and Social are in the iOS 6 dyld shared cache
// and must NOT be redirected. An earlier version (71247c2) included them, which
// broke dyld ordinal symbol binding — symbols that other frameworks expect to find
// at specific ordinals in Accounts/AdSupport/Social would instead be looked up in
// our dylib and fail. This caused a BCOVCuePoint compare: crash at launch on
// v1.4.2. Fixed by removing them from this list in b616ab2.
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

// Main entry point — __attribute__((constructor(1))) runs before main().
// Priority 1 ensures we run before any other constructors, so hooks are
// in place before SDK initializers fire.
//
// Two execution paths:
//   SpringBoard: install the app-launch patcher hook, then return
//   CTRM app:    install runtime hooks, rebind math symbols, register
//                dyld callback for late-loading SDK classes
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

    // Rebind __sincosf_stret/__sincos_stret in the main binary's lazy symbol
    // pointer table BEFORE they're lazily resolved by dyld_stub_binder.
    // Must run early — once a lazy pointer is resolved, it can't be changed.
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const struct mach_header *mh = _dyld_get_image_header(i);
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        rebindSymbolsInImage(mh, slide);
    }

    // Register dyld callback — fires every time a new image (dylib/framework)
    // is loaded. Used to hook lazily-loaded SDK classes (IMA, HockeyApp,
    // OneSignal, Branch) that aren't available at launch time.
    _dyld_register_func_for_add_image(imageLoadedCallback);
    debugLog("Registered dyld image callback");
}
