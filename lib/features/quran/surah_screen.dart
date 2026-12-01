import 'dart:math' as math;
import 'data/quran_index.dart';
import 'mushaf/mushaf_pages.dart';
import 'mushaf/mushaf_page_view.dart';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../companion/data/companion_store.dart';
import '../hifz/data/hifz_store.dart';
import '../khatma/data/khatma_store.dart';
import '../../core/settings/tr.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/error_view.dart';
import '../audio/data/activity_reciters.dart';
import '../audio/quran_audio_controller.dart';
import '../bookmarks/data/bookmark_store.dart';
import 'data/quran_repository.dart';
import 'data/reading_sources.dart';
import 'data/surah.dart';
import 'data/surah_detail.dart';
import 'data/verse_text_repository.dart';
import 'source_picker.dart';
import '../tour/app_tour.dart';

/// Reader. The surah is shown in mushaf pages (like the printed Quran):
///  - swipe left-to-right  = next page (like turning a page of an Arabic book)
///  - swipe right-to-left  = previous page
///  - swiping past the last / first page opens the next / previous surah
///  - tap a verse to open the Tafseer / Translation panel
///  - the bookmark button saves the page you are on
class SurahScreen extends StatefulWidget {
  const SurahScreen({
    super.key,
    required this.number,
    this.initialPage,
    this.startAtEnd = false,
    this.fromKhatma = false,
  });

  final int number;

  /// Opened from the Khatma: reading here does NOT change "Continue reading"
  /// (the Khatma and the normal reading each keep their own place).
  final bool fromKhatma;

  /// Mushaf page to open (route: ?page=42). null = first page of the surah.
  final int? initialPage;

  /// Open on the last page of the surah (route: ?end=1). Used when you swipe
  /// back from the next surah.
  final bool startAtEnd;

  @override
  State<SurahScreen> createState() => _SurahScreenState();
}

class _SurahScreenState extends State<SurahScreen> {
  final _repo = QuranRepository();
  late Future<SurahDetail> _future = _repo.getSurahDetail(widget.number);

  /// surah number -> surah, used for the name on the "next surah" page.
  Map<int, Surah> _names = const {};

  @override
  void initState() {
    super.initState();
    _loadNames();
  }

  Future<void> _loadNames() async {
    try {
      final surahs = await _repo.getSurahs();
      if (!mounted) return;
      setState(() => _names = {for (final s in surahs) s.number: s});
    } catch (_) {
      // names are only a nicety on the transition page
    }
  }

  void _retry() =>
      setState(() => _future = _repo.getSurahDetail(widget.number));

  void _goToSurah(int number, bool atEnd, {int? page}) {
    // the Khatma's reader stays on top of the Khatma page
    final base = widget.fromKhatma ? '/khatma/surah' : '/quran/surah';
    final query = page != null ? '?page=$page' : (atEnd ? '?end=1' : '');
    context.go('$base/$number$query');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<SurahDetail>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _SimpleShell(
            title: context.tr('Surah ${widget.number}', 'سورة ${context.n(widget.number)}'),
            fromKhatma: widget.fromKhatma,
            child: const Center(child: CircularProgressIndicator()),
          );
        }
        final detail = snapshot.data;
        if (snapshot.hasError || detail == null) {
          return _SimpleShell(
            title: context.tr('Surah ${widget.number}', 'سورة ${context.n(widget.number)}'),
            fromKhatma: widget.fromKhatma,
            child: ErrorView(
              title: context.tr("Couldn't load this surah", 'تعذّر تحميل هذه السورة'),
              onRetry: _retry,
            ),
          );
        }
        return _SurahReader(
          detail: detail,
          initialPage: widget.initialPage,
          startAtEnd: widget.startAtEnd,
          fromKhatma: widget.fromKhatma,
          names: _names,
          onGoToSurah: _goToSurah,
        );
      },
    );
  }
}

void _goBack(BuildContext context, {bool fromKhatma = false}) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(fromKhatma ? '/khatma' : '/quran');
  }
}

/// Top bar + body, used while loading or on error.
class _SimpleShell extends StatelessWidget {
  const _SimpleShell({
    required this.title,
    required this.child,
    this.fromKhatma = false,
  });

  final String title;
  final Widget child;
  final bool fromKhatma;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _TopBar(
          title: title,
          subtitle: null,
          onBack: () => _goBack(context, fromKhatma: fromKhatma),
          trailing: const SizedBox(width: 44),
        ),
        Expanded(child: child),
      ],
    );
  }
}

// ---------------------------------------------------------- reader logic

/// The verses of one mushaf page (only the verses of this surah).
class _MushafPage {
  const _MushafPage(this.number, this.ayahs);

  final int number;
  final List<Ayah> ayahs;

  int get juz => ayahs.first.juz;
}

List<_MushafPage> _groupPages(List<Ayah> ayahs) {
  final pages = <_MushafPage>[];
  var current = <Ayah>[];
  var currentPage = ayahs.first.page;
  for (final ayah in ayahs) {
    if (ayah.page != currentPage && current.isNotEmpty) {
      pages.add(_MushafPage(currentPage, current));
      current = <Ayah>[];
      currentPage = ayah.page;
    }
    current.add(ayah);
  }
  if (current.isNotEmpty) pages.add(_MushafPage(currentPage, current));
  return pages;
}

