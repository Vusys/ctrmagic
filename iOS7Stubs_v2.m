// iOS7Stubs_v2.m - Stub implementations for iOS 7+ classes
// Uses objc runtime to create classes dynamically

#include <objc/runtime.h>
#include <objc/message.h>
#include <dispatch/dispatch.h>

// Helper to get NSObject class at runtime
static Class NSObjectClass(void) {
    static Class cls = Nil;
    if (!cls) cls = objc_getClass("NSObject");
    return cls;
}

// =============================================================================
// SKReceiptRefreshRequest (iOS 7.0+, StoreKit)
// =============================================================================

static id SKReceiptRefreshRequest_init(id self, SEL _cmd) {
    struct objc_super super = { self, NSObjectClass() };
    return ((id(*)(struct objc_super*, SEL))objc_msgSendSuper)(&super, @selector(init));
}

static id SKReceiptRefreshRequest_initWithReceiptProperties(id self, SEL _cmd, id properties) {
    return SKReceiptRefreshRequest_init(self, _cmd);
}

static void SKReceiptRefreshRequest_start(id self, SEL _cmd) {
    // Stub - do nothing
}

static void SKReceiptRefreshRequest_cancel(id self, SEL _cmd) {
    // Stub
}

static void SKReceiptRefreshRequest_setDelegate(id self, SEL _cmd, id delegate) {
    objc_setAssociatedObject(self, "delegate", delegate, OBJC_ASSOCIATION_ASSIGN);
}

static id SKReceiptRefreshRequest_delegate(id self, SEL _cmd) {
    return objc_getAssociatedObject(self, "delegate");
}

// =============================================================================
// NSURLSessionConfiguration (iOS 7.0+, Foundation)
// =============================================================================

static id NSURLSessionConfiguration_defaultSessionConfiguration(id self, SEL _cmd) {
    Class cls = objc_getClass("NSURLSessionConfiguration");
    id instance = class_createInstance(cls, 0);
    return instance;
}

static id NSURLSessionConfiguration_ephemeralSessionConfiguration(id self, SEL _cmd) {
    return NSURLSessionConfiguration_defaultSessionConfiguration(self, _cmd);
}

static id NSURLSessionConfiguration_backgroundSessionConfiguration(id self, SEL _cmd, id identifier) {
    return NSURLSessionConfiguration_defaultSessionConfiguration(self, _cmd);
}

static id NSURLSessionConfiguration_backgroundSessionConfigurationWithIdentifier(id self, SEL _cmd, id identifier) {
    return NSURLSessionConfiguration_defaultSessionConfiguration(self, _cmd);
}

// =============================================================================
// NSURLSessionTask (iOS 7.0+, Foundation)
// =============================================================================

static void NSURLSessionTask_resume(id self, SEL _cmd) {
    // Stub
}

static void NSURLSessionTask_suspend(id self, SEL _cmd) {
    // Stub
}

static void NSURLSessionTask_cancel(id self, SEL _cmd) {
    // Stub
}

// =============================================================================
// NSURLSessionDataTask (iOS 7.0+, Foundation)
// =============================================================================

// Inherits from NSURLSessionTask, no additional methods needed

// =============================================================================
// NSURLSession (iOS 7.0+, Foundation)
// =============================================================================

static id _sharedNSURLSession = nil;

static id NSURLSession_sharedSession(id self, SEL _cmd) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class cls = objc_getClass("NSURLSession");
        _sharedNSURLSession = class_createInstance(cls, 0);
    });
    return _sharedNSURLSession;
}

static id NSURLSession_sessionWithConfiguration(id self, SEL _cmd, id config) {
    Class cls = objc_getClass("NSURLSession");
    return class_createInstance(cls, 0);
}

static id NSURLSession_sessionWithConfigurationDelegateQueue(id self, SEL _cmd, id config, id delegate, id queue) {
    return NSURLSession_sessionWithConfiguration(self, _cmd, config);
}

static id NSURLSession_dataTaskWithRequest(id self, SEL _cmd, id request) {
    Class cls = objc_getClass("NSURLSessionDataTask");
    return class_createInstance(cls, 0);
}

static id NSURLSession_dataTaskWithURL(id self, SEL _cmd, id url) {
    Class cls = objc_getClass("NSURLSessionDataTask");
    return class_createInstance(cls, 0);
}

static id NSURLSession_dataTaskWithRequestCompletionHandler(id self, SEL _cmd, id request, void (^handler)(id, id, id)) {
    Class cls = objc_getClass("NSURLSessionDataTask");
    if (handler) {
        dispatch_async(dispatch_get_main_queue(), ^{
            handler(nil, nil, nil);
        });
    }
    return class_createInstance(cls, 0);
}

static id NSURLSession_dataTaskWithURLCompletionHandler(id self, SEL _cmd, id url, void (^handler)(id, id, id)) {
    return NSURLSession_dataTaskWithRequestCompletionHandler(self, _cmd, nil, handler);
}

static void NSURLSession_invalidateAndCancel(id self, SEL _cmd) {
    // Stub
}

static void NSURLSession_finishTasksAndInvalidate(id self, SEL _cmd) {
    // Stub
}

