"""Check every simulator XCTest method in the same source snapshot as the local build."""
import argparse
from pathlib import Path
import plistlib
import re

ROOT = Path(__file__).resolve().parents[2]
TARGETS = {
    "PlayLog": (("PlayLogTests", "ios-tests"), ("PlayLogUITests", "ios-ui-tests")),
    "BookLogDev": (("BookLogDevUITests", "ios/Modules/BookLog/DevHost/UITests"),),
    "FilmLogDev": (("FilmLogDevUITests", "ios/Modules/FilmLog/DevHost/UITests"),),
}
CASE = re.compile(r"Test Case '-\[([\w.]+) (test\w+)\]' (passed|skipped|failed)\b")


def discover(root, scheme):
    names = set()
    for target, directory in TARGETS[scheme]:
        before = len(names)
        for path in sorted((root / directory).rglob("*.swift")):
            text = path.read_text(encoding="utf-8")
            tests = re.findall(r"\bfunc\s+(test\w+)\s*\(", text)
            if not tests:
                continue
            classes = re.findall(r"\bclass\s+(\w+)\s*:\s*XCTestCase\b", text)
            if len(classes) != 1:
                raise ValueError(f"Cannot uniquely assign XCTest methods in {path.name}")
            for test in tests:
                case = f"{target}.{classes[0]} {test}"
                if case in names:
                    raise ValueError(f"Duplicate method {case}")
                names.add(case)
        if len(names) == before:
            raise ValueError(f"No tests discovered for {target}")
    return names


def verify(expected, log, *, without_building=False):
    outcomes = {}
    for suite, method, result in CASE.findall(log):
        outcomes.setdefault(f"{suite} {method}", []).append(result)
    incomplete = {case: outcomes.get(case, []) for case in sorted(expected)
                  if outcomes.get(case) != ["passed"]}
    success = "** TEST EXECUTE SUCCEEDED **" if without_building else "** TEST SUCCEEDED **"
    if not expected or incomplete or success not in log:
        raise ValueError(f"Missing, skipped, repeated or failed cases ({len(incomplete)}): {incomplete}")
    if any("failed" in results for results in outcomes.values()):
        raise ValueError("A failing test was reported")


def verify_manifest(manifest):
    if manifest.get("CFBundleIdentifier") != "app.darkspace.playlog":
        raise ValueError("Unexpected application identifier")
    if set(manifest.get("UIDeviceFamily", [])) != {1, 2}:
        raise ValueError("Expected support for iPhone and iPad")
    if manifest.get("UIApplicationSceneManifest", {}).get("UIApplicationSupportsMultipleScenes") is not True:
        raise ValueError("Missing iPad scene support")
    if manifest.get("UIBackgroundModes") != ["fetch"]:
        raise ValueError("Expected only short background fetch")
    if manifest.get("BGTaskSchedulerPermittedIdentifiers") != ["app.darkspace.playlog.books.refresh"]:
        raise ValueError("Missing or unexpected background job")


def verify_privacy(directory):
    """Require the host and package reasons in the actual built app."""
    def declares(path, required):
        data = plistlib.loads(path.read_bytes())
        sections = data.get("NSPrivacyAccessedAPITypes", [])
        return all(any(
            element.get("NSPrivacyAccessedAPIType") == "NSPrivacyAccessedAPICategory" + category
            and set(reasons).issubset(element.get("NSPrivacyAccessedAPITypeReasons", []))
            for element in sections
        ) for category, reasons in required.items())

    name = "PrivacyInfo.xcprivacy"
    if not declares(directory / name, {"UserDefaults": ["CA92.1"], "FileTimestamp": ["C617.1", "3B52.1"]}):
        raise ValueError("Missing host preferences or file access reasons")
    packages = list(directory.rglob(name))
    for product, reasons in (("BookLogCore", {"DiskSpace": ["E174.1"], "FileTimestamp": ["C617.1", "3B52.1"]}),
                             ("BookLogUI", {"UserDefaults": ["CA92.1"]})):
        if not any(product in path.parent.name and declares(path, reasons) for path in packages):
            raise ValueError(f"Missing {product} privacy resource")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=ROOT)
    parser.add_argument("--scheme", choices=TARGETS, required=True)
    parser.add_argument("--log", type=Path)
    parser.add_argument("--manifest", type=Path)
    parser.add_argument("--ci-lane", choices=["unit", "devhost"],
                        help="Verify test-without-building output for one complete CI target")
    args = parser.parse_args()
    names = discover(args.root, args.scheme)
    if args.ci_lane:
        if not args.log or (args.ci_lane == "unit") != (args.scheme == "PlayLog"):
            parser.error("Expected the full unit target for PlayLog or all tests of a development host")
        if args.ci_lane == "unit":
            names = {name for name in names if name.startswith("PlayLogTests.")}
    if args.log is None:
        print(f"{args.scheme}: {len(names)} expected XCTest methods (inventory only)")
        return
    if args.scheme == "PlayLog":
        if not args.manifest:
            parser.error("PlayLog evidence requires the built app's Info.plist")
        verify_manifest(plistlib.loads(args.manifest.read_bytes()))
        verify_privacy(args.manifest.parent)
    verify(names, args.log.read_text(encoding="utf-8", errors="replace"),
           without_building=args.ci_lane is not None)
    print(f"{args.scheme}: {len(names)} passing XCTest methods verified")


if __name__ == "__main__":
    main()
