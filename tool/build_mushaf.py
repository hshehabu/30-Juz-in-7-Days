"""Builds assets/mushaf/mushaf.json from the Tafaseer app's database.

The mushaf text (KFGQPC Hafs, as stored) and the 604-page Madani line layout,
in one compact file. Usage: py tool/build_mushaf.py <path to tafaseer.db>
"""
import json
import sqlite3
import sys
from pathlib import Path

db = sqlite3.connect(sys.argv[1])
words = db.execute('SELECT id, is_end, text FROM mushaf_words ORDER BY id').fetchall()
assert [w[0] for w in words] == list(range(1, len(words) + 1)), 'word ids must be 1..n'
kinds = {'ayah': 0, 'surah': 1, 'basmallah': 2, 'basmala': 2}
pages = [[] for _ in range(604)]
for page, line, kind, surah, first, last in db.execute(
        'SELECT page, line, kind, surah, first_word, last_word FROM mushaf_lines ORDER BY page, line'):
    pages[page - 1].append([kinds[kind], surah or 0, first or 0, last or 0])
assert all(pages), 'every page has lines'
out = {
    # Word texts, in order; word id n is at index n - 1.
    'w': [w[2] for w in words],
    # Ids of the end-of-ayah marks.
    'e': [w[0] for w in words if w[1]],
    # Per page: [kind (0 ayah, 1 surah title, 2 bismillah), surah, first word, last word].
    'p': pages,
}
path = Path(__file__).resolve().parent.parent / 'assets' / 'mushaf' / 'mushaf.json'
path.write_text(json.dumps(out, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
print(path, path.stat().st_size // 1024, 'KB')
