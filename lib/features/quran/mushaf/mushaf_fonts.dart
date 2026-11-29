import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mushaf_layout.dart';

/// How the mushaf pages are downloaded, chosen once by the user.
enum MushafDownload {
  /// each page when it is first opened (needs internet for new pages)
  pageByPage,

  /// all 604 pages at once (about 90 MB), then fully offline
  all,
}

/// The "Mushaf" reading view: the printed Madani mushaf, drawn with the King
/// Fahd Complex page fonts (QCF V1, one font per page, from the Quran.com
/// CDN). The layout ships with the app; the fonts are downloaded once and
/// kept on the phone, so pages already downloaded work offline.
class MushafFonts extends ChangeNotifier {
  MushafFonts._();
  static final instance = MushafFonts._();

  static const _kView = 'mushaf_view_v1';
  static const _kDownload = 'mushaf_download_v1';
  static String _url(int page) =>
      'https://static.qurancdn.com/fonts/quran/hafs/v1/ttf/p$page.ttf';

  final _client = http.Client();
  SharedPreferences? _prefs;
  Directory? _dir;

  /// Pages whose font file is on the phone.
  final _onDisk = <int>{};

  /// Pages whose font is loaded in the app (ready to draw).
  final _loaded = <int>{};
  final _loading = <int, Future<bool>>{};

  /// true = the reader shows the printed mushaf, false = the text view.
  bool view = false;

  /// null until the user chooses (asked the first time the view is turned on).
  MushafDownload? download;

  bool downloadingAll = false;
  bool _cancel = false;
  String? lastError;

  int get downloaded => _onDisk.length;
  bool get complete => _onDisk.length >= MushafLayout.pageCount;
  bool isReady(int page) => _loaded.contains(page);
  static String family(int page) => 'qcf_v1_p$page';

  Future<void> load() async {
    try {
      final p = _prefs = await SharedPreferences.getInstance();
      view = p.getBool(_kView) ?? false;
      final d = p.getString(_kDownload);
      download = d == null ? null : MushafDownload.values.byName(d);
      final dir = await _folder();
      if (await dir.exists()) {
        await for (final f in dir.list()) {
          final m = RegExp(r'p(\d+)\.ttf$').firstMatch(f.path);
          if (m != null) _onDisk.add(int.parse(m[1]!));
        }
      }
    } catch (_) {}
    // the user chose "all" and it didn't finish (closed, no internet): go on
    if (view && download == MushafDownload.all && !complete) {
      unawaited(downloadAll());
    }
  }

  Future<Directory> _folder() async =>
      _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/mushaf_v1');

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

  /// Makes page [page] ready to draw: downloads its font if needed (only when
  /// the user allowed downloads) and loads it. False if it can't be done now
  /// (e.g. no internet): the reader then shows the text view for that page.
  Future<bool> prepare(int page) {
    if (_loaded.contains(page)) return Future.value(true);
    // (a block body: an arrow would return the removed future itself, and the
    // future would wait for itself forever)
    return _loading[page] ??= _prepare(page).whenComplete(() {
      _loading.remove(page);
    });
  }

  Future<bool> _prepare(int page) async {
    try {
      final file = File('${(await _folder()).path}/p$page.ttf');
      if (!await file.exists()) {
        if (download == null) return false;
        final ok = await _fetch(page, file);
        if (!ok) return false;
      }
      final bytes = await file.readAsBytes();
      final loader = FontLoader(family(page))
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      _loaded.add(page);
      notifyListeners();
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Downloads one page's font into [file]. Written under another name first,
  /// so a half-downloaded file is never used.
  Future<bool> _fetch(int page, File file) async {
    try {
      final response = await _client.get(Uri.parse(_url(page))).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200 || response.bodyBytes.length < 1000) return false;
      await file.parent.create(recursive: true);
      final part = File('${file.path}.part');
      await part.writeAsBytes(response.bodyBytes, flush: true);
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
      for (var p = 1; p <= MushafLayout.pageCount; p++)
        if (!_onDisk.contains(p)) p,
    ];
    var failures = 0;
    Future<void> worker() async {
      while (todo.isNotEmpty && !_cancel && failures < 20) {
        final page = todo.removeAt(0);
        if (!await _fetch(page, File('${dir.path}/p$page.ttf'))) failures++;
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
}
