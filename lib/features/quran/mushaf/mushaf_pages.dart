import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How a mushaf's pages are downloaded, chosen once per mushaf by the user.
enum MushafDownload {
  /// each page when it is first opened (needs internet for new pages)
  pageByPage,

  /// all 604 pages at once, then fully offline
  all,
}

/// The printed mushafs the reader can show: the King Fahd Complex Madani
/// mushaf, as page images from King Saud University's Quran project
/// (quran.ksu.edu.sa). Where each verse is on a page ships with the app
/// (assets/quran/mushaf_hafs.json, mushaf_tajweed.json, made by
/// tool/build_mushaf_pages.py).
enum MushafEdition {
  /// the Madani mushaf
  hafs(
    url: 'https://quran.ksu.edu.sa/safahat/png_big/',
    width: 622,
    height: 917,
    sizeMb: 55,
    folder: 'mushaf_ksu_hafs',
    downloadKey: 'mushaf_download_v1',
    // KSU engine.js _hlMeta.hafs: line height, text margin, text right edge,
    // offsets of the end point, surah title space, text top, text top when
    // the page starts with a surah; then the same for pages 1 and 2
    lines: (height: 30, margin: 40, right: 416, dx: 10, dy: 15, title: 110, top: 37, surahTop: 80),
    opening: (height: 20, margin: 80, right: 376, dx: 5, dy: 10, title: 110, top: 270, surahTop: 270),
  ),

  /// the Madani mushaf with the tajweed rules in colour
  tajweed(
    url: 'https://quran.ksu.edu.sa/tajweed_png/',
    width: 456,
    height: 707,
    sizeMb: 75,
    folder: 'mushaf_ksu_tajweed',
    downloadKey: 'mushaf_download_tajweed_v1',
    lines: (height: 40, margin: 25, right: 427, dx: 17, dy: 20, title: 140, top: 30, surahTop: 80),
    opening: (height: 30, margin: 100, right: 350, dx: 10, dy: 15, title: 140, top: 270, surahTop: 270),
    keyTop: 679,
  );

  const MushafEdition({
    required this.url,
    required this.width,
    required this.height,
    required this.sizeMb,
    required this.folder,
    required this.downloadKey,
    required this.lines,
    required this.opening,
    this.keyTop,
  });

  final String url;

  /// Size of the page images.
  final double width, height;

  /// About how much the whole mushaf takes.
  final int sizeMb;
  final String folder, downloadKey;
  final MushafMetrics lines, opening;

  /// Where the colour key starts under the text (image pixels), if the pages
  /// have one (from page 3 on).
  final double? keyTop;
}

/// Where the text lines are on a page, in KSU's 456-wide coordinates.
typedef MushafMetrics = ({
  double height,
  double margin,
  double right,
  double dx,
  double dy,
  double title,
  double top,
  double surahTop,
});

/// Download state of one mushaf.
class _State {
  final onDisk = <int>{};
  final loading = <int, Future<bool>>{};
  MushafDownload? download;
  bool downloadingAll = false;
  bool cancel = false;
  String? lastError;
}

/// The "Mushaf" reading view: which printed mushaf is shown, and its page
/// images, downloaded once and kept on the phone (pages already downloaded
/// work offline).
class MushafPages extends ChangeNotifier {
  MushafPages._();
  static final instance = MushafPages._();

  static const pageCount = 604;
  static const _kView = 'mushaf_view_v1';
  static const _kEdition = 'mushaf_edition_v1';

  final _client = http.Client();
  SharedPreferences? _prefs;
  String? _root;
  final _states = {for (final e in MushafEdition.values) e: _State()};

  /// true = the reader shows a printed mushaf, false = the text view.
  bool view = false;

  /// The mushaf shown when [view] is on.
  MushafEdition edition = MushafEdition.hafs;

  /// What the reader shows: null = the text view.
  MushafEdition? get shown => view ? edition : null;

  MushafDownload? downloadOf(MushafEdition e) => _states[e]!.download;
  bool downloadingAll(MushafEdition e) => _states[e]!.downloadingAll;
  int downloaded(MushafEdition e) => _states[e]!.onDisk.length;
  bool complete(MushafEdition e) => _states[e]!.onDisk.length >= pageCount;
  bool isReady(MushafEdition e, int page) => _states[e]!.onDisk.contains(page);

  /// The image of [page] (only when [isReady]).
  File file(MushafEdition e, int page) => File('$_root/${e.folder}/$page.png');

  Future<void> load() async {
    try {
      final p = _prefs = await SharedPreferences.getInstance();
      view = p.getBool(_kView) ?? false;
      final e = p.getString(_kEdition);
      edition = e == null ? MushafEdition.hafs : MushafEdition.values.byName(e);
      _root = (await getApplicationSupportDirectory()).path;
      for (final e in MushafEdition.values) {
        final s = _states[e]!;
        final d = p.getString(e.downloadKey);
        s.download = d == null ? null : MushafDownload.values.byName(d);
        final dir = Directory('$_root/${e.folder}');
        if (await dir.exists()) {
          await for (final f in dir.list()) {
            final m = RegExp(r'[/\\](\d+)\.png$').firstMatch(f.path);
            if (m != null) s.onDisk.add(int.parse(m[1]!));
          }
        }
      }
      unawaited(_removeOldFonts());
    } catch (_) {}
    // the user chose "all" and it didn't finish (closed, no internet): go on
    for (final e in MushafEdition.values) {
      if (_root != null && downloadOf(e) == MushafDownload.all && !complete(e)) {
        unawaited(downloadAll(e));
      }
    }
  }

  /// The first version drew the pages with fonts (about 90 MB): not used now.
  Future<void> _removeOldFonts() async {
    try {
      final old = Directory('$_root/mushaf_v1');
      if (await old.exists()) await old.delete(recursive: true);
    } catch (_) {}
  }

