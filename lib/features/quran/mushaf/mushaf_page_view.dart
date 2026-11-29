import 'package:material_ui/material_ui.dart';

import '../../../core/settings/tr.dart';
import '../../../core/theme/app_palette.dart';
import '../../../core/theme/app_theme.dart';
import '../data/surah.dart';
import 'mushaf_fonts.dart';
import 'mushaf_layout.dart';

/// One printed page of the Madani mushaf: its 15 lines exactly as in the
/// print, drawn with the page's own font, so it stays sharp and follows the
/// app's light/dark colours. Tapping a verse selects it (the reader then
/// opens the tafsir/translation panel), like in the text view.
///
/// Until the page's font is on the phone (page-by-page download without
/// internet), [fallback] is shown instead: the same page in the text view.
class MushafPrintedPage extends StatefulWidget {
  const MushafPrintedPage({
    super.key,
    required this.page,
    required this.surah,
    required this.selected,
    required this.playing,
    required this.onSelect,
    required this.onOtherSurah,
    required this.names,
    required this.bottomPadding,
    required this.fallback,
  });

  final int page;

  /// The surah open in the reader: its verses can be selected.
  final int surah;
  final int? selected;
  final int? playing;
  final void Function(int ayah) onSelect;

  /// A verse of another surah on the same page was tapped.
  final void Function(int surah) onOtherSurah;
  final Map<int, Surah> names;
  final double bottomPadding;
  final Widget fallback;

  @override
  State<MushafPrintedPage> createState() => _MushafPrintedPageState();
}

class _MushafPrintedPageState extends State<MushafPrintedPage> {
  final _fonts = MushafFonts.instance;
  bool _failed = false;

