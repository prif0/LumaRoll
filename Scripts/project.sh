#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.49.1
folder=".xcodegen/$version"
tool="$folder/xcodegen/bin/xcodegen"
if [[ ! -x "$tool" ]]; then
  mkdir -p "$folder"
  curl --fail --silent --show-error --location --retry 3 "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip" -o "$folder/tool.zip"
  echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  $folder/tool.zip" | shasum -a 256 -c -
  ditto -x -k "$folder/tool.zip" "$folder"
fi
"$tool" generate --spec project.yml
