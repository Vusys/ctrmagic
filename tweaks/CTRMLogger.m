// CTRMLogger - Traces iOS 7+ API usage in Cut the Rope: Magic
// Install on iOS 8.4.1 device to capture what methods the app actually calls.
// Build: clang -arch armv7 -dynamiclib -fno-objc-arc -lobjc -o CTRMLogger.dylib CTRMLogger.m \
//   -Wl,-install_name,/Library/MobileSubstrate/DynamicLibraries/CTRMLogger.dylib
// Deploy: cp CTRMLogger.dylib /Library/MobileSubstrate/DynamicLibraries/
//         cp CTRMLogger.plist /Library/MobileSubstrate/DynamicLibraries/

#include <objc/runtime.h>
#include <objc/message.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

// ============================================
// Logging infrastructure
// ============================================

#define LOG_FILENAME "ctrm_api_trace.log"
#define MAX_LOG_SIZE (10 * 1024 * 1024) // 10MB cap

static FILE *g_logFile = nil;
static int g_logCount = 0;
static char g_logPath[512] = {0};

static void openLog(void) {
    if (!g_logFile) {
        if (g_logPath[0] == '\0') {
            // Resolve at runtime: use HOME env which points to the app's sandbox container
            const char *home = getenv("HOME");
            if (home) {
                snprintf(g_logPath, sizeof(g_logPath), "%s/Documents/%s", home, LOG_FILENAME);
            } else {
                // fallback
                snprintf(g_logPath, sizeof(g_logPath), "/tmp/%s", LOG_FILENAME);
            }
        }
        g_logFile = fopen(g_logPath, "a");
    }
}

static void traceLog(const char *fmt, ...) {
    openLog();
    if (!g_logFile) return;
    if (g_logCount > 100000) return; // safety cap

    va_list args;
    va_start(args, fmt);
    vfprintf(g_logFile, fmt, args);
    va_end(args);
    fprintf(g_logFile, "\n");
    fflush(g_logFile);
    g_logCount++;
}

// ============================================
// Swizzle helper
// ============================================

// Store original IMPs
typedef struct {
    const char *className;
    const char *selName;
    BOOL isClassMethod;
    IMP original;
} HookEntry;

#define MAX_HOOKS 256
static HookEntry g_hooks[MAX_HOOKS];
static int g_hookCount = 0;

static IMP storeOriginal(const char *cls, const char *sel, BOOL isClass, IMP orig) {
    if (g_hookCount >= MAX_HOOKS) return orig;
    g_hooks[g_hookCount].className = cls;
    g_hooks[g_hookCount].selName = sel;
    g_hooks[g_hookCount].isClassMethod = isClass;
    g_hooks[g_hookCount].original = orig;
    g_hookCount++;
    return orig;
}

static IMP getOriginal(const char *cls, const char *sel, BOOL isClass) {
    for (int i = 0; i < g_hookCount; i++) {
        if (g_hooks[i].isClassMethod == isClass &&
            strcmp(g_hooks[i].className, cls) == 0 &&
            strcmp(g_hooks[i].selName, sel) == 0) {
            return g_hooks[i].original;
        }
    }
    return NULL;
}

// Hook a class method and log calls
static void hookClassMethod(Class cls, SEL sel, IMP replacement) {
    Class metaClass = object_getClass(cls);
    Method m = class_getInstanceMethod(metaClass, sel);
    if (m) {
        IMP orig = method_setImplementation(m, replacement);
        storeOriginal(class_getName(cls), sel_getName(sel), YES, orig);
    }
}

// Hook an instance method and log calls
static void hookInstanceMethod(Class cls, SEL sel, IMP replacement) {
    Method m = class_getInstanceMethod(cls, sel);
    if (m) {
        IMP orig = method_setImplementation(m, replacement);
        storeOriginal(class_getName(cls), sel_getName(sel), NO, orig);
    }
}

// ============================================
// NSURLSession hooks
// ============================================

// +[NSURLSessionConfiguration defaultSessionConfiguration]
static id h_NSURLSessionConfig_default(id self, SEL _cmd) {
    IMP orig = getOriginal("NSURLSessionConfiguration", "defaultSessionConfiguration", YES);
    id result = ((id(*)(id,SEL))orig)(self, _cmd);
    traceLog("TRACE +[NSURLSessionConfiguration defaultSessionConfiguration] => %p (class: %s)",
             result, result ? object_getClassName(result) : "nil");
    return result;
}

