#!/bin/bash
# Run on the Mac before signing/distributing. Does not publish or reset business data.
set -euo pipefail
export DASH__SUPPRESS_ANALYTICS=true FLUTTER_SUPPRESS_ANALYTICS=true CI=true
if [[ "$(uname -s)" != Darwin ]]; then
  echo 'This check requires macOS with full Xcode and an installed iPhone Simulator.' >&2
  exit 2
fi
project_dir="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$project_dir"
command -v flutter >/dev/null || { echo 'Install Flutter 3.47.7 and add its bin directory to PATH.' >&2; exit 2; }
xcodebuild -version
flutter --version
flutter --version --machine | python3 -c 'import json,sys; assert json.load(sys.stdin)["frameworkVersion"] == "3.47.7", "Use pinned Flutter 3.47.7"'
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter build ios --simulator --debug --no-codesign --no-pub
# Pass an available simulator UUID, or choose the first available iPhone automatically.
ios_simulator_id="${1:-}"
if [[ -z "$ios_simulator_id" ]]; then
  ios_simulator_id="$(xcrun simctl list devices available -j | python3 -c 'import json,sys; devices=json.load(sys.stdin)["devices"]; print(next(d["udid"] for runtime,items in devices.items() if "iOS" in runtime for d in items if "iPhone" in d["name"]))')"
fi
xcodebuild test -workspace ios/Runner.xcworkspace -scheme Runner \
  -destination "platform=iOS Simulator,id=$ios_simulator_id" \
  -resultBundlePath "build/ios-native-tests-$(date +%Y%m%d-%H%M%S).xcresult" \
  CODE_SIGNING_ALLOWED=NO
printf '\nSimulator checks complete. Run the physical-device checklist in docs/IOS_SETUP.md before distributing.\n'
