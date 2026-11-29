import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'surah.dart';
import 'surah_detail.dart';

/// The Quran: the text, the English translation and Tafsir al-Muyassar all
/// ship with the app (assets/quran, made by tool/build_quran.py from the
/// Al-Quran Cloud API), so reading never needs internet. Downloading from
/// https://api.alquran.cloud is kept only as a fallback.
class QuranRepository {
  QuranRepository({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _base = 'https://api.alquran.cloud/v1';
  static const _listCacheKey = 'surah_list_v1';

  // Edition identifiers on Al-Quran Cloud
  static const _arabic = 'quran-uthmani'; //  Uthmani script
  static const _translation = 'en.sahih'; //  Saheeh International
  static const _tafseer = 'ar.muyassar'; //   Tafsir Al-Muyassar

  // ------------------------------------------------------------ surah list

  /// The 114 surahs, from the copy shipped with the app.
  Future<List<Surah>> getSurahs() async {
    try {
      return _list ??= _parseList(await rootBundle.loadString('assets/quran/surahs.json'));
    } catch (_) {
      return _downloadSurahs();
    }
  }

  static List<Surah>? _list;

  /// Fallback: the surah list from the API, saved after the first download.
  Future<List<Surah>> _downloadSurahs() async {
    final prefs = await SharedPreferences.getInstance();

    final cached = prefs.getString(_listCacheKey);
    if (cached != null) {
      try {
        return _parseList(cached);
      } catch (_) {
        await prefs.remove(_listCacheKey); // damaged copy, download again
      }
    }

    final body = await _get('$_base/surah');
    final surahs = _parseList(body);
    await prefs.setString(_listCacheKey, body);
    return surahs;
  }

  List<Surah> _parseList(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final data = json['data'] as List<dynamic>;
    final surahs = data
        .map((e) => Surah.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    if (surahs.isEmpty) throw const FormatException('Empty surah list');
    return surahs;
  }

  // ---------------------------------------------------------- surah verses

  /// All verses of one surah: Arabic + English translation + Arabic tafseer,
  /// from the copy shipped with the app.
  Future<SurahDetail> getSurahDetail(int number) async {
    try {
      final name = number.toString().padLeft(3, '0');
      return _parseBundled(number, await rootBundle.loadString('assets/quran/surah/$name.json'));
    } catch (_) {
      return _downloadDetail(number);
    }
  }

  /// One surah file from assets/quran/surah:
  /// {"s": surah info, "a": [[ayah, arabic, english, tafsir, page, juz, quarter], ...]}
  SurahDetail _parseBundled(int number, String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final rows = (json['a'] as List<dynamic>).cast<List<dynamic>>();
    if (rows.isEmpty) throw const FormatException('Empty surah');
    final ayahs = <Ayah>[
      for (final r in rows)
        Ayah.fromEditions(
          surahNumber: number,
          arabic: {
            'numberInSurah': r[0],
            'text': r[1],
            'page': r[4],
            'juz': r[5],
            'hizbQuarter': r[6],
          },
          translation: {'text': r[2]},
          tafseer: {'text': r[3]},
        ),
    ];
    return SurahDetail(
      surah: Surah.fromJson(json['s'] as Map<String, dynamic>),
      ayahs: ayahs,
      quarterEnds: _quarterEnds(ayahs),
    );
  }

  /// Fallback: all verses of one surah from the API in a single request,
  /// saved in the app's cache folder.
  Future<SurahDetail> _downloadDetail(int number) async {
    final file = _cacheFile(number);

    if (file != null && await file.exists()) {
      try {
        return _parseDetail(number, await file.readAsString());
      } catch (_) {
        await file.delete().catchError((_) => file); // damaged, download again
      }
    }

    try {
      final body = await _get('$_base/surah/$number/editions/'
          '$_arabic,$_translation,$_tafseer');
      final detail = _parseDetail(number, body);
      await _save(file, body);
      return detail;
    } catch (_) {
      // If only the tafseer edition is the problem, still let people read.
      final body = await _get('$_base/surah/$number/editions/'
          '$_arabic,$_translation');
      return _parseDetail(number, body); // not saved: tafseer is missing
    }
  }

  SurahDetail _parseDetail(int number, String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final editions = (json['data'] as List<dynamic>)
        .cast<Map<String, dynamic>>();

    // Find a list of verses by edition name; null if that edition is absent.
    List<Map<String, dynamic>>? ayahsOf(String identifier) {
      for (final e in editions) {
        final edition = e['edition'] as Map<String, dynamic>?;
        if (edition?['identifier'] == identifier) {
          return (e['ayahs'] as List<dynamic>).cast<Map<String, dynamic>>();
        }
      }
      return null;
    }

    final arabic = ayahsOf(_arabic);
    if (arabic == null || arabic.isEmpty) {
      throw const FormatException('Arabic text missing');
    }
    final translation = ayahsOf(_translation);
    final tafseer = ayahsOf(_tafseer);

    final ayahs = <Ayah>[
      for (var i = 0; i < arabic.length; i++)
        Ayah.fromEditions(
          surahNumber: number,
          arabic: arabic[i],
          translation:
              translation != null && i < translation.length ? translation[i] : null,
          tafseer: tafseer != null && i < tafseer.length ? tafseer[i] : null,
        ),
    ];

    return SurahDetail(
      surah: Surah.fromJson(editions.first),
      ayahs: ayahs,
      quarterEnds: _quarterEnds(ayahs),
    );
  }

  /// A verse ends a quarter when the next verse is in a different quarter.
  /// (A quarter that ends exactly on the last verse of the surah cannot be
  /// seen from here, because the next verse belongs to the next surah.)
  static Set<int> _quarterEnds(List<Ayah> ayahs) {
    final quarterEnds = <int>{};
    for (var i = 0; i + 1 < ayahs.length; i++) {
      final current = ayahs[i];
      if (current.hizbQuarter != 0 &&
          ayahs[i + 1].hizbQuarter != current.hizbQuarter) {
        quarterEnds.add(current.numberInSurah);
      }
    }
    return quarterEnds;
  }

  // ----------------------------------------------------------------- utils

  Future<String> _get(String url) async {
    final response =
        await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('Server error (${response.statusCode})');
    }
    return utf8.decode(response.bodyBytes); // keeps the Arabic text correct
  }

  /// The app's cache folder. The system may clear it, which only means the
  /// surah is downloaded again.
  File? _cacheFile(int number) {
    try {
      return File('${Directory.systemTemp.path}/surah_${number}_v1.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(File? file, String body) async {
    if (file == null) return;
    try {
      await file.writeAsString(body);
    } catch (_) {
      // saving is only a speed-up, never fail the screen because of it
    }
  }
}
