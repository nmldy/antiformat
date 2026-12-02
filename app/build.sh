#!/system/bin/sh
# AntiFormat APK 构建脚本（Termux 工具链，dx 后端）
set -e

P=/data/data/com.termux/files/usr
export PATH=$P/bin:$PATH
export LD_LIBRARY_PATH=$P/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
JAVA_HOME=$P/lib/jvm/java-17-openjdk
JAVA=$JAVA_HOME/bin/java
export HOME=/data/local/tmp/txhome
export TMPDIR=/data/local/tmp/txhome/tmp
mkdir -p "$TMPDIR" "$HOME"

ANDROID_JAR=/data/local/tmp/sdk/android-34/android.jar
DXJAR=/data/local/tmp/bt2/android-11/lib/dx.jar

cd "$(dirname "$0")"
rm -rf build
mkdir -p build/gen build/classes

echo "[1/5] aapt2 compile"
aapt2 compile --dir res -o build/res.zip

echo "[2/5] aapt2 link"
aapt2 link -o build/base.apk -I "$ANDROID_JAR" \
    --manifest AndroidManifest.xml -A assets build/res.zip

echo "[3/5] javac"
javac -encoding UTF-8 -source 8 -target 8 -bootclasspath "$ANDROID_JAR" \
    -d build/classes $(find src -name '*.java')

echo "[4/5] dex"
"$JAVA" -cp "$DXJAR" com.android.dx.command.Main --dex \
    --output=build/classes.dex build/classes
(cd build && zip -q -j base.apk classes.dex)
zipalign -f 4 build/base.apk build/aligned.apk

echo "[5/5] sign"
if [ ! -f build/af.keystore ]; then
    keytool -genkeypair -keystore build/af.keystore -alias af \
        -keyalg RSA -keysize 2048 -validity 10000 \
        -storepass antiformat -keypass antiformat \
        -dname "CN=AntiFormat,O=Garnet,C=CN" >/dev/null 2>&1
fi
apksigner sign --ks build/af.keystore --ks-pass pass:antiformat \
    --key-pass pass:antiformat --out build/AntiFormat.apk build/aligned.apk

ls -la build/AntiFormat.apk
echo "BUILD OK"
