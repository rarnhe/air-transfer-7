TARGET := iphone:clang:11.4:7.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AirTransferBulletin
AirTransferBulletin_INSTALL_PATH = /System/Library/BulletinBoardPlugins
AirTransferBulletin_FILES = AirTransferBulletinDataProvider.m
AirTransferBulletin_DYNAMIC_LIBRARY = NO
AirTransferBulletin_FRAMEWORKS = Foundation UIKit CoreGraphics
AirTransferBulletin_CFLAGS = -fobjc-arc -fno-objc-exceptions -fno-exceptions -fno-threadsafe-statics -Wno-expansion-to-defined -Wno-deprecated-declarations
AirTransferBulletin_LDFLAGS = -bundle -Wl,-undefined,dynamic_lookup

include $(THEOS_MAKE_PATH)/bundle.mk
