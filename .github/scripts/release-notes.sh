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
NOTES
