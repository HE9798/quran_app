"""Builds assets/quran/mushaf_<edition>.json: where each verse ends on the
printed mushaf page images of King Saud University's Quran project
(https://quran.ksu.edu.sa), King Fahd Complex Madani mushaf:
  hafs     images safahat/png_big/<page>.png (622 x 917)
  tajweed  images tajweed_png/<page>.png     (456 x 707, colour-coded tajweed)

For each of the 604 pages: [[surah, ayah, x, y], ...] in reading order, where
(x, y) is the verse-end point in KSU's 456-wide page coordinates (the same
data their site uses to highlight verses). The app rebuilds the highlight
bands from these points (see mushaf_page_view.dart).

Usage: python -I tool/build_mushaf_pages.py <cache folder> hafs|tajweed   (from quran_app)
"""
import json
import os
import sys
import time
import urllib.request

edition = sys.argv[2]
assert edition in ('hafs', 'tajweed')
cache = os.path.join(sys.argv[1], edition)
os.makedirs(cache, exist_ok=True)
URL = 'https://quran.ksu.edu.sa/interface.php?ui=pc&do=hilites&mosshaf=' + edition + '&t=28&page={}'


def fetch(page):
    path = os.path.join(cache, f'{page}.json')
    if not os.path.exists(path):
        for attempt in range(5):
            try:
                req = urllib.request.Request(URL.format(page), headers={'User-Agent': 'Mozilla/5.0'})
                body = urllib.request.urlopen(req, timeout=30).read().decode('utf-8')
                json.loads(body)
                break
            except Exception:
                time.sleep(2 + attempt * 3)
        else:
            raise SystemExit(f'page {page} failed')
        with open(path, 'w', encoding='utf-8') as f:
            f.write(body)
        time.sleep(0.15)
    with open(path, encoding='utf-8') as f:
        return json.load(f)[str(page)]


pages = []
count = 0
for page in range(1, 605):
    rows = []
    for key, (x, y) in fetch(page).items():  # dict order = reading order
        s, a = key.split('_')
        rows.append([int(s), int(a), x, y])
    count += len(rows)
    pages.append(rows)

assert count == 6236, count
with open(f'assets/quran/mushaf_{edition}.json', 'w', encoding='utf-8') as f:
    json.dump(pages, f, separators=(',', ':'))
print('ok', count)
