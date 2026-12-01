import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/settings/tr.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../athkar/data/athkar_models.dart';
import '../athkar/data/athkar_repository.dart';
import '../dua/dua_data.dart';
import '../hadith/data/hadith_models.dart';
import '../hadith/data/hadith_repository.dart';
import '../quran/data/quran_index.dart';
import '../quran/data/quran_repository.dart';
import '../quran/data/surah.dart';
import '../tools/manasik/manasik_data.dart';

/// Search across the app: its pages, the surahs, every verse of the Quran,
/// the duas, the athkar, the hadith and the Hajj & Umrah guide. The Quran
/// and the duas ship with the app, so they are found without internet.
/// If the answer isn't in the app, a button searches Google instead (only
/// when the user taps it).
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

/// Something that can be found: [key] is normalized text to match against.
class _Entry {
  _Entry({required this.key, required this.build});

  final String key;

  /// [key] without spaces, for words typed without one ("سورةالبقرة").
  late final String compact = key.replaceAll(' ', '');
  final _Result Function(BuildContext context) build;
}

/// One line in the results.
class _Result {
  const _Result({
    required this.title,
    this.subtitle,
    this.icon,
    this.arabicTitle = false,
    required this.onTap,
  });

  final String title;
  final IconData? icon;
  final String? subtitle;
  final bool arabicTitle;
  final void Function(BuildContext context) onTap;
}

