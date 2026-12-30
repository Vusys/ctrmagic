# Cut the Rope: Magic - iOS 6 Compatibility Kit

As it turns out, Claude Code can reverse engineer backwards compatibility for legacy iOS games from crash dumps and bespoke logging tweaks if you give it SSH connections to jailbroken iPads. Neat.

Run **Cut the Rope: Magic** (iOS 7+) on iOS 6.1.3. The only classic Cut the Rope game missing from iOS 6 now runs. Tested on an iPad 2 (iOS 6.1.3) and iPad 4 (iOS 6.1.3, tethered boot), and as far as the first level on an emulated iPod touch 4G (iOS 6.1.6).

[![About screen (v1.0.0)](screenshots/IMG_0006_thumb.png)](screenshots/IMG_0006.png) [![Gameplay (v1.0.0)](screenshots/IMG_0007_thumb.png)](screenshots/IMG_0007.png)

## Compatibility

| Version | Binary | Arch | Launch | Gameplay | Notes |
|---------|--------|------|--------|----------|-------|
| 1.0.0 | `ctrm.premium` | FAT (armv7) | Yes | Yes | Full iPad version, fully playable |
| 1.1.0 | `ctrm.release` | FAT (armv7) | Yes | **Freezes** | |
| 1.1.1 – 1.4.1 | `ctrm.release` | armv7 thin | Yes | Untested | iPhone-only UI (UIDeviceFamily=[1]) |
| 1.4.2 | `ctrm.release` | armv7 thin | Yes | **Freezes** | Universal UI; freezes entering first level |
| 1.5.0 – 1.6.0 | `ctrm.release` | armv7 thin | Untested | Untested | Adds AdSupport/Social/WebKit links |
| 1.7.0 – 1.8.1 | `ctrm` | armv7 thin | Untested | Untested | |
| 1.9.0+ | `ctrm` | **arm64 only** | No | No | Not patchable (no armv7 slice) |

### Known Issues

- **v1.4.2 level freeze:** The app launches and menus work, but entering any level causes a freeze. Investigation shows it's not IMA ads, not WKWebView, and not MPMoviePlayer — likely something deeper in the game engine's level-loading code path. The main thread stays responsive (run loop running) but the level never loads.
- **v1.1.1–1.4.1** have `UIDeviceFamily=[1]` (iPhone only), so they render at iPhone resolution on iPad.

## Install

