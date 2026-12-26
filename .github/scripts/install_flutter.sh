#!/bin/bash
# Installs, for the next steps of a GitHub job, the Flutter that pubspec.yaml
# asks for. Taken straight from its repository: no action by others to trust.
set -euo pipefail

version=$(yq '.environment.flutter' pubspec.yaml)
git clone --quiet --depth 1 --branch "$version" \
  https://github.com/flutter/flutter.git "$RUNNER_TEMP/flutter"
echo "$RUNNER_TEMP/flutter/bin" >>"$GITHUB_PATH"
