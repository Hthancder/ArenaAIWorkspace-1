ARCHS := arm64 arm64e
TARGET := iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES := Preferences

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := OmniTranslatePrefs

OmniTranslatePrefs_FILES += $(wildcard *.mm)
OmniTranslatePrefs_FILES += $(wildcard *.swift)
OmniTranslatePrefs_FILES += ../Library/OmniTranslateCore/Sources/OmniTranslateCore/OmniTranslateConfig.swift
OmniTranslatePrefs_FILES += ../Library/OmniTranslateCore/Sources/OmniTranslateCore/OfflineTranslationManager.swift
OmniTranslatePrefs_FILES += ../Library/OmniTranslateCore/Sources/OmniTranslateCore/OfflineLanguagePacksView.swift
OmniTranslatePrefs_FILES += ../Library/OmniTranslateCore/Sources/OmniTranslateCore/OmniTranslateClient.swift

ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
OmniTranslatePrefs_FILES += ../libroot/dyn.c
endif

OmniTranslatePrefs_CFLAGS += -fobjc-arc
OmniTranslatePrefs_CFLAGS += -I..
OmniTranslatePrefs_CFLAGS += -DPACKAGE_VERSION=\"$(PACKAGE_VERSION)\"

OmniTranslatePrefs_LDFLAGS += -FLibrary
OmniTranslatePrefs_FRAMEWORKS += UIKit SwiftUI Network
OmniTranslatePrefs_PRIVATE_FRAMEWORKS += Preferences

OmniTranslatePrefs_SWIFT_BRIDGING_HEADER += OmniTranslatePrefs-Bridging-Header.h
OmniTranslatePrefs_INSTALL_PATH += /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