String _arabicDigits(int n) => n
    .toString()
    .split('')
    .map((d) => String.fromCharCode(0x0660 + int.parse(d)))
    .join();

class _SurahReader extends StatefulWidget {
  const _SurahReader({
    required this.detail,
    required this.initialPage,
    required this.startAtEnd,
    required this.fromKhatma,
    required this.names,
    required this.onGoToSurah,
  });

  final SurahDetail detail;
  final int? initialPage;
  final bool startAtEnd;
  final bool fromKhatma;
  final Map<int, Surah> names;
  final void Function(int surah, bool atEnd, {int? page}) onGoToSurah;

  @override
  State<_SurahReader> createState() => _SurahReaderState();
}

class _SurahReaderState extends State<_SurahReader> {
  late final List<_MushafPage> _pages = _groupPages(widget.detail.ayahs);
  late final bool _hasPrev = widget.detail.surah.number > 1;
  late final bool _hasNext = widget.detail.surah.number < 114;
  late final PageController _controller;

  /// Index inside the PageView. Page 0 is the "previous surah" page when
  /// there is one, and the last page is the "next surah" page.
  late int _index;

  final _recognizers = <int, TapGestureRecognizer>{};
  final _fitCache = <String, double>{}; // font size found for each page
  final _visited = <int>{}; // content pages the reader has been on (for "finished the surah")
  int? _selected; //      verse that is highlighted (panel open)
  int? _lastSelected; //   keeps the panel content while it slides away
  bool _tafseerTab = true;
  bool _leaving = false; // already opening another surah

  final _audio = QuranAudioController.instance;
  int? _lastAudioAyah;

  /// The printed mushaf shown instead of the text view (MushafPages), or
  /// null for the text view.
  final _mushaf = MushafPages.instance;
  late MushafEdition? _edition = _mushaf.shown;
  bool get _mushafView => _edition != null;

  void _onMushaf() {
    if (mounted && _mushaf.shown != _edition) {
      _zoom.value = Matrix4.identity();
      setState(() => _edition = _mushaf.shown);
    }
  }

  /// Pinch zoom of the mushaf pages, shared by all of them, so it stays when
  /// the page turns. While zoomed, swiping moves the page instead of turning it.
  final _zoom = TransformationController();
  bool _zoomed = false;

