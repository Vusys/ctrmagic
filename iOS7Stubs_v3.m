// iOS7Stubs_v3.m - Complete stub implementations for iOS 7+ classes
// Provides stub implementations loaded before app to satisfy dyld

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
// StoreKit Stubs
// =============================================================================

// SKReceiptRefreshRequest (iOS 7.0+)
static id SKReceiptRefreshRequest_init(id self, SEL _cmd) {
    struct objc_super super = { self, NSObjectClass() };
    return ((id(*)(struct objc_super*, SEL))objc_msgSendSuper)(&super, @selector(init));
}

static id SKReceiptRefreshRequest_initWithReceiptProperties(id self, SEL _cmd, id properties) {
    return SKReceiptRefreshRequest_init(self, _cmd);
}

static void SKReceiptRefreshRequest_start(id self, SEL _cmd) {}
static void SKReceiptRefreshRequest_cancel(id self, SEL _cmd) {}

static void SKReceiptRefreshRequest_setDelegate(id self, SEL _cmd, id delegate) {
    objc_setAssociatedObject(self, "delegate", delegate, OBJC_ASSOCIATION_ASSIGN);
}

static id SKReceiptRefreshRequest_delegate(id self, SEL _cmd) {
    return objc_getAssociatedObject(self, "delegate");
}

// SKPayment - exists on iOS 6 but stub anyway for safety
static id SKPayment_paymentWithProduct(id self, SEL _cmd, id product) {
    Class cls = objc_getClass("SKPayment");
    return class_createInstance(cls, 0);
}

static id SKPayment_paymentWithProductIdentifier(id self, SEL _cmd, id identifier) {
    Class cls = objc_getClass("SKPayment");
    return class_createInstance(cls, 0);
}

static id SKPayment_productIdentifier(id self, SEL _cmd) {
    return objc_getAssociatedObject(self, "productIdentifier");
}

static int SKPayment_quantity(id self, SEL _cmd) {
    return 1;
}

// SKPaymentQueue - exists on iOS 6 but stub anyway
static id SKPaymentQueue_defaultQueue(id self, SEL _cmd) {
    static id queue = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class cls = objc_getClass("SKPaymentQueue");
        queue = class_createInstance(cls, 0);
    });
    return queue;
}

static void SKPaymentQueue_addPayment(id self, SEL _cmd, id payment) {}
static void SKPaymentQueue_restoreCompletedTransactions(id self, SEL _cmd) {}
static void SKPaymentQueue_finishTransaction(id self, SEL _cmd, id transaction) {}
static void SKPaymentQueue_addTransactionObserver(id self, SEL _cmd, id observer) {
    objc_setAssociatedObject(self, "observer", observer, OBJC_ASSOCIATION_RETAIN);
}
static void SKPaymentQueue_removeTransactionObserver(id self, SEL _cmd, id observer) {
    objc_setAssociatedObject(self, "observer", nil, OBJC_ASSOCIATION_RETAIN);
}
static BOOL SKPaymentQueue_canMakePayments(id self, SEL _cmd) {
    return NO;  // Return NO to indicate IAP not available
}

// SKProductsRequest - exists on iOS 6 but stub
static id SKProductsRequest_initWithProductIdentifiers(id self, SEL _cmd, id identifiers) {
    struct objc_super super = { self, NSObjectClass() };
    return ((id(*)(struct objc_super*, SEL))objc_msgSendSuper)(&super, @selector(init));
}

static void SKProductsRequest_start(id self, SEL _cmd) {
    // Call delegate with empty response
    id delegate = objc_getAssociatedObject(self, "delegate");
    if (delegate) {
        // Would call productsRequest:didReceiveResponse: but we don't have a response object
    }
}

static void SKProductsRequest_cancel(id self, SEL _cmd) {}

static void SKProductsRequest_setDelegate(id self, SEL _cmd, id delegate) {
    objc_setAssociatedObject(self, "delegate", delegate, OBJC_ASSOCIATION_ASSIGN);
}

// SKStoreProductViewController (iOS 6.0+)
static void SKStoreProductViewController_loadProductWithParameters(id self, SEL _cmd, id params, void(^completion)(BOOL, id)) {
    if (completion) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(NO, nil);  // Report failure
        });
    }
}

// =============================================================================
// NSURLSession Stubs (iOS 7.0+)
// =============================================================================

