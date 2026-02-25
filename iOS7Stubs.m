// iOS7Stubs.m - Stub implementations for iOS 7+ classes
// This allows iOS 7+ apps to launch on iOS 6.1.3
// Classes are minimal stubs - they exist to satisfy dyld symbol resolution

#import <Foundation/Foundation.h>

// =============================================================================
// SKReceiptRefreshRequest (iOS 7.0+, StoreKit)
// Used for refreshing App Store receipts
// =============================================================================

@interface SKReceiptRefreshRequest : NSObject
@property (nonatomic, copy) NSDictionary *receiptProperties;
@property (nonatomic, assign) id delegate;
@end

@implementation SKReceiptRefreshRequest
@synthesize receiptProperties = _receiptProperties;
@synthesize delegate = _delegate;

- (id)init {
    return [super init];
}

- (id)initWithReceiptProperties:(NSDictionary *)properties {
    self = [super init];
    if (self) {
        _receiptProperties = [properties copy];
    }
    return self;
}

- (void)start {
    // Stub - do nothing
    // In real iOS 7+, this would refresh the receipt from App Store
    NSLog(@"[iOS7Stubs] SKReceiptRefreshRequest start called (stub)");
}

- (void)cancel {
    NSLog(@"[iOS7Stubs] SKReceiptRefreshRequest cancel called (stub)");
}

@end

// =============================================================================
// NSURLSessionConfiguration (iOS 7.0+, Foundation)
// Configuration for URL sessions
// =============================================================================

@interface NSURLSessionConfiguration : NSObject
@property (nonatomic) NSTimeInterval timeoutIntervalForRequest;
@property (nonatomic) NSTimeInterval timeoutIntervalForResource;
@property (nonatomic) BOOL allowsCellularAccess;
@property (nonatomic, copy) NSDictionary *HTTPAdditionalHeaders;
@end

@implementation NSURLSessionConfiguration
@synthesize timeoutIntervalForRequest = _timeoutIntervalForRequest;
@synthesize timeoutIntervalForResource = _timeoutIntervalForResource;
@synthesize allowsCellularAccess = _allowsCellularAccess;
@synthesize HTTPAdditionalHeaders = _HTTPAdditionalHeaders;

+ (id)defaultSessionConfiguration {
    return [[self alloc] init];
}

+ (id)ephemeralSessionConfiguration {
    return [[self alloc] init];
}

+ (id)backgroundSessionConfiguration:(NSString *)identifier {
    return [[self alloc] init];
}

+ (id)backgroundSessionConfigurationWithIdentifier:(NSString *)identifier {
    return [[self alloc] init];
}

- (id)init {
    self = [super init];
    if (self) {
        _timeoutIntervalForRequest = 60.0;
        _timeoutIntervalForResource = 604800.0;
        _allowsCellularAccess = YES;
    }
    return self;
}

@end

// =============================================================================
// NSURLSessionTask (iOS 7.0+, Foundation)
// Base class for session tasks
// =============================================================================

@interface NSURLSessionTask : NSObject
@property (nonatomic, readonly) NSUInteger taskIdentifier;
@property (nonatomic, readonly, copy) NSURLRequest *originalRequest;
@property (nonatomic, readonly, copy) NSURLRequest *currentRequest;
@property (nonatomic, readonly, copy) NSURLResponse *response;
@property (nonatomic, readonly) int64_t countOfBytesReceived;
@property (nonatomic, readonly) int64_t countOfBytesSent;
@property (nonatomic, readonly) int64_t countOfBytesExpectedToReceive;
@property (nonatomic, readonly) int64_t countOfBytesExpectedToSend;
@property (nonatomic, readonly) NSInteger state;
@property (nonatomic, readonly, copy) NSError *error;
@end

@implementation NSURLSessionTask
@synthesize taskIdentifier = _taskIdentifier;
@synthesize originalRequest = _originalRequest;
@synthesize currentRequest = _currentRequest;
@synthesize response = _response;
@synthesize countOfBytesReceived = _countOfBytesReceived;
@synthesize countOfBytesSent = _countOfBytesSent;
@synthesize countOfBytesExpectedToReceive = _countOfBytesExpectedToReceive;
@synthesize countOfBytesExpectedToSend = _countOfBytesExpectedToSend;
@synthesize state = _state;
@synthesize error = _error;