// +[NSURLSessionConfiguration ephemeralSessionConfiguration]
static id h_NSURLSessionConfig_ephemeral(id self, SEL _cmd) {
    IMP orig = getOriginal("NSURLSessionConfiguration", "ephemeralSessionConfiguration", YES);
    id result = ((id(*)(id,SEL))orig)(self, _cmd);
    traceLog("TRACE +[NSURLSessionConfiguration ephemeralSessionConfiguration] => %p", result);
    return result;
}

// +[NSURLSession sharedSession]
static id h_NSURLSession_shared(id self, SEL _cmd) {
    IMP orig = getOriginal("NSURLSession", "sharedSession", YES);
    id result = ((id(*)(id,SEL))orig)(self, _cmd);
    traceLog("TRACE +[NSURLSession sharedSession] => %p", result);
    return result;
}

// +[NSURLSession sessionWithConfiguration:]
static id h_NSURLSession_withConfig(id self, SEL _cmd, id config) {
    IMP orig = getOriginal("NSURLSession", "sessionWithConfiguration:", YES);
    id result = ((id(*)(id,SEL,id))orig)(self, _cmd, config);
    traceLog("TRACE +[NSURLSession sessionWithConfiguration:%p] => %p", config, result);
    return result;
}

// +[NSURLSession sessionWithConfiguration:delegate:delegateQueue:]
static id h_NSURLSession_withConfigDelegate(id self, SEL _cmd, id config, id delegate, id queue) {
    IMP orig = getOriginal("NSURLSession", "sessionWithConfiguration:delegate:delegateQueue:", YES);
    id result = ((id(*)(id,SEL,id,id,id))orig)(self, _cmd, config, delegate, queue);
    traceLog("TRACE +[NSURLSession sessionWithConfiguration:%p delegate:%p delegateQueue:%p] => %p",
             config, delegate, queue, result);
    return result;
}

// -[NSURLSession dataTaskWithRequest:]
static id h_NSURLSession_dataTaskReq(id self, SEL _cmd, id request) {
    IMP orig = getOriginal("NSURLSession", "dataTaskWithRequest:", NO);
    id result = ((id(*)(id,SEL,id))orig)(self, _cmd, request);
    // Log URL from request
    SEL urlSel = sel_registerName("URL");
    SEL absSel = sel_registerName("absoluteString");
    SEL utf8Sel = sel_registerName("UTF8String");
    id url = ((id(*)(id,SEL))objc_msgSend)(request, urlSel);
    id urlStr = url ? ((id(*)(id,SEL))objc_msgSend)(url, absSel) : nil;
    const char *cStr = urlStr ? ((const char*(*)(id,SEL))objc_msgSend)(urlStr, utf8Sel) : "nil";
    traceLog("TRACE -[NSURLSession dataTaskWithRequest: URL=%s] => %p (class: %s)",
             cStr, result, result ? object_getClassName(result) : "nil");
    return result;
}

// -[NSURLSession dataTaskWithURL:]
static id h_NSURLSession_dataTaskURL(id self, SEL _cmd, id url) {
    IMP orig = getOriginal("NSURLSession", "dataTaskWithURL:", NO);
    id result = ((id(*)(id,SEL,id))orig)(self, _cmd, url);
    SEL absSel = sel_registerName("absoluteString");
    SEL utf8Sel = sel_registerName("UTF8String");
    id urlStr = url ? ((id(*)(id,SEL))objc_msgSend)(url, absSel) : nil;
    const char *cStr = urlStr ? ((const char*(*)(id,SEL))objc_msgSend)(urlStr, utf8Sel) : "nil";
    traceLog("TRACE -[NSURLSession dataTaskWithURL:%s] => %p", cStr, result);
    return result;
}

// -[NSURLSessionTask resume]
static void h_NSURLSessionTask_resume(id self, SEL _cmd) {
    traceLog("TRACE -[NSURLSessionTask(%s) resume] self=%p", object_getClassName(self), self);
    IMP orig = getOriginal("NSURLSessionTask", "resume", NO);
    ((void(*)(id,SEL))orig)(self, _cmd);
}

// -[NSURLSessionTask cancel]
static void h_NSURLSessionTask_cancel(id self, SEL _cmd) {
    traceLog("TRACE -[NSURLSessionTask(%s) cancel] self=%p", object_getClassName(self), self);
    IMP orig = getOriginal("NSURLSessionTask", "cancel", NO);
    ((void(*)(id,SEL))orig)(self, _cmd);
}