  void _onZoom() {
    final zoomed = _zoom.value.getMaxScaleOnAxis() > 1.01;
    if (mounted && zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  /// The verse being recited, only when it is in THIS surah.
  int? get _playingVerse =>
      _audio.surah?.number == widget.detail.surah.number ? _audio.ayah : null;

  int get _offset => _hasPrev ? 1 : 0;
  int get _total => _pages.length + _offset + (_hasNext ? 1 : 0);
  bool _isContent(int i) => i >= _offset && i < _offset + _pages.length;
  _MushafPage get _current =>
      _pages[(_index - _offset).clamp(0, _pages.length - 1)];

  @override
  void initState() {
    super.initState();
    var content = 0;
    final start = widget.initialPage;
    if (widget.startAtEnd) {
      content = _pages.length - 1;
    } else if (start != null) {
      final found = _pages.indexWhere((p) => p.number == start);
      if (found != -1) content = found;
    }
    _index = content + _offset;
    _visited.add(_index);
    _controller = PageController(initialPage: _index);
    _checkFinished(_index); // a one-page surah is finished as soon as it is open

    _lastAudioAyah = _playingVerse;
    _audio.addListener(_onAudio);
    _mushaf.addListener(_onMushaf);
    _zoom.addListener(_onZoom);

    // remember where we are (after the first frame, not during build)
    WidgetsBinding.instance.addPostFrameCallback((_) => _saveLastRead());

    // Amiri is downloaded the first time it is used. Sizes measured before it
    // arrived used a fallback font, so measure again once it has loaded.
    GoogleFonts.pendingFonts().then((_) {
      if (!mounted) return;
      setState(_fitCache.clear);
    });
  }

  @override
  void dispose() {
    _audio.removeListener(_onAudio);
    _mushaf.removeListener(_onMushaf);
    _zoom.dispose();
    _controller.dispose();
    for (final r in _recognizers.values) {
      r.dispose();
    }
    super.dispose();
  }

  SavedPage _savedPage() {
    final surah = widget.detail.surah;
    final page = _current;
    return SavedPage(
      surahNumber: surah.number,
      surahName: surah.englishName,
      arabicName: surah.arabicName,
      page: page.number,
      juz: page.juz,
      savedAt: DateTime.now(),
    );
  }

  void _saveLastRead() {
    if (!mounted) return;
    if (widget.fromKhatma) {
      // the Khatma has its own place, separate from "Continue reading"
      KhatmaStore.instance.readUpTo(_current.number).then((todayDone) {
        if (todayDone) CompanionStore.instance.khatmaDayDone();
      });
      if (_current.number >= KhatmaStore.totalPages) _offerToFinishKhatma();
      return;
    }
    BookmarkStore.instance.setLastRead(_savedPage());
  }

  bool _askedToFinish = false;

  /// The Khatma reader reached the last page of the mushaf: ask once whether
  /// the khatma is complete (finishing stays the user's choice), then open
  /// the congratulations and دعاء ختم القرآن.
  Future<void> _offerToFinishKhatma() async {
    final store = KhatmaStore.instance;
    if (_askedToFinish || !store.active) return;
    _askedToFinish = true;
    final done = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('The end of the Quran', 'خاتمة المصحف')),
        content: Text(context.tr(
          'You reached the last page. Did you complete your khatma?',
          'وصلت إلى آخر صفحة في المصحف. هل أتممت ختمتك؟',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Not yet', 'ليس بعد')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Yes, completed', 'نعم، أتممتها')),
          ),
        ],
      ),
    );
    if (done != true || !mounted) return;
    final finished = await store.setPage(KhatmaStore.totalPages);
    CompanionStore.instance.khatmaDayDone(); // coins + bubble (only if Companion mode is on)
    if (finished && mounted) context.go('/khatma/dua?done=1');
  }

  Future<void> _toggleBookmark() async {
    final saved = await BookmarkStore.instance.toggle(_savedPage());
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(saved
            ? context.tr('Page ${_current.number} saved',
                'تم حفظ الصفحة ${context.n(_current.number)}')
            : context.tr('Bookmark removed', 'تمت إزالة الإشارة')),
      ));
  }

  TapGestureRecognizer _recognizerFor(int verse) {
    return _recognizers.putIfAbsent(
      verse,
      () => TapGestureRecognizer()..onTap = () => _selectVerse(verse),
    );
  }

  void _selectVerse(int verse) {
    setState(() {
      if (_selected == verse) {
        _selected = null; // tap the same verse again to close
      } else {
        _selected = verse;
        _lastSelected = verse;
      }
    });
  }

  void _closePanel() => setState(() => _selected = null);

  /// The audio moved to another verse: repaint, and turn the page so the
  /// verse being recited stays on screen.
  void _onAudio() {
    if (!mounted) return;
    final verse = _playingVerse;
    setState(() {});
    // the recitation went on into the next surah (this one ended, or "next"
    // in the player): follow it there, if this screen was following it
    final number = widget.detail.surah.number;
    if (verse == null &&
        _lastAudioAyah != null &&
        !_leaving &&
        _audio.surah?.number == number + 1) {
      _leaving = true;
      _lastAudioAyah = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onGoToSurah(number + 1, false);
      });
      return;
    }
    if (verse == null || verse == _lastAudioAyah) return;
    _lastAudioAyah = verse;
    if (!_audio.playing) return;

    final target = _pages.indexWhere(
      (page) => page.ayahs.any((a) => a.numberInSurah == verse),
    );
    if (target == -1) return;
    final index = target + _offset;
    if (index != _index && _controller.hasClients) {
      _controller.animateToPage(
        index,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// Play button next to the bookmark button.
  ///  - a verse is selected: listen from that verse
  ///  - this surah is already loaded: pause / resume
  ///  - otherwise: start from the first verse of the visible page
  void _onPlayPressed() {
    final surah = widget.detail.surah;
    final selected = _selected;
    final audio = _audio;
    final sameSurah = audio.surah?.number == surah.number;

    if (selected != null) {
      if (sameSurah && audio.ayah == selected && audio.playing) {
        audio.togglePlay();
      } else {
        _play(surah, selected);
      }
      setState(() => _selected = null); // close the panel
    } else if (sameSurah && (audio.playing || audio.activity == _activity)) {
      // pause what is playing; resume only when it is in this screen's voice
      audio.togglePlay();
    } else {
      _play(surah, _current.ayahs.first.numberInSurah);
    }
  }

  /// Opened from the Khatma: listen with the Khatma's own reciter.
  /// Otherwise: the Quran player's reciter.
  String? get _activity =>
      widget.fromKhatma ? ActivityReciters.khatmaKey : null;

  Future<void> _play(Surah surah, int startAyah) async {
    final activity = _activity;
    if (activity == null) {
      await _audio.playSurah(surah, startAyah: startAyah);
      return;
    }
    await ActivityReciters.instance.load();
    await _audio.playSurah(
      surah,
      startAyah: startAyah,
      activity: activity,
      voice: ActivityReciters.instance.of(activity),
    );
  }

  void _copy(Ayah ayah) {
    final surah = widget.detail.surah;
    Clipboard.setData(ClipboardData(
      text: '${ayah.arabic}\n\n${ayah.translation}\n\n'
          '— ${surah.englishName} ${surah.number}:${ayah.numberInSurah}',
    ));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(context.tr('Verse copied', 'تم نسخ الآية')),
      ));
  }

  /// "Memorise this": add the verse (and a few after it) to Hifz and open it.
  Future<void> _memorise(Ayah ayah) async {
    final surah = widget.detail.surah;
    final start = ayah.numberInSurah;
    final end = await showDialog<int>(
      context: context,
      builder: (_) => _MemoriseDialog(start: start, last: surah.ayahCount),
    );
    if (end == null || !mounted) return;
    // let the dialog finish closing before the page changes
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    final item = await HifzStore.instance.add(
      surah: surah.number,
      surahEn: surah.englishName,
      surahAr: surah.arabicName,
      from: start,
      to: end,
    );
    if (!mounted) return;
    context.go('/hifz/${item.id}');
  }

  void _onPageChanged(int index) {
    setState(() {
      _index = index;
      _selected = null;
    });
    if (_isContent(index)) {
      _visited.add(index);
      _saveLastRead();
      _checkFinished(index);
    }
  }

  /// Reached the last page of the surah after reading most of it: that is a
  /// finished surah (coins + a bubble, only when Companion mode is on).
  void _checkFinished(int index) {
    final last = _offset + _pages.length - 1;
    if (index != last) return;
    final need = (_pages.length * 0.6).ceil().clamp(1, _pages.length);
    if (_visited.length >= need) {
      CompanionStore.instance.surahFinished(widget.detail.surah.number);
    }
  }

  /// When a swipe ends on the "next/previous surah" page, open that surah.
  void _onScrollEnd() {
    if (_leaving || !_controller.hasClients) return;
    final page = _controller.page;
    if (page == null) return;
    final i = page.round();
    if ((page - i).abs() > 0.02) return;

    final number = widget.detail.surah.number;
    if (_hasPrev && i == 0) {
      _leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _leave(number, forward: false));
    } else if (_hasNext && i == _total - 1) {
      _leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _leave(number, forward: true));
    }
  }

  /// Opens the next / previous surah. In the mushaf view a printed page can
  /// hold the end of one surah and the start of the next (or several short
  /// surahs): go on to the next printed page instead of showing it again.
  Future<void> _leave(int number, {required bool forward}) async {
    if (!_mushafView) {
      widget.onGoToSurah(forward ? number + 1 : number - 1, !forward);
      return;
    }
    try {
      final ranges = await QuranIndex.surahPages();
      if (forward) {
        final last = _pages.last.number;
        for (var s = number + 1; s <= 114; s++) {
          if (ranges[s]!.last > last) {
            widget.onGoToSurah(s, false, page: ranges[s]!.first > last ? null : last + 1);
            return;
          }
        }
      } else {
        final first = _pages.first.number;
        for (var s = number - 1; s >= 1; s--) {
          if (ranges[s]!.first < first) {
            widget.onGoToSurah(s, true, page: ranges[s]!.last < first ? null : first - 1);
            return;
          }
        }
      }
    } catch (_) {}
    widget.onGoToSurah(forward ? number + 1 : number - 1, !forward);
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final surah = detail.surah;
    final current = _current;
    final panelOpen = _selected != null;

    Ayah? panelAyah;
    if (_lastSelected != null) {
      for (final a in detail.ayahs) {
        if (a.numberInSurah == _lastSelected) panelAyah = a;
      }
    }

    return Column(
      children: [
        ListenableBuilder(
          listenable: BookmarkStore.instance,
          builder: (context, _) {
            final saved =
                BookmarkStore.instance.isSaved(surah.number, current.number);
            final scheme = Theme.of(context).colorScheme;
            return _TopBar(
              title: context.isArabic ? 'سورة ${surah.arabicName}' : surah.englishName,
              subtitle: context.isArabic
                  ? 'صفحة ${context.n(current.number)} · الجزء ${context.n(current.juz)}'
                  : 'Page ${current.number} · Juz ${current.juz}',
              onBack: () => _goBack(context, fromKhatma: widget.fromKhatma),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const TourTarget(id: 'reader.view', child: ReadingViewMenu()),
                  const SizedBox(width: 8),
                  TourTarget(id: 'reader.play', child: ListenableBuilder(
                    listenable: _audio,
                    builder: (context, _) {
                      final here = _audio.surah?.number == surah.number;
                      final playingHere = here && _audio.playing;
                      final busy = here && _audio.loading && !_audio.playing;
                      return _BarButton(
                        icon: busy
                            ? Icons.hourglass_top_rounded
                            : playingHere
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                        tooltip: _selected != null
                            ? context.tr('Listen from verse $_selected',
                                'استمع من الآية ${context.n(_selected!)}')
                            : playingHere
                                ? context.tr('Pause', 'إيقاف مؤقت')
                                : context.tr('Listen', 'استماع'),
                        color: playingHere ? scheme.primary : null,
                        onPressed: _onPlayPressed,
                      );
                    },
                  )),
                  const SizedBox(width: 8),
                  TourTarget(id: 'reader.bookmark', child: _BarButton(
                    icon: saved
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    tooltip: saved
                        ? context.tr('Remove bookmark', 'إزالة الإشارة')
                        : context.tr('Save this page', 'احفظ هذه الصفحة'),
                    color: saved ? scheme.primary : null,
                    onPressed: _toggleBookmark,
                  )),
                ],
              ),
            );
          },
        ),
        const MushafDownloadBar(),
        Expanded(
          child: TourTarget(id: 'reader.page', child: Stack(
            children: [
              Positioned.fill(
                child: NotificationListener<ScrollEndNotification>(
                  onNotification: (notification) {
                    if (notification.depth == 0) _onScrollEnd();
                    return false;
                  },
                  // right-to-left, like an Arabic book: the next page is
                  // revealed by swiping from left to right
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: PageView.builder(
                      controller: _controller,
                      physics: _zoomed && _mushafView ? const NeverScrollableScrollPhysics() : null,
                      onPageChanged: _onPageChanged,
                      itemCount: _total,
                      itemBuilder: (context, i) {
                        if (_hasPrev && i == 0) {
                          return _TransitionPage(
                            label: context.tr('Previous surah', 'السورة السابقة'),
                            name: widget.names[surah.number - 1]
                                    ?.name(context.isArabic) ??
                                context.tr('Surah ${surah.number - 1}',
                                    'سورة ${context.n(surah.number - 1)}'),
                          );
                        }
                        if (_hasNext && i == _total - 1) {
                          return _TransitionPage(
                            label: context.tr('Next surah', 'السورة التالية'),
                            name: widget.names[surah.number + 1]
                                    ?.name(context.isArabic) ??
                                context.tr('Surah ${surah.number + 1}',
                                    'سورة ${context.n(surah.number + 1)}'),
                          );
                        }
                        final contentIndex = i - _offset;
                        final textPage = _MushafPageView(
                          page: _pages[contentIndex],
                          detail: detail,
                          showHeader: contentIndex == 0,
                          selected: _selected,
                          playing: _playingVerse,
                          recognizerFor: _recognizerFor,
                          onSelect: _selectVerse,
                          // The font is sized so the page fits without scrolling.
                          // Extra room only while the panel is open.
                          bottomPadding: panelOpen ? 320 : 0,
                          fitCache: _fitCache,
                        );
                        if (!_mushafView) return textPage;
                        final number = _pages[contentIndex].number;
                        return MushafPrintedPage(
                          key: ValueKey('mushaf-${_edition!.name}-$number'),
                          edition: _edition!,
                          page: number,
                          surah: surah.number,
                          selected: _selected,
                          playing: _playingVerse,
                          onSelect: _selectVerse,
                          onOtherSurah: (s) => widget.onGoToSurah(s, false, page: number),
                          names: widget.names,
                          bottomPadding: panelOpen ? 320 : 0,
                          fallback: textPage,
                          zoom: _zoom,
                          zoomed: _zoomed,
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (panelAyah != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    ignoring: !panelOpen,
                    child: AnimatedSlide(
                      offset: panelOpen ? Offset.zero : const Offset(0, 1.05),
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      child: _VersePanel(
                        surah: surah,
                        ayah: panelAyah,
                        tafseerTab: _tafseerTab,
                        onTab: (tafseer) =>
                            setState(() => _tafseerTab = tafseer),
                        onCopy: () => _copy(panelAyah!),
                        onMemorise: () => _memorise(panelAyah!),
                        onClose: _closePanel,
                      ),
                    ),
                  ),
                ),
            ],
          )),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------- top bar

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.subtitle,
    required this.onBack,
    required this.trailing,
  });

  final String title;
  final String? subtitle;
  final VoidCallback onBack;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Row(
        children: [
          _BarButton(
            icon: Icons.arrow_back_rounded,
            tooltip: context.tr('Back', 'رجوع'),
            onPressed: onBack,
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
              ],
            ),
          ),
          trailing,
        ],
      ),
    );
  }
}

