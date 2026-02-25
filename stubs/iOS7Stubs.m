// iOS7Stubs - Version 7 with better version string
#include <objc/runtime.h>
#include <objc/message.h>
#include <stdlib.h>
#include <stdio.h>

#ifndef NS_ROOT_CLASS
#define NS_ROOT_CLASS __attribute__((objc_root_class))
#endif

static void debugLog(const char *msg) {
    FILE *f = fopen("/tmp/ios7stubs_debug.log", "a");
    if (f) { fprintf(f, "%s\n", msg); fclose(f); }
}

// Global version string - use 7.1.2 for proper format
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
        // Retain multiple times to prevent deallocation
        ((id(*)(id,SEL))objc_msgSend)(g_fakeVersion, sel_registerName("retain"));
        ((id(*)(id,SEL))objc_msgSend)(g_fakeVersion, sel_registerName("retain"));
        ((id(*)(id,SEL))objc_msgSend)(g_fakeVersion, sel_registerName("retain"));
    }
}

static id hooked_systemVersion(id self, SEL _cmd) {
    debugLog(">>> systemVersion - returning 7.1.2 <<<");
    if (g_fakeVersion) return g_fakeVersion;
    if (g_original_systemVersion) {
        return ((id(*)(id,SEL))g_original_systemVersion)(self, _cmd);
    }
    return nil;
}

static void hooked_verifyRuntimeVersion(id self, SEL _cmd) {
    debugLog(">>> verifyRuntimeVersion BYPASSED <<<");
}

static id hooked_iOSVersion(id self, SEL _cmd) {
    debugLog(">>> iOSVersion - returning 7.1.2 <<<");
    return g_fakeVersion;
}

static id hooked_minimalRuntimeVersion(id self, SEL _cmd) {
    debugLog(">>> minimalRuntimeVersion BYPASSED <<<");
    return g_fakeVersion;
}

static void hooked_processVersionTooOldError(id self, SEL _cmd) {
    debugLog(">>> processVersionTooOldError BYPASSED <<<");
}

static BOOL hooked_isPreiOS7Environment(id self, SEL _cmd) {
    debugLog(">>> isPreiOS7Environment - returning NO <<<");
    return NO;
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
        debugLog("Found UIDevice");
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
    debugLog("=== Hooks complete ===");
}

NS_ROOT_CLASS @interface _iOS7StubsHooker { Class isa; } + (void)load; @end
@implementation _iOS7StubsHooker
+ (void)load { debugLog("+load"); installHooks(); }
@end

#define SAFE_STUB(name) \
NS_ROOT_CLASS @interface name { Class isa; } @end \
@implementation name \
+ (id)alloc { id obj = calloc(1, 64); if(obj) object_setClass(obj, self); return obj; } \
+ (id)allocWithZone:(void*)z { return [self alloc]; } \
- (id)init { return self; } \
- (id)retain { return self; } \
- (oneway void)release {} \
- (id)autorelease { return self; } \
- (unsigned long)retainCount { return 1; } \
- (BOOL)respondsToSelector:(SEL)sel { return class_respondsToSelector(object_getClass(self), sel); } \
- (void)dealloc {} \
@end

SAFE_STUB(SKReceiptRefreshRequest)
SAFE_STUB(SKPayment)
SAFE_STUB(SKPaymentQueue)
SAFE_STUB(SKProductsRequest)
SAFE_STUB(SKStoreProductViewController)
SAFE_STUB(NSURLSessionConfiguration)
SAFE_STUB(NSURLSessionTask)
SAFE_STUB(NSURLSessionDataTask)
SAFE_STUB(NSURLSessionUploadTask)
SAFE_STUB(NSURLSession)
SAFE_STUB(UIUserNotificationSettings)
SAFE_STUB(WKWebViewConfiguration)
SAFE_STUB(WKWebView)

@implementation SKReceiptRefreshRequest (M)
- (id)initWithReceiptProperties:(id)p { return self; }
- (void)start {} - (void)cancel {}
- (void)setDelegate:(id)d {} - (id)delegate { return nil; }
@end

