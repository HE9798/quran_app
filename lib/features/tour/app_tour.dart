import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/router/app_router.dart';
import '../../core/settings/tr.dart';
import '../../core/theme/app_palette.dart';
import '../bookmarks/data/bookmark_store.dart';

/// The app tour: a spotlight walk through the whole app (Home, then each tab
/// and the Quran reader), shown once after the first install, and again from
/// Settings > About > App tour.
///
/// Screens mark what the tour points at with [TourTarget] (an id). Each step
/// names the page to be on and the target to light up; a step whose target
/// isn't on screen (e.g. no location yet on the Prayer page) still shows its
/// text, in the middle of the screen.
class AppTour extends ChangeNotifier {
  AppTour._();
  static final instance = AppTour._();

  static const _kDone = 'app_tour_done_v1';

  /// The step shown, or null when the tour isn't running.
  int? index;

  /// The tour was skipped: show where to replay it.
  bool skipped = false;

  bool get running => index != null;
  TourStep? get step => index == null ? null : tourSteps[index!];

  /// A one-time tip shown with the same spotlight (one bubble, "Got it"),
  /// e.g. the first time the tajweed mushaf is opened.
  TourStep? tip;

  /// What the overlay shows: a tour step, or a tip.
  TourStep? get current => step ?? tip;

  void showTip(TourStep t) {
    if (running) return;
    tip = t;
    notifyListeners();
  }

  void closeTip() {
    tip = null;
    notifyListeners();
  }

  static const _kTajweedTip = 'tip_tajweed_key_v1';

  /// The first time a tajweed mushaf page is shown: how to read its colour key.
  Future<void> tajweedTipOnce() async {
    if (running || tip != null) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_kTajweedTip) ?? false) return;
    await prefs.setBool(_kTajweedTip, true);
    showTip(const TourStep(
      '',
      'mushaf.key',
      'The colour key',
      'دليل الألوان',
      'These pages are scans, so the colour key under the page can be hard to read. Tap it to see what each colour means. You can also pinch or double-tap the page to zoom.',
      'هذه الصفحات مصوّرة، لذا قد يصعب قراءة دليل الألوان أسفل الصفحة. اضغط عليه لترى معنى كل لون. ويمكنك أيضًا تكبير الصفحة بإصبعين أو بنقرتين.',
    ));
  }

  /// After the first install (and the welcome message): once.
  Future<void> startIfFirstTime() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_kDone) ?? false) return;
    await prefs.setBool(_kDone, true);
    start();
  }

  void start() {
    skipped = false;
    _go(0);
  }

  void next() {
    final i = index;
    if (i == null) return;
    if (i + 1 >= tourSteps.length) {
      _finish();
    } else {
      _go(i + 1);
    }
  }

  void back() {
    final i = index;
    if (i == null || i == 0) return;
    _go(i - 1);
  }

  void skip() {
    _finish();
    skipped = true;
    notifyListeners();
  }

  void dismissSkipped() {
    skipped = false;
    notifyListeners();
  }

  void _finish() {
    final wasOnReader = step?.route == _reader;
    index = null;
    notifyListeners();
    _leave(wasOnReader, '/');
  }

  void _go(int i) {
    final from = step;
    index = i;
    notifyListeners();
    final to = tourSteps[i].route;
    _leave(from?.route == _reader && to != _reader, to);
  }

  /// Goes to [route]. Leaving the reader, its tab goes back to the surah list
  /// first, so the Quran tab doesn't stay open on the reader afterwards.
  void _leave(bool fromReader, String route) {
    final target = route == _reader ? _readerRoute() : route;
    if (fromReader) appRouter.go('/quran');
    if (fromReader) {
      // let the Quran tab settle on its list before switching tabs
      Future.delayed(const Duration(milliseconds: 60), () => appRouter.go(target));
    } else {
      appRouter.go(target);
    }
  }

  /// The reader opens where the user would continue reading (Al-Fatiha on a
  /// fresh install), so the tour doesn't move their place in the Quran.
  static String _readerRoute() {
    final last = BookmarkStore.instance.lastRead;
    return last == null ? '/quran/surah/1' : '/quran/surah/${last.surahNumber}?page=${last.page}';
  }
}

/// Placeholder route of the reader steps (see [AppTour._readerRoute]).
const _reader = 'reader';

@immutable
class TourStep {
  const TourStep(this.route, this.target, this.titleEn, this.titleAr, this.textEn, this.textAr);

  final String route;

  /// The [TourTarget] id to light up (null: a message in the middle).
  final String? target;
  final String titleEn, titleAr, textEn, textAr;
}

