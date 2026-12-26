"""Check the SwiftPM package output without opening an app archive."""
import argparse
from pathlib import Path
import plistlib


def verify(output: Path) -> None:
    reasons = {
        "BookLogCore": {"DiskSpace": ["E174.1"], "FileTimestamp": ["C617.1", "3B52.1"]},
        "BookLogUI": {"UserDefaults": ["CA92.1"]},
    }
    sources = Path(__file__).resolve().parents[1] / "Sources"
    for target, expected in reasons.items():
        source = sources / target / "PrivacyInfo.xcprivacy"
        roots = [
            output / f"BookLog_{target}.resources",
            output / f"BookLog_{target}.bundle",
            output / f"BookLog_{target}.bundle" / "Contents" / "Resources",
        ]
        files = [root / source.name for root in roots if (root / source.name).is_file()]
        if len(files) != 1 or files[0].read_bytes() != source.read_bytes():
            raise SystemExit(f"{target}: missing, duplicate or mismatched package manifest")
        manifest = plistlib.loads(files[0].read_bytes())
        entries = manifest["NSPrivacyAccessedAPITypes"]
        actual = {entry["NSPrivacyAccessedAPIType"]: entry["NSPrivacyAccessedAPITypeReasons"]
                  for entry in entries}
        wanted = {"NSPrivacyAccessedAPICategory" + key: values for key, values in expected.items()}
        if len(entries) != len(wanted) or actual != wanted:
            raise SystemExit(f"{target}: review required reason declarations")
        print(f"PASS {target} privacy manifest matches the SwiftPM resource")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="SwiftPM build products directory")
    verify(parser.parse_args().output)
