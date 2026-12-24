"""Synthetic logs exercise the checker, never count as simulator evidence."""
import unittest
from tests.integration.native_evidence import ROOT, TARGETS, discover, verify


class NativeEvidenceTests(unittest.TestCase):
    def test_inventory(self):
        for scheme, targets in TARGETS.items():
            methods = discover(ROOT, scheme)
            for target, _ in targets:
                self.assertTrue(any(case.startswith(target + ".") for case in methods))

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