const tourSteps = <TourStep>[
  // --------------------------------------------------------------- Home
  TourStep('/', null, 'Welcome', 'أهلًا بك',
      'A quick tour of where everything is. It takes about a minute.',
      'جولة سريعة لتعرف مكان كل شيء في التطبيق. تستغرق دقيقة تقريبًا.'),
  TourStep('/', 'home.search', 'Search', 'البحث',
      'Search the Quran, duas, athkar and more. The Quran works without internet, and if nothing is found you can search Google.',
      'ابحث في القرآن والأدعية والأذكار وغيرها. القرآن يعمل بدون إنترنت، وإن لم تجد ما تريد يمكنك البحث في جوجل.'),
  TourStep('/', 'home.prayer', 'Next prayer', 'الصلاة القادمة',
      'The next prayer, the time left, and today\'s prayer times.',
      'الصلاة القادمة والوقت المتبقي لها، ومواقيت صلوات اليوم.'),
  TourStep('/', 'home.continue', 'Continue reading', 'تابع القراءة',
      'Opens the Quran where you stopped. The play button recites from there.',
      'يفتح المصحف من حيث توقفت، وزر التشغيل يتلو من هناك.'),
  TourStep('/', 'home.khatma', 'Khatma', 'الختمة',
      'Plan to finish the whole Quran, with a portion for each day.',
      'خطة لختم القرآن كاملًا، مع ورد لكل يوم.'),
  TourStep('/', 'home.hifz', 'Hifz', 'الحفظ',
      'Memorise surahs and verses, with repetition and review.',
      'احفظ السور والآيات، مع التكرار والمراجعة.'),
  TourStep('/', 'home.dua', 'Dua', 'الدعاء',
      'Supplications from the Quran and the Sunnah, by topic.',
      'أدعية من القرآن والسنة، مرتبة حسب الموضوع.'),
  TourStep('/', 'home.tools', 'Tools', 'الأدوات',
      'Qibla, Hijri calendar, Zakat calculator, Hajj & Umrah, and the floating Tasbeeh button.',
      'القبلة، والتقويم الهجري، وحاسبة الزكاة، ومناسك الحج والعمرة، وزر التسبيح العائم.'),
  TourStep('/', 'home.saved', 'Saved', 'المحفوظات',
      'The Quran pages and ahadith you saved.',
      'صفحات القرآن والأحاديث التي حفظتها.'),
  TourStep('/', 'home.settings', 'Settings', 'الإعدادات',
      'Language, font size, theme, notifications and the companion. This tour can be replayed from here.',
      'اللغة، وحجم الخط، والمظهر، والإشعارات، والرفيق. ويمكنك إعادة هذه الجولة من هنا.'),
  TourStep('/', 'nav', 'The main sections', 'الأقسام الرئيسية',
      'Home, Quran, Prayer, Athkar and Hadith. Let\'s visit them.',
      'الرئيسية، والقرآن، والصلاة، والأذكار، والحديث. لنمرّ عليها.'),
  // -------------------------------------------------------------- Quran
  TourStep('/quran', 'quran.reciter', 'Quran', 'القرآن',
      'Read or listen to the whole Quran. Choose the reciter you like here.',
      'اقرأ القرآن كاملًا أو استمع إليه. اختر القارئ الذي تحب من هنا.'),
  TourStep('/quran', 'quran.search', 'Find a surah', 'ابحث عن سورة',
      'Search by name or number, then tap a surah to open it.',
      'ابحث بالاسم أو الرقم، ثم اضغط على السورة لفتحها.'),
  TourStep(_reader, 'reader.view', 'Reading view', 'طريقة العرض',
      'Switch between the text, the printed Mushaf pages and the colour-coded Tajweed mushaf.',
      'بدّل بين النص، وصفحات المصحف المطبوع، ومصحف التجويد الملوّن.'),
  TourStep(_reader, 'reader.play', 'Listen', 'الاستماع',
      'Recites the surah, and the page follows the verse being recited.',
      'يتلو السورة، وتتابع الصفحة الآية التي تُتلى.'),
  TourStep(_reader, 'reader.bookmark', 'Save this page', 'احفظ هذه الصفحة',
      'Saves the page to Saved, on the Home page.',
      'يحفظ الصفحة في المحفوظات بالصفحة الرئيسية.'),
  TourStep(_reader, 'reader.page', 'The page', 'الصفحة',
      'Tap a verse for its tafsir and translation. Swipe to turn the page. On the mushaf pages, pinch or double-tap to zoom.',
      'اضغط على آية لترى تفسيرها وترجمتها، واسحب لتقليب الصفحات. وفي صفحات المصحف، كبّر بإصبعين أو بنقرتين.'),
  // ------------------------------------------------------------- Prayer
  TourStep('/prayer', 'prayer.next', 'Prayer', 'الصلاة',
      'Today\'s prayer times for where you are. Each prayer has its own adhan switch, and the Qibla compass is at the bottom.',
      'مواقيت صلوات اليوم حسب موقعك. لكل صلاة زر لتشغيل الأذان، وبوصلة القبلة في الأسفل.'),
  // ------------------------------------------------------------- Athkar
  TourStep('/athkar', 'athkar.tabs', 'Athkar', 'الأذكار',
      'The morning and evening athkar, with a counter for each one.',
      'أذكار الصباح والمساء، مع عدّاد لكل ذكر.'),
  // ------------------------------------------------------------- Hadith
  TourStep('/hadith', 'hadith.tabs', 'Hadith', 'الحديث',
      'Nawawi\'s Forty, Sahih al-Bukhari and Muslim, and Hadith Qudsi.',
      'الأربعون النووية، وصحيحا البخاري ومسلم، والأحاديث القدسية.'),
  // ---------------------------------------------------------------- end
  TourStep('/', null, 'You\'re all set', 'كل شيء جاهز',
      'You can replay this tour anytime from Settings, under About.',
      'يمكنك إعادة هذه الجولة في أي وقت من الإعدادات، تحت «حول التطبيق».'),
];

