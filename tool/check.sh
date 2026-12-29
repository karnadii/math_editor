#!/usr/bin/env bash
# Runs the analyzer, the formatter and all tests.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -f vendor/katex/packages/katex_layout/pubspec.yaml ]; then
  git submodule update --init --recursive
fi

dart pub get
dart analyze --fatal-infos packages
git ls-files -z '*.dart' | xargs -0 dart format --output=none --set-exit-if-changed

for package in math_editor_core math_editor_expressions; do
  echo "==> $package"
  (cd "packages/$package" && dart test)
done
for package in flutter_math_editor flutter_math_editor_keyboard flutter_math_editor/example; do
  echo "==> $package"
  (cd "packages/$package" && flutter test)
done
echo "All checks passed."
