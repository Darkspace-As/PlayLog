"""Protect the iOS validation gate against silent test omission."""
import unittest
from tests.integration.ios_validation_plan import SUITES, discover, validate, verify_log


class IOSValidationPlanTests(unittest.TestCase):
    def test_entire_real_ui_suite_is_assigned_once(self):
        validate(SUITES, discover())

    def test_missing_duplicate_or_unknown_test_fails_closed(self):
        discovered = discover()
        with self.assertRaises(ValueError):
            validate(SUITES, discovered + ["testNewUnassignedCase"])
        with self.assertRaises(ValueError):
            validate(SUITES, discovered[:-1])
        duplicated = dict(SUITES)
        duplicated["visual-roots"] += duplicated["visual-layouts"]
        with self.assertRaises(ValueError):
            validate(duplicated, discovered)
        with self.assertRaises(ValueError):
            validate({**SUITES, "unit": ("PlayLogTests/OneOnly",)}, discovered)

    def test_evidence_requires_actual_pass_for_every_assigned_case(self):
        suite = "navigation-resilience"
        lines = ["Test Case '-[PlayLogUITests.NavigationUITests " + n + "]' passed (1.0 seconds)."
                 for n in SUITES[suite]]
        verify_log(suite, "\n".join(lines))
        with self.assertRaises(ValueError):
            verify_log(suite, "\n".join(lines[:-1]))
        with self.assertRaises(ValueError):
            verify_log("visual-layouts", "Test Case '-[PlayLogUITests.NavigationUITests testV47SixLayoutEvidence]' skipped")
        verify_log("unit", "Test Case '-[PlayLogTests.TodayTests testToday]' passed (1.0 seconds).")
        with self.assertRaises(ValueError):
            verify_log("unit", "Executed 0 tests, with 0 failures")