@implementation SKPayment (M)
+ (id)paymentWithProduct:(id)p { return [[self alloc] init]; }
+ (id)paymentWithProductIdentifier:(id)i { return [[self alloc] init]; }
- (id)productIdentifier { return nil; } - (long)quantity { return 1; }
@end

static id _queue = nil;
@implementation SKPaymentQueue (M)
+ (id)defaultQueue { if(!_queue) _queue = [[self alloc] init]; return _queue; }
+ (signed char)canMakePayments { return 0; }
- (void)addPayment:(id)p {} - (void)restoreCompletedTransactions {}
- (void)finishTransaction:(id)t {}
- (void)addTransactionObserver:(id)o {} - (void)removeTransactionObserver:(id)o {}
@end

@implementation SKProductsRequest (M)
- (id)initWithProductIdentifiers:(id)ids { return self; }
- (void)start {} - (void)cancel {}
- (void)setDelegate:(id)d {} - (id)delegate { return nil; }
@end

@implementation SKStoreProductViewController (M)
- (void)loadProductWithParameters:(id)p completionBlock:(void(^)(signed char, id))b {}
@end

@implementation NSURLSessionConfiguration (M)
+ (id)defaultSessionConfiguration { return [[self alloc] init]; }
+ (id)ephemeralSessionConfiguration { return [[self alloc] init]; }
+ (id)backgroundSessionConfiguration:(id)i { return [[self alloc] init]; }
+ (id)backgroundSessionConfigurationWithIdentifier:(id)i { return [[self alloc] init]; }
@end

@implementation NSURLSessionTask (M)
- (void)resume {} - (void)suspend {} - (void)cancel {}
@end
@implementation NSURLSessionDataTask (M)
- (void)resume {} - (void)suspend {} - (void)cancel {}
@end
@implementation NSURLSessionUploadTask (M)
- (void)resume {} - (void)suspend {} - (void)cancel {}
@end

static id _session = nil;
@implementation NSURLSession (M)
+ (id)sharedSession { if(!_session) _session = [[self alloc] init]; return _session; }
+ (id)sessionWithConfiguration:(id)c { return [[self alloc] init]; }
+ (id)sessionWithConfiguration:(id)c delegate:(id)d delegateQueue:(id)q { return [[self alloc] init]; }
- (id)dataTaskWithRequest:(id)r { return [[objc_getClass("NSURLSessionDataTask") alloc] init]; }
- (id)dataTaskWithURL:(id)u { return [[objc_getClass("NSURLSessionDataTask") alloc] init]; }
- (id)dataTaskWithRequest:(id)r completionHandler:(void(^)(id,id,id))h { return [self dataTaskWithRequest:r]; }
- (id)dataTaskWithURL:(id)u completionHandler:(void(^)(id,id,id))h { return [self dataTaskWithURL:u]; }
- (id)uploadTaskWithRequest:(id)r fromData:(id)d { return [[objc_getClass("NSURLSessionUploadTask") alloc] init]; }
- (id)uploadTaskWithRequest:(id)r fromFile:(id)f { return [[objc_getClass("NSURLSessionUploadTask") alloc] init]; }
- (id)uploadTaskWithRequest:(id)r fromData:(id)d completionHandler:(void(^)(id,id,id))h { return [self uploadTaskWithRequest:r fromData:d]; }
- (id)uploadTaskWithRequest:(id)r fromFile:(id)f completionHandler:(void(^)(id,id,id))h { return [self uploadTaskWithRequest:r fromFile:f]; }
- (void)invalidateAndCancel {} - (void)finishTasksAndInvalidate {}
@end

@implementation UIUserNotificationSettings (M)
+ (id)settingsForTypes:(unsigned long)types categories:(id)cats { return [[self alloc] init]; }
@end

@implementation WKWebViewConfiguration (M) @end

@implementation WKWebView (M)
- (id)initWithFrame:(struct{float x,y,w,h;})frame configuration:(id)config { return self; }
@end

const char *SKErrorDomain = "SKErrorDomain";
const char *SKStoreProductParameterITunesItemIdentifier = "SKStoreProductParameterITunesItemIdentifier";

__attribute__((constructor(1))) static void earlyInit(void) { debugLog("constructor"); installHooks(); }
