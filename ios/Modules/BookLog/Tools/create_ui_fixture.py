"""Generate only the small synthetic fixture for standalone XCUITest."""
from io import BytesIO
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_STORED
import json
REVISION = "2026-02-01 12:00:00"
def make_zip(files):
    buf = BytesIO()
    with ZipFile(buf, 'w') as z:
        for name, data in files.items():
            info = ZipInfo(name, (2026, 2, 1, 12, 0, 0))
            info.compress_type = ZIP_STORED
            z.writestr(info, data)
    return buf.getvalue()
def encoded(rows):
    return json.dumps([dict(row, update_at=REVISION) for row in rows], ensure_ascii=True, sort_keys=True).encode()
def fixture():
    tables = {
        'book': [dict(id='synthetic-b1', title='Synthetic Novel', author='Synthetic Author', type='EPUB', read_progress=2500)],
        'read_record': [dict(id='synthetic-d1', book_id='synthetic-b1', date='2026-02-01', read_seconds=3600, word_count=6000)],
        'book_character': [dict(id='synthetic-p1', book_id='synthetic-b1', name='Synthetic Lead', sort_order=1), dict(id='synthetic-p2', book_id='synthetic-b1', name='Synthetic Ally', sort_order=2)],
        'book_character_relation': [dict(id='synthetic-r1', book_id='synthetic-b1', from_role_id='synthetic-p1', to_role_id='synthetic-p2', relation_type='Synthetic Relation')],
    }
    metadata = make_zip({name+'.json': encoded(rows) for name, rows in tables.items()})
    return make_zip({'manifest.json': b'{"format":"reeden_full_backup","version":1}', 'metadata.zip': metadata})
if __name__ == '__main__':
    destination = Path(__file__).resolve().parents[1] / 'DevHost' / 'Fixtures' / 'synthetic-ui.red'
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(fixture())
