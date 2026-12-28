export PACKAGE_VERSION := 1.0

ARCHS := arm64 arm64e
TARGET := iphone:clang:latest:15.0
GO_EASY_ON_ME := 1

include $(THEOS)/makefiles/common.mk

SUBPROJECTS += OmniTranslatePrefs

include $(THEOS_MAKE_PATH)/aggregate.mk

TWEAK_NAME := OmniTranslate

OmniTranslate_FILES += OmniTranslate.xm
OmniTranslate_FILES += OmniTranslateStub.swift

ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
OmniTranslate_FILES += libroot/dyn.c
endif

OmniTranslate_CFLAGS += -fobjc-arc
OmniTranslate_CFLAGS += -fvisibility=hidden
OmniTranslate_CFLAGS += -I.
OmniTranslate_CFLAGS += -DPACKAGE_VERSION=\"$(PACKAGE_VERSION)\"

OmniTranslate_CFLAGS += -Wno-unused-variable
OmniTranslate_CFLAGS += -Wno-unused-function

OmniTranslate_LDFLAGS += -Wl,-all_load

OmniTranslate_CFLAGS += -FFrameworks/OmniTranslateCore.xcframework/ios-arm64_arm64e -framework OmniTranslateCore
OmniTranslate_LDFLAGS += -FFrameworks/OmniTranslateCore.xcframework/ios-arm64_arm64e -framework OmniTranslateCore
OmniTranslate_SWIFTFLAGS += -FFrameworks/OmniTranslateCore.xcframework/ios-arm64_arm64e -framework OmniTranslateCore

OmniTranslate_FRAMEWORKS += UIKit SwiftUI Vision WebKit AVFoundation QuartzCore CoreGraphics CoreImage Network

include $(THEOS_MAKE_PATH)/tweak.mk

export DEBUG
before-all::
	devkit/print-version.sh
	devkit/build-spm.sh

clean::
	$(ECHO_NOTHING)rm -rf Frameworks/OmniTranslateCore.xcframework || true$(ECHO_END)
