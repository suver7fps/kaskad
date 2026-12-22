#!/bin/sh
# Собирает kaskad.apk: код — только ассемблер ARM64, без Java и Gradle.
# Нужны Android SDK (build-tools, platform 36), NDK и JDK (keytool).
set -e
cd "$(dirname "$0")"
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
NDK="${ANDROID_NDK:-$(ls -d "$SDK"/ndk/* | sort -V | tail -1)}"
BT="$SDK/build-tools/$(ls "$SDK/build-tools" | sort -V | tail -1)"
CC="$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin/clang"
OUT=build
rm -rf "$OUT" && mkdir -p "$OUT/apk/lib/arm64-v8a"

python3 gen_font.py
"$CC" --target=aarch64-linux-android26 -shared -nostdlib -s \
    -Wl,-z,max-page-size=16384 -Wl,--build-id=none \
    -o "$OUT/apk/lib/arm64-v8a/libkaskad.so" kaskad_android.s -landroid -lc

"$BT/aapt2" link -o "$OUT/base.apk" --manifest AndroidManifest.xml \
    -I "$SDK/platforms/android-36/android.jar"
(cd "$OUT/apk" && zip -q -0 ../base.apk lib/arm64-v8a/libkaskad.so)
"$BT/zipalign" -f -P 16 4 "$OUT/base.apk" "$OUT/aligned.apk"

KS="$HOME/.android/debug.keystore"
[ -f "$KS" ] || keytool -genkeypair -keystore "$KS" -storepass android -keypass android \
    -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=Android Debug,O=Android,C=US" >/dev/null 2>&1
"$BT/apksigner" sign --ks "$KS" --ks-pass pass:android --out kaskad.apk "$OUT/aligned.apk"
echo "Готово: kaskad.apk ($(wc -c < kaskad.apk) байт), библиотека $(wc -c < "$OUT/apk/lib/arm64-v8a/libkaskad.so") байт"