  Future<void> setView(bool on) async {
    view = on;
    notifyListeners();
    await _prefs?.setBool(_kView, on);
  }

  Future<void> setEdition(MushafEdition e) async {
    edition = e;
    notifyListeners();
    await _prefs?.setString(_kEdition, e.name);
  }

  Future<void> setDownload(MushafEdition e, MushafDownload choice) async {
    _states[e]!.download = choice;
    notifyListeners();
    await _prefs?.setString(e.downloadKey, choice.name);
    if (choice == MushafDownload.all) unawaited(downloadAll(e));
  }

  /// Makes page [page] ready to show: downloads its image if needed (only when
  /// the user allowed downloads). False if it can't be done now (e.g. no
  /// internet): the reader then shows the text view for that page.
  Future<bool> prepare(MushafEdition e, int page) {
    final s = _states[e]!;
    if (s.onDisk.contains(page)) return Future.value(true);
    if (s.download == null || _root == null) return Future.value(false);
    // (a block body: an arrow would return the removed future itself, and the
    // future would wait for itself forever)
    return s.loading[page] ??= _fetch(e, page).whenComplete(() {
      s.loading.remove(page);
    });
  }

  /// Downloads one page's image. Written under another name first, so a
  /// half-downloaded file is never used.
  Future<bool> _fetch(MushafEdition e, int page) async {
    try {
      final response = await _client.get(Uri.parse('${e.url}$page.png')).timeout(const Duration(seconds: 30));
      final bytes = response.bodyBytes;
      // a PNG starts with 0x89 'P' 'N' 'G'
      if (response.statusCode != 200 || bytes.length < 1000 || bytes[1] != 0x50) return false;
      final file = this.file(e, page);
      await file.parent.create(recursive: true);
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
      _states[e]!.onDisk.add(page);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Downloads every page of [e] not on the phone yet, 4 at a time. Safe to
  /// call again: pages already there are skipped.
  Future<void> downloadAll(MushafEdition e) async {
    final s = _states[e]!;
    if (s.downloadingAll || _root == null) return;
    s.downloadingAll = true;
    s.cancel = false;
    s.lastError = null;
    notifyListeners();
    final todo = [
      for (var p = 1; p <= pageCount; p++)
        if (!s.onDisk.contains(p)) p,
    ];
    var failures = 0;
    Future<void> worker() async {
      while (todo.isNotEmpty && !s.cancel && failures < 20) {
        final page = todo.removeAt(0);
        if (!await _fetch(e, page)) failures++;
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    s.downloadingAll = false;
    if (!complete(e) && !s.cancel) s.lastError = 'offline';
    notifyListeners();
  }

  void cancelDownload(MushafEdition e) {
    _states[e]!.cancel = true;
  }

  static final _boxes = <MushafEdition, Future<List<List<MushafVerseBox>>>>{};

  /// Where each verse is on each page of [e], in image pixels.
  static Future<List<List<MushafVerseBox>>> boxes(MushafEdition e) =>
      _boxes[e] ??= _loadBoxes(e);

  static Future<List<List<MushafVerseBox>>> _loadBoxes(MushafEdition e) async {
    final body = await rootBundle.loadString('assets/quran/mushaf_${e.name}.json');
    return compute(_parseBoxes, (body, e));
  }
}

/// The area of one verse on a page: one to three rectangles (the end of its
/// first line, the full lines between, the start of its last line).
@immutable
class MushafVerseBox {
  const MushafVerseBox(this.surah, this.ayah, this.rects);

  final int surah, ayah;
  final List<Rect> rects;

  bool contains(Offset point) => rects.any((r) => r.contains(point));
}

/// Rebuilds the verse areas from the verse-end points, the same way KSU's
/// site does (its engine.js, hilitePage), in its 456-wide page coordinates,
/// then scales them to the image.
List<List<MushafVerseBox>> _parseBoxes((String, MushafEdition) input) {
  final (body, edition) = input;
  final scale = edition.width / 456;
  final raw = jsonDecode(body) as List<dynamic>;
  final result = <List<MushafVerseBox>>[];
  for (var i = 0; i < raw.length; i++) {
    final m = i < 2 ? edition.opening : edition.lines;
    final boxes = <MushafVerseBox>[];
    double prevTop = 0, prevLeft = m.right;
    final rows = (raw[i] as List<dynamic>).cast<List<dynamic>>();
    for (var n = 0; n < rows.length; n++) {
      final surah = rows[n][0] as int, ayah = rows[n][1] as int;
      final top = (rows[n][3] as num).toDouble() - m.dy;
      final left = (rows[n][2] as num).toDouble() - m.dx;
      if (n == 0) {
        prevLeft = m.right;
        prevTop = ayah == 1 ? m.surahTop : m.top;
      } else if (ayah == 1) {
        prevTop += m.title;
        prevLeft = m.right;
      }
      Rect r(double t, double l, double w, double h) =>
          Rect.fromLTWH(l * scale, t * scale, w * scale, h * scale);
      final diff = top - prevTop;
      final rects = diff > m.height * 1.6
          ? [
              r(prevTop, m.margin, prevLeft - m.margin, m.height),
              r(prevTop + m.height, m.margin, m.right - m.margin, diff - m.height),
              r(top, left, m.right - left, m.height),
            ]
          : diff > m.height * 0.6
              ? [
                  r(prevTop, m.margin, prevLeft - m.margin, m.height),
                  r(top, left, m.right - left, m.height),
                ]
              : [r(top, left, prevLeft - left, m.height)];
      boxes.add(MushafVerseBox(surah, ayah, rects));
      prevTop = top;
      prevLeft = left;
    }
    result.add(boxes);
  }
  return result;
}
