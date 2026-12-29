#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p reports
xcodebuild -version
xcrun simctl list -j devices available > reports/devices.json
device=$(python3 - <<'PY'
import json, re
data = json.load(open('reports/devices.json'))['devices']
items = [(tuple(map(int,re.findall(r'\d+',k.split('iOS-')[-1]))),d['name'],d['udid'])
         for k,v in data.items() if 'iOS-' in k for d in v if d['name'].startswith('iPhone')]
for name in ['iPhone 17','iPhone 16 Pro','iPhone 16','iPhone 15']:
    matches = [i for i in items if i[1] == name]
    if matches:
        print(max(matches)[2])
        break
else:
    print(max(items)[2])
PY
)
echo "Simulator $device"
if [[ "${GITHUB_ACTIONS:-false}" == true ]]; then
  trap 'xcrun simctl shutdown "$device" || true' EXIT
fi
xcrun simctl boot "$device" || true
xcrun simctl bootstatus "$device" -b > reports/boot.log
xcrun simctl addmedia "$device" Tests/Portrait.mp4 App/Amalfi.png
scope=()
if [[ "${FOCUSED:-false}" == true ]]; then
  scope=(
    -only-testing:LumaRollTests/StageElevenTests
    -only-testing:LumaRollTests/ShareBatchTests
    -only-testing:LumaRollTests/LumaRollTests/testSharedPhotoUsesRollProfileAndDoesNotDuplicate
    -only-testing:LumaRollUITests/EditorTests/testDrawerEffectsAndUpscale
    -only-testing:LumaRollUITests/EditorTests/testShareImportOpensFramedMenu
    -only-testing:LumaRollUITests/EditorTests/testZShareSheetFramedBatchSavesCopies
    -only-testing:LumaRollUITests/EditorTests/testSmartModeAndBatchEdit
    -only-testing:LumaRollUITests/EditorTests/testAppearanceAndCopiedBatch
  )
fi
xcodebuild -project LumaRoll.xcodeproj -scheme LumaRoll -configuration Debug \
  -destination "platform=iOS Simulator,id=$device" -derivedDataPath build/DerivedData \
  ${scope[@]+"${scope[@]}"} \
  -parallel-testing-enabled NO -resultBundlePath build/Checks.xcresult \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 180 \
  test 2>&1 | awk '/^SwiftCompile normal arm64 .*\.swift |^Test (Case|Suite)|error:|warning:|failed|^Executed |^\*\* TEST/ { print; fflush() }' | tee reports/tests.log
