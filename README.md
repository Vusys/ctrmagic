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

## Files

### On Device (192.168.1.147)

| Path | Description |
|------|-------------|
| `/tmp/s.dylib` | Current stub dylib (binary loads this) |
| `/Library/MobileSubstrate/DynamicLibraries/iOS7Stubs.dylib` | MobileSubstrate copy |
| `/Library/MobileSubstrate/DynamicLibraries/iOS7Stubs.plist` | Filter for com.zeptolab.ctrm |
| `/var/mobile/Applications/99F06FAF-.../ctrm.premium.app/` | Installed app |
| `/tmp/ios7stubs_debug.log` | Debug output from hooks |

### Source Files (Local)

| File | Description |
|------|-------------|
| `/tmp/iOS7Stubs_v7.m` | Latest stub source with all hooks |
| `/tmp/ctrm_original.bin` | Original unmodified binary |
| `/tmp/ctrm_storekit_replaced.bin` | Binary with patched load commands |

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

## Next Steps

1. **Identify failing stub** - Determine which stub method is returning nil inappropriately at crash offset +2405656
2. **Implement NSURLSession properly** - The app likely needs functional network session objects
3. **Add more method stubs** - Implement methods that return valid mock objects instead of nil
4. **Consider binary patching** - May need to NOP out specific version checks in app code

## Environment

- **Device:** iPad (iOS 6.1.3, jailbroken)
- **IP:** 192.168.1.147
- **Credentials:** mobile/alpine, root/alpine
- **Installed:** MobileSubstrate, AppSync, ldid
- **App:** Cut the Rope: Magic 1.0.0 (com.zeptolab.ctrm)
- **SDK:** iPhoneOS6.1.sdk at `/home/bryan/theos/sdks/`