- (void)resume {
    NSLog(@"[iOS7Stubs] NSURLSessionTask resume called (stub)");
}

- (void)suspend {
    NSLog(@"[iOS7Stubs] NSURLSessionTask suspend called (stub)");
}

- (void)cancel {
    NSLog(@"[iOS7Stubs] NSURLSessionTask cancel called (stub)");
}

@end

// =============================================================================
// NSURLSessionDataTask (iOS 7.0+, Foundation)
// Data task subclass
// =============================================================================

@interface NSURLSessionDataTask : NSURLSessionTask
@end

@implementation NSURLSessionDataTask
@end

// =============================================================================
// NSURLSession (iOS 7.0+, Foundation)
// Modern networking API
// =============================================================================

@interface NSURLSession : NSObject
@property (nonatomic, readonly, copy) NSURLSessionConfiguration *configuration;
@property (nonatomic, readonly) id delegate;
@property (nonatomic, readonly, copy) NSOperationQueue *delegateQueue;
@end

@implementation NSURLSession
@synthesize configuration = _configuration;
@synthesize delegate = _delegate;
@synthesize delegateQueue = _delegateQueue;

static NSURLSession *_sharedSession = nil;

+ (NSURLSession *)sharedSession {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        _sharedSession = [[NSURLSession alloc] init];
    });
    return _sharedSession;
}

+ (NSURLSession *)sessionWithConfiguration:(NSURLSessionConfiguration *)configuration {
    NSURLSession *session = [[NSURLSession alloc] init];
    return session;
}

+ (NSURLSession *)sessionWithConfiguration:(NSURLSessionConfiguration *)configuration
                                  delegate:(id)delegate
                             delegateQueue:(NSOperationQueue *)queue {
    NSURLSession *session = [[NSURLSession alloc] init];
    return session;
}

- (id)init {
    self = [super init];
    return self;
}

- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request {
    NSLog(@"[iOS7Stubs] NSURLSession dataTaskWithRequest called (stub)");
    return [[NSURLSessionDataTask alloc] init];
}

- (NSURLSessionDataTask *)dataTaskWithURL:(NSURL *)url {
    NSLog(@"[iOS7Stubs] NSURLSession dataTaskWithURL called (stub)");
    return [[NSURLSessionDataTask alloc] init];
}

- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request
                            completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))completionHandler {
    NSLog(@"[iOS7Stubs] NSURLSession dataTaskWithRequest:completionHandler called (stub)");
    // Call completion handler with error
    if (completionHandler) {
        NSError *error = [NSError errorWithDomain:@"iOS7StubsErrorDomain"
                                             code:-1
                                         userInfo:@{NSLocalizedDescriptionKey: @"NSURLSession not available on iOS 6"}];
        dispatch_async(dispatch_get_main_queue(), ^{
            completionHandler(nil, nil, error);
        });
    }
    return [[NSURLSessionDataTask alloc] init];
}

- (NSURLSessionDataTask *)dataTaskWithURL:(NSURL *)url
                        completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))completionHandler {
    NSLog(@"[iOS7Stubs] NSURLSession dataTaskWithURL:completionHandler called (stub)");
    if (completionHandler) {
        NSError *error = [NSError errorWithDomain:@"iOS7StubsErrorDomain"
                                             code:-1
                                         userInfo:@{NSLocalizedDescriptionKey: @"NSURLSession not available on iOS 6"}];
        dispatch_async(dispatch_get_main_queue(), ^{
            completionHandler(nil, nil, error);
        });
    }
    return [[NSURLSessionDataTask alloc] init];
}

- (void)invalidateAndCancel {
    NSLog(@"[iOS7Stubs] NSURLSession invalidateAndCancel called (stub)");
}

- (void)finishTasksAndInvalidate {
    NSLog(@"[iOS7Stubs] NSURLSession finishTasksAndInvalidate called (stub)");
}

- (void)getTasksWithCompletionHandler:(void (^)(NSArray *, NSArray *, NSArray *))completionHandler {
    if (completionHandler) {
        completionHandler(@[], @[], @[]);
    }
}

@end

// =============================================================================
// Constructor - runs when dylib is loaded
// =============================================================================

__attribute__((constructor))
static void iOS7StubsInit(void) {
    NSLog(@"[iOS7Stubs] Loaded - providing iOS 7+ class stubs for iOS 6.1.3 compatibility");
}
