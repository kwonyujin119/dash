#!/bin/bash
# 0mile 위젯 APK 만들기. 필요한 것: aapt2 · zipalign · apksigner · android.jar(우분투 꾸러미 aapt, zipalign, apksigner, libandroid-23-java), JDK, d8(r8.jar).
# 쓰는 법: R8_JAR=/path/r8.jar KEYSTORE=/path/key.jks KS_PASS=... ./build.sh  → build/0mile-widget.apk
set -euo pipefail
cd "$(dirname "$0")"
AJAR=${ANDROID_JAR:-/usr/lib/android-sdk/platforms/android-23/android.jar}
rm -rf build && mkdir -p build/gen build/cls build/dex
aapt2 compile --dir res -o build/res.zip
aapt2 link -o build/base.apk -I "$AJAR" --manifest AndroidManifest.xml --java build/gen --min-sdk-version 26 --target-sdk-version 34 --version-code "${VCODE:-1}" --version-name "${VNAME:-1.0}" build/res.zip
javac -nowarn --release 8 -cp "$AJAR" -d build/cls $(find src build/gen -name '*.java')
java -cp "$R8_JAR" com.android.tools.r8.D8 --lib "$AJAR" --min-api 26 --release --output build/dex $(find build/cls -name '*.class')
(cd build/dex && zip -q -j ../base.apk classes.dex)
zipalign -f -p 4 build/base.apk build/aligned.apk
apksigner sign --ks "$KEYSTORE" --ks-pass "pass:$KS_PASS" --out build/0mile-widget.apk build/aligned.apk
apksigner verify --verbose build/0mile-widget.apk | head -6