// ------------------------------------------------------------------ targets

/// Marks [child] as something the tour can point at.
class TourTarget extends StatefulWidget {
  const TourTarget({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  static final _keys = <String, GlobalKey>{};

  /// Where target [id] is on the screen, or null if it isn't there.
  static Rect? rectOf(String id) {
    final ctx = _keys[id]?.currentContext;
    final box = ctx?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.isEmpty ? null : rect;
  }

  static BuildContext? contextOf(String id) => _keys[id]?.currentContext;

  @override
  State<TourTarget> createState() => _TourTargetState();
}

class _TourTargetState extends State<TourTarget> {
  final _key = GlobalKey();

  @override
  void initState() {
    super.initState();
    TourTarget._keys[widget.id] = _key;
  }

  @override
  void dispose() {
    if (TourTarget._keys[widget.id] == _key) TourTarget._keys.remove(widget.id);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(key: _key, child: widget.child);
}

// ------------------------------------------------------------------ overlay

/// Draws the tour over the app (in MaterialApp.builder, under the welcome
/// message): the screen dimmed except the target, and a bubble with the text.
class AppTourOverlay extends StatefulWidget {
  const AppTourOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<AppTourOverlay> createState() => _AppTourOverlayState();
}

class _AppTourOverlayState extends State<AppTourOverlay> {
  final _tour = AppTour.instance;
  Rect? _rect;
  Object? _shownKey; // the step index, or the tip
  bool _ready = false; // the step's page is shown (and scrolled to the target)
  Timer? _measure;

  @override
  void initState() {
    super.initState();
    _tour.addListener(_onTour);
  }

  @override
  void dispose() {
    _tour.removeListener(_onTour);
    _measure?.cancel();
    super.dispose();
  }

  void _onTour() {
    final current = _tour.current;
    if (current == null) {
      _measure?.cancel();
      setState(() {
        _shownKey = null;
        _ready = false;
        _rect = null;
      });
      return;
    }
    final key = _tour.running ? _tour.index : current;
    if (key != _shownKey) _prepare(key!, current);
    setState(() {});
  }

  /// Waits for the step's page and target, scrolls the target into view, then
  /// keeps measuring it (pages finish loading and move things around).
  Future<void> _prepare(Object i, TourStep s) async {
    _shownKey = i;
    _measure?.cancel();
    setState(() => _ready = false);
    final id = s.target;
    // let the page change happen
    await Future<void>.delayed(const Duration(milliseconds: 380));
    if (id != null) {
      for (var t = 0; t < 15 && TourTarget.rectOf(id) == null; t++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (_shownKey != i) return;
      }
      final ctx = TourTarget.contextOf(id);
      if (ctx != null && ctx.mounted) {
        try {
          await Scrollable.ensureVisible(ctx,
              alignment: 0.3, duration: const Duration(milliseconds: 250));
        } catch (_) {}
      }
    }
    if (!mounted || _shownKey != i) return;
    setState(() {
      _ready = true;
      _rect = id == null ? null : TourTarget.rectOf(id);
    });
    if (id != null) {
      _measure = Timer.periodic(const Duration(milliseconds: 250), (_) {
        final r = TourTarget.rectOf(id);
        if (mounted && r != _rect) setState(() => _rect = r);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final step = _tour.current;
    return Stack(
      children: [
        widget.child,
        if (step != null)
          Positioned.fill(
            child: _ready
                ? _spotlight(context, step)
                // between pages: block taps, nothing drawn yet
                : const AbsorbPointer(child: SizedBox.expand()),
          ),
        if (_tour.skipped) Positioned.fill(child: _skippedNote(context)),
      ],
    );
  }

  Widget _spotlight(BuildContext context, TourStep step) {
    final size = MediaQuery.sizeOf(context);
    final scheme = Theme.of(context).colorScheme;
    final hole = _rect?.inflate(6);
    final i = _tour.index;
    final last = i == tourSteps.length - 1;

    final bubble = i == null
        // a tip: one bubble
        ? _Bubble(
            title: context.tr(step.titleEn, step.titleAr),
            text: context.tr(step.textEn, step.textAr),
            onNext: _tour.closeTip,
            nextLabel: context.tr('Got it', 'فهمت'),
          )
        : _Bubble(
      title: context.tr(step.titleEn, step.titleAr),
      text: context.tr(step.textEn, step.textAr),
      progress: '${context.n(i + 1)}/${context.n(tourSteps.length)}',
      onSkip: last ? null : _tour.skip,
      onBack: i == 0 ? null : _tour.back,
      onNext: _tour.next,
      nextLabel: last
          ? context.tr('Done', 'تم')
          : i == 0
              ? context.tr('Start', 'ابدأ')
              : context.tr('Next', 'التالي'),
        );

    // the bubble goes where there is room: under the target, else above it;
    // a big target (the whole page) gets it at the bottom, over the target
    const room = 250.0;
    final pad = MediaQuery.paddingOf(context);
    Widget placed;
    if (hole == null) {
      placed = Center(child: Padding(padding: const EdgeInsets.all(20), child: bubble));
    } else if (size.height - pad.bottom - hole.bottom >= room) {
      placed = Positioned(left: 16, right: 16, top: hole.bottom + 14, child: bubble);
    } else if (hole.top - pad.top >= room) {
      placed = Positioned(left: 16, right: 16, bottom: size.height - hole.top + 14, child: bubble);
    } else {
      placed = Positioned(left: 16, right: 16, bottom: pad.bottom + 24, child: bubble);
    }

    return Stack(
      children: [
        // taps outside the bubble do nothing
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            child: hole == null
                ? const ColoredBox(color: _dim, child: SizedBox.expand())
                : TweenAnimationBuilder<Rect?>(
                    tween: RectTween(end: hole),
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    builder: (context, r, _) => CustomPaint(
                      size: Size.infinite,
                      painter: _DimPainter(hole: r ?? hole, ring: scheme.primary),
                    ),
                  ),
          ),
        ),
        placed,
      ],
    );
  }

  Widget _skippedNote(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _tour.dismissSkipped,
            child: const ColoredBox(color: _dim, child: SizedBox.expand()),
          ),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: _Bubble(
              title: context.tr('Tour skipped', 'تم تخطي الجولة'),
              text: context.tr(
                'You can replay the tour anytime from Settings, under About.',
                'يمكنك إعادة الجولة في أي وقت من الإعدادات، تحت «حول التطبيق».',
              ),
              onNext: _tour.dismissSkipped,
              nextLabel: context.tr('OK', 'حسنًا'),
            ),
          ),
        ),
      ],
    );
  }
}