static void NSURLSession_getTasksWithCompletionHandler(id self, SEL _cmd, void (^handler)(id, id, id)) {
    if (handler) {
        handler(nil, nil, nil);
    }
}

// =============================================================================
// Register all classes
// =============================================================================

static void registerSKReceiptRefreshRequest(void) {
    Class cls = objc_allocateClassPair(NSObjectClass(), "SKReceiptRefreshRequest", 0);
    if (!cls) return; // Already exists

    class_addMethod(cls, @selector(init), (IMP)SKReceiptRefreshRequest_init, "@@:");
    class_addMethod(cls, @selector(initWithReceiptProperties:), (IMP)SKReceiptRefreshRequest_initWithReceiptProperties, "@@:@");
    class_addMethod(cls, @selector(start), (IMP)SKReceiptRefreshRequest_start, "v@:");
    class_addMethod(cls, @selector(cancel), (IMP)SKReceiptRefreshRequest_cancel, "v@:");
    class_addMethod(cls, @selector(setDelegate:), (IMP)SKReceiptRefreshRequest_setDelegate, "v@:@");
    class_addMethod(cls, @selector(delegate), (IMP)SKReceiptRefreshRequest_delegate, "@@:");

    objc_registerClassPair(cls);
}

static void registerNSURLSessionConfiguration(void) {
    Class cls = objc_allocateClassPair(NSObjectClass(), "NSURLSessionConfiguration", 0);
    if (!cls) return;

    Class meta = object_getClass(cls);
    class_addMethod(meta, @selector(defaultSessionConfiguration), (IMP)NSURLSessionConfiguration_defaultSessionConfiguration, "@@:");
    class_addMethod(meta, @selector(ephemeralSessionConfiguration), (IMP)NSURLSessionConfiguration_ephemeralSessionConfiguration, "@@:");
    class_addMethod(meta, @selector(backgroundSessionConfiguration:), (IMP)NSURLSessionConfiguration_backgroundSessionConfiguration, "@@:@");
    class_addMethod(meta, @selector(backgroundSessionConfigurationWithIdentifier:), (IMP)NSURLSessionConfiguration_backgroundSessionConfigurationWithIdentifier, "@@:@");

    objc_registerClassPair(cls);
}

static void registerNSURLSessionTask(void) {
    Class cls = objc_allocateClassPair(NSObjectClass(), "NSURLSessionTask", 0);
    if (!cls) return;

    class_addMethod(cls, @selector(resume), (IMP)NSURLSessionTask_resume, "v@:");
    class_addMethod(cls, @selector(suspend), (IMP)NSURLSessionTask_suspend, "v@:");
    class_addMethod(cls, @selector(cancel), (IMP)NSURLSessionTask_cancel, "v@:");

    objc_registerClassPair(cls);
}

static void registerNSURLSessionDataTask(void) {
    Class taskCls = objc_getClass("NSURLSessionTask");
    if (!taskCls) taskCls = NSObjectClass();

    Class cls = objc_allocateClassPair(taskCls, "NSURLSessionDataTask", 0);
    if (!cls) return;

    objc_registerClassPair(cls);
}

static void registerNSURLSession(void) {
    Class cls = objc_allocateClassPair(NSObjectClass(), "NSURLSession", 0);
    if (!cls) return;

    Class meta = object_getClass(cls);
    class_addMethod(meta, @selector(sharedSession), (IMP)NSURLSession_sharedSession, "@@:");
    class_addMethod(meta, @selector(sessionWithConfiguration:), (IMP)NSURLSession_sessionWithConfiguration, "@@:@");
    class_addMethod(meta, @selector(sessionWithConfiguration:delegate:delegateQueue:), (IMP)NSURLSession_sessionWithConfigurationDelegateQueue, "@@:@@@");

    class_addMethod(cls, @selector(dataTaskWithRequest:), (IMP)NSURLSession_dataTaskWithRequest, "@@:@");
    class_addMethod(cls, @selector(dataTaskWithURL:), (IMP)NSURLSession_dataTaskWithURL, "@@:@");
    class_addMethod(cls, @selector(dataTaskWithRequest:completionHandler:), (IMP)NSURLSession_dataTaskWithRequestCompletionHandler, "@@:@?");
    class_addMethod(cls, @selector(dataTaskWithURL:completionHandler:), (IMP)NSURLSession_dataTaskWithURLCompletionHandler, "@@:@?");
    class_addMethod(cls, @selector(invalidateAndCancel), (IMP)NSURLSession_invalidateAndCancel, "v@:");
    class_addMethod(cls, @selector(finishTasksAndInvalidate), (IMP)NSURLSession_finishTasksAndInvalidate, "v@:");
    class_addMethod(cls, @selector(getTasksWithCompletionHandler:), (IMP)NSURLSession_getTasksWithCompletionHandler, "v@:?");

    objc_registerClassPair(cls);
}

// =============================================================================
// Constructor - runs when dylib is loaded
// =============================================================================

__attribute__((constructor))
static void iOS7StubsInit(void) {
    // Register classes in order of dependencies
    registerSKReceiptRefreshRequest();
    registerNSURLSessionConfiguration();
    registerNSURLSessionTask();
    registerNSURLSessionDataTask();
    registerNSURLSession();
}