/// Round 44px icon button. The icon colour is set explicitly so it is always
/// visible (in light and dark mode).
class _BarButton extends StatelessWidget {
  const _BarButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: p.surface,
        foregroundColor: color ?? scheme.onSurface,
        fixedSize: const Size(44, 44),
        side: BorderSide(color: p.border),
      ),
      icon: Icon(icon, size: 22),
    );
  }
}

// ---------------------------------------------------------------- header

class _SurahHeader extends StatelessWidget {
  const _SurahHeader({required this.detail});

  final SurahDetail detail;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final primary = Theme.of(context).colorScheme.primary;
    final surah = detail.surah;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Divider(color: p.border, height: 1)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  children: [
                    Directionality(
                      textDirection: TextDirection.rtl,
                      child: Text(
                        surah.arabicName,
                        style: AppTheme.arabic(
                          size: 30,
                          height: 1.4,
                          color: primary,
                        ),
                      ),
                    ),
                    Text(
                      context.isArabic
                          ? surah.metaFor(true)
                          : '${surah.revelationType} · ${surah.ayahCount} verses',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                  ],
                ),
              ),
              Expanded(child: Divider(color: p.border, height: 1)),
            ],
          ),
          if (detail.showBismillah) ...[
            const SizedBox(height: 12),
            Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
                textAlign: TextAlign.center,
                style: AppTheme.arabic(size: 28, height: 1.8),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ----------------------------------------------------------- a mushaf page

// The font is sized per page so the whole page fits on the screen without
// scrolling: pages with little text get big letters, dense pages get smaller
// ones (like the printed Quran, where every page has about the same area).
const _lineHeight = 2.0;
const _minFont = 14.0;
const _maxFont = 26.0;

/// The verses of one page as inline spans: text, circled verse number, and
/// a star after the verse that ends a quarter of a hizb.
/// When [onSelect] is null the spans are only used to measure the page.
List<InlineSpan> _verseSpans(
  _MushafPage page,
  double fontSize,
  Set<int> quarterEnds, {
  int? selected,
  int? playing,
  Color? highlight,
  TapGestureRecognizer Function(int verse)? recognizerFor,
  void Function(int verse)? onSelect,
}) {
  final measuring = onSelect == null;
  final markerSize = fontSize * 1.3;
  final quarterSize = fontSize * 1.5;
  final spans = <InlineSpan>[];
  for (final ayah in page.ayahs) {
    final isSelected = selected == ayah.numberInSurah;
    final isPlaying = playing == ayah.numberInSurah;
    spans.add(TextSpan(
      text: ayah.arabic,
      recognizer: measuring ? null : recognizerFor!(ayah.numberInSurah),
      style: TextStyle(
          backgroundColor: (isSelected || isPlaying) ? highlight : null,
        ),
    ));
    // word joiner: the number can never be pushed to the next line alone
    spans.add(const TextSpan(text: '\u2060'));
    spans.add(WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: measuring
          ? const SizedBox.shrink()
          : _VerseMarker(
              number: ayah.numberInSurah,
              selected: isSelected,
              size: markerSize,
              onTap: () => onSelect(ayah.numberInSurah),
            ),
    ));
    spans.add(const TextSpan(text: ' '));

    if (quarterEnds.contains(ayah.numberInSurah)) {
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: measuring
            ? const SizedBox.shrink()
            : _QuarterMark(size: quarterSize, quarter: ayah.hizbQuarter),
      ));
      spans.add(const TextSpan(text: ' '));
    }
  }
  return spans;
}