// ============================================
// SKPaymentQueue / StoreKit hooks
// ============================================

static id h_SKPaymentQueue_default(id self, SEL _cmd) {
    IMP orig = getOriginal("SKPaymentQueue", "defaultQueue", YES);
    id result = ((id(*)(id,SEL))orig)(self, _cmd);
    traceLog("TRACE +[SKPaymentQueue defaultQueue] => %p", result);
    return result;
}

static signed char h_SKPaymentQueue_canMake(id self, SEL _cmd) {
    IMP orig = getOriginal("SKPaymentQueue", "canMakePayments", YES);
    signed char result = ((signed char(*)(id,SEL))orig)(self, _cmd);
    traceLog("TRACE +[SKPaymentQueue canMakePayments] => %d", result);
    return result;
}

static void h_SKPaymentQueue_addObs(id self, SEL _cmd, id observer) {
    traceLog("TRACE -[SKPaymentQueue addTransactionObserver:%p (%s)]",
             observer, observer ? object_getClassName(observer) : "nil");
    IMP orig = getOriginal("SKPaymentQueue", "addTransactionObserver:", NO);
    ((void(*)(id,SEL,id))orig)(self, _cmd, observer);
}

static void h_SKPaymentQueue_removeObs(id self, SEL _cmd, id observer) {
    traceLog("TRACE -[SKPaymentQueue removeTransactionObserver:%p]", observer);
    IMP orig = getOriginal("SKPaymentQueue", "removeTransactionObserver:", NO);
    ((void(*)(id,SEL,id))orig)(self, _cmd, observer);
}

static void h_SKPaymentQueue_addPayment(id self, SEL _cmd, id payment) {
    traceLog("TRACE -[SKPaymentQueue addPayment:%p]", payment);
    IMP orig = getOriginal("SKPaymentQueue", "addPayment:", NO);
    ((void(*)(id,SEL,id))orig)(self, _cmd, payment);
}

static void h_SKPaymentQueue_restore(id self, SEL _cmd) {
    traceLog("TRACE -[SKPaymentQueue restoreCompletedTransactions]");
    IMP orig = getOriginal("SKPaymentQueue", "restoreCompletedTransactions", NO);
    ((void(*)(id,SEL))orig)(self, _cmd);
}

static id h_SKProductsRequest_init(id self, SEL _cmd, id identifiers) {
    traceLog("TRACE -[SKProductsRequest initWithProductIdentifiers:%p]", identifiers);
    IMP orig = getOriginal("SKProductsRequest", "initWithProductIdentifiers:", NO);
    return ((id(*)(id,SEL,id))orig)(self, _cmd, identifiers);
}

static void h_SKProductsRequest_start(id self, SEL _cmd) {
    traceLog("TRACE -[SKProductsRequest start]");
    IMP orig = getOriginal("SKProductsRequest", "start", NO);
    ((void(*)(id,SEL))orig)(self, _cmd);
}

// ============================================
// WKWebView hooks
// ============================================

typedef struct { float x, y, w, h; } CGRectF;

static id h_WKWebView_initFrame(id self, SEL _cmd, CGRectF frame, id config) {
    traceLog("TRACE -[WKWebView initWithFrame:{%.0f,%.0f,%.0f,%.0f} configuration:%p]",
             frame.x, frame.y, frame.w, frame.h, config);
    IMP orig = getOriginal("WKWebView", "initWithFrame:configuration:", NO);
    return ((id(*)(id,SEL,CGRectF,id))orig)(self, _cmd, frame, config);
}

// ============================================
// UIUserNotificationSettings hooks
// ============================================

static id h_UIUserNotif_settings(id self, SEL _cmd, unsigned long types, id cats) {
    traceLog("TRACE +[UIUserNotificationSettings settingsForTypes:%lu categories:%p]", types, cats);
    IMP orig = getOriginal("UIUserNotificationSettings", "settingsForTypes:categories:", YES);
    return ((id(*)(id,SEL,unsigned long,id))orig)(self, _cmd, types, cats);
}

// ============================================
// IMA SDK hooks (trace only)
// ============================================