enum _Group { pages, surahs, verses, duas, athkar, hadith, manasik }

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  /// What can be found, per group. Groups fill in as their data loads.
  final _entries = <_Group, List<_Entry>>{};

  /// Groups opened with "Show all".
  final _expanded = <_Group>{};

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        setState(() {
          _query = value.trim();
          _expanded.clear();
        });
      }
    });
  }

  // ------------------------------------------------------------- loading

  void _put(_Group group, List<_Entry> entries) {
    if (mounted) setState(() => _entries[group] = entries);
  }

  /// Each source loads on its own; one that fails (e.g. no internet for
  /// athkar the first time) is simply left out.
  void _loadAll() {
    _put(_Group.pages, _pages);
    _loadSurahs();
    _loadVerses();
    _loadDuas();
    _loadAthkar();
    _loadHadith();
    _loadManasik();
  }

  Future<void> _loadSurahs() async {
    try {
      final surahs = await QuranRepository().getSurahs();
      _put(_Group.surahs, [
        for (final s in surahs)
          _Entry(
            key: normalizeArabic(
              '${s.number} ${s.englishName} ${s.translation} ${s.arabicName} '
              '${Surah.normalize(s.englishName)} ${Surah.normalize(s.arabicName)}',
            ),
            build: (context) => _Result(
              title: context.isArabic
                  ? 'سورة ${s.arabicName}'
                  : '${s.number}. ${s.englishName}',
              subtitle: context.isArabic ? s.metaFor(true) : s.translation,
              onTap: (context) => context.go('/quran/surah/${s.number}'),
            ),
          ),
      ]);
    } catch (_) {}
  }

  Future<void> _loadVerses() async {
    try {
      final verses = await QuranIndex.verses();
      final surahs = await QuranRepository().getSurahs();
      _put(_Group.verses, [
        for (final v in verses)
          _Entry(
            key: v.searchKey,
            build: (context) {
              final s = surahs[v.surah - 1];
              return _Result(
                title: v.arabic,
                arabicTitle: true,
                subtitle: context.isArabic
                    ? 'سورة ${s.arabicName} · ${context.n(v.ayah)}'
                    : '${s.englishName} ${v.surah}:${v.ayah} · ${v.english}',
                onTap: (context) =>
                    context.go('/quran/surah/${v.surah}?page=${v.page}'),
              );
            },
          ),
      ]);
    } catch (_) {}
  }

  Future<void> _loadDuas() async {
    try {
      final book = await DuaBook.load();
      _put(_Group.duas, [
        for (final d in book.quran)
          _Entry(
            key: d.searchKey,
            build: (context) => _Result(
              title: context.isArabic ? d.arabic : d.english,
              arabicTitle: context.isArabic,
              subtitle: context.tr(
                '${d.surahEn} ${d.surah}:${d.verses}',
                'سورة ${d.surahAr}: ${context.n(d.verses)}',
              ),
              onTap: (context) => _showText(
                context,
                arabic: d.arabic,
                english: d.english,
                source: context.tr(
                  '${d.surahEn} ${d.surah}:${d.verses}',
                  'سورة ${d.surahAr}: ${context.n(d.verses)}',
                ),
              ),
            ),
          ),
        for (final d in book.hadith)
          _Entry(
            key: d.searchKey,
            build: (context) {
              final source = d.isBukhari
                  ? context.tr(
                      'Sahih al-Bukhari ${d.number}',
                      'رواه البخاري (${context.n(d.number)})',
                    )
                  : context.tr(
                      'Sahih Muslim ${d.number}',
                      'رواه مسلم (${context.n(d.number)})',
                    );
              return _Result(
                title: context.isArabic ? d.arabic : d.english,
                arabicTitle: context.isArabic,
                subtitle: source,
                onTap: (context) => _showText(
                  context,
                  arabic: d.arabic,
                  english: d.english,
                  source: source,
                ),
              );
            },
          ),
      ]);
    } catch (_) {}
  }

  Future<void> _loadAthkar() async {
    try {
      final all = await AthkarRepository.instance.loadAll();
      _put(_Group.athkar, [
        for (final entry in all.entries)
          for (final d in entry.value)
            _Entry(
              key: normalizeArabic(
                '${d.text} ${d.source ?? ''} ${d.virtue ?? ''}',
              ),
              build: (context) => _Result(
                title: d.text,
                arabicTitle: true,
                subtitle: context.tr(
                  entry.key == AthkarSet.morning
                      ? 'Morning athkar'
                      : 'Evening athkar',
                  entry.key.arabic,
                ),
                onTap: (context) => _showText(
                  context,
                  arabic: d.text,
                  source: [
                    entry.key.arabic,
                    if (d.source != null) d.source!,
                  ].join(' · '),
                  route: '/athkar',
                  routeLabel: context.tr('Open the athkar', 'افتح الأذكار'),
                ),
              ),
            ),
      ]);
    } catch (_) {}
  }

  Future<void> _loadHadith() async {
    final entries = <_Entry>[];
    for (final book in [HadithBook.nawawi, HadithBook.qudsi]) {
      try {
        final collection = await HadithRepository.instance.load(book);
        for (final h in collection.hadiths) {
          entries.add(
            _Entry(
              key: h.searchKey,
              build: (context) {
                final source =
                    '${book.titleFor(context.isArabic)} · ${context.digits(h.number)}';
                return _Result(
                  title: h.text,
                  arabicTitle: true,
                  subtitle: source,
                  onTap: (context) => _showText(
                    context,
                    arabic: h.text,
                    source: source,
                    route: '/hadith',
                    routeLabel: context.tr('Open the hadith', 'افتح الحديث'),
                  ),
                );
              },
            ),
          );
        }
      } catch (_) {}
    }
    _put(_Group.hadith, entries);
  }

  Future<void> _loadManasik() async {
    try {
      final book = await ManasikBook.load();
      final steps = [for (final g in book.guides) ...g.steps, ...book.info];
      _put(_Group.manasik, [
        for (final s in steps)
          _Entry(
            key: normalizeArabic(
              '${s.titleAr} ${s.titleEn} ${s.pointsAr.join(' ')} ${s.pointsEn.join(' ')}',
            ),
            build: (context) => _Result(
              title: context.isArabic ? s.titleAr : s.titleEn,
              subtitle: context.tr('Hajj & Umrah', 'الحج والعمرة'),
              onTap: (context) => context.go('/tools/manasik'),
            ),
          ),
      ]);
    } catch (_) {}
  }

  /// The app's pages, with words people may type for them.
  static final _pages = <_Entry>[
    _page(
      '/quran',
      Icons.menu_book_rounded,
      'Quran',
      'القرآن',
      'quran mushaf read surah قران مصحف قراءة',
    ),
    _page(
      '/quran/player',
      Icons.headphones_rounded,
      'Listen to the Quran',
      'الاستماع للقرآن',
      'listen audio reciter player recitation استماع صوت قارئ تلاوة',
    ),
    _page(
      '/prayer',
      Icons.access_time_rounded,
      'Prayer times',
      'مواقيت الصلاة',
      'prayer times adhan salah salat fajr dhuhr asr maghrib isha صلاة اذان مواقيت فجر ظهر عصر مغرب عشاء',
    ),
    _page(
      '/tools/qibla',
      Icons.explore_rounded,
      'Qibla',
      'القبلة',
      'qibla direction compass kaaba قبلة اتجاه بوصلة كعبة',
    ),
    _page(
      '/athkar',
      Icons.wb_sunny_rounded,
      'Athkar',
      'الأذكار',
      'athkar azkar adhkar dhikr morning evening اذكار ذكر صباح مساء',
    ),
    _page(
      '/hadith',
      Icons.article_rounded,
      'Hadith',
      'الحديث',
      'hadith bukhari muslim nawawi qudsi حديث احاديث بخاري مسلم نووية قدسي',
    ),
    _page(
      '/khatma',
      Icons.auto_stories_rounded,
      'Khatma',
      'الختمة',
      'khatma khatmah finish complete ختمة ختم',
    ),
    _page(
      '/hifz',
      Icons.school_rounded,
      'Hifz',
      'الحفظ',
      'hifz memorize memorise memorization حفظ تحفيظ',
    ),
    _page(
      '/dua',
      Icons.volunteer_activism_rounded,
      'Dua',
      'الأدعية',
      'dua duaa supplication دعاء ادعية',
    ),
    _page(
      '/companion',
      Icons.emoji_people_rounded,
      'Companion',
      'الرفيق',
      'companion coins رفيق عملات',
    ),
    _page(
      '/bookmarks',
      Icons.bookmark_rounded,
      'Bookmarks',
      'المحفوظات',
      'bookmarks saved علامات محفوظات حفظ',
    ),
    _page(
      '/settings',
      Icons.tune_rounded,
      'Settings',
      'الإعدادات',
      'settings language theme dark font notifications adhan sound اعدادات لغة خط اشعارات تنبيهات',
    ),
    _page('/tools', Icons.grid_view_rounded, 'Tools', 'الأدوات', 'tools ادوات'),
    _page(
      '/settings/credits',
      Icons.volunteer_activism_rounded,
      'Credits & sources',
      'المصادر والشكر',
      'credits sources about licence license مصادر شكر حول ترخيص',
    ),
    _page(
      '/settings',
      Icons.tour_rounded,
      'App tour',
      'جولة في التطبيق',
      'tour tutorial help guide جولة شرح مساعدة دليل',
    ),
    _page(
      '/tools/tasbeeh',
      Icons.touch_app_rounded,
      'Tasbeeh button',
      'زر التسبيح',
      'tasbeeh counter floating button tasbih تسبيح سبحة عداد زر',
    ),
    _page(
      '/tools/calendar',
      Icons.calendar_month_rounded,
      'Hijri calendar',
      'التقويم الهجري',
      'calendar hijri date ramadan تقويم هجري تاريخ رمضان',
    ),
    _page(
      '/tools/zakat',
      Icons.calculate_rounded,
      'Zakat calculator',
      'حاسبة الزكاة',
      'zakat zakah calculator زكاة حاسبة',
    ),
    _page(
      '/tools/manasik',
      Icons.mosque_rounded,
      'Hajj & Umrah',
      'الحج والعمرة',
      'hajj umrah manasik حج عمرة مناسك',
    ),
  ];

  static _Entry _page(
    String route,
    IconData icon,
    String en,
    String ar,
    String words,
  ) => _Entry(
    key: normalizeArabic('$en $ar $words'),
    build: (context) => _Result(
      title: context.tr(en, ar),
      icon: icon,
      onTap: (context) => context.go(route),
    ),
  );

  // ------------------------------------------------------------- matching

  /// Words people add that the entries don't have: "سورة البقرة", "surah
  /// al-baqara", "ayat al-kursi". They are left out of the match (unless
  /// nothing else was typed).
  static const _filler = {
    'سوره', 'سورت', 'surah', 'sura', 'surat', 'soorah', 'سور',
  };

  /// "سورهالبقره" -> "البقره", "surahbaqara" -> "baqara": the filler word
  /// typed stuck to the name. Longest first, so "surah" isn't cut as "sura".
  static const _fillerPrefixes = ['soorah', 'surah', 'surat', 'sura', 'سوره', 'سورت'];

  static String _withoutFiller(String w) {
    for (final f in _fillerPrefixes) {
      if (w.startsWith(f) && w.length - f.length >= 3) return w.substring(f.length);
    }
    return w;
  }

  List<_Entry> _matches(_Group group) {
    // Arabic-Indic digits (٢) count as numbers too
    final query = _query.replaceAllMapped(
      RegExp('[٠-٩]'),
      (m) => '${m[0]!.codeUnitAt(0) - 0x0660}',
    );
    final all = normalizeArabic(query)
        .replaceAll(RegExp(r'[-_.,،:؛]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (all.isEmpty) return const [];
    final kept = [
      for (final w in all)
        if (!_filler.contains(w)) _withoutFiller(w),
    ];
    final words = kept.isEmpty ? all : kept;
    final number = int.tryParse(words.join(' '));
    // a word fits if it is in the entry, also with the entry's spaces left
    // out (typed without a space); an English word ending in "h" also fits
    // without it ("baqarah" -> "baqara", "fatihah" -> "fatiha")
    bool inEntry(_Entry e, String w) => e.key.contains(w) || e.compact.contains(w);
    bool has(_Entry e, String w) =>
        inEntry(e, w) ||
        (w.length > 4 && w.endsWith('h') && inEntry(e, w.substring(0, w.length - 1)));
    // a page shows if any real word fits ("zakat gold price" -> Zakat
    // calculator); everything else needs all the words
    final pageWords = words.where((w) => w.length >= 3).toList();
    bool fits(_Entry e) => switch (group) {
          _Group.surahs when number != null => e.key.startsWith('$number '),
          _Group.pages => words.every((w) => has(e, w)) ||
              pageWords.any((w) => has(e, w)),
          _ => words.every((w) => has(e, w)),
        };
    return [
      for (final e in _entries[group] ?? const <_Entry>[])
        if (fits(e)) e,
    ];
  }

  Future<void> _google() async {
    final url = Uri.https('www.google.com', '/search', {'q': _query});
    final ok = await launchUrl(
      url,
      mode: LaunchMode.externalApplication,
    ).catchError((_) => false);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Could not open the browser', 'تعذّر فتح المتصفح'),
          ),
        ),
      );
    }
  }

  // ------------------------------------------------------------- building

  String _groupTitle(BuildContext context, _Group g) => switch (g) {
    _Group.pages => context.tr('In the app', 'في التطبيق'),
    _Group.surahs => context.tr('Surahs', 'السور'),
    _Group.verses => context.tr('Verses', 'الآيات'),
    _Group.duas => context.tr('Duas', 'الأدعية'),
    _Group.athkar => context.tr('Athkar', 'الأذكار'),
    _Group.hadith => context.tr('Hadith', 'الأحاديث'),
    _Group.manasik => context.tr('Hajj & Umrah', 'الحج والعمرة'),
  };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final children = <Widget>[];
    var found = 0;

    if (_query.isNotEmpty) {
      for (final g in _Group.values) {
        final matches = _matches(g);
        if (matches.isEmpty) continue;
        found += matches.length;
        final limit = _expanded.contains(g)
            ? matches.length
            : (g == _Group.verses ? 5 : 3);
        children.add(
          _GroupHeader(title: _groupTitle(context, g), count: matches.length),
        );
        for (final e in matches.take(limit)) {
          children.add(_ResultTile(result: e.build(context)));
        }
        if (matches.length > limit) {
          children.add(
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => setState(() => _expanded.add(g)),
                child: Text(
                  context.tr(
                    'Show all ${matches.length}',
                    'عرض الكل (${context.n(matches.length)})',
                  ),
                ),
              ),
            ),
          );
        }
        children.add(const SizedBox(height: 8));
      }
      if (found == 0) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              context.tr(
                'Nothing found in the app.',
                'لم نجد نتائج في التطبيق.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted),
            ),
          ),
        );
      }
      // the answer may not be in the app: Google, only if the user taps
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: _GoogleButton(
            query: _query,
            highlighted: found == 0,
            onTap: _google,
          ),
        ),
      );
    } else {
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 12),
          child: Text(
            context.tr(
              'Search the Quran, duas, athkar, hadith and the app\'s pages. Works without internet.',
              'ابحث في القرآن والأدعية والأذكار والأحاديث وصفحات التطبيق. يعمل بدون إنترنت.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(color: p.muted, height: 1.5),
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 16, 8),
          child: Row(
            children: [
              IconButton(
                tooltip: context.tr('Back', 'رجوع'),
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/'),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _SearchField(
                  controller: _controller,
                  onChanged: _onChanged,
                  autofocus: true,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: children,
          ),
        ),
      ],
    );
  }
}