const _dim = Color(0xB3000000);

class _DimPainter extends CustomPainter {
  const _DimPainter({required this.hole, required this.ring});

  final Rect? hole;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final dim = Paint()..color = _dim;
    final h = hole;
    if (h == null) {
      canvas.drawRect(Offset.zero & size, dim);
      return;
    }
    final r = RRect.fromRectAndRadius(h, const Radius.circular(16));
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(r),
      dim,
    );
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = ring,
    );
  }

  @override
  bool shouldRepaint(covariant _DimPainter old) => old.hole != hole || old.ring != ring;
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.title,
    required this.text,
    required this.onNext,
    required this.nextLabel,
    this.progress,
    this.onSkip,
    this.onBack,
  });

  final String title, text, nextLabel;
  final String? progress;
  final VoidCallback onNext;
  final VoidCallback? onSkip, onBack;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.surface,
      elevation: 6,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ),
                if (progress != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: Text(progress!, style: TextStyle(fontSize: 12, color: p.muted)),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Text(text, style: const TextStyle(fontSize: 15, height: 1.45)),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (onSkip != null)
                  TextButton(
                    onPressed: onSkip,
                    child: Text(context.tr('Skip', 'تخطي'), style: TextStyle(color: p.muted)),
                  ),
                const Spacer(),
                if (onBack != null)
                  TextButton(onPressed: onBack, child: Text(context.tr('Back', 'السابق'))),
                const SizedBox(width: 4),
                FilledButton(onPressed: onNext, child: Text(nextLabel)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
