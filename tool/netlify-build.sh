#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
node tool/build-config.cjs

sdk="$(mktemp -d)/flutter"
git clone --quiet --depth 1 --branch 3.44.4 https://github.com/flutter/flutter.git "$sdk"
test "$(git -C "$sdk" rev-parse HEAD)" = ad70ec4617166f1c38e5d2bfd388af71fda14f06
export PATH="$sdk/bin:$PATH"
flutter config --no-analytics --enable-web
flutter pub get --enforce-lockfile
flutter test --no-pub
flutter build web --release --no-pub --no-web-resources-cdn --no-wasm-dry-run
node tool/package.cjs --netlify
