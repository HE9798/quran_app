import '../../quran/data/quran_index.dart';

/// Finds which surah a mushaf page belongs to (needed to open the reader at
/// a page), from the Quran shipped with the app, so it works offline. A
/// built-in table of surah start pages is the fallback.
class KhatmaRepository {
  static final _memory = <int, int>{};

  Future<int> surahForPage(int page) async {
    final cached = _memory[page];
    if (cached != null) return cached;
    try {
      final surah = await QuranIndex.surahOnPage(page);
      if (surah != null) return _memory[page] = surah;
    } catch (_) {
      // use the table below
    }
    return _fromTable(page);
  }

  /// Surah that is on [page], from the first page of each surah.
  static int _fromTable(int page) {
    var surah = 1;
    for (var i = 0; i < _startPages.length; i++) {
      if (_startPages[i] <= page) surah = i + 1;
    }
    return surah;
  }

  // Madinah mushaf (604 pages): page where each surah (1..114) starts.
  static const _startPages = [
    1, 2, 50, 77, 106, 128, 151, 177, 187, 208, 221, 235, 249, 255, 262, 267,
    282, 293, 305, 312, 322, 332, 342, 350, 359, 367, 377, 385, 396, 404, 411,
    415, 418, 428, 434, 440, 446, 453, 458, 467, 477, 483, 489, 496, 499, 502,
    507, 511, 515, 518, 520, 523, 526, 528, 531, 534, 537, 542, 545, 549, 551,
    553, 554, 556, 558, 560, 562, 564, 566, 568, 570, 572, 574, 575, 577, 578,
    580, 582, 583, 585, 586, 587, 587, 589, 590, 591, 591, 592, 593, 594, 595,
    595, 596, 596, 597, 597, 598, 598, 599, 599, 600, 600, 601, 601, 601, 602,
    602, 602, 603, 603, 603, 604, 604, 604,
  ];
}
