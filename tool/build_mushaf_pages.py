"""Builds assets/quran/mushaf_hafs.json: where each verse ends on the printed
mushaf page images of King Saud University's Quran project
(https://quran.ksu.edu.sa, images: safahat/png_big/<page>.png, 622 x 917,
the King Fahd Complex Madani mushaf).

For each of the 604 pages: [[surah, ayah, x, y], ...] in reading order, where
(x, y) is the verse-end point in KSU's 456 x 672 page coordinates (the same
data their site uses to highlight verses). The app rebuilds the highlight
bands from these points (see mushaf_page_view.dart).

Usage: python -I tool/build_mushaf_pages.py <cache folder>   (from quran_app)
"""
import json
import os
import sys
import time
import urllib.request

cache = sys.argv[1]
os.makedirs(cache, exist_ok=True)
URL = 'https://quran.ksu.edu.sa/interface.php?ui=pc&do=hilites&mosshaf=hafs&t=28&page={}'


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
with open('assets/quran/mushaf_hafs.json', 'w', encoding='utf-8') as f:
    json.dump(pages, f, separators=(',', ':'))
print('ok', count)
