import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../quran/data/quran_repository.dart';
import '../quran/data/surah.dart';
import 'data/audio_downloads.dart';
import 'data/audio_repository.dart';
import 'data/reciter.dart';

/// The one audio player of the app. The reader, the Listening tab, the mini
/// player and the full player all use this, so they always agree.
///
/// A surah is played as a list of verses (one mp3 per verse). That is what
/// allows starting from a chosen verse and following the verse that is
/// being recited.
class QuranAudioController extends ChangeNotifier {
  QuranAudioController._();
  static final instance = QuranAudioController._();

  static const _reciterKey = 'reciter_v1';
  static const speeds = [0.75, 1.0, 1.25, 1.5];

  final _player = AudioPlayer();
  final _audio = AudioRepository();
  final _quran = QuranRepository();

  bool _ready = false;
  int _token = 0; // newest play request wins
  bool _completionHandled = false;
  int? _loaded; // the surah whose verses are in the player (null while loading)

  // ------------------------------------------------------------- state

  /// The Quran player's own reciter (Quran page, Listening tab, player).
  Reciter reciter = Reciter.alafasy;

  /// Which activity started the audio that is loaded: null = the Quran
  /// player, otherwise an [ActivityReciters] key (the Khatma, say). Each
  /// activity keeps its own reciter, so Khatma listening never changes the
  /// player's voice and the other way round.
  String? activity;
  Reciter? _activityVoice;

  /// The voice actually reciting now.
  Reciter get activeReciter => _activityVoice ?? reciter;
  List<Reciter> reciters = Reciter.fallbackList;
  bool recitersLoaded = false;

  /// The surah that is loaded (playing or paused). Null = nothing.
  Surah? surah;

  /// The verse being recited (1-based).
  int ayah = 1;

  bool playing = false;
  bool loading = false;
  bool repeatAyah = false;
  double speed = 1.0;

  /// Set when something failed. Screens show a message, then call [clearError].
  Object? error;

  // ------------------------------------------------------- sleep timer

  /// Time left before the player stops by itself. Null = no timer.
  Duration? sleepRemaining;

  /// Stop when the surah that is playing ends (instead of going on).
  bool sleepAtSurahEnd = false;

  Timer? _sleepTimer;

  bool get sleepActive => sleepRemaining != null || sleepAtSurahEnd;

