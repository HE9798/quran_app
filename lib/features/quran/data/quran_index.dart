import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../hadith/data/hadith_models.dart' show normalizeArabic;

/// One verse, for search and for finding pages (assets/quran/search.json,
/// shipped with the app, made by tool/build_quran.py).
@immutable
class IndexedVerse {
  const IndexedVerse({
    required this.surah,
    required this.ayah,
    required this.page,
    required this.arabic,
    required this.english,
    required this.searchKey,
  });

  final int surah, ayah, page;

  /// Plain spelling (with harakat, without the Uthmani signs).
  final String arabic;
  final String english;

  /// Arabic and English, normalized for search (see [normalizeArabic]).
  final String searchKey;
}

/// Every verse of the Quran, loaded once, in the background. Works offline.
class QuranIndex {
  QuranIndex._();

  static Future<List<IndexedVerse>>? _verses;

  static Future<List<IndexedVerse>> verses() => _verses ??= _load();

  static Future<List<IndexedVerse>> _load() async {
    final body = await rootBundle.loadString('assets/quran/search.json');
    return compute(_parse, body);
  }

  /// surah -> (first page, last page) in the mushaf.
  static Future<Map<int, ({int first, int last})>> surahPages() async {
    final result = <int, ({int first, int last})>{};
    for (final v in await verses()) {
      final r = result[v.surah];
      result[v.surah] = r == null ? (first: v.page, last: v.page) : (first: r.first, last: v.page);
    }
    return result;
  }

  /// The first surah that has a verse on mushaf [page] (1..604), or null.
  static Future<int?> surahOnPage(int page) async {
    for (final v in await verses()) {
      if (v.page == page) return v.surah;
      if (v.page > page) break;
    }
    return null;
  }
}

List<IndexedVerse> _parse(String body) {
  final rows = jsonDecode(body) as List<dynamic>;
  return [
    for (final r in rows.cast<List<dynamic>>())
      IndexedVerse(
        surah: r[0] as int,
        ayah: r[1] as int,
        page: r[2] as int,
        arabic: r[3] as String,
        english: r[4] as String,
        searchKey: normalizeArabic('${r[3]} ${r[4]}'),
      ),
  ];
}
