ARCHS = arm64
TARGET := iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = rootless
GO_EASY_ON_ME = 1
INSTALL_TARGET_PROCESSES = DebHTPN

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = DebHTPN

DebHTPN_FILES = main.m DHCore.c DHStore.m DHGitHub.m DHListController.m DHSettingsController.m
DebHTPN_FRAMEWORKS = UIKit Foundation CoreGraphics Security
DebHTPN_CFLAGS = -fobjc-arc
DebHTPN_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk
