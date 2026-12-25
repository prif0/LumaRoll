#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p reports build/Payload
xcodebuild -project LumaRoll.xcodeproj -scheme LumaRoll -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/Device \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  COMPILER_INDEX_STORE_ENABLE=NO -quiet build 2>&1 | tee reports/device.log
app=build/Device/Build/Products/Release-iphoneos/LumaRoll.app
test -x "$app/LumaRoll"
plutil -lint "$app/Info.plist" "$app/PrivacyInfo.xcprivacy"
xcrun vtool -show-build "$app/LumaRoll"
ditto "$app" build/Payload/LumaRoll.app
(cd build && /usr/bin/zip -q -r -y LumaRoll.ipa Payload)
python3 Scripts/verify.py build/LumaRoll.ipa | tee reports/package.json
(cd build && shasum -a 256 LumaRoll.ipa > LumaRoll.ipa.sha256)
