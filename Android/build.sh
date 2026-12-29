#!/bin/bash
set -eu
cd "$(dirname "$0")"
umask 077
w="$PWD/../work/android"
mkdir -p "$w"
: "${ANDROID_HOME:?Set ANDROID_HOME to your Android SDK}"
bt="$ANDROID_HOME/build-tools/${BUILD_TOOLS_VERSION:-37.0.0}"
jarfile="$ANDROID_HOME/platforms/android-37/android.jar"
mkdir -p "$w/classes"
awk '/^const send=/{while((getline line < "adapter.js")>0)print line;next}1' ../Orbit/Portal/sync.js > assets/sync.js
cp ../Orbit/Portal/core.js assets/
"$bt/aapt2" compile --dir res -o "$w/res.zip"
"$bt/aapt2" link -I "$jarfile" --manifest AndroidManifest.xml -A assets -o "$w/base.apk" "$w/res.zip"
javac --release 8 -cp "$jarfile" -d "$w/classes" Diary.java Files.java TechnicalLog.java
"$bt/d8" --min-api 26 --lib "$jarfile" --output "$w" "$w"/classes/dev/study/orbit/diary/*.class
(cd "$w" && zip -q base.apk classes.dex)
"$bt/zipalign" -f 4 "$w/base.apk" "$w/ready.apk"
umask 077
if ! test -f "$w/key.p12";then
 openssl rand -hex 32 > "$w/pass"
 keytool -genkeypair -keystore "$w/key.p12" -storepass:file "$w/pass" -alias orbit -keyalg RSA -keysize 3072 -validity 10000 -dname "CN=Orbit Android"
fi
apk=../Orbit-Android-1.0.apk
"$bt/apksigner" sign --ks "$w/key.p12" --ks-pass file:"$w/pass" --out "$apk" "$w/ready.apk"
"$bt/apksigner" verify --verbose "$apk"
"$bt/aapt2" dump badging "$apk" | head -8
