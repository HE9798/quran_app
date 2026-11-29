"""Builds the layout of the printed Madani mushaf (King Fahd Complex, 1405H,
604 pages, 15 lines), used by the reader's "Mushaf" view together with the
page fonts (QCF V1, downloaded by the app).

Source: the Quran.com API, one request per page
    https://api.quran.com/api/v4/verses/by_page/<n>?mushaf=2&words=true
        &word_fields=code_v1,line_number,page_number
(responses are kept in <cache folder> so the build can be run again offline).

Output: assets/quran/mushaf.json
    [page 1, page 2, ...]; a page is a list of its 15 lines (fewer on pages
    1-2); a line is one of
        ["h", surah]        the surah's name (header)
        ["b"]               Bismillah
        [[surah, ayah, "w1 w2 ..."], ...]
                            words, grouped by verse, right to left; each word
                            is the glyph(s) of the page font, the verse-end
                            number is its last word

Usage: python -I tool/build_mushaf.py <cache folder> assets/quran/mushaf.json
"""
import json
import os
import sys
import time
import urllib.request

cache, out = sys.argv[1], sys.argv[2]
os.makedirs(cache, exist_ok=True)

URL = ('https://api.quran.com/api/v4/verses/by_page/%d?mushaf=2&words=true'
       '&word_fields=code_v1,line_number,page_number&per_page=50&page=%d')


def fetch(page):
    verses = []
    part = 1
    while True:
        path = os.path.join(cache, 'p%03d_%d.json' % (page, part))
        if not os.path.exists(path):
            req = urllib.request.Request(URL % (page, part),
                                         headers={'User-Agent': 'mushaf-layout-build'})
            for attempt in range(5):
                try:
                    with urllib.request.urlopen(req, timeout=60) as r:
                        body = r.read()
                    break
                except Exception:
                    time.sleep(2 + attempt * 3)
            else:
                raise SystemExit('could not download page %d' % page)
            with open(path, 'wb') as f:
                f.write(body)
            time.sleep(0.25)  # be gentle with the API
        with open(path, encoding='utf-8') as f:
            j = json.load(f)
        verses += j['verses']
        if not j['pagination'].get('next_page'):
            return verses
        part += 1


# first pass: the words of each page, by line; None for an empty line
raw = []
total_words = 0
for page in range(1, 605):
    lines = {}
    for v in fetch(page):
        surah, ayah = map(int, v['verse_key'].split(':'))
        for w in v['words']:
            assert w['page_number'] == page, (page, v['verse_key'])
            n = w['line_number']
            code = w['code_v1']
            assert code, (page, v['verse_key'])
            groups = lines.setdefault(n, [])
            if groups and groups[-1][0] == surah and groups[-1][1] == ayah:
                groups[-1][2].append(code)
            else:
                groups.append([surah, ayah, [code]])
            total_words += 1
    last = 8 if page <= 2 else 15
    assert max(lines) <= last, (page, max(lines))
    raw.append([lines.get(n) for n in range(1, last + 1)])
    if page % 100 == 0:
        print('page', page)

# second pass: an empty line belongs to the surah that starts after it
# (possibly on the next page): its name, then the Bismillah (none for
# al-Fatiha and at-Tawba). Walk all lines of the mushaf in order.
flat = [(pi, li) for pi, page in enumerate(raw) for li in range(len(page))]
pages = [[None] * len(page) for page in raw]
pending = []  # empty lines waiting for the next surah start
for pi, li in flat:
    line = raw[pi][li]
    if line is None:
        pending.append((pi, li))
        continue
    if pending:
        first = line[0]
        surah, ayah = first[0], first[1]
        assert ayah == 1, ('empty lines before a verse that is not the first', pi + 1, li + 1)
        kinds = ['h'] if surah in (1, 9) else ['h', 'b']
        assert len(pending) == len(kinds), (pi + 1, li + 1, surah, len(pending))
        for (ppi, pli), kind in zip(pending, kinds):
            pages[ppi][pli] = ['h', surah] if kind == 'h' else ['b']
        pending = []
    pages[pi][li] = [[s, a, ' '.join(ws)] for s, a, ws in line]
assert not pending

assert total_words > 77000, total_words
with open(out, 'w', encoding='utf-8') as f:
    json.dump(pages, f, ensure_ascii=False, separators=(',', ':'))
print('pages:', len(pages), 'words:', total_words)