/// Height the page text needs at [fontSize] when it is [width] wide.
double _measureHeight(
  _MushafPage page,
  double fontSize,
  double width,
  TextScaler scaler,
  Set<int> quarterEnds,
) {
  final markerSize = fontSize * 1.3;
  final quarterSize = fontSize * 1.5;

  // one entry per WidgetSpan, in the same order as in _verseSpans
  final placeholders = <PlaceholderDimensions>[];
  for (final ayah in page.ayahs) {
    placeholders.add(PlaceholderDimensions(
      size: Size(markerSize + 6, markerSize), // circle + its 3px margins
      alignment: PlaceholderAlignment.middle,
    ));
    if (quarterEnds.contains(ayah.numberInSurah)) {
      placeholders.add(PlaceholderDimensions(
        size: Size(quarterSize + 4, quarterSize),
        alignment: PlaceholderAlignment.middle,
      ));
    }
  }

  final painter = TextPainter(
    text: TextSpan(
      style: AppTheme.arabic(size: fontSize, height: _lineHeight),
      children: _verseSpans(page, fontSize, quarterEnds),
    ),
    textDirection: TextDirection.rtl,
    textAlign: TextAlign.start,
    textScaler: scaler,
  );
  painter.setPlaceholderDimensions(placeholders);
  painter.layout(maxWidth: width);
  final height = painter.height;
  painter.dispose();
  return height;
}

