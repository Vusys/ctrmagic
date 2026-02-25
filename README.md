# Cut the Rope: Magic - iOS 6 Compatibility Kit

Run **Cut the Rope: Magic** (iOS 7+ app) on a jailbroken **iOS 6.1.3** iPad.

## Quick Install (deb package)

```bash
# On your computer — build the package
cd deb
make build-on-device   # compiles on the iPad via SSH
make deploy            # builds .deb, copies to device, installs

# On the device — install the app
ipainstaller /tmp/magic.ipa

# Tap the app icon — the binary is patched automatically on first launch
```

Or manually:

```bash
scp tweak.deb magic.ipa root@<device-ip>:/tmp/
ssh root@<device-ip>
dpkg -i /tmp/tweak.deb
ipainstaller /tmp/magic.ipa
# Tap the app icon
```

### Prerequisites

- **MobileSubstrate** (via Cydia)
- **ldid** (via Cydia)
- **clang** (org.coolstar.llvm-clang, via Cydia) — for on-device compilation
- **AppSync** (via Cydia) — for IPA installation

### After Install

- Launch Cut the Rope: Magic from SpringBoard
- First launch: SpringBoard hook patches the binary automatically
- Debug log: `/tmp/ios7stubs_debug.log`
- Uninstall: `dpkg -r com.local.ctrm-compat` (restores original binary from backup)

## How It Works

The app crashes on iOS 6 because dyld can't resolve iOS 7+ symbols at load time:

```
Symbol not found: _OBJC_CLASS_$_SKReceiptRefreshRequest
Expected in: /System/Library/Frameworks/StoreKit.framework/StoreKit
```

Three components fix this:

### 1. Patch-on-Launch (SpringBoard hook)

The tweak loads into SpringBoard via MobileSubstrate. When the user taps the CTRM icon, the hook:
1. Finds the app binary in `/var/mobile/Applications/`
2. Checks if the `LC_LOAD_DYLIB` still references StoreKit
3. If so: backs up the binary, rewrites the StoreKit path to `/usr/lib/iOS7Stubs.dylib`, re-signs with `ldid`
4. Lets the launch proceed

### 2. Stub Library (`/usr/lib/iOS7Stubs.dylib`)

Loaded by dyld as the StoreKit replacement. Provides stub classes for iOS 7+ symbols:
- StoreKit: `SKReceiptRefreshRequest`, `SKPayment`, `SKPaymentQueue`, `SKProductsRequest`, `SKStoreProductViewController`
- Foundation: `NSURLSession`, `NSURLSessionConfiguration`, `NSURLSessionTask`, `NSURLSessionDataTask`, `NSURLSessionUploadTask`
- UIKit: `UIUserNotificationSettings`
- WebKit: `WKWebView`, `WKWebViewConfiguration`
- Math: `__sincosf_stret`, `__sincos_stret`

### 3. MobileSubstrate Tweak (runtime hooks)

Injected into the CTRM process at launch. Provides:

**Version spoofing:** `[[UIDevice currentDevice] systemVersion]` returns `"7.1.2"`

**SDK bypasses:** IMA SDK version checks, HockeyApp `isPreiOS7Environment`, DDLog crash prevention

**Exception suppression:** `+[NSException raise:format:]`, `-[NSException raise]`, and C-level `objc_exception_throw` hook — all suppress IMA SDK exceptions

**Method stubs:** `-[NSBundle appStoreReceiptURL]`, `-[UIApplication beginBackgroundTaskWithName:expirationHandler:]`

**Symbol rebinding:** fishhook-style patching of `__sincosf_stret` / `__sincos_stret` lazy symbol pointers

## Deb Package Layout

```
/Library/MobileSubstrate/DynamicLibraries/
    iOS7Stubs.dylib           ← MobileSubstrate injection (hooks + SpringBoard patcher)
    iOS7Stubs.plist           ← Filter: com.apple.springboard + com.zeptolab.ctrm
/usr/lib/
    iOS7Stubs.dylib           ← dyld loads this as StoreKit replacement
/usr/bin/
    patch_binary              ← Standalone tool for manual use
```

Both dylib copies are the same file. MobileSubstrate loads one for hooks; dyld loads the other for stub symbols.

## Repository Structure

```
magic/
├── README.md
├── install.sh                  # Legacy all-in-one script (run on device)
├── deb/
│   ├── Makefile                # build-on-device, package, deploy, clean
│   └── DEBIAN/
│       ├── control             # Package metadata
│       ├── postinst            # Signs dylibs after install
│       └── prerm               # Restores binary backup on removal
├── stubs/
│   ├── iOS7Stubs.m             # Tweak source (stubs + hooks + SpringBoard patcher)
│   ├── iOS7Stubs.plist         # MobileSubstrate filter
│   └── patch_binary.c          # Standalone binary patcher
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
  -framework CoreFoundation \
  -o iOS7Stubs.dylib iOS7Stubs.m \
  -Wl,-install_name,/Library/MobileSubstrate/DynamicLibraries/iOS7Stubs.dylib
ldid -S iOS7Stubs.dylib

# Compile the binary patcher
clang -arch armv7 -o patch_binary patch_binary.c

# Install
cp iOS7Stubs.dylib /Library/MobileSubstrate/DynamicLibraries/
cp iOS7Stubs.plist /Library/MobileSubstrate/DynamicLibraries/
cp iOS7Stubs.dylib /usr/lib/iOS7Stubs.dylib

# Respring to activate SpringBoard hook
killall -9 SpringBoard

# Now just install the IPA and tap the icon — patching is automatic
```

## Environment

| | Details |
|---|---|
| **Target device** | iPad, iOS 6.1.3, jailbroken |
| **App** | Cut the Rope: Magic 1.0.0 (`com.zeptolab.ctrm`) |
| **Required** | MobileSubstrate, ldid, AppSync |
| **Optional** | clang (for compiling from source) |
