#!/usr/bin/env bash
# Makes the key that signs TaxWidget for Android. Run it once, in a terminal. Run it again to check the password.
# Phones only accept an update signed with the same key, so keep the file and its password for good.
set -e
folder="${TAXWIDGET_KEY_FOLDER:-$HOME/TaxWidget signing}" # Outside the project, so it can't be published by mistake.
key="$folder/taxwidget.jks"
if [ -z "$JAVA_HOME" ] && [ "$(uname -s)" = Darwin ]; then JAVA_HOME=$(/usr/libexec/java_home -v 21); fi
keytool="${JAVA_HOME:+$JAVA_HOME/bin/}keytool"

umask 077 # Only your account can open what this makes.
mkdir -p "$folder"
if [ -e "$key" ]; then
    echo "You already have a key, so this only checks its password. Nothing will be replaced."
else
    echo "Choose a long password, 20 letters and numbers or more, and save it in your password manager first."
    echo "Nothing shows while you type or paste it. You'll be asked for it twice."
    echo
    "$keytool" -genkeypair -keystore "$key" -storetype PKCS12 -alias taxwidget -keyalg RSA -keysize 4096 -validity 36500 -dname "CN=TaxWidget"
fi

echo
echo "Now paste the password from your password manager, to check that the saved one works."
if ! details=$("$keytool" -list -v -keystore "$key" -alias taxwidget); then
    echo
    echo "That password didn't open the key. Run this again to try once more. The key is still there."
    exit 1
fi
# The fingerprint isn't secret. It lets people check that a download is really yours.
echo "$details" | sed -n 's/^.*SHA256: //p' | head -1 > "$folder/fingerprint.txt"
echo
echo "The key works. Its public fingerprint is:"
cat "$folder/fingerprint.txt"
echo
echo "The key is here: $key"
echo "Copy that file to a USB stick or another offline place now. Never send it to anyone or put it on GitHub."