static void h_IMAEnv_verify(id self, SEL _cmd) {
    traceLog("TRACE +[IMAEnvironmentUtils verifyRuntimeVersion]");
    IMP orig = getOriginal("IMAEnvironmentUtils", "verifyRuntimeVersion", YES);
    ((void(*)(id,SEL))orig)(self, _cmd);
}

static id h_IMAEnv_iOSVersion(id self, SEL _cmd) {
    IMP orig = getOriginal("IMAEnvironmentUtils", "iOSVersion", YES);
    id result = ((id(*)(id,SEL))orig)(self, _cmd);
    SEL utf8Sel = sel_registerName("UTF8String");
    const char *cStr = result ? ((const char*(*)(id,SEL))objc_msgSend)(result, utf8Sel) : "nil";
    traceLog("TRACE +[IMAEnvironmentUtils iOSVersion] => %s", cStr);
    return result;
}

static id h_IMAAdsLoader_initJSBridge(id self, SEL _cmd, id bridge, id settings) {
    traceLog("TRACE -[IMAAdsLoader initWithJavascriptBridge:%p settings:%p]", bridge, settings);
    IMP orig = getOriginal("IMAAdsLoader", "initWithJavascriptBridge:settings:", NO);
    return ((id(*)(id,SEL,id,id))orig)(self, _cmd, bridge, settings);
}

// ============================================
// HockeyApp hooks (trace only)
// ============================================

static BOOL h_BIT_isPreiOS7(id self, SEL _cmd) {
    IMP orig = getOriginal("BITHockeyBaseManager", "isPreiOS7Environment", NO);
    BOOL result = ((BOOL(*)(id,SEL))orig)(self, _cmd);
    traceLog("TRACE -[BITHockeyBaseManager isPreiOS7Environment] => %d", result);
    return result;
}

// ============================================
// Instance size logger
// ============================================

static void logClassInfo(const char *name) {
    Class cls = objc_getClass(name);
    if (!cls) {
        traceLog("CLASS %s: NOT FOUND", name);
        return;
    }

    traceLog("CLASS %s: instanceSize=%zu superclass=%s",
             name, class_getInstanceSize(cls),
             class_getSuperclass(cls) ? class_getName(class_getSuperclass(cls)) : "nil");

    // Log instance methods
    unsigned int methodCount = 0;
    Method *methods = class_copyMethodList(cls, &methodCount);
    for (unsigned int i = 0; i < methodCount && i < 50; i++) {
        SEL sel = method_getName(methods[i]);
        const char *types = method_getTypeEncoding(methods[i]);
        traceLog("  - %s [%s]", sel_getName(sel), types ? types : "?");
    }
    if (methods) free(methods);

    // Log class methods
    Class meta = object_getClass(cls);
    methods = class_copyMethodList(meta, &methodCount);
    for (unsigned int i = 0; i < methodCount && i < 50; i++) {
        SEL sel = method_getName(methods[i]);
        const char *types = method_getTypeEncoding(methods[i]);
        traceLog("  + %s [%s]", sel_getName(sel), types ? types : "?");
    }
    if (methods) free(methods);

    // Log ivars
    unsigned int ivarCount = 0;
    Ivar *ivars = class_copyIvarList(cls, &ivarCount);
    for (unsigned int i = 0; i < ivarCount; i++) {
        const char *ivarName = ivar_getName(ivars[i]);
        const char *ivarType = ivar_getTypeEncoding(ivars[i]);
        ptrdiff_t offset = ivar_getOffset(ivars[i]);
        traceLog("  ivar @%td: %s (%s)", offset, ivarName ? ivarName : "?", ivarType ? ivarType : "?");
    }
    if (ivars) free(ivars);
}

// ============================================
// Main init
// ============================================