  /// Stops the playback after [after] (cuts the audio, no fade).
  void setSleepTimer(Duration after) {
    cancelSleep();
    sleepRemaining = after;
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) => _sleepTick());
    notifyListeners();
  }

  /// Stops when the current surah finishes.
  void setSleepAtSurahEnd() {
    cancelSleep();
    sleepAtSurahEnd = true;
    notifyListeners();
  }

  void cancelSleep() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    final had = sleepActive;
    sleepRemaining = null;
    sleepAtSurahEnd = false;
    _player.setVolume(1.0);
    if (had) notifyListeners();
  }

  void _sleepTick() {
    final left = sleepRemaining;
    if (left == null) return;
    final next = left - const Duration(seconds: 1);
    if (next <= Duration.zero) {
      _sleepTimer?.cancel();
      _sleepTimer = null;
      sleepRemaining = null;
      _player.pause();
      notifyListeners();
      return;
    }
    sleepRemaining = next;
    notifyListeners();
  }

  bool get isActive => surah != null;
  bool isPlayingSurah(int number) => surah?.number == number && playing;

  // ------------------------------------------------------------- setup

  /// Call once at start (reads the saved reciter, listens to the player).
  Future<void> init() async {
    if (_ready) return;
    _ready = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_reciterKey);
      if (saved != null) {
        reciter = Reciter.fromJson(jsonDecode(saved) as Map<String, dynamic>);
      }
    } catch (_) {}

    _player.currentIndexStream.listen((index) {
      // only once this surah's verses are loaded: while another surah's
      // list is still in the player, its index means nothing here
      if (index != null && surah != null && _loaded == surah!.number &&
          ayah != index + 1) {
        ayah = index + 1;
        notifyListeners();
      }
    });

    _player.playerStateStream.listen((state) {
      final nowLoading = state.processingState == ProcessingState.loading ||
          state.processingState == ProcessingState.buffering;
      final changed = playing != state.playing || loading != nowLoading;
      playing = state.playing;
      loading = nowLoading;
      if (changed) notifyListeners();

      if (state.processingState == ProcessingState.completed) {
        _onFinished();
      }
    });

    // playback errors (no internet in the middle of a verse, ...)
    _player.playbackEventStream.listen((_) {}, onError: (Object e, _) {
      error = e;
      notifyListeners();
    });
  }

  /// Downloads the list of reciters (saved after the first time).
  Future<void> loadReciters() async {
    if (recitersLoaded) return;
    try {
      reciters = await _audio.getReciters();
      recitersLoaded = true;
      // the saved reciter may carry names from an older list: refresh them
      final match = reciters.where((r) => r.id == reciter.id);
      if (match.isNotEmpty) reciter = match.first;
    } catch (_) {
      reciters = Reciter.fallbackList;
    }
    notifyListeners();
  }

  // ----------------------------------------------------------- control

  /// Plays [target] from verse [startAyah] to the end.
  ///
  /// Without [activity] it uses the Quran player's reciter. With an
  /// [activity] key it uses [voice], that activity's own reciter; the next
  /// surah, replay and so on keep that voice until another play starts.
  Future<void> playSurah(
    Surah target, {
    int startAyah = 1,
    String? activity,
    Reciter? voice,
  }) {
    this.activity = activity;
    _activityVoice = activity == null ? null : voice;
    return _play(target, startAyah: startAyah);
  }

  /// Same as [playSurah] but keeps the current activity and its voice.
  /// [start] false loads the surah without playing it (paused).
  Future<void> _play(Surah target, {int startAyah = 1, bool start = true}) async {
    final token = ++_token;
    _completionHandled = false;
    error = null;
    surah = target;
    _loaded = null;
    ayah = startAyah.clamp(1, target.ayahCount);
    loading = true;
    notifyListeners();

    try {
      // downloaded: from the phone, no internet needed
      final local = AudioDownloads.instance.files(activeReciter, target.number);
      final sources = local != null
          ? [for (final path in local) AudioSource.file(path)]
          : [
              for (final url in await _audio.getSurahUrls(
                  target.number, activeReciter.id))
                AudioSource.uri(Uri.parse(url)),
            ];
      if (token != _token) return; // another request started meanwhile

      await _player.setAudioSources(
        sources,
        initialIndex: (ayah - 1).clamp(0, sources.length - 1),
      );
      if (token != _token) return;
      _loaded = target.number;

      await _player.setSpeed(speed);
      await _player.setLoopMode(repeatAyah ? LoopMode.one : LoopMode.off);
      if (start) {
        unawaited(_player.play()); // completes only when playback stops
      } else {
        loading = false;
        notifyListeners();
      }
    } catch (e) {
      if (token != _token) return;
      // a partial recording without this surah: unload what was playing, so
      // play doesn't resume the previous reciter's audio under this name
      if (e is SurahNotRecorded) await _player.stop();
      error = e;
      loading = false;
      playing = false;
      notifyListeners();
    }
  }

  Future<void> togglePlay() async {
    if (surah == null) return;
    if (_player.playing) {
      await _player.pause();
    } else if (_player.processingState == ProcessingState.completed ||
        _player.processingState == ProcessingState.idle) {
      await _play(surah!, startAyah: 1);
    } else {
      unawaited(_player.play());
    }
  }

  Future<void> seekToAyah(int number) async {
    if (surah == null) return;
    await _player.seek(Duration.zero, index: (number - 1).clamp(0, surah!.ayahCount - 1));
  }

  Future<void> nextAyah() async {
    if (surah != null && ayah < surah!.ayahCount) await seekToAyah(ayah + 1);
  }

  Future<void> previousAyah() async {
    if (surah != null && ayah > 1) await seekToAyah(ayah - 1);
  }

  Future<void> nextSurah() => _goToSurah(_recorded((surah?.number ?? 0) + 1, 1));

  Future<void> previousSurah() => _goToSurah(_recorded((surah?.number ?? 2) - 1, -1));

  /// [from], or the next surah in [step]'s direction the reciter has (a
  /// partial recording skips the ones it doesn't have). 0 or 115: none.
  int _recorded(int from, int step) {
    var n = from;
    while (n >= 1 && n <= 114 && !activeReciter.has(n)) {
      n += step;
    }
    return n;
  }

  Future<void> _goToSurah(int number) async {
    if (number < 1 || number > 114) return;
    try {
      final all = await _quran.getSurahs();
      final target = all.firstWhere((s) => s.number == number);
      await _play(target);
    } catch (e) {
      error = e;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    _token++;
    cancelSleep();
    await _player.stop();
    surah = null;
    activity = null;
    _activityVoice = null;
    playing = false;
    loading = false;
    notifyListeners();
  }

  Future<void> setReciter(Reciter value) async {
    if (value == reciter) return;
    reciter = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_reciterKey, jsonEncode(value.toJson()));
    } catch (_) {}
    // a surah loaded with the player's voice: load it again in the new
    // one from the same verse, playing only if it was playing (an
    // activity's audio keeps its own voice)
    final current = surah;
    if (current != null && activity == null) {
      await _play(current, startAyah: ayah, start: _player.playing);
    }
  }

  /// An activity's reciter changed. If that activity is playing now, go on
  /// from the same verse in the new voice.
  Future<void> setActivityVoice(String key, Reciter value) async {
    if (activity != key || value == _activityVoice) return;
    _activityVoice = value;
    notifyListeners();
    final current = surah;
    if (current != null) {
      await _play(current, startAyah: ayah, start: _player.playing);
    }
  }

  Future<void> cycleSpeed() async {
    final next = speeds[(speeds.indexOf(speed) + 1) % speeds.length];
    speed = next;
    notifyListeners();
    await _player.setSpeed(next);
  }

  Future<void> toggleRepeatAyah() async {
    repeatAyah = !repeatAyah;
    notifyListeners();
    await _player.setLoopMode(repeatAyah ? LoopMode.one : LoopMode.off);
  }

  void reportError(Object e) {
    error = e;
    notifyListeners();
  }

  void clearError() {
    if (error == null) return;
    error = null;
    notifyListeners();
  }

  /// A surah ended: go on with the next one (stops after surah 114).
  void _onFinished() {
    if (_completionHandled) return;
    _completionHandled = true;
    if (sleepAtSurahEnd) {
      // sleep timer "end of surah": stay here instead of going on
      cancelSleep();
      _player.pause();
      playing = false;
      notifyListeners();
      return;
    }
    final current = surah;
    final next = current == null ? 115 : _recorded(current.number + 1, 1);
    if (next <= 114) {
      _goToSurah(next);
    } else {
      playing = false;
      notifyListeners();
    }
  }
}
