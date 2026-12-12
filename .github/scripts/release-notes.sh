#!/usr/bin/env bash

set -euo pipefail

notes_file=${1:-release-notes.md}
version=$(awk -F': *' '$1 == "Version" { print $2; exit }' control)
release_sha=${RELEASE_SHA:-${GITHUB_SHA:-HEAD}}

if [[ -z "${version}" ]]; then
    echo "Unable to read Version from control." >&2
    exit 1
fi

cat > "${notes_file}" <<NOTES
## Douyin-Assistant ${version}

- Commit: \`${release_sha}\`
- Rootful: \`Douyin-Assistant_${version}_arm-rootful.deb\`
- Rootless: \`Douyin-Assistant_${version}_arm64-rootless.deb\`
- Roothide: \`Douyin-Assistant_${version}_arm64e-roothide.deb\`
- Dylib: \`Douyin-Assistant.dylib\`
- 配套运行库: \`DySkin_v1.8.1.dylib\`、\`DYins.dylib\`

deb 已包含配套运行库，主库通过授权后加载。使用独立 dylib 时只注入主库，把两份配套库放在同一 Frameworks 目录，按设备支持的流程签名。DYtcS 兼容诊断编入主库。
NOTES