__attribute__((constructor)) static void init(void) {
    openLog();
    traceLog("=== CTRMLogger loaded ===");

    // Dump class info for all classes we need to stub
    const char *classes[] = {
        "SKReceiptRefreshRequest", "SKPayment", "SKPaymentQueue",
        "SKProductsRequest", "SKStoreProductViewController",
        "NSURLSession", "NSURLSessionConfiguration",
        "NSURLSessionTask", "NSURLSessionDataTask", "NSURLSessionUploadTask",
        "UIUserNotificationSettings",
        "WKWebView", "WKWebViewConfiguration",
        "IMAEnvironmentUtils", "IMAAdsLoader",
        "BITHockeyBaseManager",
        NULL
    };
    for (int i = 0; classes[i]; i++) {
        logClassInfo(classes[i]);
    }
    traceLog("=== Class dump complete ===");

    // Install trace hooks
    Class cls;

    // NSURLSessionConfiguration
    cls = objc_getClass("NSURLSessionConfiguration");
    if (cls) {
        hookClassMethod(cls, sel_registerName("defaultSessionConfiguration"), (IMP)h_NSURLSessionConfig_default);
        hookClassMethod(cls, sel_registerName("ephemeralSessionConfiguration"), (IMP)h_NSURLSessionConfig_ephemeral);
    }

    // NSURLSession
    cls = objc_getClass("NSURLSession");
    if (cls) {
        hookClassMethod(cls, sel_registerName("sharedSession"), (IMP)h_NSURLSession_shared);
        hookClassMethod(cls, sel_registerName("sessionWithConfiguration:"), (IMP)h_NSURLSession_withConfig);
        hookClassMethod(cls, sel_registerName("sessionWithConfiguration:delegate:delegateQueue:"), (IMP)h_NSURLSession_withConfigDelegate);
        hookInstanceMethod(cls, sel_registerName("dataTaskWithRequest:"), (IMP)h_NSURLSession_dataTaskReq);
        hookInstanceMethod(cls, sel_registerName("dataTaskWithURL:"), (IMP)h_NSURLSession_dataTaskURL);
    }

    // NSURLSessionTask (also hooks subclasses)
    cls = objc_getClass("NSURLSessionTask");
    if (cls) {
        hookInstanceMethod(cls, sel_registerName("resume"), (IMP)h_NSURLSessionTask_resume);
        hookInstanceMethod(cls, sel_registerName("cancel"), (IMP)h_NSURLSessionTask_cancel);
    }

    // SKPaymentQueue
    cls = objc_getClass("SKPaymentQueue");
    if (cls) {
        hookClassMethod(cls, sel_registerName("defaultQueue"), (IMP)h_SKPaymentQueue_default);
        hookClassMethod(cls, sel_registerName("canMakePayments"), (IMP)h_SKPaymentQueue_canMake);
        hookInstanceMethod(cls, sel_registerName("addTransactionObserver:"), (IMP)h_SKPaymentQueue_addObs);
        hookInstanceMethod(cls, sel_registerName("removeTransactionObserver:"), (IMP)h_SKPaymentQueue_removeObs);
        hookInstanceMethod(cls, sel_registerName("addPayment:"), (IMP)h_SKPaymentQueue_addPayment);
        hookInstanceMethod(cls, sel_registerName("restoreCompletedTransactions"), (IMP)h_SKPaymentQueue_restore);
    }

    // SKProductsRequest
    cls = objc_getClass("SKProductsRequest");
    if (cls) {
        hookInstanceMethod(cls, sel_registerName("initWithProductIdentifiers:"), (IMP)h_SKProductsRequest_init);
        hookInstanceMethod(cls, sel_registerName("start"), (IMP)h_SKProductsRequest_start);
    }

    // WKWebView
    cls = objc_getClass("WKWebView");
    if (cls) {
        hookInstanceMethod(cls, sel_registerName("initWithFrame:configuration:"), (IMP)h_WKWebView_initFrame);
    }

    // UIUserNotificationSettings
    cls = objc_getClass("UIUserNotificationSettings");
    if (cls) {
        hookClassMethod(cls, sel_registerName("settingsForTypes:categories:"), (IMP)h_UIUserNotif_settings);
    }

    // IMA SDK
    cls = objc_getClass("IMAEnvironmentUtils");
    if (cls) {
        hookClassMethod(cls, sel_registerName("verifyRuntimeVersion"), (IMP)h_IMAEnv_verify);
        hookClassMethod(cls, sel_registerName("iOSVersion"), (IMP)h_IMAEnv_iOSVersion);
    }

    cls = objc_getClass("IMAAdsLoader");
    if (cls) {
        hookInstanceMethod(cls, sel_registerName("initWithJavascriptBridge:settings:"), (IMP)h_IMAAdsLoader_initJSBridge);
    }

    // HockeyApp
    cls = objc_getClass("BITHockeyBaseManager");
    if (cls) {
        hookInstanceMethod(cls, sel_registerName("isPreiOS7Environment"), (IMP)h_BIT_isPreiOS7);
    }

    traceLog("=== Hooks installed ===");
}