/// Largest font size (between [_minFont] and [_maxFont]) at which the page
/// text fits in [height]. If even the smallest size does not fit, the page
/// is allowed to scroll a little.
double _fitFontSize(
  _MushafPage page,
  double width,
  double height,
  TextScaler scaler,
  Set<int> quarterEnds,
) {
  double measure(double size) =>
      _measureHeight(page, size, width, scaler, quarterEnds);

  if (measure(_maxFont) <= height) return _maxFont;
  if (measure(_minFont) > height) return _minFont;

  var low = _minFont; //  fits
  var high = _maxFont; // does not fit
  for (var i = 0; i < 7; i++) {
    final mid = (low + high) / 2;
    if (measure(mid) <= height) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return (low * 10).floorToDouble() / 10; // round down to 0.1
}

/// One page of the Quran: header (first page only), the verses as justified
/// text with circled numbers, and the page number at the bottom.
class _MushafPageView extends StatelessWidget {
  const _MushafPageView({
    required this.page,
    required this.detail,
    required this.showHeader,
    required this.selected,
    required this.playing,
    required this.recognizerFor,
    required this.onSelect,
    required this.bottomPadding,
    required this.fitCache,
  });

  final _MushafPage page;
  final SurahDetail detail;
  final bool showHeader;
  final int? selected;

  /// Verse being recited right now (null when this surah is not playing).
  final int? playing;
  final TapGestureRecognizer Function(int verse) recognizerFor;
  final void Function(int verse) onSelect;

  /// Extra space under the text. Only used while the bottom panel is open
  /// (so the page can be scrolled to uncover the text behind the panel).
  final double bottomPadding;

  /// Remembers the font size found for each page.
  final Map<String, double> fitCache;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scaler = MediaQuery.textScalerOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showHeader) _SurahHeader(detail: detail),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth - 40; // 20px each side
              final height = constraints.maxHeight - 16; // small safety margin
              final key =
                  '${page.number}-${width.round()}-${height.round()}-${scaler.scale(10).round()}';
              final fontSize = fitCache.putIfAbsent(
                key,
                () => _fitFontSize(
                  page,
                  width,
                  height,
                  scaler,
                  detail.quarterEnds,
                ),
              );

              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, 4, 20, bottomPadding),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Text.rich(
                    TextSpan(
                      style: AppTheme.arabic(
                        size: fontSize,
                        height: _lineHeight,
                      ),
                      children: _verseSpans(
                        page,
                        fontSize,
                        detail.quarterEnds,
                        selected: selected,
                        playing: playing,
                        highlight: p.primarySoft,
                        recognizerFor: recognizerFor,
                        onSelect: onSelect,
                      ),
                    ),
                    textAlign: TextAlign.start,
                  ),
                ),
              );
            },
          ),
        ),
        SizedBox(
          height: 36,
          child: Center(
            child: Text(
              _arabicDigits(page.number),
              style: AppTheme.arabic(size: 16, height: 1.2, color: p.muted),
            ),
          ),
        ),
      ],
    );
  }
}