  /// font size per page and width, measured once
  static final _sizes = <String, double>{};

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    if (_fonts.isReady(widget.page)) {
      if (widget.page < MushafLayout.pageCount) _fonts.prepare(widget.page + 1);
      return;
    }
    final ok = await _fonts.prepare(widget.page);
    if (mounted) setState(() => _failed = !ok);
    // get the next page ready too, so turning the page doesn't wait
    if (ok && widget.page < MushafLayout.pageCount) _fonts.prepare(widget.page + 1);
  }

  @override
  Widget build(BuildContext context) {
    if (!_fonts.isReady(widget.page)) {
      return Stack(
        children: [
          Positioned.fill(child: widget.fallback),
          Positioned(
            top: 4,
            left: 0,
            right: 0,
            child: Center(child: _StatusChip(failed: _failed, onRetry: () {
              setState(() => _failed = false);
              _prepare();
            })),
          ),
        ],
      );
    }
    return FutureBuilder<List<List<MushafLine>>>(
      future: MushafLayout.pages(),
      builder: (context, snap) {
        final pages = snap.data;
        if (pages == null) return widget.fallback;
        return LayoutBuilder(
          builder: (context, c) => SingleChildScrollView(
            padding: EdgeInsets.only(bottom: widget.bottomPadding),
            child: SizedBox(
              height: c.maxHeight,
              child: _page(context, pages[widget.page - 1], c.maxWidth, c.maxHeight),
            ),
          ),
        );
      },
    );
  }

  Widget _page(BuildContext context, List<MushafLine> lines, double maxWidth, double maxHeight) {
    final p = context.palette;
    final scheme = Theme.of(context).colorScheme;
    final family = MushafFonts.family(widget.page);
    final width = maxWidth - 24;
    const numberHeight = 30.0;
    final opening = widget.page <= 2; // al-Fatiha and the start of al-Baqara
    final rows = opening ? 11 : 15;
    final lineHeight = (maxHeight - numberHeight - 8) / rows;

    // one size for the whole page: the widest line fills the width
    final key = '${widget.page}-${width.round()}-${lineHeight.round()}';
    final fontSize = _sizes.putIfAbsent(key, () {
      var widest = 0.0;
      for (final line in lines) {
        if (line.kind != MushafLineKind.words) continue;
        widest = widest < _natural(line, family, 100) ? _natural(line, family, 100) : widest;
      }
      final byWidth = widest == 0 ? 30.0 : width * 100 / widest;
      final byHeight = lineHeight * (opening ? 0.55 : 0.62);
      return byWidth < byHeight ? byWidth : byHeight;
    });

    Widget words(MushafLine line) {
      final natural = _natural(line, family, fontSize);
      // full lines are justified like the print; short ones (opening pages,
      // the last line of some surahs) are centred
      final full = !opening && natural > width * 0.8;
      final children = <Widget>[
        for (final w in line.words) _word(context, w, family, fontSize),
      ];
      return SizedBox(
        width: width,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: full ? width : null,
            child: Row(
              mainAxisSize: full ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: full ? MainAxisAlignment.spaceBetween : MainAxisAlignment.center,
              children: full
                  ? children
                  : [
                      for (var i = 0; i < children.length; i++) ...[
                        if (i > 0) SizedBox(width: fontSize * 0.22),
                        children[i],
                      ],
                    ],
            ),
          ),
        ),
      );
    }

    Widget header(int surah) {
      final name = widget.names[surah]?.arabicName ?? '';
      return Container(
        width: width,
        height: lineHeight * 0.86,
        decoration: BoxDecoration(
          color: p.primarySoft,
          borderRadius: BorderRadius.circular(lineHeight * 0.3),
          border: Border.all(color: scheme.primary.withValues(alpha: 0.6), width: 1.4),
        ),
        alignment: Alignment.center,
        child: Text(
          'سورة $name',
          textDirection: TextDirection.rtl,
          style: AppTheme.arabic(size: lineHeight * 0.46, height: 1.2, color: p.onPrimarySoft),
        ),
      );
    }

    final bismillah = Text(
      'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
      textDirection: TextDirection.rtl,
      style: AppTheme.arabic(size: lineHeight * 0.5, height: 1.2),
    );

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        children: [
          const SizedBox(height: 4),
          Expanded(
            child: Column(
              mainAxisAlignment: opening ? MainAxisAlignment.center : MainAxisAlignment.start,
              children: [
                for (final line in lines)
                  SizedBox(
                    height: lineHeight,
                    child: Center(
                      child: switch (line.kind) {
                        MushafLineKind.words => words(line),
                        MushafLineKind.header => header(line.surah),
                        MushafLineKind.bismillah => bismillah,
                      },
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: numberHeight,
            child: Center(
              child: Text(
                toArabicDigits('${widget.page}'),
                style: AppTheme.arabic(size: 15, height: 1.2, color: p.muted),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _word(BuildContext context, MushafWord w, String family, double fontSize) {
    final p = context.palette;
    final mine = w.surah == widget.surah;
    final lit = mine && (w.ayah == widget.selected || w.ayah == widget.playing);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => mine ? widget.onSelect(w.ayah) : widget.onOtherSurah(w.surah),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: fontSize * 0.04),
        decoration: lit
            ? BoxDecoration(color: p.primarySoft, borderRadius: BorderRadius.circular(4))
            : null,
        child: Text(
          w.glyph,
          textDirection: TextDirection.rtl,
          style: TextStyle(
            fontFamily: family,
            fontSize: fontSize,
            height: 1.35,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    );
  }

  /// Width of a line's words at [fontSize], with the small gaps used for
  /// short lines.
  static final _widths = <String, double>{};
  static double _natural(MushafLine line, String family, double fontSize) {
    final text = line.words.map((w) => w.glyph).join();
    final base = _widths.putIfAbsent('$family|$text', () {
      final painter = TextPainter(
        text: TextSpan(text: text, style: TextStyle(fontFamily: family, fontSize: 100)),
        textDirection: TextDirection.rtl,
      )..layout();
      final w = painter.width;
      painter.dispose();
      return w;
    });
    return base * fontSize / 100 + (line.words.length - 1) * fontSize * 0.22;
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fonts = MushafFonts.instance;
    final text = failed
        ? (fonts.download == null
            ? context.tr('Mushaf not downloaded · showing text', 'المصحف غير محمّل · يُعرض النص')
            : context.tr('No internet · showing text · tap to retry',
                'لا يوجد اتصال · يُعرض النص · اضغط للمحاولة'))
        : context.tr('Loading the mushaf page…', 'جارٍ تحميل صفحة المصحف…');
    return Material(
      color: p.surface,
      shape: StadiumBorder(side: BorderSide(color: p.border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: failed && fonts.download != null ? onRetry : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            text,
            textDirection: context.isArabic ? TextDirection.rtl : TextDirection.ltr,
            style: TextStyle(fontSize: 12, color: p.muted),
          ),
        ),
      ),
    );
  }
}

/// Asked the first time the mushaf view is turned on.
Future<MushafDownload?> askMushafDownload(BuildContext context) {
  return showDialog<MushafDownload>(
    context: context,
    builder: (context) {
      Widget option(MushafDownload value, IconData icon, String title, String subtitle) => ListTile(
            leading: Icon(icon),
            title: Text(title),
            subtitle: Text(subtitle),
            contentPadding: EdgeInsets.zero,
            onTap: () => Navigator.of(context).pop(value),
          );
      return AlertDialog(
        title: Text(context.tr('Download the mushaf', 'تحميل المصحف')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.tr(
              'The printed mushaf pages are downloaded once, then they open without internet.',
              'تُحمَّل صفحات المصحف مرة واحدة، ثم تفتح بدون إنترنت.',
            )),
            const SizedBox(height: 12),
            option(
              MushafDownload.all,
              Icons.download_for_offline_rounded,
              context.tr('The whole mushaf now', 'المصحف كاملًا الآن'),
              context.tr('About 90 MB, takes a minute or two on Wi-Fi. Then everything works offline.',
                  'حوالي ٩٠ ميجابايت، يستغرق دقيقة أو دقيقتين على الواي فاي. ثم يعمل كله بدون إنترنت.'),
            ),
            option(
              MushafDownload.pageByPage,
              Icons.auto_stories_rounded,
              context.tr('Page by page as I read', 'صفحة بصفحة أثناء القراءة'),
              context.tr('Starts right away. New pages need internet the first time.',
                  'يبدأ فورًا. الصفحات الجديدة تحتاج إنترنت أول مرة.'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel', 'إلغاء')),
          ),
        ],
      );
    },
  );
}

/// Turns the mushaf view on or off; the first time, asks how to download.
/// False if the user cancelled.
Future<bool> toggleMushafView(BuildContext context) async {
  final fonts = MushafFonts.instance;
  if (fonts.view) {
    await fonts.setView(false);
    return true;
  }
  if (fonts.download == null) {
    final choice = await askMushafDownload(context);
    if (choice == null) return false;
    await fonts.setDownload(choice);
  }
  await fonts.setView(true);
  return true;
}

/// Thin progress line while the whole mushaf downloads.
class MushafDownloadBar extends StatelessWidget {
  const MushafDownloadBar({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ListenableBuilder(
      listenable: MushafFonts.instance,
      builder: (context, _) {
        final f = MushafFonts.instance;
        if (!f.view || !f.downloadingAll) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
          child: Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: f.downloaded / MushafLayout.pageCount,
                    minHeight: 4,
                    backgroundColor: p.border,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                context.tr('Mushaf ${f.downloaded}/${MushafLayout.pageCount}',
                    'المصحف ${context.n(f.downloaded)}/${context.n(MushafLayout.pageCount)}'),
                style: TextStyle(fontSize: 11, color: p.muted),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Settings: Text or Mushaf view in the reader, and the mushaf download.
class MushafSettingsTile extends StatelessWidget {
  const MushafSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ListenableBuilder(
      listenable: MushafFonts.instance,
      builder: (context, _) {
        final f = MushafFonts.instance;
        final total = MushafLayout.pageCount;
        String status;
        if (f.downloadingAll) {
          status = context.tr('Downloading the mushaf: ${f.downloaded} of $total pages',
              'جارٍ تحميل المصحف: ${context.n(f.downloaded)} من ${context.n(total)} صفحة');
        } else if (f.complete) {
          status = context.tr('The whole mushaf is downloaded and works offline.',
              'المصحف كامل محمّل ويعمل بدون إنترنت.');
        } else {
          status = context.tr('${f.downloaded} of $total pages downloaded',
              'تم تحميل ${context.n(f.downloaded)} من ${context.n(total)} صفحة');
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.notes_rounded),
                  label: Text(context.tr('Text', 'نص')),
                ),
                ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.auto_stories_rounded),
                  label: Text(context.tr('Mushaf', 'المصحف')),
                ),
              ],
              selected: {f.view},
              onSelectionChanged: (v) {
                if (v.first != f.view) toggleMushafView(context);
              },
            ),
            const SizedBox(height: 6),
            Text(
              context.tr('Mushaf shows the pages as in the printed Madani mushaf.',
                  'المصحف يعرض الصفحات كما في مصحف المدينة المطبوع.'),
              style: TextStyle(fontSize: 12, color: p.muted),
            ),
            if (f.view) ...[
              const SizedBox(height: 10),
              Text(status, style: TextStyle(fontSize: 13, color: p.muted)),
              if (f.downloadingAll) ...[
                const SizedBox(height: 6),
                LinearProgressIndicator(value: f.downloaded / total, minHeight: 4),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: f.cancelDownload,
                    child: Text(context.tr('Stop', 'إيقاف')),
                  ),
                ),
              ] else if (!f.complete)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    icon: const Icon(Icons.download_for_offline_rounded),
                    label: Text(context.tr('Download the whole mushaf (about 90 MB)',
                        'تحميل المصحف كاملًا (حوالي ٩٠ ميجابايت)')),
                    onPressed: () => f.setDownload(MushafDownload.all),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}
