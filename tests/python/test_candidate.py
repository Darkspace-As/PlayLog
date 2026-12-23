import hashlib
from pathlib import Path
import tempfile
import unittest
import zipfile

from verify_candidate import MOBILE, PORTABLE, verify, ROOT
import re
import xml.etree.ElementTree as ET


class CandidateTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.dist = Path(self.temp.name)
        for name in MOBILE + PORTABLE:
            with zipfile.ZipFile(self.dist / name, "w") as z:
                entries = ["Payload/PlayLog.app/PlayLog", "Payload/PlayLog.app/Info.plist"] if name.endswith(".ipa") else [
                    "AndroidManifest.xml", "classes.dex", "assets/index.html"] if name.endswith(".apk") else ["fixture"]
                for entry in entries:
                    z.writestr(entry, b"test")
        (self.dist / "SHA256SUMS").write_text("".join(f"{hashlib.sha256((self.dist/n).read_bytes()).hexdigest()}  {n}\n" for n in PORTABLE))

    def test_complete_candidate(self):
        verify(self.dist, "a"*40, "123")
        self.assertEqual(len((self.dist / "SHA256SUMS").read_text().splitlines()), 5)
        info = (self.dist / "BUILD_INFO.txt").read_text()
        self.assertIn("a"*40, info)
        ios = re.search(r'CURRENT_PROJECT_VERSION: "([0-9]+)"', (ROOT / "ios/project.yml").read_text())[1]
        android = ET.parse(ROOT / "android/AndroidManifest.xml").getroot().attrib["{http://schemas.android.com/apk/res/android}versionCode"]
        self.assertIn(f"iOS Build {ios} / Android Build {android}", info)

    def test_missing_or_unexpected_inputs(self):
        (self.dist / MOBILE[0]).unlink()
        with self.assertRaises(ValueError):
            verify(self.dist, "a"*40, "123")
        (self.dist / MOBILE[0]).write_bytes(b"bad")
        (self.dist / "unexpected").touch()
        with self.assertRaises(ValueError):
            verify(self.dist, "a"*40, "123")

    def test_changed_portable_hash(self):
        with zipfile.ZipFile(self.dist / PORTABLE[0], "w") as z:
            z.writestr("changed", b"test")
        with self.assertRaisesRegex(ValueError, "checksum mismatch"):
            verify(self.dist, "b"*40, "123")

    def test_bad_provenance_or_broken_mobile(self):
        with self.assertRaises(ValueError):
            verify(self.dist, "not-a-commit", "123")
        (self.dist / MOBILE[1]).write_bytes(b"not an ipa")
        with self.assertRaises(zipfile.BadZipFile):
            verify(self.dist, "b"*40, "123")
