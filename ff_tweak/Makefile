# language: Makefile (Theos), file: Makefile
TARGET := iphone:clang:latest:15.0
ARCHS := arm64
INSTALL_TARGET_PROCESSES := FreeFire

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = FFNheTam
FFNheTam_FILES = Tweak.xm
FFNheTam_CFLAGS = -fobjc-arc -O2 -Wno-deprecated-declarations
FFNheTam_FRAMEWORKS = UIKit Foundation QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk
