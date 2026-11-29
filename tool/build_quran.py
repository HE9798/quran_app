"""Builds the Quran files shipped with the app, so reading and search work
without internet.

Input: a folder with the full-Quran responses of the Al-Quran Cloud API
(https://api.alquran.cloud/v1/quran/<edition>) and its surah list
(https://api.alquran.cloud/v1/surah):
    quran-uthmani.json  - the text shown in the reader (with page/juz/quarter)
    en-sahih.json       - Saheeh International translation
    ar.muyassar.json    - Tafsir al-Muyassar
    quran-simple.json   - plain spelling, used for search
    surahs.json         - the 114 surahs

Output (in assets/quran/):
    surahs.json         - the surah list, same shape as the API
    surah/001.json ...  - one file per surah:
        {"s": surah info, "a": [[ayah, arabic, english, tafsir, page, juz, quarter], ...]}
    search.json         - [[surah, ayah, page, plain arabic, english], ...]

Usage: python -I tool/build_quran.py <input folder> assets/quran
"""
import json
import os
import re
import sys

src, out = sys.argv[1], sys.argv[2]


def load(name):
    with open(os.path.join(src, name), encoding='utf-8') as f:
        return json.load(f)['data']


uthmani = load('quran-uthmani.json')
english = load('en-sahih.json')
tafsir = load('ar.muyassar.json')
simple = load('quran-simple.json')
surahs = load('surahs.json')

for edition in (uthmani, english, tafsir, simple):
    assert len(edition['surahs']) == 114
assert len(surahs) == 114

HARAKAT = re.compile('[ً-ٰٟۖ-ۭـ]')


def plain(text):
    text = HARAKAT.sub('', text)
    text = re.sub('[ٱآأإ]', 'ا', text)
    return re.sub(r'\s+', ' ', text).strip()


BISMILLAH = plain('بسم الله الرحمن الرحيم')


def without_bismillah(surah, ayah, text):
    """Verse 1 of each surah (except al-Fatiha) starts with the Bismillah in
    the data; the reader shows it on its own, so search doesn't list it."""
    if ayah != 1 or surah == 1:
        return text
    words = text.split()
    if len(words) > 4 and plain(' '.join(words[:4])) == BISMILLAH:
        return ' '.join(words[4:])
    return text


os.makedirs(os.path.join(out, 'surah'), exist_ok=True)

with open(os.path.join(out, 'surahs.json'), 'w', encoding='utf-8') as f:
    json.dump({'data': surahs}, f, ensure_ascii=False, separators=(',', ':'))

search = []
total = 0
for i in range(114):
    s = uthmani['surahs'][i]
    number = s['number']
    info = {k: s[k] for k in ('number', 'name', 'englishName',
                               'englishNameTranslation', 'revelationType')}
    info['numberOfAyahs'] = len(s['ayahs'])
    assert info['numberOfAyahs'] == surahs[i]['numberOfAyahs']
    rows = []
    for j, a in enumerate(s['ayahs']):
        en = english['surahs'][i]['ayahs'][j]
        tf = tafsir['surahs'][i]['ayahs'][j]
        sp = simple['surahs'][i]['ayahs'][j]
        n = a['numberInSurah']
        assert en['numberInSurah'] == tf['numberInSurah'] == sp['numberInSurah'] == n
        assert '�' not in a['text'] + en['text'] + tf['text']
        rows.append([n, a['text'], en['text'], tf['text'],
                     a['page'], a['juz'], a['hizbQuarter']])
        search.append([number, n, a['page'],
                       without_bismillah(number, n, sp['text']), en['text']])
        total += 1
    with open(os.path.join(out, 'surah', '%03d.json' % number), 'w', encoding='utf-8') as f:
        json.dump({'s': info, 'a': rows}, f, ensure_ascii=False, separators=(',', ':'))

assert total == 6236, total
with open(os.path.join(out, 'search.json'), 'w', encoding='utf-8') as f:
    json.dump(search, f, ensure_ascii=False, separators=(',', ':'))
print('surahs: 114, verses:', total)
