"""Offline CLI regression checks. The only input is a local executable path."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import sys

from create_ui_fixture import encoded, make_zip


ROOT = Path(__file__).resolve().parents[1]
PRIVATE = "SYNTHETIC_DO_NOT_PRINT"


def archive(**tables):
    files = {name + ".json": encoded(rows) for name, rows in tables.items()}
    return make_zip({"manifest.json": b'{"format":"reeden_full_backup","version":1}',
                     "metadata.zip": make_zip(files)})


def main(executable):
    checked = 0

    def expect(path, status, *lines):
        nonlocal checked
        result = subprocess.run([str(executable), str(path)], stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, timeout=60, check=False)
        if result.returncode != status:
            raise RuntimeError(f"fixture {checked + 1} returned {result.returncode}, expected {status}")
        output = result.stdout
        if PRIVATE in output or str(path) in output or str(path.parent) in output:
            raise RuntimeError("private data in output")
        if status == 0:
            lines = (*lines, "V5 source-work projection", "V7 filtered daily/hourly",
                     "V8 identity-scoped character", "V9 aggregate digest", "integrity: PASS")
        elif "PASS" in output or "Import check failed" not in output:
            raise RuntimeError("bad input did not fail cleanly")
        if not all(line in output for line in lines):
            raise RuntimeError(f"fixture {checked + 1} did not reach expected checks")
        checked += 1

    def categories(n):
        return f"Category IDs and membership counts verified: {n}"

    expect(ROOT / "DevHost/Fixtures/synthetic-ui.red", 0, categories(0), "repeated duplicates: 5")
    with TemporaryDirectory(prefix="booklog-cli-") as folder:
        path = Path(folder) / (PRIVATE + ".red")

        def fixture(data, status, *lines):
            path.write_bytes(data)
            expect(path, status, *lines)

        # Category is optional. A declared but empty category is a real shelf.
        fixture(archive(book=[], read_record=[]), 0, categories(0), "Book count: 0;")
        book = {"id": "b", "title": PRIVATE, "author": PRIVATE}
        day = {"id": "d", "book_id": "b", "date": "2024-02-29", "read_seconds": 0}
        fixture(archive(book=[book], read_record=[day], category=[]), 0,
                categories(0), "positive days: 0;", "daily seconds: 0;")
        fixture(archive(book=[book], read_record=[], category=[{"id": "empty", "name": PRIVATE}]),
                0, categories(1), "daily seconds: unknown;")
        # Exercise projection pagination, the ranking limit, non-2026 records,
        # zero-second rows, hourly-only years and one unused declared category.
        books = [dict(book, id=f"b{i}", category_id=("first" if i % 2 else "second"))
                 for i in range(507)]
        days = [dict(day, id=f"d{i}", book_id=f"b{i}", read_seconds=30, word_count=5,
                     date="2024-02-29" if i % 2 else "2023-12-31") for i in range(36)]
        hourly = [dict(day, id="hour", book_id="b0", date="2025-02-28", read_seconds=60, hour=10)]
        declarations = [{"id": key, "name": PRIVATE} for key in ("first", "second", "empty")]
        fixture(archive(book=books, read_record=days, read_record_hourly=hourly, category=declarations),
                0, categories(3), "Book count: 507; read books: 36;", "Annual rollups verified: 3",
                "daily seconds: 1080; hourly seconds (not added): 60; words: 180;")

        # A count of zero alone cannot make malformed or ineligible exports pass.
        fixture(archive(book=[book]), 1)
        fixture(archive(book=[book, book], read_record=[]), 1)
        fixture(archive(book=[book], read_record=[dict(day, book_id="unknown")]), 1)
        fixture(archive(book=[book], read_record=[day], category=[{"name": PRIVATE}]), 1)
        fixture(archive(book=[dict(book, is_private=1)], read_record=[]), 1)
        fixture(archive(book=[dict(book, is_deleted=1)], read_record=[]), 1)
        fixture(archive(book=[book], read_record=[dict(day, date="2023-02-29")]), 1)
        fixture(b"unreadable", 1)
    print(f"PASS {checked} offline booklog-reeden-check cases (5 valid, 8 rejected)")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: python3 -B Tools/verify_reeden_check.py <booklog-reeden-check executable>")
    main(Path(sys.argv[1]).resolve(strict=True))
