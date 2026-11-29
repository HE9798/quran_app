import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How the mushaf pages are downloaded, chosen once by the user.
enum MushafDownload {
  /// each page when it is first opened (needs internet for new pages)
  pageByPage,

  /// all 604 pages at once (about 55 MB), then fully offline
  all,
}

/// The "Mushaf" reading view: the printed Madani mushaf (King Fahd Complex),
/// as page images from King Saud University's Quran project
/// (quran.ksu.edu.sa). The images are downloaded once and kept on the phone,
/// so pages already downloaded work offline. Where each verse is on a page
/// ships with the app (assets/quran/mushaf_hafs.json).
class MushafPages extends ChangeNotifier {
  MushafPages._();
  static final instance = MushafPages._();

  static const pageCount = 604;

  /// Size of the page images, and of the page in the verse positions.
  static const imageWidth = 622.0, imageHeight = 917.0;
  static const _kView = 'mushaf_view_v1';
  static const _kDownload = 'mushaf_download_v1';
  static String _url(int page) => 'https://quran.ksu.edu.sa/safahat/png_big/$page.png';

  final _client = http.Client();
  SharedPreferences? _prefs;
  Directory? _dir;

  /// Pages whose image is on the phone.
  final _onDisk = <int>{};
  final _loading = <int, Future<bool>>{};

  /// true = the reader shows the printed mushaf, false = the text view.
  bool view = false;

  /// null until the user chooses (asked the first time the view is turned on).
  MushafDownload? download;

  bool downloadingAll = false;
  bool _cancel = false;
  String? lastError;

  int get downloaded => _onDisk.length;
  bool get complete => _onDisk.length >= pageCount;
  bool isReady(int page) => _onDisk.contains(page);

  /// The image of [page] (only when [isReady]).
  File file(int page) => File('${_dir!.path}/$page.png');

  Future<void> load() async {
    try {
      final p = _prefs = await SharedPreferences.getInstance();
      view = p.getBool(_kView) ?? false;
      final d = p.getString(_kDownload);
      download = d == null ? null : MushafDownload.values.byName(d);
      final dir = await _folder();
      if (await dir.exists()) {
        await for (final f in dir.list()) {
          final m = RegExp(r'[/\\](\d+)\.png$').firstMatch(f.path);
          if (m != null) _onDisk.add(int.parse(m[1]!));
        }
      }
      unawaited(_removeOldFonts());
    } catch (_) {}
    // the user chose "all" and it didn't finish (closed, no internet): go on
    if (view && download == MushafDownload.all && !complete) {
      unawaited(downloadAll());
    }
  }

  /// The first version drew the pages with fonts (about 90 MB): not used now.
  Future<void> _removeOldFonts() async {
    try {
      final old = Directory('${(await getApplicationSupportDirectory()).path}/mushaf_v1');
      if (await old.exists()) await old.delete(recursive: true);
    } catch (_) {}
  }

  Future<Directory> _folder() async =>
      _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/mushaf_ksu_hafs');

  Future<void> setView(bool on) async {
    view = on;
    notifyListeners();
    await _prefs?.setBool(_kView, on);
  }

  Future<void> setDownload(MushafDownload choice) async {
    download = choice;
    notifyListeners();
    await _prefs?.setString(_kDownload, choice.name);
    if (choice == MushafDownload.all) unawaited(downloadAll());
  }

  /// Makes page [page] ready to show: downloads its image if needed (only when
  /// the user allowed downloads). False if it can't be done now (e.g. no
  /// internet): the reader then shows the text view for that page.
  Future<bool> prepare(int page) {
    if (_onDisk.contains(page)) return Future.value(true);
    // (a block body: an arrow would return the removed future itself, and the
    // future would wait for itself forever)
    return _loading[page] ??= _prepare(page).whenComplete(() {
      _loading.remove(page);
    });
  }

  Future<bool> _prepare(int page) async {
    if (download == null) return false;
    final dir = await _folder();
    return _fetch(page, File('${dir.path}/$page.png'));
  }

