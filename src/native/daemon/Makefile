TARGET := iphone:clang:11.4:7.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

TOOL_NAME = airtransfer7d
airtransfer7d_FILES = main.m
airtransfer7d_FRAMEWORKS = Foundation JavaScriptCore AssetsLibrary AVFoundation MediaPlayer UIKit CoreMedia CoreData ImageIO CoreGraphics
airtransfer7d_CFLAGS = -fobjc-arc -fno-objc-exceptions -fno-exceptions -fno-threadsafe-statics -I../includes -Iincludes -Wno-expansion-to-defined -Wno-deprecated-declarations
airtransfer7d_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/tool.mk
