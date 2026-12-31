#!/usr/bin/env bash
# Signs the release app with the key from make-key.sh. Build it first: ./build.sh assembleRelease
# Asks for the key's password in the terminal. It isn't saved anywhere.
set -e
cd "$(dirname "$0")"
folder="${TAXWIDGET_KEY_FOLDER:-$HOME/TaxWidget signing}"
if [ "$(uname -s)" = Darwin ]; then
    : "${ANDROID_HOME:=$HOME/Library/Android/sdk}" "${JAVA_HOME:=$(/usr/libexec/java_home -v 21)}"
    export JAVA_HOME
else
    : "${ANDROID_HOME:=$HOME/Android/Sdk}"
fi
tools="$ANDROID_HOME/build-tools/36.0.0"
apks=app/build/outputs/apk/release
unsigned="$apks/app-release-unsigned.apk"
[ -f "$folder/taxwidget.jks" ] || { echo "No key found in \"$folder\". Run make-key.sh first." >&2; exit 1; }
[ -f "$unsigned" ] || { echo "Nothing to sign yet. Run ./build.sh assembleRelease first." >&2; exit 1; }
version=$("$tools/aapt2" dump badging "$unsigned" | sed -n "s/^package:.*versionName='\([^']*\)'.*/\1/p")
signed="$apks/TaxWidget-$version.apk"

rm -f "$signed" "$apks/aligned.apk"
trap 'rm -f "$apks/aligned.apk"' EXIT
"$tools/zipalign" -p 4 "$unsigned" "$apks/aligned.apk"
echo "Signing TaxWidget $version. Paste the key's password and press Return. Nothing shows as you paste."
if ! "$tools/apksigner" sign --ks "$folder/taxwidget.jks" --ks-key-alias taxwidget --v4-signing-enabled false --out "$signed" "$apks/aligned.apk"; then
    rm -f "$signed"
    echo
    echo "It wasn't signed. If the password was wrong, run this again."
    exit 1
fi
found=$("$tools/apksigner" verify --print-certs "$signed" | sed -n 's/^.*certificate SHA-256 digest: //p' | head -1)
expected=$(tr -d ':\n' < "$folder/fingerprint.txt" | tr 'A-F' 'a-f')
[ "$found" = "$expected" ] || { rm -f "$signed"; echo "The signature doesn't match your key's fingerprint, so the file was removed." >&2; exit 1; }
echo
echo "Signed with your key: Android/$signed"