/// End-of-quarter mark (rub' al-hizb): a solid eight-pointed star with a dot.
/// It is drawn as a shape, not typed as a character, so it is always visible
/// whatever the font supports, and it looks different from the round verse
/// numbers.
class _QuarterMark extends StatelessWidget {
  const _QuarterMark({required this.size, required this.quarter});

  final double size;

  /// 1-240. Only used for the screen-reader label.
  final int quarter;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = quarter > 0
        ? context.tr(
            'End of quarter ${(quarter - 1) % 4 + 1} of hizb ${(quarter - 1) ~/ 4 + 1}',
            'نهاية الربع ${context.n((quarter - 1) % 4 + 1)} من الحزب ${context.n((quarter - 1) ~/ 4 + 1)}')
        : context.tr('End of quarter', 'نهاية الربع');
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        margin: const EdgeInsets.symmetric(horizontal: 2),
        child: CustomPaint(
          painter: _QuarterMarkPainter(fill: scheme.primary, dot: scheme.onPrimary),
        ),
      ),
    );
  }
}

class _QuarterMarkPainter extends CustomPainter {
  const _QuarterMarkPainter({required this.fill, required this.dot});

  final Color fill;
  final Color dot;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.width / 2;
    final inner = outer * 0.765; // two overlapping squares = 8-point star

