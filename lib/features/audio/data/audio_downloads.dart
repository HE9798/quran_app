import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'audio_repository.dart';
import 'reciter.dart';

/// Surahs downloaded to listen without internet, chosen one by one by the
/// user, per reciter.
///
/// Kept like the online audio: one mp3 per verse, so a downloaded surah
/// plays and follows verse by verse exactly the same. Saved in the app's own
/// storage (`audio_v1/<reciter>/<surah>/001.mp3`, ...), left out of the
/// Google backup (see data_extraction_rules.xml); a `done` file marks a surah
/// whose verses are all there. The player uses the files whenever they are
/// there (see QuranAudioController).
///
/// One surah downloads at a time; the others wait in line.
class AudioDownloads extends ChangeNotifier {
  AudioDownloads._();
  static final instance = AudioDownloads._();

  static const _folder = 'audio_v1';

  final _repo = AudioRepository();
  final _client = http.Client();

  String? _root;
  final _done = <String>{}; //          "reciterId|surah" fully on the phone
  final _queue = <(Reciter, int)>[]; // waiting, in order
  final _progress = <String, double>{}; // downloading or waiting: 0..1
  final _stopped = <String>{}; //       stopped by the user (not a failure)
  String? _running;
  bool _cancel = false;

  static String _key(String reciterId, int surah) => '$reciterId|$surah';

  /// Finds what is already downloaded. Call once at start.
  Future<void> load() async {
    if (_root != null) return;
    try {
      _root = '${(await getApplicationSupportDirectory()).path}/$_folder';
      final root = Directory(_root!);
      if (!await root.exists()) return;
      await for (final r in root.list()) {
        if (r is! Directory) continue;
        final id = r.uri.pathSegments.where((s) => s.isNotEmpty).last;
        await for (final s in r.list()) {
          final n = int.tryParse(s.uri.pathSegments.where((x) => x.isNotEmpty).last);
          if (n != null && await File('${s.path}/done').exists()) {
            _done.add(_key(id, n));
          }
        }
      }
    } catch (_) {}
    notifyListeners();
  }

  bool isDownloaded(String reciterId, int surah) =>
      _done.contains(_key(reciterId, surah));

  /// 0..1 while downloading or waiting in line, null otherwise.
  double? progress(String reciterId, int surah) =>
      _progress[_key(reciterId, surah)];

  bool isWaiting(String reciterId, int surah) {
    final k = _key(reciterId, surah);
    return _progress.containsKey(k) && _running != k;
  }

  int get count => _done.length;

  Directory _dir(String reciterId, int surah) =>
      Directory('$_root/$reciterId/$surah');

  /// The verse files of a downloaded surah, in order; null if not downloaded.
  List<String>? files(Reciter reciter, int surah) {
    if (_root == null || !isDownloaded(reciter.id, surah)) return null;
    final dir = _dir(reciter.id, surah).path;
    return [
      for (var a = 1; a <= ayahCounts[surah - 1]; a++)
        '$dir/${a.toString().padLeft(3, '0')}.mp3',
    ];
  }

  /// Puts [surah] in [reciter]'s voice in line to download. Completes when
  /// it is on the phone (true), or failed / was cancelled (false).
  Future<bool> download(Reciter reciter, int surah) async {
    final k = _key(reciter.id, surah);
    if (_root == null || isDownloaded(reciter.id, surah)) return true;
    if (!_progress.containsKey(k)) {
      _stopped.remove(k);
      _progress[k] = 0;
      _queue.add((reciter, surah));
      notifyListeners();
      if (_running == null) unawaited(_run());
    }
    // wait until it leaves the line one way or the other
    while (_progress.containsKey(k)) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    return isDownloaded(reciter.id, surah);
  }

  /// Stops a download (or takes it out of the line). Verses already saved
  /// are kept, so downloading it again goes on from there.
  void cancel(String reciterId, int surah) {
    final k = _key(reciterId, surah);
    if (_progress.containsKey(k)) _stopped.add(k);
    if (_running == k) {
      _cancel = true;
    } else {
      _queue.removeWhere((e) => _key(e.$1.id, e.$2) == k);
      _progress.remove(k);
      notifyListeners();
    }
  }

  Future<void> _run() async {
    while (_queue.isNotEmpty) {
      final (reciter, surah) = _queue.removeAt(0);
      final k = _key(reciter.id, surah);
      _running = k;
      _cancel = false;
      try {
        await _fetchSurah(reciter, surah, k);
      } catch (_) {
        // no internet, server down, ...: the saved verses stay for next time
      }
      _progress.remove(k);
      _running = null;
      notifyListeners();
    }
  }

  Future<void> _fetchSurah(Reciter reciter, int surah, String k) async {
    final urls = await _repo.getSurahUrls(surah, reciter.id);
    final dir = _dir(reciter.id, surah);
    await dir.create(recursive: true);
    var saved = 0;
    final todo = <int>[];
    for (var i = 0; i < urls.length; i++) {
      if (await File(_verse(dir, i)).exists()) {
        saved++;
      } else {
        todo.add(i);
      }
    }
    var failed = false;
    Future<void> worker() async {
      while (todo.isNotEmpty && !_cancel && !failed) {
        final i = todo.removeAt(0);
        if (await _fetchVerse(urls[i], _verse(dir, i))) {
          saved++;
          _progress[k] = saved / urls.length;
          notifyListeners();
        } else {
          failed = true;
        }
      }
    }

    await Future.wait([for (var w = 0; w < 3; w++) worker()]);
    if (failed || _cancel || saved < urls.length) return;
    await File('${dir.path}/done').writeAsString('${urls.length}', flush: true);
    _done.add(k);
  }

  static String _verse(Directory dir, int index) =>
      '${dir.path}/${(index + 1).toString().padLeft(3, '0')}.mp3';

  /// One verse, tried up to 3 times. Written under another name first, so a
  /// half-downloaded file is never played.
  Future<bool> _fetchVerse(String url, String path) async {
    for (var attempt = 0; attempt < 3 && !_cancel; attempt++) {
      try {
        final response = await _client
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 60));
        if (response.statusCode != 200 || response.bodyBytes.length < 500) {
          continue;
        }
        final part = File('$path.part');
        await part.writeAsBytes(response.bodyBytes, flush: true);
        await part.rename(path);
        return true;
      } catch (_) {
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    return false;
  }

  /// True when the last download of this surah was stopped by the user.
  bool wasCancelled(String reciterId, int surah) =>
      _stopped.contains(_key(reciterId, surah));

  /// Removes one downloaded surah.
  Future<void> delete(String reciterId, int surah) async {
    cancel(reciterId, surah);
    _done.remove(_key(reciterId, surah));
    notifyListeners();
    try {
      await _dir(reciterId, surah).delete(recursive: true);
    } catch (_) {}
  }

  /// Removes every downloaded surah of every reciter.
  Future<void> deleteAll() async {
    for (final (r, s) in [..._queue]) {
      cancel(r.id, s);
    }
    _cancel = true;
    _done.clear();
    notifyListeners();
    try {
      final root = Directory(_root!);
      if (await root.exists()) await root.delete(recursive: true);
    } catch (_) {}
  }

  /// Space used by the downloads, in bytes.
  Future<int> bytesUsed() async {
    var total = 0;
    try {
      final root = Directory(_root!);
      if (!await root.exists()) return 0;
      await for (final f in root.list(recursive: true)) {
        if (f is File) total += await f.length();
      }
    } catch (_) {}
    return total;
  }
}
