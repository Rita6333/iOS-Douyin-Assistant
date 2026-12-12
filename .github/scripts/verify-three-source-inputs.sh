#!/usr/bin/env bash

set -euo pipefail

if [[ -e src/Headers/DouyinHeaders.h ]] || find src -iname '*fishhook*' -print | grep .; then
    echo 'Retired host header or fishhook file still exists.' >&2
    exit 1
fi

retired='DYKillerProfileOverride|com\.dy778\.profileStudio|DYKillerProfileStudioSettings|DKProfileStudioInstall|DY778InstallRecallHooks|DY778InstallRadar|DY778InstallAutoSpark|DKRuntimeConfigStart|DKDySkinMigrate|DKDySkinSettingsTitleHook|DKKeyDySkinTheme|DKChatGlassStore|DouyinHeaders\.h|fishhook\.h|\brebind_symbols(_image)?\b'
result=0
git grep -nE "$retired" -- src Makefile .github/workflows || result=$?
if [[ "$result" != 1 ]]; then
    echo "Retired symbol check failed (git grep exit ${result})." >&2
    exit 1
fi

if find layout -type f \( -name '*.deb' -o -name '*.plist' -o -name 'DYins.dylib' -o -name 'DYtcS.dylib' \) -print | grep .; then
    echo 'Unexpected package, injection plist, or companion library in layout.' >&2
    exit 1
fi
if [[ -d packages ]] && find packages -type f \( -name '*.deb' -o -name '*.dylib' -o -name '*.zip' \) -print | grep .; then
    echo 'The CI checkout contains previously built packages.' >&2
    exit 1
fi

echo 'Retired symbols: zero matches. Packaging inputs: clean.'