    final path = Path();
    for (var i = 0; i < 16; i++) {
      final radius = i.isEven ? outer : inner;
      final angle = -math.pi / 2 + i * math.pi / 8;
      final point = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();

    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawCircle(center, outer * 0.28, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(covariant _QuarterMarkPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.dot != dot;
}

/// Circled verse number, written with Arabic-Indic digits (١ ٢ ٣).
class _VerseMarker extends StatelessWidget {
  const _VerseMarker({
    required this.number,
    required this.selected,
    required this.size,
    required this.onTap,
  });

  final int number;
  final bool selected;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: context.tr('Verse $number', 'الآية ${context.n(number)}'),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: EdgeInsets.all(size * 0.1),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.primary,
            // the selected verse gets an extra ring so it still stands out
            border: selected
                ? Border.all(color: scheme.onSurface, width: 2)
                : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _arabicDigits(number),
              style: AppTheme.arabic(
                size: size * 0.5,
                height: 1.3,
                // white on the green (dark mode's lighter green needs dark text)
                color: Theme.of(context).brightness == Brightness.dark
                    ? scheme.onPrimary
                    : AppColors.cream,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown while swiping past the first / last page of a surah.
class _TransitionPage extends StatelessWidget {
  const _TransitionPage({required this.label, required this.name});

  final String label;
  final String name;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          const SizedBox(height: 18),
          Text(label, style: TextStyle(fontSize: 13, color: p.muted)),
          const SizedBox(height: 4),
          Text(
            name,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------- bottom panel

/// Panel pinned to the bottom of the page: verse info, copy / close buttons
/// and two tabs, Tafseer and Translation.
class _VersePanel extends StatelessWidget {
  const _VersePanel({
    required this.surah,
    required this.ayah,
    required this.tafseerTab,
    required this.onTab,
    required this.onCopy,
    required this.onMemorise,
    required this.onClose,
  });

  final Surah surah;
  final Ayah ayah;
  final bool tafseerTab;
  final void Function(bool tafseer) onTab;
  final VoidCallback onCopy;
  final VoidCallback onMemorise;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: p.border)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x24061812),
            blurRadius: 24,
            offset: Offset(0, -8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // drag handle: swipe down to close
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0) > 150) onClose();
            },
            child: SizedBox(
              height: 26,
              width: double.infinity,
              child: Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: p.muted.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('Verse ${ayah.numberInSurah}',
                          'الآية ${context.n(ayah.numberInSurah)}'),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      context.digits(
                          '${surah.name(context.isArabic)} ${surah.number}:${ayah.numberInSurah}'),
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.tr('Memorise this', 'احفظ هذه الآية'),
                onPressed: onMemorise,
                icon: const Icon(Icons.school_outlined),
              ),
              IconButton(
                tooltip: context.tr('Copy verse', 'نسخ الآية'),
                onPressed: onCopy,
                icon: const Icon(Icons.copy_rounded),
              ),
              IconButton(
                tooltip: context.tr('Close', 'إغلاق'),
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: p.surfaceAlt,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                _PanelTab(
                  label: context.tr('Tafseer', 'التفسير'),
                  selected: tafseerTab,
                  onTap: () => onTab(true),
                ),
                _PanelTab(
                  label: context.tr('Translation', 'الترجمة'),
                  selected: !tafseerTab,
                  onTap: () => onTab(false),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // the chosen tafsir / translation: tap to choose another
          _SourceChip(kind: tafseerTab ? SourceKind.tafsir : SourceKind.translation),
          const SizedBox(height: 8),
          // long tafseer scrolls inside the panel
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: SingleChildScrollView(
              child: SizedBox(
                width: double.infinity,
                child: _VerseSourceText(
                  kind: tafseerTab ? SourceKind.tafsir : SourceKind.translation,
                  surah: surah.number,
                  ayah: ayah,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The name of the chosen tafsir or translation, with a little arrow: tap to
/// pick another one from the full list.
class _SourceChip extends StatelessWidget {
  const _SourceChip({required this.kind});

  final SourceKind kind;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ListenableBuilder(
      listenable: ReadingSources.instance,
      builder: (context, _) {
        final source = ReadingSources.instance.chosen(kind);
        return Material(
          color: p.primarySoft,
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => showSourcePicker(context, kind),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 6, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      source.name(context.isArabic),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.onPrimarySoft,
                      ),
                    ),
                  ),
                  Icon(Icons.expand_more_rounded, size: 18, color: p.onPrimarySoft),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The text of the chosen tafsir or translation for one verse. Downloads it
/// when needed (saved on the phone after that) and follows a new choice.
class _VerseSourceText extends StatefulWidget {
  const _VerseSourceText({required this.kind, required this.surah, required this.ayah});

  final SourceKind kind;
  final int surah;
  final Ayah ayah;

  @override
  State<_VerseSourceText> createState() => _VerseSourceTextState();
}

class _VerseSourceTextState extends State<_VerseSourceText> {
  final _sources = ReadingSources.instance;
  Future<VerseText>? _future;
  String? _loadedFor;

  @override
  void initState() {
    super.initState();
    _sources.addListener(_onSources);
  }

  @override
  void dispose() {
    _sources.removeListener(_onSources);
    super.dispose();
  }

  void _onSources() {
    if (mounted) setState(() {});
  }

  Future<VerseText> _futureFor(TextSource source) {
    final key = '${source.key}|${widget.surah}|${widget.ayah.numberInSurah}';
    if (key != _loadedFor || _future == null) {
      _loadedFor = key;
      _future = VerseTextRepository.instance.load(source, widget.surah, widget.ayah);
    }
    return _future!;
  }

  void _retry() => setState(() => _future = null);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final source = _sources.chosen(widget.kind);
    final isTafsir = widget.kind == SourceKind.tafsir;

    return FutureBuilder<VerseText>(
      future: _futureFor(source),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))),
          );
        }
        final data = snap.data;
        if (snap.hasError || data == null) {
          return Row(
            children: [
              Expanded(
                child: Text(
                  context.tr("Couldn't load it. Check your internet connection.",
                      'تعذّر التحميل. تحقق من اتصالك بالإنترنت.'),
                  style: TextStyle(fontSize: 14, color: p.muted),
                ),
              ),
              TextButton(onPressed: _retry, child: Text(context.tr('Retry', 'إعادة المحاولة'))),
            ],
          );
        }
        if (data.text.isEmpty) {
          return Text(
            isTafsir
                ? context.tr('This tafsir has nothing for this verse.', 'لا يوجد في هذا التفسير شيء لهذه الآية.')
                : context.tr('Translation is not available for this verse.', 'الترجمة غير متاحة لهذه الآية.'),
            style: TextStyle(fontSize: 14, color: p.muted),
          );
        }

        // right to left only when the text really is in a right-to-left script
        // (e.g. "Roman Urdu" is Urdu written in Latin letters)
        final rtl = source.rtl && RegExp('[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]').hasMatch(data.text);
        final TextStyle style;
        if (source.isArabic) {
          style = AppTheme.arabic(size: 20, height: 1.9);
        } else if (rtl) {
          style = const TextStyle(fontSize: 17, height: 1.8);
        } else {
          style = const TextStyle(fontSize: 15, height: 1.55);
        }

        // a passage that explains a few verses together says so
        final covers = data.covers;
        final range = covers.length > 1
            ? '${covers.first.split(':').last}–${covers.last.split(':').last}'
            : null;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (range != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  context.tr('Explains verses $range together', 'تفسير الآيات ${context.digits(range)} معًا'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.muted),
                ),
              ),
            Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: SizedBox(
                width: double.infinity,
                child: Text(data.text, style: style),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PanelTab extends StatelessWidget {
  const _PanelTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = context.palette;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? scheme.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: SizedBox(
              height: 40,
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? scheme.onSurface : p.muted,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


/// Asks until which verse to memorise. Owns its text field, so nothing is
/// disposed while the dialog is still closing.
class _MemoriseDialog extends StatefulWidget {
  const _MemoriseDialog({required this.start, required this.last});

  final int start;
  final int last;

  @override
  State<_MemoriseDialog> createState() => _MemoriseDialogState();
}

class _MemoriseDialogState extends State<_MemoriseDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final suggested = widget.start + 4;
    _controller = TextEditingController(
        text: '${suggested > widget.last ? widget.last : suggested}');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Memorise from verse ${widget.start}',
          'احفظ من الآية ${context.n(widget.start)}')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.tr('Until which verse?', 'إلى أي آية؟')),
          const SizedBox(height: 8),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.number,
            autofocus: true,
            decoration: InputDecoration(
              helperText: context.tr(
                  'From ${widget.start} to ${widget.last}',
                  'من ${context.n(widget.start)} إلى ${context.n(widget.last)}'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel', 'إلغاء')),
        ),
        FilledButton(
          onPressed: () {
            FocusScope.of(context).unfocus();
            final n = int.tryParse(_controller.text.trim());
            Navigator.of(context).pop(
                n != null && n >= widget.start && n <= widget.last ? n : null);
          },
          child: Text(context.tr('Start', 'ابدأ')),
        ),
      ],
    );
  }
}