static id NSURLSessionConfiguration_defaultSessionConfiguration(id self, SEL _cmd) {
    Class cls = objc_getClass("NSURLSessionConfiguration");
    return class_createInstance(cls, 0);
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

static void NSURLSessionTask_resume(id self, SEL _cmd) {}
static void NSURLSessionTask_suspend(id self, SEL _cmd) {}
static void NSURLSessionTask_cancel(id self, SEL _cmd) {}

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

static void NSURLSession_invalidateAndCancel(id self, SEL _cmd) {}
static void NSURLSession_finishTasksAndInvalidate(id self, SEL _cmd) {}

static void NSURLSession_getTasksWithCompletionHandler(id self, SEL _cmd, void (^handler)(id, id, id)) {
    if (handler) handler(nil, nil, nil);
}

// =============================================================================
// Register all classes
// =============================================================================

static void registerSKReceiptRefreshRequest(void) {
    Class cls = objc_allocateClassPair(NSObjectClass(), "SKReceiptRefreshRequest", 0);
    if (!cls) return;

    class_addMethod(cls, @selector(init), (IMP)SKReceiptRefreshRequest_init, "@@:");
    class_addMethod(cls, @selector(initWithReceiptProperties:), (IMP)SKReceiptRefreshRequest_initWithReceiptProperties, "@@:@");
    class_addMethod(cls, @selector(start), (IMP)SKReceiptRefreshRequest_start, "v@:");
    class_addMethod(cls, @selector(cancel), (IMP)SKReceiptRefreshRequest_cancel, "v@:");
    class_addMethod(cls, @selector(setDelegate:), (IMP)SKReceiptRefreshRequest_setDelegate, "v@:@");
    class_addMethod(cls, @selector(delegate), (IMP)SKReceiptRefreshRequest_delegate, "@@:");

    objc_registerClassPair(cls);
}

static void registerSKPayment(void) {
    // Check if class already exists (it should on iOS 6)
    if (objc_getClass("SKPayment")) return;

    Class cls = objc_allocateClassPair(NSObjectClass(), "SKPayment", 0);
    if (!cls) return;

    Class meta = object_getClass(cls);
    class_addMethod(meta, @selector(paymentWithProduct:), (IMP)SKPayment_paymentWithProduct, "@@:@");
    class_addMethod(meta, @selector(paymentWithProductIdentifier:), (IMP)SKPayment_paymentWithProductIdentifier, "@@:@");
    class_addMethod(cls, @selector(productIdentifier), (IMP)SKPayment_productIdentifier, "@@:");
    class_addMethod(cls, @selector(quantity), (IMP)SKPayment_quantity, "i@:");

    objc_registerClassPair(cls);
}

static void registerSKPaymentQueue(void) {
    // Check if class already exists (it should on iOS 6)
    if (objc_getClass("SKPaymentQueue")) return;

    Class cls = objc_allocateClassPair(NSObjectClass(), "SKPaymentQueue", 0);
    if (!cls) return;

    Class meta = object_getClass(cls);
    class_addMethod(meta, @selector(defaultQueue), (IMP)SKPaymentQueue_defaultQueue, "@@:");
    class_addMethod(meta, @selector(canMakePayments), (IMP)SKPaymentQueue_canMakePayments, "c@:");
    class_addMethod(cls, @selector(addPayment:), (IMP)SKPaymentQueue_addPayment, "v@:@");
    class_addMethod(cls, @selector(restoreCompletedTransactions), (IMP)SKPaymentQueue_restoreCompletedTransactions, "v@:");
    class_addMethod(cls, @selector(finishTransaction:), (IMP)SKPaymentQueue_finishTransaction, "v@:@");
    class_addMethod(cls, @selector(addTransactionObserver:), (IMP)SKPaymentQueue_addTransactionObserver, "v@:@");
    class_addMethod(cls, @selector(removeTransactionObserver:), (IMP)SKPaymentQueue_removeTransactionObserver, "v@:@");

    objc_registerClassPair(cls);
}

static void registerSKProductsRequest(void) {
    // Check if class already exists (it should on iOS 6)
    if (objc_getClass("SKProductsRequest")) return;

    Class cls = objc_allocateClassPair(NSObjectClass(), "SKProductsRequest", 0);
    if (!cls) return;

    class_addMethod(cls, @selector(initWithProductIdentifiers:), (IMP)SKProductsRequest_initWithProductIdentifiers, "@@:@");
    class_addMethod(cls, @selector(start), (IMP)SKProductsRequest_start, "v@:");
    class_addMethod(cls, @selector(cancel), (IMP)SKProductsRequest_cancel, "v@:");
    class_addMethod(cls, @selector(setDelegate:), (IMP)SKProductsRequest_setDelegate, "v@:@");

    objc_registerClassPair(cls);
}

static void registerSKStoreProductViewController(void) {
    // Check if class already exists (it should on iOS 6)
    if (objc_getClass("SKStoreProductViewController")) return;

    Class uivc = objc_getClass("UIViewController");
    if (!uivc) uivc = NSObjectClass();

    Class cls = objc_allocateClassPair(uivc, "SKStoreProductViewController", 0);
    if (!cls) return;

    class_addMethod(cls, @selector(loadProductWithParameters:completionBlock:), (IMP)SKStoreProductViewController_loadProductWithParameters, "v@:@?");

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
    // Register iOS 7+ StoreKit classes (only SKReceiptRefreshRequest is truly new)
    registerSKReceiptRefreshRequest();

    // Register these only if they don't exist (they should on iOS 6)
    registerSKPayment();
    registerSKPaymentQueue();
    registerSKProductsRequest();
    registerSKStoreProductViewController();

    // Register iOS 7+ Foundation classes
    registerNSURLSessionConfiguration();
    registerNSURLSessionTask();
    registerNSURLSessionDataTask();
    registerNSURLSession();
}
