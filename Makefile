THEOS ?= $(HOME)/theos

TARGET = iphone:6.1:6.0
ARCHS = armv7
THEOS_BUILD_DIR = debs
GO_EASY_ON_ME = 1

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = iOS7Stubs
iOS7Stubs_FILES = stubs/iOS7Stubs.m
iOS7Stubs_CFLAGS = -fno-objc-arc
iOS7Stubs_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries
# The patched game looks here for everything in UIKit and CoreTelephony, so this passes on the real ones too.
iOS7Stubs_LDFLAGS = -Wl,-undefined,dynamic_lookup -Wl,-reexport_framework,UIKit -Wl,-reexport_framework,CoreTelephony \
	-compatibility_version 1.0.0 -current_version 1.0.0
# Theos would also copy it into its own folder. It's installed below instead.
iOS7Stubs_INSTALL = 0

TOOL_NAME = patch_binary
patch_binary_FILES = stubs/patch_binary.c

include $(THEOS_MAKE_PATH)/library.mk
include $(THEOS_MAKE_PATH)/tool.mk

# The dylib does two jobs, so there are two copies. MobileSubstrate loads the first for its hooks, and the patched game
# loads the one in /usr/lib in place of the frameworks that iOS 6 lacks.
after-stage::
	$(ECHO_NOTHING)install -d "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries" "$(THEOS_STAGING_DIR)/usr/lib"$(ECHO_END)
	$(ECHO_NOTHING)install -m 644 stubs/iOS7Stubs.plist "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/"$(ECHO_END)
	$(ECHO_NOTHING)install -m 755 "$(THEOS_OBJ_DIR)/iOS7Stubs.dylib" "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/"$(ECHO_END)
	$(ECHO_NOTHING)install -m 755 "$(THEOS_OBJ_DIR)/iOS7Stubs.dylib" "$(THEOS_STAGING_DIR)/usr/lib/"$(ECHO_END)