/// A dua, dhikr or hadith in full, with its source, a copy button and,
/// when it has a page, a button to open it.
void _showText(
  BuildContext context, {
  required String arabic,
  String? english,
  required String source,
  String? route,
  String? routeLabel,
}) {
  final p = context.palette;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (sheet, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Text(
            arabic,
            textDirection: TextDirection.rtl,
            style: AppTheme.arabic(size: 21, height: 1.9),
          ),
          if (english != null && english.isNotEmpty && !context.isArabic) ...[
            const SizedBox(height: 12),
            Text(english, style: const TextStyle(fontSize: 15, height: 1.6)),
          ],
          const SizedBox(height: 12),
          Text(
            source,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: p.muted,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: Text(context.tr('Copy', 'نسخ')),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: '$arabic\n\n$source'));
                  Navigator.of(sheet).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(context.tr('Copied', 'تم النسخ'))),
                  );
                },
              ),
              if (route != null) ...[
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: () {
                    Navigator.of(sheet).pop();
                    context.go(route);
                  },
                  child: Text(routeLabel ?? context.tr('Open', 'فتح')),
                ),
              ],
            ],
          ),
        ],
      ),
    ),
  );
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.onChanged,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, color: p.muted),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: autofocus,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: context.tr('Search the app', 'ابحث في التطبيق'),
                hintStyle: TextStyle(color: p.muted),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isCollapsed: true,
              ),
              style: const TextStyle(fontSize: 15),
            ),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.text.isEmpty
                ? const SizedBox.shrink()
                : GestureDetector(
                    onTap: () {
                      controller.clear();
                      onChanged('');
                    },
                    child: Icon(Icons.close_rounded, color: p.muted, size: 20),
                  ),
          ),
        ],
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Text(
        '$title · ${context.n(count)}',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: p.muted,
        ),
      ),
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({required this.result});

  final _Result result;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: p.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => result.onTap(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: result.icon != null
                ? Row(
                    children: [
                      Icon(
                        result.icon,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          result.title,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: p.muted),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        result.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textDirection: result.arabicTitle
                            ? TextDirection.rtl
                            : null,
                        style: result.arabicTitle
                            ? AppTheme.arabic(size: 18, height: 1.8)
                            : const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                      ),
                      if (result.subtitle != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          result.subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: p.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _GoogleButton extends StatelessWidget {
  const _GoogleButton({
    required this.query,
    required this.highlighted,
    required this.onTap,
  });

  final String query;
  final bool highlighted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = context.tr(
      'Search Google for "$query"',
      'ابحث في جوجل عن "$query"',
    );
    final icon = const Icon(Icons.travel_explore_rounded);
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(50)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return highlighted
        ? FilledButton.icon(
            onPressed: onTap,
            style: style,
            icon: icon,
            label: text,
          )
        : OutlinedButton.icon(
            onPressed: onTap,
            style: style,
            icon: icon,
            label: text,
          );
  }
}
