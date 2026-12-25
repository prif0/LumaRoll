#!/bin/bash
# Run on a disposable compact simulator in Actions. No changes to a developer's existing devices.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p reports
xcrun simctl list -j runtimes > reports/runtimes.json
xcrun simctl list -j devicetypes > reports/types.json
python3 - <<'PY' > reports/compact.env
import json, re, shlex
runtimes = [r for r in json.load(open('reports/runtimes.json'))['runtimes']
            if '.iOS-' in r['identifier'] and r['isAvailable']]
runtimes.sort(key=lambda r: tuple(map(int,re.findall(r'\d+',r['version']))), reverse=True)
types = json.load(open('reports/types.json'))['devicetypes']
for name in ['iPhone SE (3rd generation)', 'iPhone 13 mini', 'iPhone 16e', 'iPhone 17e']:
    for runtime in runtimes:
        supported = [d['identifier'] for d in runtime.get('supportedDeviceTypes',[])]
        target = next((d for d in types if d['name']==name and
                       (not supported or d['identifier'] in supported)),None)
        if target:
            print('runtime='+shlex.quote(runtime['identifier']))
            print('model='+shlex.quote(target['identifier']))
            raise SystemExit(0)
raise RuntimeError("Couldn't find a compatible compact iPhone")
PY
source reports/compact.env
echo "Compact test using $model on $runtime"
device=$(xcrun simctl create "LumaRoll compact UI" "$model" "$runtime")
trap 'xcrun simctl shutdown "$device" || true; xcrun simctl delete "$device" || true' EXIT
xcrun simctl bootstatus "$device" -b > reports/compact-boot.log
xcrun simctl ui "$device" content_size accessibility-large
xcrun simctl ui "$device" increase_contrast enabled
xcodebuild -project LumaRoll.xcodeproj -scheme LumaRoll -configuration Debug \
  -destination "platform=iOS Simulator,id=$device" -derivedDataPath build/DerivedData \
  -parallel-testing-enabled NO -resultBundlePath build/Compact.xcresult \
  -only-testing:LumaRollUITests/EditorTests/testVisibleEditingControls \
  -quiet test-without-building 2>&1 | tee reports/compact.log
