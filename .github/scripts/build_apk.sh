#!/bin/bash
# Builds the signed APK and its SHA-256 in release/.
# Usage: build_apk.sh <version>, with the four secrets in the environment.
set -euo pipefail

apk=alert-hf-$1.apk
keystore=android/alert-hf.jks
properties=android/key.properties

# Stops the pipeline, with an error that GitHub shows at the top of the run.
fail() {
  echo "::error::$1" >&2
  exit 1
}

# Without a key Gradle would use the debug one, without saying so.
for name in KEYSTORE_BASE64 KEYSTORE_PASSWORD KEY_ALIAS KEY_PASSWORD; do
  [[ -n ${!name:-} ]] || fail "The secret $name is missing."
done

# Both files are deleted at the end: on a computer they could be the real key.
for file in "$keystore" "$properties"; do
  [[ ! -e $file ]] || fail "$file is already there: this script is only for the pipeline."
done
trap 'rm -f "$keystore" "$properties"' EXIT

base64 -d <<<"$KEYSTORE_BASE64" >"$keystore" || fail "KEYSTORE_BASE64 is not valid Base64."
# In a .properties file the backslash is special, and is written twice.
cat >"$properties" <<END
storeFile=alert-hf.jks
storePassword=${KEYSTORE_PASSWORD//\\/\\\\}
keyAlias=${KEY_ALIAS//\\/\\\\}
keyPassword=${KEY_PASSWORD//\\/\\\\}
END

flutter build apk --release
built=build/app/outputs/flutter-apk/app-release.apk

build_tools=$(printf '%s\n' "$ANDROID_HOME"/build-tools/* | sort -V | tail -n 1)
certificate=$("$build_tools/apksigner" verify --print-certs "$built") ||
  fail "The signature of the APK is not valid."
echo "$certificate"
[[ $certificate != *"CN=Android Debug"* ]] || fail "The APK is signed with the debug key."

mkdir -p release
cp "$built" "release/$apk"
# From inside the folder, so that the file has the name without the path.
(cd release && sha256sum "$apk" >"$apk.sha256")
