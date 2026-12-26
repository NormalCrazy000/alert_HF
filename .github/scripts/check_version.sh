#!/bin/bash
# Checks that the current commit can be released with a tag, before building.
# Usage: check_version.sh <tag>, with the history, the tags and origin/main.
set -euo pipefail

tag=$1
# A name and a number, like 1.1.0+2.
valid='^[^+]+\+[0-9]+$'

# Stops the pipeline, with an error that GitHub shows at the top of the run.
fail() {
  echo "::error::$1" >&2
  exit 1
}

# Prints the version in the pubspec of a commit, or nothing if there is none.
version_of() {
  git show "$1:pubspec.yaml" 2>/dev/null | sed -n 's/^version: *\([^ ]*\).*/\1/p' || true
}

version=$(version_of HEAD)
[[ $version =~ $valid ]] ||
  fail "The version in pubspec.yaml is '$version': it must be like 1.1.0+2."
[[ $tag == "v${version%+*}" ]] ||
  fail "The tag is $tag, but the version in pubspec.yaml is $version: the tag must be v${version%+*}."
git merge-base --is-ancestor HEAD origin/main ||
  fail "The commit of $tag is not on main."

# Android refuses an update whose number is lower than the one installed.
number=${version##*+}
for other in $(git tag --list 'v*'); do
  other_version=$(version_of "refs/tags/$other")
  # A mistaken tag released nothing: it must not stop the right one.
  if [[ $other == "$tag" || $other != "v${other_version%+*}" || ! $other_version =~ $valid ]]; then
    continue
  fi
  [[ $number -gt ${other_version##*+} ]] ||
    fail "The number after the + in $version must be higher than in $other, which is $other_version."
done
