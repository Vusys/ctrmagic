// iOS7Stubs_minimal.m - Minimal stub implementations for iOS 7+ classes
// Uses only objc runtime, no SDK headers required

#include <objc/runtime.h>
#include <objc/message.h>
#include <dispatch/dispatch.h>

// Forward declarations
@class NSObject, NSDictionary, NSString, NSURL, NSURLRequest, NSURLResponse;
@class NSData, NSError, NSOperationQueue;

// =============================================================================
// SKReceiptRefreshRequest (iOS 7.0+, StoreKit)
// =============================================================================

@interface SKReceiptRefreshRequest : NSObject {
    id _receiptProperties;
    id _delegate;
}
@end

@implementation SKReceiptRefreshRequest

- (id)init {
    return self;
}

- (id)initWithReceiptProperties:(id)properties {
    _receiptProperties = properties;
    return self;
}

- (void)setDelegate:(id)delegate {
    _delegate = delegate;
}

- (id)delegate {
    return _delegate;
}

- (void)start {
    // Stub
}

- (void)cancel {
    // Stub
}

@end

// =============================================================================
// NSURLSessionConfiguration (iOS 7.0+, Foundation)
// =============================================================================

@interface NSURLSessionConfiguration : NSObject {
    double _timeoutIntervalForRequest;
    double _timeoutIntervalForResource;
    BOOL _allowsCellularAccess;
    id _HTTPAdditionalHeaders;
}
@end

@implementation NSURLSessionConfiguration

+ (id)defaultSessionConfiguration {
    return [[self alloc] init];
}

+ (id)ephemeralSessionConfiguration {
    return [[self alloc] init];
}

+ (id)backgroundSessionConfiguration:(id)identifier {
    return [[self alloc] init];
}

+ (id)backgroundSessionConfigurationWithIdentifier:(id)identifier {
    return [[self alloc] init];
}

- (id)init {
    _timeoutIntervalForRequest = 60.0;
    _timeoutIntervalForResource = 604800.0;
    _allowsCellularAccess = 1;
    return self;
}

@end

// =============================================================================
// NSURLSessionTask (iOS 7.0+, Foundation)
// =============================================================================

@interface NSURLSessionTask : NSObject {
    unsigned long _taskIdentifier;
    id _originalRequest;
    id _currentRequest;
    id _response;
    long long _countOfBytesReceived;
    long long _countOfBytesSent;
    long long _countOfBytesExpectedToReceive;
    long long _countOfBytesExpectedToSend;
    long _state;
    id _error;
}
@end

@implementation NSURLSessionTask

- (void)resume {
}

- (void)suspend {
}

- (void)cancel {
}

@end

// =============================================================================
// NSURLSessionDataTask (iOS 7.0+, Foundation)
// =============================================================================

@interface NSURLSessionDataTask : NSURLSessionTask
@end

@implementation NSURLSessionDataTask
@end

// =============================================================================
// NSURLSession (iOS 7.0+, Foundation)
// =============================================================================

@interface NSURLSession : NSObject {
    id _configuration;
    id _delegate;
    id _delegateQueue;
}
@end

static id _sharedSession = nil;

@implementation NSURLSession

+ (id)sharedSession {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _sharedSession = [[self alloc] init];
    });
    return _sharedSession;
}

+ (id)sessionWithConfiguration:(id)configuration {
    return [[self alloc] init];
}

+ (id)sessionWithConfiguration:(id)configuration delegate:(id)delegate delegateQueue:(id)queue {
    return [[self alloc] init];
}

- (id)init {
    return self;
}

- (id)dataTaskWithRequest:(id)request {
    return [[NSURLSessionDataTask alloc] init];
}

- (id)dataTaskWithURL:(id)url {
    return [[NSURLSessionDataTask alloc] init];
}

- (id)dataTaskWithRequest:(id)request completionHandler:(void (^)(id, id, id))completionHandler {
    // Call completion handler with nil data, nil response, and an error
    if (completionHandler) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completionHandler(nil, nil, nil);
        });
    }
    return [[NSURLSessionDataTask alloc] init];
}

- (id)dataTaskWithURL:(id)url completionHandler:(void (^)(id, id, id))completionHandler {
    if (completionHandler) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completionHandler(nil, nil, nil);
        });
    }
    return [[NSURLSessionDataTask alloc] init];
}

- (void)invalidateAndCancel {
}

- (void)finishTasksAndInvalidate {
}

- (void)getTasksWithCompletionHandler:(void (^)(id, id, id))completionHandler {
    if (completionHandler) {
        completionHandler(nil, nil, nil);
    }
}

@end

// =============================================================================
// Constructor
// =============================================================================

__attribute__((constructor))
static void iOS7StubsInit(void) {
    // Stub classes loaded
}
