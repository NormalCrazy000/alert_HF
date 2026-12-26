#!/bin/bash
# Looks for known vulnerabilities in the Dart and Android libraries, with
# osv-scanner and Trivy, which must be in the PATH.
# Usage: check_vulnerabilities.sh <gradle.lockfile>, from the project folder.
set -euo pipefail

# Reports an error, which GitHub shows at the top of the run.
error() {
  echo "::error::$1" >&2
}

# Trivy says that all is well when there are no libraries to check.
grep -q '^    version:' pubspec.lock ||
  { error "No Dart libraries in pubspec.lock: nothing was checked."; exit 1; }
grep -q '^[^#=]*:.*=' "$1" ||
  { error "No Android libraries in $1: nothing was checked."; exit 1; }

# Only the two lists, under the names that the tools recognise.
lists=$(mktemp -d)
trap 'rm -r "$lists"' EXIT
cp pubspec.lock "$lists/pubspec.lock"
cp "$1" "$lists/gradle.lockfile"

# The exceptions: the tools fail if they are given a file that isn't there.
osv_exceptions=()
[[ ! -e osv-scanner.toml ]] || osv_exceptions=(--config osv-scanner.toml)
trivy_exceptions=()
[[ ! -e .trivyignore.yaml ]] || trivy_exceptions=(--ignorefile .trivyignore.yaml)

# Both always run, to see everything that is found at once.
failed=0
osv-scanner scan source "${osv_exceptions[@]}" \
  -L "$lists/pubspec.lock" -L "$lists/gradle.lockfile" ||
  { error "osv-scanner found vulnerabilities, or could not check: see the log."; failed=1; }
# Without telemetry and version check, Trivy only downloads its database.
trivy fs --scanners vuln --exit-code 1 --disable-telemetry --skip-version-check \
  "${trivy_exceptions[@]}" "$lists" ||
  { error "trivy found vulnerabilities, or could not check: see the log."; failed=1; }
exit "$failed"
