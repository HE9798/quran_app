import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// One word of a mushaf page: the glyph(s) in that page's font, and the
/// verse it belongs to. The verse-end number is the verse's last word.
@immutable
class MushafWord {
  const MushafWord(this.surah, this.ayah, this.glyph);

  final int surah, ayah;
  final String glyph;
}

enum MushafLineKind { words, header, bismillah }

/// One of the 15 lines of a printed page.
@immutable
class MushafLine {
  const MushafLine.words(this.words)
      : kind = MushafLineKind.words,
        surah = 0;
  const MushafLine.header(this.surah)
      : kind = MushafLineKind.header,
        words = const [];
  const MushafLine.bismillah()
      : kind = MushafLineKind.bismillah,
        surah = 0,
        words = const [];

  final MushafLineKind kind;

  /// The surah whose name is on a header line.
  final int surah;
  final List<MushafWord> words;
}

/// The layout of the printed Madani mushaf (604 pages, 15 lines), shipped
/// with the app (assets/quran/mushaf.json, made by tool/build_mushaf.py).
class MushafLayout {
  MushafLayout._();

  static const pageCount = 604;
  static Future<List<List<MushafLine>>>? _pages;

  static Future<List<List<MushafLine>>> pages() => _pages ??= _load();

  static Future<List<List<MushafLine>>> _load() async {
    final body = await rootBundle.loadString('assets/quran/mushaf.json');
    return compute(_parse, body);
  }
}

List<List<MushafLine>> _parse(String body) {
  final raw = jsonDecode(body) as List<dynamic>;
  return [
    for (final page in raw.cast<List<dynamic>>())
      [
        for (final line in page.cast<List<dynamic>>())
          if (line.first == 'h')
            MushafLine.header(line[1] as int)
          else if (line.first == 'b')
            const MushafLine.bismillah()
          else
            MushafLine.words([
              for (final group in line.cast<List<dynamic>>())
                for (final glyph in (group[2] as String).split(' '))
                  MushafWord(group[0] as int, group[1] as int, glyph),
            ]),
      ],
  ];
}
