TARGET := iphone:clang:11.4:7.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AirTransferBulletin AirTransferVideosBulletin
AirTransferBulletin_INSTALL_PATH = /System/Library/BulletinBoardPlugins
AirTransferBulletin_FILES = AirTransferBulletinDataProvider.m
AirTransferBulletin_DYNAMIC_LIBRARY = NO
AirTransferBulletin_FRAMEWORKS = Foundation UIKit CoreGraphics
AirTransferBulletin_CFLAGS = -fobjc-arc -fno-objc-exceptions -fno-exceptions -fno-threadsafe-statics -Wno-expansion-to-defined -Wno-deprecated-declarations
AirTransferBulletin_LDFLAGS = -bundle -Wl,-undefined,dynamic_lookup

# Use a distinct compilation unit so incremental builds cannot share object files.
AirTransferVideosBulletin_INSTALL_PATH = $(AirTransferBulletin_INSTALL_PATH)
AirTransferVideosBulletin_FILES = AirTransferVideosBulletin.m
AirTransferVideosBulletin_DYNAMIC_LIBRARY = NO
AirTransferVideosBulletin_FRAMEWORKS = $(AirTransferBulletin_FRAMEWORKS)
AirTransferVideosBulletin_CFLAGS = $(AirTransferBulletin_CFLAGS)
AirTransferVideosBulletin_LDFLAGS = $(AirTransferBulletin_LDFLAGS)
AirTransferVideosBulletin_RESOURCE_DIRS = VideoResources

include $(THEOS_MAKE_PATH)/bundle.mk
