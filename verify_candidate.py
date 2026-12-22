"""Join the five independently built platform packages only after all CI jobs pass."""

from hashlib import sha256
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path(__file__).resolve().parent
MOBILE = ("PlayLog-Android-preview.apk", "PlayLog-iOS-unsigned.ipa")
PORTABLE = ("PlayLog-0.4.0-rc.2-desktop.zip", "PlayLog-0.4.0-rc.2-portable.zip",
            "PlayLog-0.4.0-rc.2-web.pyz")


def digest(file):
    h = sha256()
    with file.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def verify(dist, commit, run):
    if not re.fullmatch(r"[a-f0-9]{40}", commit) or not re.fullmatch(r"[0-9]+", run):
        raise ValueError("invalid build provenance")
    expected = set(MOBILE + PORTABLE)
    if {p.name for p in dist.iterdir()} != expected | {"SHA256SUMS"}:
        raise ValueError("candidate inputs are missing or unexpected")
    original = (dist / "SHA256SUMS").read_text().splitlines()
    parsed = {}
    for line in original:
        match = re.fullmatch(r"([a-f0-9]{64})  (.+)", line)
        if not match or match[2] in parsed:
            raise ValueError("invalid portable checksums")
        parsed[match[2]] = match[1]
    if set(parsed) != set(PORTABLE):
        raise ValueError("wrong portable checksums")
    for name in sorted(expected):
        file = dist / name
        if file.is_symlink() or not file.is_file():
            raise ValueError("nonfile build input")
        with zipfile.ZipFile(file) as archive:
            if archive.testzip():
                raise ValueError("unreadable archive: " + name)
            entries = set(archive.namelist())
            if name.endswith(".ipa") and not {"Payload/PlayLog.app/PlayLog", "Payload/PlayLog.app/Info.plist"} <= entries:
                raise ValueError("unexpected IPA contents")
            if name.endswith(".apk") and not {"AndroidManifest.xml", "classes.dex", "assets/index.html"} <= entries:
                raise ValueError("unexpected APK contents")
        actual = digest(file)
        if name in parsed and parsed[name] != actual:
            raise ValueError("portable checksum mismatch")
        parsed[name] = actual
    project = (ROOT / "ios/project.yml").read_text()
    build = re.search(r'CURRENT_PROJECT_VERSION: "([0-9]+)"', project)[1]
    manifest = ET.parse(ROOT / "android/AndroidManifest.xml").getroot()
    android_build = manifest.attrib["{http://schemas.android.com/apk/res/android}versionCode"]
    if not re.fullmatch(r"[0-9]+", android_build):
        raise ValueError("invalid Android build number")
    (dist / "BUILD_INFO.txt").write_text(
        f"PlayLog mobile preview · iOS Build {build} / Android Build {android_build}\nSource commit: {commit}\nWorkflow run: {run}\n"
        "Android: temporary preview signing (not guaranteed to upgrade another build).\n"
        "iOS: arm64 unsigned IPA; sign using the existing team and bundle identifier.\n"
        "CI: package integrity, iOS simulator, Android emulator, isolated browser and local regressions.\n"
        "Not real-account, physical-device or cloud-provider acceptance. Back up before installation.\n",
        encoding="utf-8")
    (dist / "SHA256SUMS").write_text("".join(f"{parsed[n]}  {n}\n" for n in sorted(parsed)), encoding="utf-8")
    print("PASS: exactly five verified platform packages, original portable hashes, build and provenance")


if __name__ == "__main__":
    verify(Path(sys.argv[1]), sys.argv[2], sys.argv[3])
