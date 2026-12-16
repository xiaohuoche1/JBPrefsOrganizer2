# User-requested build commands:
# make clean package THEOS_PACKAGE_SCHEME=rootless THEOS_PACKAGE_DEBUG=0
# make clean package THEOS_PACKAGE_SCHEME=roothide THEOS_PACKAGE_DEBUG=0
TARGET = iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
INSTALL_TARGET_PROCESSES = Preferences
ifeq ($(THEOS_PACKAGE_DEBUG),0)
FINALPACKAGE = 1
DEBUG = 0
endif
# Apple signing on Xcode hosts signs both genuine slices after stripping.
# Non-Xcode/device builds keep the Theos default signer.
ifneq ($(shell command -v xcrun 2>/dev/null),)
TARGET_CODESIGN = /usr/bin/codesign
TARGET_CODESIGN_FLAGS = --force --sign - --timestamp=none --identifier com.jiboteng.prefsorganizer
endif
include $(THEOS)/makefiles/common.mk
TWEAK_NAME = JBOOrganizer
JBOOrganizer_FILES = Sources/Tweak.xm Sources/JBOCore.m Sources/JBOListController.m Sources/JBOItemEditor.m Sources/JBOEntryEditor.m Sources/JBOOrder.c Sources/JBOControls.m Sources/JBOSettingsController.m
JBOOrganizer_FRAMEWORKS = UIKit Foundation CoreFoundation PhotosUI UniformTypeIdentifiers ImageIO
JBOOrganizer_PRIVATE_FRAMEWORKS = Preferences
JBOOrganizer_LDFLAGS = -F$(THEOS_PROJECT_DIR)/Frameworks
JBOOrganizer_CFLAGS = -ISources -fobjc-arc -fobjc-exceptions -Wno-deprecated-declarations -Wno-unused-parameter
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
JBOOrganizer_CFLAGS += -DJBO_ROOTHIDE=1
JBOOrganizer_LIBRARIES += roothide
else ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
JBOOrganizer_CFLAGS += -DJBO_ROOTLESS=1
else
$(error Only rootless and roothide are supported)
endif
include $(THEOS_MAKE_PATH)/tweak.mk