Add `http://vusys.github.io/cydia` as a source in Cydia and install **CTRM iOS 6 Compatibility**, or get the `.deb` from
[Releases](https://github.com/Vusys/ctrmagic/releases) and run `dpkg -i` on it.

The game isn't included. You need your own decrypted IPA, and AppSync to install it. The game says it needs iOS 7, so
either use `ipainstaller`, or set `MinimumOSVersion` to 6.0 in a copy's `Info.plist`.

### After Install

- Respring, then launch Cut the Rope: Magic
- First launch: SpringBoard hook patches the binary automatically
- Debug log: `/tmp/ios7stubs_debug.log`
- Uninstall: `dpkg -r com.vusys.ctrm-compat` (restores original binary from backup)

## How It Works

The app requires iOS 7+ and links against frameworks whose dylibs are missing or incomplete on iOS 6. Three components fix this:

### 1. Patch-on-Launch (SpringBoard hook)

The tweak loads into SpringBoard via MobileSubstrate. When the user taps the CTRM icon, the hook:
1. Finds the app binary in `/var/mobile/Applications/` (supports `ctrm.premium`, `ctrm.release`, `ctrm`)
2. Checks if any `LC_LOAD_DYLIB` entries reference frameworks that need redirection
3. If so: backs up the binary, rewrites the paths to `/usr/lib/iOS7Stubs.dylib`, re-signs with `ldid`
4. Lets the launch proceed

**Redirected frameworks:**
- **StoreKit** — dylib not loadable on iOS 6
- **WebKit** — not present on iOS 6 (added in iOS 8)
- **UIKit, CoreTelephony** — present but missing iOS 7+ symbols; our dylib re-exports the real frameworks and adds the missing constants

**Not redirected** (present in iOS 6 dyld shared cache): Accounts, AdSupport, Social

### 2. Stub Library (`/usr/lib/iOS7Stubs.dylib`)

Loaded by dyld as the replacement for patched frameworks. Uses `LC_REEXPORT_DYLIB` to re-export UIKit and CoreTelephony (so all original symbols still resolve), while adding:

- **StoreKit stubs:** `SKReceiptRefreshRequest`, `SKPayment`, `SKPaymentQueue`, `SKProductsRequest`, `SKStoreProductViewController`, etc.
- **Foundation stubs:** `NSURLSessionConfiguration`, `NSURLSessionTask`, `NSURLSessionDataTask`, etc.
- **UIKit stubs:** `UIUserNotificationSettings`, plus iOS 7+ constants (`UITransitionContextToViewControllerKey`, `UIFontDescriptorTraitsAttribute`, etc.)
- **WebKit stubs:** `WKWebView`, `WKWebViewConfiguration`, `WKNavigation`, etc.
- **AdSupport stubs:** `ASIdentifierManager`
- **Social stubs:** `SLComposeViewController`
- **Math:** `__sincosf_stret`, `__sincos_stret` (compiler-generated, missing on iOS 6)

### 3. MobileSubstrate Tweak (runtime hooks)

Injected into the CTRM process at launch:

- **Version spoofing:** `[[UIDevice currentDevice] systemVersion]` returns `"7.1.2"`
- **SDK neutralization:** Branch SDK (`+[Branch getInstance]` → nil), OneSignal (`initWithLaunchOptions:` → no-op, `+[OneSignalTrackIAP canTrack]` → NO)
- **IMA/Brightcove ads:** `IMAAdsLoader initWithSettings:` neutered (skips JS bridge creation), `BCOVIMASession requestAdsCuePoint:` skipped, `IMAAdsLoader requestAdsWithRequest:` → immediate failure
- **BCOVCuePoint compare:** safe wrapper to prevent Brightcove SDK crash
- **MPMoviePlayerControllerOld:** 33 methods added dynamically (iOS 6 internal variant lacks modern API)
- **SDK bypasses:** IMA SDK version checks, HockeyApp `isPreiOS7Environment`, DDLog crash prevention
- **Exception handling:** `+[NSException raise:format:]`, `-[NSException raise]`, C-level `objc_exception_throw` hook via MSHookFunction
- **Method stubs:** `-[NSBundle appStoreReceiptURL]`, `-[UIApplication beginBackgroundTaskWithName:expirationHandler:]`
- **Symbol rebinding:** fishhook-style patching of `__sincosf_stret` / `__sincos_stret` lazy symbol pointers

## Deb Package Layout

```
/Library/MobileSubstrate/DynamicLibraries/
    iOS7Stubs.dylib           ← MobileSubstrate injection (hooks + SpringBoard patcher)
    iOS7Stubs.plist           ← Filter: com.apple.springboard + com.zeptolab.ctrm
/usr/lib/
    iOS7Stubs.dylib           ← dyld loads this as framework replacement
/usr/bin/
    patch_binary              ← Standalone tool for manual use
```

Both dylib copies are the same file. MobileSubstrate loads one for hooks; dyld loads the other for stub symbols.

## Build

You need [Theos](https://theos.dev) and an iPhoneOS 6.1 SDK.

    make package FINALPACKAGE=1

The package goes in `debs/packages`. GitHub builds every push with
[legacy-ios-actions](https://github.com/Vusys/legacy-ios-actions). To release, change `Version` in `control`, commit,
then push a matching tag such as `v1.2.1`.

## Repository Structure

```
├── control                     # Package metadata
├── Makefile
├── layout/DEBIAN/
│   ├── postinst                # Signs dylibs after install
│   └── prerm                   # Restores binary backup on removal
├── stubs/
│   ├── iOS7Stubs.m             # Tweak source (stubs + hooks + SpringBoard patcher)
│   ├── iOS7Stubs.plist         # MobileSubstrate filter
│   └── patch_binary.c          # Standalone binary patcher
└── tweaks/
    ├── CTRMLogger.m            # API tracing tweak (for iOS 8 reference device)
    ├── CTRMLogger.plist        # MobileSubstrate filter
    └── deploy-logger.sh        # Build & deploy script
```

## Licence

[MIT](LICENSE). Cut the Rope is a trademark of ZeptoLab, who have nothing to do with this project.
