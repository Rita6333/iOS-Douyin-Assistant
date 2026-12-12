#
#  DYKiller —— 抖音 UI 增强插件（模块化 hook 框架）
#

TARGET = iphone:clang:latest:14.0
ARCHS = arm64 arm64e

INSTALL_TARGET_PROCESSES = Aweme

DK_VERSION := $(shell awk -F': *' '$$1 == "Version" { print $$2; exit }' control)
DYKILLER_PACKAGE_SCHEME ?= $(if $(THEOS_PACKAGE_SCHEME),$(THEOS_PACKAGE_SCHEME),rootful)
DK_COMPANION_PATH = Library/MobileSubstrate/DynamicLibraries/Douyin-Assistant
DK_DYINS_SOURCE = DYins-reversed/prebuilt/DYins.dylib

ifeq ($(strip $(DK_VERSION)),)
$(error Missing Version in control)
endif

ifeq ($(DYKILLER_PACKAGE_SCHEME),rootful)
unexport THEOS_PACKAGE_SCHEME
DYKILLER_PACKAGE_SUFFIX = arm-rootful
else ifeq ($(DYKILLER_PACKAGE_SCHEME),rootless)
export THEOS_PACKAGE_SCHEME = rootless
DYKILLER_PACKAGE_SUFFIX = arm64-rootless
else ifeq ($(DYKILLER_PACKAGE_SCHEME),roothide)
export THEOS_PACKAGE_SCHEME = roothide
DYKILLER_PACKAGE_SUFFIX = arm64e-roothide
else
$(error Unsupported DYKILLER_PACKAGE_SCHEME: $(DYKILLER_PACKAGE_SCHEME))
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = DYKiller
DYKiller_FILES := $(shell find src -type f \( -name '*.m' -o -name '*.mm' -o -name '*.x' -o -name '*.xm' -o -name '*.c' -o -name '*.cc' -o -name '*.cpp' \) | sort)
DYKiller_INCLUDE_DIRS := $(shell find src -type d | sort)
DYKiller_CFLAGS = -fobjc-arc $(addprefix -I,$(DYKiller_INCLUDE_DIRS)) -DDK_VERSION=@\"$(DK_VERSION)\"
DYKiller_FRAMEWORKS = UIKit Foundation Security Network CFNetwork CoreGraphics
DYKiller_LOGOS_DEFAULT_GENERATOR = internal

export THEOS_STRICT_LOGOS = 0
export ERROR_ON_WARNINGS = 0
export LOGOS_DEFAULT_GENERATOR = internal

include $(THEOS_MAKE_PATH)/tweak.mk

clean::
	@rm -rf .theos

package-rootful::
	@rm -rf .theos
	@$(MAKE) all package DYKILLER_PACKAGE_SCHEME=rootful FINALPACKAGE=1

package-rootless::
	@rm -rf .theos
	@$(MAKE) all package DYKILLER_PACKAGE_SCHEME=rootless FINALPACKAGE=1

package-roothide::
	@if [ -d "$(THEOS_VENDOR_MODULE_PATH)/roothide" ] || [ -d "$(THEOS_MODULE_PATH)/roothide" ]; then \
		rm -rf .theos; \
		$(MAKE) all package DYKILLER_PACKAGE_SCHEME=roothide FINALPACKAGE=1; \
	elif [ "$$GITHUB_ACTIONS" = "true" ]; then \
		echo "error: roothide Theos package scheme is required in CI."; \
		exit 1; \
	else \
		echo "warning: roothide Theos package scheme not found; skipped roothide package."; \
	fi

all-packages::
	@mkdir -p packages
	@$(MAKE) package-rootful FINALPACKAGE=1
	@$(MAKE) package-rootless FINALPACKAGE=1
	@$(MAKE) package-roothide FINALPACKAGE=1

# The wrapper targets recurse into Theos. Its top-level after-stage hook is
# skipped in that invocation, while before-package runs before deb creation.
before-package::
	@mkdir -p "$(THEOS_STAGING_DIR)/$(DK_COMPANION_PATH)"
	@cp -f "$(DK_DYINS_SOURCE)" "$(THEOS_STAGING_DIR)/$(DK_COMPANION_PATH)/DYins.dylib"
	@ldid -S "$(THEOS_STAGING_DIR)/$(DK_COMPANION_PATH)/DYins.dylib"
	@python3 .github/tests/dyskin-package-tests.py --dyins-image "$(THEOS_STAGING_DIR)/$(DK_COMPANION_PATH)/DYins.dylib"
	@if [ "$(DYKILLER_PACKAGE_SCHEME)" = "rootful" ]; then \
		mkdir -p packages && cp -f "$(THEOS_STAGING_DIR)/$(DK_COMPANION_PATH)/DYins.dylib" packages/DYins.dylib; \
	fi
ifneq ($(THEOS_PACKAGE_INSTALL_PREFIX),)
	@mkdir -p "$(_THEOS_SCHEME_STAGE)"
endif

after-package::
	@mkdir -p packages
	@DEB=$$(cat "$(_THEOS_LOCAL_DATA_DIR)/last_package" 2>/dev/null || true); \
	 OUT="packages/Douyin-Assistant_$(DK_VERSION)_$(DYKILLER_PACKAGE_SUFFIX).deb"; \
	 if [ -z "$$DEB" ] || [ ! -f "$$DEB" ]; then \
		 echo "error: Theos last_package did not identify a deb for $$OUT (reported '$$DEB')." >&2; exit 1; \
	 fi; \
	 if [ "$$DEB" != "$$OUT" ]; then mv -f "$$DEB" "$$OUT"; fi
	@if [ "$(DYKILLER_PACKAGE_SCHEME)" = "rootful" ]; then \
		DYLIB="$(THEOS_OBJ_DIR)/DYKiller.dylib"; \
		if [ -n "$$DYLIB" ]; then cp -f "$$DYLIB" packages/Douyin-Assistant.dylib; fi; \
	fi
	@cp -f "layout/$(DK_COMPANION_PATH)/DySkin_v1.8.1.dylib" packages/DySkin_v1.8.1.dylib
	@echo "==> 成品: packages/Douyin-Assistant_$(DK_VERSION)_$(DYKILLER_PACKAGE_SUFFIX).deb"
