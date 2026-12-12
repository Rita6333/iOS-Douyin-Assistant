#!/usr/bin/env bash

set -euo pipefail

theos_dir=${THEOS_DIR:-"${GITHUB_WORKSPACE}/theos"}
theos_src=${THEOS_SRC:-"https://github.com/roothide/theos"}

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Douyin-Assistant CI builds require a macOS runner." >&2
    exit 1
fi

# Theos resolves 'latest' from Xcode on macOS. No additional SDK archive is needed.
min_ios_sdk=${DYKILLER_MIN_IOS_SDK:-26}
sdk_version=$(xcrun --sdk iphoneos --show-sdk-version)
if [[ "${sdk_version%%.*}" -lt "${min_ios_sdk}" ]]; then
    echo "Douyin-Assistant CI expects iOS SDK ${min_ios_sdk} or later; Xcode provides ${sdk_version}." >&2
    echo "  runner: $(sw_vers -productVersion), xcode: $(xcodebuild -version | head -1)" >&2
    exit 1
fi

brew install ldid make

gnu_make_path="$(brew --prefix make)/libexec/gnubin"
if [[ -n "${GITHUB_PATH:-}" ]]; then
    echo "${gnu_make_path}" >> "${GITHUB_PATH}"
fi
if [[ -n "${GITHUB_ENV:-}" ]]; then
    echo "THEOS=${theos_dir}" >> "${GITHUB_ENV}"
fi
export THEOS="${theos_dir}"
export PATH="${gnu_make_path}:${PATH}"

if [[ ! -d "${theos_dir}/.git" ]]; then
    rm -rf "${theos_dir}"
    git clone --recursive --jobs 4 "${theos_src}" "${theos_dir}"
else
    git -C "${theos_dir}" submodule update --init --recursive
fi

# Use the Logos revision selected by the build workflow.
if ! git -C "${theos_dir}/vendor/logos" cat-file -e "${THEOS_LOGOS_REV:?THEOS_LOGOS_REV must be set}^{commit}" 2>/dev/null; then
    git -C "${theos_dir}/vendor/logos" fetch origin "${THEOS_LOGOS_REV}"
fi
git -C "${theos_dir}/vendor/logos" checkout --detach "${THEOS_LOGOS_REV}"
echo "Douyin-Assistant Logos revision: $(git -C "${theos_dir}/vendor/logos" rev-parse HEAD)"

if [[ -d "${theos_dir}/vendor/mod/roothide" || -d "${theos_dir}/mod/roothide" ]]; then
    echo "Theos roothide module is present."
else
    echo "::warning::Theos roothide module is missing. Rootful/rootless builds will still run. The roothide target will report a failure."
fi

echo "Douyin-Assistant Theos environment is ready at ${theos_dir}."
