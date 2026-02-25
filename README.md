# Cut the Rope: Magic - iOS 6 Compatibility Kit

Run **Cut the Rope: Magic** (iOS 7+ app) on a jailbroken **iOS 6.1.3** iPad.

## Quick Install

SSH into your jailbroken iOS 6 device and run:

```bash
# Copy the repo's stubs/ directory and install.sh to the device
scp -r stubs/ install.sh root@<device-ip>:/tmp/

# On the device:
ssh root@<device-ip>
cd /tmp && bash install.sh
```

The script will:
1. Compile the tweak dylib (or use a pre-compiled copy)
2. Install it as a MobileSubstrate tweak
3. Patch the app binary to load our dylib instead of StoreKit
4. Respring

### Prerequisites

- **MobileSubstrate** (via Cydia)
- **ldid** (via Cydia)
- **clang** (org.coolstar.llvm-clang, via Cydia) - optional if using pre-compiled dylib

### After Install

- Launch Cut the Rope: Magic from SpringBoard
- Debug log: `/tmp/ios7stubs_debug.log`

## How It Works

The app crashes on iOS 6 because dyld can't resolve iOS 7+ symbols at load time:

```
Symbol not found: _OBJC_CLASS_$_SKReceiptRefreshRequest
Expected in: /System/Library/Frameworks/StoreKit.framework/StoreKit
```

Two components fix this:

### 1. Binary Patch

The app binary's `LC_LOAD_DYLIB` for StoreKit is rewritten to point to `/tmp/s.dylib` (our stub library). This must happen at the binary level because dyld resolves these symbols before any code runs.

### 2. MobileSubstrate Tweak (iOS7Stubs.dylib)

A tweak injected via MobileSubstrate that provides:

**Stub classes** for iOS 7+ symbols the app references:
- StoreKit: `SKReceiptRefreshRequest`, `SKPayment`, `SKPaymentQueue`, `SKProductsRequest`, `SKStoreProductViewController`
- Foundation: `NSURLSession`, `NSURLSessionConfiguration`, `NSURLSessionTask`, `NSURLSessionDataTask`, `NSURLSessionUploadTask`
- UIKit: `UIUserNotificationSettings`
- WebKit: `WKWebView`, `WKWebViewConfiguration`

**Runtime hooks:**
- `[[UIDevice currentDevice] systemVersion]` returns `"7.1.2"`
- IMA SDK version checks bypassed (`verifyRuntimeVersion`, `iOSVersion`, etc.)
- HockeyApp `isPreiOS7Environment` returns `NO`
- `+[NSException raise:format:]` and `-[NSException raise]` suppress IMA SDK exceptions
- `objc_exception_throw` C-level hook catches `@throw` statements from IMA SDK
- DDLog/CocoaLumberjack hooks prevent iOS 6 crash in `DDLogMessage` init

**Method stubs:**
- `-[NSBundle appStoreReceiptURL]` returns nil
- `-[UIApplication beginBackgroundTaskWithName:expirationHandler:]` forwards to iOS 6 API

**Symbol rebinding (fishhook-style):**
- `__sincosf_stret` and `__sincos_stret` math functions missing from iOS 6 libSystem

## Repository Structure

```
magic/
├── install.sh                  # All-in-one installation script (run on device)
├── stubs/
│   ├── iOS7Stubs.m             # Tweak source code
│   ├── iOS7Stubs.plist         # MobileSubstrate filter (com.zeptolab.ctrm)
│   └── patch_binary.c          # C tool to patch LC_LOAD_DYLIB in the app binary
└── tweaks/
    ├── CTRMLogger.m            # API tracing tweak (for iOS 8 reference device)
    ├── CTRMLogger.plist        # MobileSubstrate filter
    └── deploy-logger.sh        # Build & deploy script
```

## Manual Build

If you prefer to build manually on the device:

```bash
# Compile the tweak
clang -arch armv7 -dynamiclib -fno-objc-arc -lobjc \
  -o iOS7Stubs.dylib iOS7Stubs.m \
  -Wl,-install_name,/Library/MobileSubstrate/DynamicLibraries/iOS7Stubs.dylib
ldid -S iOS7Stubs.dylib

# Compile the binary patcher
clang -arch armv7 -o patch_binary patch_binary.c

# Install
cp iOS7Stubs.dylib /Library/MobileSubstrate/DynamicLibraries/
cp iOS7Stubs.plist /Library/MobileSubstrate/DynamicLibraries/
cp iOS7Stubs.dylib /tmp/s.dylib

# Patch the binary (find your app path first)
./patch_binary /var/mobile/Applications/*/ctrm.premium.app/ctrm.premium
ldid -S /var/mobile/Applications/*/ctrm.premium.app/ctrm.premium

# Respring
killall -9 SpringBoard
```

## Environment

| | Details |
|---|---|
| **Target device** | iPad, iOS 6.1.3, jailbroken |
| **App** | Cut the Rope: Magic 1.0.0 (`com.zeptolab.ctrm`) |
| **Required** | MobileSubstrate, ldid |
| **Optional** | clang (for compiling from source) |
