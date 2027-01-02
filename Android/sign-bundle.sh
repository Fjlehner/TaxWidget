#!/usr/bin/env bash
# Signs the app bundle for Google Play with the key from make-key.sh. Build it first: ./build.sh bundleRelease
# Asks for the key's password in the terminal. It isn't saved anywhere.
set -e
cd "$(dirname "$0")"
folder="${TAXWIDGET_KEY_FOLDER:-$HOME/TaxWidget signing}"
if [ "$(uname -s)" = Darwin ]; then : "${JAVA_HOME:=$(/usr/libexec/java_home -v 21)}"; fi
tools="${JAVA_HOME:+$JAVA_HOME/bin/}"
unsigned=app/build/outputs/bundle/release/app-release.aab
[ -f "$folder/taxwidget.jks" ] || { echo "No key found in \"$folder\". Run make-key.sh first." >&2; exit 1; }
[ -f "$unsigned" ] || { echo "Nothing to sign yet. Run ./build.sh bundleRelease first." >&2; exit 1; }
version=$(sed -n 's/^ *versionName = "\(.*\)"$/\1/p' app/build.gradle.kts)
signed="app/build/outputs/bundle/release/TaxWidget-$version.aab"
rm -f "$signed"

echo "Signing the TaxWidget $version bundle. Paste the key's password and press Return. Nothing shows as you paste."
if ! "${tools}jarsigner" -sigalg SHA256withRSA -digestalg SHA-256 -keystore "$folder/taxwidget.jks" -signedjar "$signed" "$unsigned" taxwidget > /dev/null; then
    rm -f "$signed"
    echo
    echo "It wasn't signed. If the password was wrong, run this again."
    exit 1
fi
found=$("${tools}keytool" -printcert -jarfile "$signed" | sed -n 's/^.*SHA256: //p' | head -1 | tr -d ': \n' | tr 'A-F' 'a-f')
expected=$(tr -d ':\n' < "$folder/fingerprint.txt" | tr 'A-F' 'a-f')
[ "$found" = "$expected" ] || { rm -f "$signed"; echo "The signature doesn't match your key's fingerprint, so the file was removed." >&2; exit 1; }
echo
echo "Signed with your key: Android/$signed"