  /// Downloads one page's image into [file]. Written under another name
  /// first, so a half-downloaded file is never used.
  Future<bool> _fetch(int page, File file) async {
    try {
      final response = await _client.get(Uri.parse(_url(page))).timeout(const Duration(seconds: 30));
      final bytes = response.bodyBytes;
      // a PNG starts with 0x89 'P' 'N' 'G'
      if (response.statusCode != 200 || bytes.length < 1000 || bytes[1] != 0x50) return false;
      await file.parent.create(recursive: true);
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
      _onDisk.add(page);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Downloads every page not on the phone yet, 4 at a time. Safe to call
  /// again: pages already there are skipped.
  Future<void> downloadAll() async {
    if (downloadingAll) return;
    downloadingAll = true;
    _cancel = false;
    lastError = null;
    notifyListeners();
    final dir = await _folder();
    final todo = [
      for (var p = 1; p <= pageCount; p++)
        if (!_onDisk.contains(p)) p,
    ];
    var failures = 0;
    Future<void> worker() async {
      while (todo.isNotEmpty && !_cancel && failures < 20) {
        final page = todo.removeAt(0);
        if (!await _fetch(page, File('${dir.path}/$page.png'))) failures++;
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    downloadingAll = false;
    if (!complete && !_cancel) lastError = 'offline';
    notifyListeners();
  }

  void cancelDownload() {
    _cancel = true;
  }

  static Future<List<List<MushafVerseBox>>>? _boxes;

  /// Where each verse is on each page, in image pixels.
  static Future<List<List<MushafVerseBox>>> boxes() => _boxes ??= _loadBoxes();

  static Future<List<List<MushafVerseBox>>> _loadBoxes() async {
    final body = await rootBundle.loadString('assets/quran/mushaf_hafs.json');
    return compute(_parseBoxes, body);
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
/// then scales them to the image (622 wide).
List<List<MushafVerseBox>> _parseBoxes(String body) {
  const scale = MushafPages.imageWidth / 456;
  final raw = jsonDecode(body) as List<dynamic>;
  final result = <List<MushafVerseBox>>[];
  for (var i = 0; i < raw.length; i++) {
    final page = i + 1;
    final opening = page <= 2;
    // line height, text margin, text right edge, offsets of the end point,
    // the space a surah title takes, where the text starts
    final height = opening ? 20.0 : 30.0;
    final margin = opening ? 80.0 : 40.0;
    final right = opening ? 376.0 : 416.0;
    final dx = opening ? 5.0 : 10.0;
    final dy = opening ? 10.0 : 15.0;
    const titleSpace = 110.0, pageTop = 37.0, surahTop = 80.0;

    final boxes = <MushafVerseBox>[];
    double prevTop = 0, prevLeft = right;
    final rows = (raw[i] as List<dynamic>).cast<List<dynamic>>();
    for (var n = 0; n < rows.length; n++) {
      final surah = rows[n][0] as int, ayah = rows[n][1] as int;
      final top = (rows[n][3] as num).toDouble() - dy;
      final left = (rows[n][2] as num).toDouble() - dx;
      if (n == 0) {
        prevLeft = right;
        prevTop = opening ? 270 : (ayah == 1 ? surahTop : pageTop);
      } else if (ayah == 1) {
        prevTop += titleSpace;
        prevLeft = right;
      }
      Rect r(double t, double l, double w, double h) =>
          Rect.fromLTWH(l * scale, t * scale, w * scale, h * scale);
      final diff = top - prevTop;
      final rects = diff > height * 1.6
          ? [
              r(prevTop, margin, prevLeft - margin, height),
              r(prevTop + height, margin, right - margin, diff - height),
              r(top, left, right - left, height),
            ]
          : diff > height * 0.6
              ? [
                  r(prevTop, margin, prevLeft - margin, height),
                  r(top, left, right - left, height),
                ]
              : [r(top, left, prevLeft - left, height)];
      boxes.add(MushafVerseBox(surah, ayah, rects));
      prevTop = top;
      prevLeft = left;
    }
    result.add(boxes);
  }
  return result;
}
