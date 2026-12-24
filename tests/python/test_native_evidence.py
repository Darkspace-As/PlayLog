"""Synthetic logs exercise the checker, never count as simulator evidence."""
import plistlib
import unittest
from tests.integration.native_evidence import ROOT, TARGETS, discover, verify, verify_manifest


class NativeEvidenceTests(unittest.TestCase):
    def test_inventory(self):
        for scheme, targets in TARGETS.items():
            methods = discover(ROOT, scheme)
            for target, _ in targets:
                self.assertTrue(any(case.startswith(target + ".") for case in methods))

    def test_manifest_is_checked_against_release_identity(self):
        project = (ROOT / "ios/project.yml").read_text(encoding="utf8")
        self.assertIn("INFOPLIST_FILE: AppShell/Info.plist", project)
        self.assertIn('TARGETED_DEVICE_FAMILY: "1,2"', project)
        scene = plistlib.loads((ROOT / "ios/AppShell/Info.plist").read_bytes())
        self.assertEqual(len(set(scene["UISupportedInterfaceOrientations~ipad"])), 4)
        fixture = dict(scene, UIDeviceFamily=[1, 2], CFBundleIdentifier="app.darkspace.playlog")
        verify_manifest(fixture)
        for change in (dict(CFBundleIdentifier="wrong"), dict(UIDeviceFamily=[1]),
                       dict(UIBackgroundModes=[]), dict(UIBackgroundModes=["fetch","processing"]),
                       dict(BGTaskSchedulerPermittedIdentifiers=["unknown"]),
                       dict(BGTaskSchedulerPermittedIdentifiers=[]),
                       dict(UIApplicationSceneManifest={"UIApplicationSupportsMultipleScenes": False})):
            with self.assertRaises(ValueError):
                verify_manifest({**fixture, **change})

    def test_every_result_required(self):
        names = {"Example.Target testFirst", "Example.Target testSecond"}
        first, second = [f"Test Case '-[{method}]' passed (0.1 seconds)." for method in sorted(names)]
        done = "** TEST SUCCEEDED **"
        verify(names, "\n".join([first, second, done]))
        for missing in [first, first + second, first + done, first * 2 + second + done,
                        first + second.replace("passed", "skipped") + done,
                        first + second.replace("passed", "failed") + done,
                        first + second.replace("Example.", "Other.") + done]:
            with self.assertRaises(ValueError):
                verify(names, missing)
        with self.assertRaises(ValueError):
            verify(set(), done)
