# Cut the Rope: Magic on iOS 6.1.3

Attempting to run Cut the Rope: Magic (iOS 7+ app) on a jailbroken iOS 6.1.3 iPad.

## Problem

The app crashes on launch with:
```
Symbol not found: _OBJC_CLASS_$_SKReceiptRefreshRequest
Expected in: /System/Library/Frameworks/StoreKit.framework/StoreKit
```

This is a **dyld load-time failure** - the dynamic linker can't resolve iOS 7+ class symbols that don't exist on iOS 6.

### iOS 7+ Classes Referenced by the Binary

| Class | Minimum iOS | Framework |
|-------|-------------|-----------|
| `SKReceiptRefreshRequest` | 7.0 | StoreKit |
| `NSURLSession` | 7.0 | Foundation |
| `NSURLSessionConfiguration` | 7.0 | Foundation |
| `NSURLSessionDataTask` | 7.0 | Foundation |
| `NSURLSessionUploadTask` | 7.0 | Foundation |
| `WKWebView` | 8.0 | WebKit |
| `WKWebViewConfiguration` | 8.0 | WebKit |
| `UIUserNotificationSettings` | 8.0 | UIKit |

### Additional Challenges

- **Google IMA SDK** - Embedded video ads SDK that checks iOS version and throws exception "IMA SDK requires at least iOS %@"
- **HockeyApp SDK** - Crash reporting SDK with `isPreiOS7Environment` checks

## Solution Approach

### Phase 1: Dyld Symbol Resolution ✅

Created a stub dylib (`iOS7Stubs.dylib`) that exports the missing iOS 7+ class symbols. The binary was patched to load our dylib instead of the real StoreKit framework.

**Technique:** Replaced the StoreKit load path in the binary's LC_LOAD_DYLIB command with `/tmp/s.dylib` pointing to our stub library.

### Phase 2: IMA SDK Version Bypass ✅

The IMA SDK checks iOS version via `[IMAEnvironmentUtils verifyRuntimeVersion]` and throws an exception if running on iOS < 7.

**Solution:** Hook `[[UIDevice currentDevice] systemVersion]` to return "7.1.2" instead of "6.1.3".

### Phase 3: Runtime Stubs (In Progress)

The app now gets past dyld and the version check, but crashes when trying to use our stub classes which return nil for most operations.

## Current Status

| Phase | Status | Notes |
|-------|--------|-------|
| Dyld symbol resolution | ✅ Complete | Binary patched, symbols exported |
| IMA SDK version check | ✅ Bypassed | systemVersion returns "7.1.2" |
| HockeyApp version check | ✅ Bypassed | isPreiOS7Environment returns NO |
| Runtime functionality | ❌ Crashing | Stubs too minimal |

### Latest Crash

```
Exception Type:  EXC_BAD_ACCESS (SIGSEGV)
Exception Codes: KERN_INVALID_ADDRESS at 0x00000038
```

Crash is in Foundation string operations when app tries to use a nil object returned from stub classes. This is a different crash location (+2405656) than the original IMA SDK exception (+3497222).

## Repository Structure

```
magic/
├── README.md
├── stubs/
│   └── iOS7Stubs.m          # Stub dylib source (deployed to iOS 6 device)
└── tweaks/
    ├── CTRMLogger.m          # API tracing tweak (for iOS 8 device)
    ├── CTRMLogger.plist      # MobileSubstrate filter
    └── deploy-logger.sh      # Build & deploy script
```

## Files on iOS 6 Device (192.168.1.147)

| Path | Description |
|------|-------------|
| `/tmp/s.dylib` | Current stub dylib (binary loads this) |
| `/Library/MobileSubstrate/DynamicLibraries/iOS7Stubs.dylib` | MobileSubstrate copy |
| `/Library/MobileSubstrate/DynamicLibraries/iOS7Stubs.plist` | Filter for com.zeptolab.ctrm |
| `/var/mobile/Applications/99F06FAF-.../ctrm.premium.app/` | Installed app |
| `/tmp/ios7stubs_debug.log` | Debug output from hooks |

## Stub Implementation

The dylib provides:

### Root Classes (NS_ROOT_CLASS)
Minimal implementations with manual memory management:
- `+alloc` - calloc(1, 64) with object_setClass
- `-init` - returns self
- `-retain/-release/-autorelease` - no-op (objects leak but don't crash)
- `-respondsToSelector:` - checks actual method list

### Stubbed Classes
- StoreKit: `SKReceiptRefreshRequest`, `SKPayment`, `SKPaymentQueue`, `SKProductsRequest`, `SKStoreProductViewController`
- Foundation: `NSURLSession`, `NSURLSessionConfiguration`, `NSURLSessionTask`, `NSURLSessionDataTask`, `NSURLSessionUploadTask`
- UIKit: `UIUserNotificationSettings`
- WebKit: `WKWebView`, `WKWebViewConfiguration`

### Runtime Hooks
- `+[IMAEnvironmentUtils verifyRuntimeVersion]` → no-op
- `+[IMAEnvironmentUtils iOSVersion]` → returns "7.1.2"
- `+[IMAEnvironmentUtils minimalRuntimeVersion]` → returns "7.1.2"
- `-[IMAAdsLoader processVersionTooOldError]` → no-op
- `-[BITHockeyBaseManager isPreiOS7Environment]` → returns NO
- `-[UIDevice systemVersion]` → returns "7.1.2"

## Build Commands

```bash
# Compile on device
cd /tmp && clang -arch armv7 -dynamiclib -fno-objc-arc -lobjc \
  -o iOS7Stubs.dylib iOS7Stubs.m \
  -Wl,-install_name,/Library/MobileSubstrate/DynamicLibraries/iOS7Stubs.dylib,\
-current_version,1.0.0,-compatibility_version,1.0.0

# Sign
ldid -S iOS7Stubs.dylib

# Deploy
cp iOS7Stubs.dylib /Library/MobileSubstrate/DynamicLibraries/
cp iOS7Stubs.dylib /tmp/s.dylib
```

## Debug Output Example

```
+load
=== Installing hooks ===
Created fake version 7.1.2
Found UIDevice
Hooked systemVersion
=== Hooks complete ===
constructor
>>> systemVersion - returning 7.1.2 <<<
>>> systemVersion - returning 7.1.2 <<<
>>> systemVersion - returning 7.1.2 <<<
>>> systemVersion - returning 7.1.2 <<<
>>> systemVersion - returning 7.1.2 <<<
>>> systemVersion - returning 7.1.2 <<<
```

## CTRMLogger (iOS 8 Tracing Tweak)

A MobileSubstrate tweak for a **jailbroken iOS 8.4.1** device that traces all iOS 7+ API calls the app makes. This data tells us exactly which stub methods need real implementations.

### What It Captures

1. **Class metadata** - Instance sizes, method lists, ivar layouts for all stubbed classes
2. **NSURLSession** - Every session creation, data task, upload task, resume/cancel
3. **StoreKit** - Payment queue operations, product requests, observers
4. **WKWebView** - Creation and configuration
5. **IMA SDK** - Version checks, ads loader initialization
6. **HockeyApp** - iOS version detection calls

### Deploy

```bash
# To iOS 8.4.1 device:
./tweaks/deploy-logger.sh <device-ip> [password]

# Launch app, play for a bit, then pull the log:
scp mobile@<device-ip>:/var/mobile/Documents/ctrm_api_trace.log .
```

### Output

The log file (`ctrm_api_trace.log`) contains:
- Full class dumps (instance sizes, methods, ivars) for every class we need to stub
- Every traced API call with arguments and return values
- URLs from network requests

## Next Steps

1. **Deploy CTRMLogger on iOS 8.4.1** - Capture real API usage data
2. **Analyze trace log** - Determine which methods need real implementations
3. **Fix stubs based on trace data** - Match instance sizes, implement called methods
4. **Fix crash at +2405656** - Likely a stub returning nil where a real object is needed

## Environment

### iOS 6.1.3 (Target)
- **Device:** iPad, jailbroken
- **IP:** 192.168.1.147
- **Credentials:** mobile/alpine, root/alpine
- **Installed:** MobileSubstrate, AppSync, ldid

### iOS 8.4.1 (Reference, Pending)
- Needed for running CTRMLogger to capture real API behavior

### App
- **Name:** Cut the Rope: Magic 1.0.0
- **Bundle ID:** com.zeptolab.ctrm
- **SDK:** iPhoneOS6.1.sdk at `/home/bryan/theos/sdks/`
