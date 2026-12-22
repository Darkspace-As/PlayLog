#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sdk="${ANDROID_HOME:?Android SDK required}"
export PATH="$sdk/build-tools/35.0.0:$PATH"
platform="$sdk/platforms/android-35/android.jar"
mkdir -p "$tmp"/{classes,dex,compiled,assets} dist
cp web/* "$tmp/assets/"
rm "$tmp/assets/sw.js"
cp android/transfer.js "$tmp/assets/"
sed -i 's@</html>@<script src="/transfer.js"></script></html>@' "$tmp/assets/index.html"
sed -i '/^function profilePage(games,list){/a\ if(profilePane==="mobile")return MobileTransfer.panel()' "$tmp/assets/profile.js"
sed -i "s/entry('sync','连接与同步','本机档案与服务器连接')+entry('accounts','游戏账号','Steam 授权与其他平台导入')/entry('mobile','跨设备同步','账号、游戏、场次与个人档案')/" "$tmp/assets/profile.js"
grep -q "entry('mobile'" "$tmp/assets/profile.js"
node --check "$tmp/assets/profile.js"
node --check "$tmp/assets/transfer.js"
node android/transfer.test.js
mkdir -p "$tmp/recovery-test"
javac --release 8 -d "$tmp/recovery-test" android/FolderRecovery.java android/tests/FolderRecoveryTest.java
java -cp "$tmp/recovery-test" app.darkspace.playlog.preview.FolderRecoveryTest
# Only the APK copy uses the system document picker instead of blob downloads.
python3 - "$tmp/assets/app.js" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
# Keep the offline package disconnected, including archives from older APKs.
core=p.parent/'core.js'
source=core.read_text()
assert 'function archiveCredential(){' in source
core.write_text(source.replace('function archiveCredential(){','function archiveCredential(){return undefined;'))
s=p.read_text().replace("case 'connect':", "case 'connect':return alert('当前为本机测试版，暂不支持服务器同步');")
start=s.index('function download(body,name){')
end=s.index('document.onclick=',start)
p.write_text(s[:start]+"""function download(body,name){
 const reader=new FileReader()
 reader.onload=()=>PlayLogFiles.save(name,reader.result.split(',')[1])
 reader.onerror=()=>alert('导出失败')
 reader.readAsDataURL(body instanceof Blob ? body : new Blob([body]))
}
"""+s[end:])
PY
node --check "$tmp/assets/app.js"
aapt2 compile --dir android/res -o "$tmp/compiled/"
aapt2 link -o "$tmp/base.apk" -I "$platform" --manifest android/AndroidManifest.xml -A "$tmp/assets" "$tmp"/compiled/*.flat
javac -encoding UTF-8 --release 8 -classpath "$platform" -d "$tmp/classes" android/*.java
d8 --lib "$platform" --min-api 28 --output "$tmp/dex" "$tmp"/classes/app/darkspace/playlog/preview/*.class
(cd "$tmp/dex" && zip -q "$tmp/base.apk" classes.dex)
zipalign -f 4 "$tmp/base.apk" "$tmp/aligned.apk"
apk=dist/PlayLog-Android-preview.apk
if [[ -n "${PLAYLOG_ANDROID_KEYSTORE:-}" || -n "${PLAYLOG_ANDROID_KEY_ALIAS:-}" || -n "${PLAYLOG_ANDROID_STORE_PASS:-}" || -n "${PLAYLOG_ANDROID_KEY_PASS:-}" ]]; then
    : "${PLAYLOG_ANDROID_KEYSTORE:?Path to existing keystore required}"
    : "${PLAYLOG_ANDROID_KEY_ALIAS:?Existing signing alias required}"
    : "${PLAYLOG_ANDROID_STORE_PASS:?Keystore password required}"
    : "${PLAYLOG_ANDROID_KEY_PASS:?Key password required}"
    test -f "$PLAYLOG_ANDROID_KEYSTORE"
    apksigner sign --ks "$PLAYLOG_ANDROID_KEYSTORE" --ks-key-alias "$PLAYLOG_ANDROID_KEY_ALIAS" \
        --ks-pass env:PLAYLOG_ANDROID_STORE_PASS --key-pass env:PLAYLOG_ANDROID_KEY_PASS --out "$apk" "$tmp/aligned.apk"
else
    export PREVIEW_PASS="$(openssl rand -hex 24)"
    keytool -genkeypair -keystore "$tmp/preview.p12" -storepass:env PREVIEW_PASS -alias preview -keyalg RSA -keysize 2048 -validity 3650 -dname "CN=PlayLog Temporary Preview"
    apksigner sign --ks "$tmp/preview.p12" --ks-pass env:PREVIEW_PASS --out "$apk" "$tmp/aligned.apk"
fi
apksigner verify --verbose --print-certs "$apk"
aapt2 dump badging "$apk" > "$tmp/info"
expected_code=$(python3 -c 'import xml.etree.ElementTree as E; print(E.parse("android/AndroidManifest.xml").getroot().attrib["{http://schemas.android.com/apk/res/android}versionCode"])')
grep -F "versionCode='$expected_code'" "$tmp/info"
grep "launchable-activity: name='app.darkspace.playlog.preview.MainActivity'" "$tmp/info"
unzip -tq "$apk"
unzip -p "$apk" assets/index.html | grep -q '游迹'
