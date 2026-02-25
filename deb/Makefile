DEVICE ?= ipad
DEVICE_USER ?= root
DEVICE_PORT ?= 22
PACKAGE_ID = com.local.ctrm-compat
VERSION = 1.0.1

DEVICE_PASS ?=

ifdef DEVICE_PASS
  SSH = sshpass -p $(DEVICE_PASS) ssh -p $(DEVICE_PORT) -o StrictHostKeyChecking=no $(DEVICE_USER)@$(DEVICE)
  SCP = sshpass -p $(DEVICE_PASS) scp -P $(DEVICE_PORT) -o StrictHostKeyChecking=no
else
  SSH = ssh -p $(DEVICE_PORT) $(DEVICE_USER)@$(DEVICE)
  SCP = scp -P $(DEVICE_PORT)
endif

PREBUILT = prebuilt
STAGE = stage

.PHONY: build-on-device package deploy clean

## build-on-device: compile iOS7Stubs.dylib + patch_binary on the iPad, copy back
build-on-device:
	@echo "==> Uploading sources to device..."
	$(SSH) "mkdir -p /tmp/ctrm-build"
	$(SCP) ../stubs/iOS7Stubs.m ../stubs/patch_binary.c $(DEVICE_USER)@$(DEVICE):/tmp/ctrm-build/

	@echo "==> Compiling on device..."
	$(SSH) "\
		cd /tmp/ctrm-build && \
		echo 'void __dummy(void){}' > dummy.c && \
		clang -arch armv7 -dynamiclib \
			-install_name /System/Library/Frameworks/UIKit.framework/UIKit \
			-o libUIKit_stub.dylib dummy.c && \
		clang -arch armv7 -dynamiclib \
			-install_name /System/Library/Frameworks/CoreTelephony.framework/CoreTelephony \
			-o libCoreTelephony_stub.dylib dummy.c && \
		clang -arch armv7 -dynamiclib -fno-objc-arc -lobjc -Wl,-undefined,dynamic_lookup \
			-Wl,-reexport_library,libUIKit_stub.dylib \
			-Wl,-reexport_library,libCoreTelephony_stub.dylib \
			-o iOS7Stubs.dylib iOS7Stubs.m \
			-Wl,-install_name,/Library/MobileSubstrate/DynamicLibraries/iOS7Stubs.dylib \
			-compatibility_version 1.0.0 -current_version 1.0.0 && \
		ldid -S iOS7Stubs.dylib && \
		clang -arch armv7 -L/var/sdk/usr/lib -o patch_binary patch_binary.c && \
		ldid -S patch_binary && \
		echo 'Build OK'"

	@echo "==> Fetching binaries..."
	mkdir -p $(PREBUILT)
	$(SCP) $(DEVICE_USER)@$(DEVICE):/tmp/ctrm-build/iOS7Stubs.dylib $(PREBUILT)/
	$(SCP) $(DEVICE_USER)@$(DEVICE):/tmp/ctrm-build/patch_binary $(PREBUILT)/

	@echo "==> Build complete. Binaries in $(PREBUILT)/"

## package: assemble staging tree and build .deb
package:
	@test -f $(PREBUILT)/iOS7Stubs.dylib || { echo "Error: run 'make build-on-device' first"; exit 1; }
	@test -f $(PREBUILT)/patch_binary || { echo "Error: run 'make build-on-device' first"; exit 1; }

	rm -rf $(STAGE)
	mkdir -p $(STAGE)/DEBIAN
	mkdir -p $(STAGE)/Library/MobileSubstrate/DynamicLibraries
	mkdir -p $(STAGE)/usr/lib
	mkdir -p $(STAGE)/usr/bin

	# Control files
	cp DEBIAN/control $(STAGE)/DEBIAN/
	cp DEBIAN/postinst $(STAGE)/DEBIAN/
	cp DEBIAN/prerm $(STAGE)/DEBIAN/
	chmod 755 $(STAGE)/DEBIAN/postinst $(STAGE)/DEBIAN/prerm

	# MobileSubstrate tweak (hooks + patcher)
	cp $(PREBUILT)/iOS7Stubs.dylib $(STAGE)/Library/MobileSubstrate/DynamicLibraries/
	cp ../stubs/iOS7Stubs.plist $(STAGE)/Library/MobileSubstrate/DynamicLibraries/

	# dyld replacement library (same dylib, loaded as StoreKit substitute)
	cp $(PREBUILT)/iOS7Stubs.dylib $(STAGE)/usr/lib/

	# Standalone patcher tool
	cp $(PREBUILT)/patch_binary $(STAGE)/usr/bin/

	dpkg-deb -Zgzip -b $(STAGE) $(PACKAGE_ID)_$(VERSION)_iphoneos-arm.deb
	@echo "==> Package: $(PACKAGE_ID)_$(VERSION)_iphoneos-arm.deb"

## deploy: build package, copy to device, install
deploy: package
	$(SCP) $(PACKAGE_ID)_$(VERSION)_iphoneos-arm.deb $(DEVICE_USER)@$(DEVICE):/tmp/
	$(SSH) "dpkg -i /tmp/$(PACKAGE_ID)_$(VERSION)_iphoneos-arm.deb"
	@echo "==> Deployed. Install the IPA and tap the app icon."

## clean: remove build artifacts
clean:
	rm -rf $(STAGE) $(PREBUILT) *.deb
