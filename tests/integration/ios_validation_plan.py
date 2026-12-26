"""Fail-closed, exhaustive iPhone simulator lanes for the main workflow."""
import argparse
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
UI_TARGET = "PlayLogUITests/NavigationUITests/"
SUITES = {
    "unit": ("PlayLogTests",),
    "delivery-journey": ("testThreeLibrariesSurviveRelaunch",),
    # Isolate the two cases with previous AX/idle timeouts from the
    # long-running swipe/minimize cases; every original method remains required.
    "navigation-roots": (
        "testRootTabsAndHelpHierarchy",
        "testModuleSwitchRestoresNavigationAndLastApplication",
        "testBackupCenterAndIndependentRoots",
        "testCloudSetupRequiresExplicitPairedAuthorization",
        "testBookBackupRequiresMatchingPasswordsInHost",
        "testFilmBackupRequiresMatchingPasswordsInHost",
        "testDiscardModuleManagementDraft",
        "testPauseChecksAndPreserveIndividualChoices",
        "testBackgroundStatusDoesNotGrantPermission",
    ),
    "navigation-appearance": ("testAppearanceThirdLevelAndLibraryFilters",),
    "navigation-resilience": (
        "testNativeBackSwipeKeepsSecondLevelHidden",
        "testMinimizeSettingDoesNotExposeTabsInDeepPages",
    ),
    "navigation-library": (
        "testLibraryToolbarAndReturn",
        "testDayStatisticsAndWishlistHierarchy",
        "testDiscoverHasSeparateSearchAndFilters",
        "testAccountAndWishlistNeverShowRootTabs",
    ),
    "navigation-recording": (
        "testTimeEditorIsPresentedSeparately",
        "testTodaySettingsAndRecordingAcrossLaunch",
        "testWeeklyInstallAndPermissionControls",
        "testWeeklyToolAndSettingsHaveNativeBackPaths",
        "testWrittenSwitchAccountSurvivesRestart",
    ),
    "visual-roots": ("testV47VisualRootEvidence",),
    "visual-layouts": ("testV47SixLayoutEvidence",),
    "visual-palettes": ("testV47EightPaletteEvidence",),
}


def validate(suites, discovered):
    """Every discovered UI test must occur once; unit suite stays unfiltered."""
    if suites.get("unit") != ("PlayLogTests",):
        raise ValueError("Unit lane must run the whole PlayLogTests target")
    planned = [name for suite, tests in suites.items() if suite != "unit" for name in tests]
    if any(not tests for tests in suites.values()) or len(planned) != len(set(planned)):
        raise ValueError("Duplicate tests or empty lanes")
    if set(planned) != set(discovered):
        raise ValueError(f"Unassigned: {sorted(set(discovered)-set(planned))}; "
                         f"unknown: {sorted(set(planned)-set(discovered))}")
    if len(discovered) != len(set(discovered)):
        raise ValueError("Duplicate discovered UI tests")


def discover():
    names = []
    for path in sorted((ROOT / "ios-ui-tests").rglob("*.swift")):
        methods = re.findall(r"\bfunc\s+(test\w+)\s*\(", path.read_text(encoding="utf-8"))
        if methods and path.name != "NavigationUITests.swift":
            raise ValueError(f"New test class needs explicit target mapping: {path.name}")
        names.extend(methods)
    if not names:
        raise ValueError("No UI tests discovered")
    return names


def verify_log(suite, content):
    # Require a real passing test-case line for every assigned method, not merely
    # an existing (possibly empty or skipped) xcresult directory.
    if suite == "unit":
        if not re.search(r"Test Case '-\[PlayLogTests\.\w+ test\w+\]' passed", content):
            raise ValueError("No passing PlayLogTests case in unit log")
    else:
        missing = [name for name in SUITES[suite] if not re.search(
            r"Test Case '-\[PlayLogUITests\.NavigationUITests " + re.escape(name) + r"\]' passed", content)]
        if missing:
            raise ValueError(f"No passing result for {missing}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--matrix", action="store_true")
    group.add_argument("--suite", choices=SUITES)
    group.add_argument("--verify-log", choices=SUITES)
    parser.add_argument("--log", type=Path)
    args = parser.parse_args()
    validate(SUITES, discover())
    if args.matrix:
        print(json.dumps({"suite": list(SUITES)}, separators=(",", ":")))
    elif args.suite:
        print("\n".join(test if args.suite == "unit" else UI_TARGET + test for test in SUITES[args.suite]))
    else:
        if args.log is None:
            parser.error("--verify-log needs --log")
        verify_log(args.verify_log, args.log.read_text(encoding="utf-8", errors="replace"))
        print(f"PASS: {args.verify_log} contains required passing test cases")


if __name__ == "__main__":
    main()
