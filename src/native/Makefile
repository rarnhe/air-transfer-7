TARGET := iphone:clang:11.4:7.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = AirTransfer7
AirTransfer7_RESOURCE_DIRS = $(if $(wildcard Resources/Info.plist),Resources,../../Resources)
AirTransfer7_FILES = main.m
AirTransfer7_FRAMEWORKS = UIKit Foundation
AirTransfer7_CFLAGS = -fobjc-arc -fno-objc-exceptions -fno-exceptions -fno-threadsafe-statics -Wno-expansion-to-defined -Wno-deprecated-declarations

SUBPROJECTS += daemon tweak bulletin photos

include $(THEOS_MAKE_PATH)/application.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
