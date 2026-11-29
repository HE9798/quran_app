import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../../core/settings/tr.dart';
import '../../../core/theme/app_palette.dart';
import '../data/surah.dart';
import 'mushaf_pages.dart';

/// One page of a printed Madani mushaf, as the page image (frame, top bar,
/// hizb markers and all). Tapping a verse selects it (the reader then opens
/// the tafsir/translation panel), like in the text view; the selected and the
/// recited verse are highlighted. At night the page is inverted (dark paper,
/// light text); the tajweed mushaf keeps its colours, as they are the rules.
///
/// Pinch (or double-tap) to zoom: the page stays zoomed, also on the next
/// pages, until it is zoomed out. On the tajweed mushaf, tapping the colour
/// key under the page opens it in a readable size.
///
/// Until the page's image is on the phone (page-by-page download without
/// internet), [fallback] is shown instead: the same page in the text view.
class MushafPrintedPage extends StatefulWidget {
  const MushafPrintedPage({
    super.key,
    required this.edition,
    required this.page,
    required this.surah,
    required this.selected,
    required this.playing,
    required this.onSelect,
    required this.onOtherSurah,
    required this.names,
    required this.bottomPadding,
    required this.fallback,
    required this.zoom,
    required this.zoomed,
  });

  final MushafEdition edition;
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

  /// The zoom, shared by the reader's pages.
  final TransformationController zoom;

  /// The page is zoomed in: one finger moves the page (instead of turning it).
  final bool zoomed;

  @override
  State<MushafPrintedPage> createState() => _MushafPrintedPageState();
}

class _MushafPrintedPageState extends State<MushafPrintedPage> {
  final _pages = MushafPages.instance;
  bool _failed = false;

  /// Inverts the page (white paper -> near black, black ink -> near white).
  static const _invert = ColorFilter.matrix([
    -0.87, 0, 0, 0, 236, //
    0, -0.87, 0, 0, 236, //
    0, 0, -0.87, 0, 236, //
    0, 0, 0, 1, 0, //
  ]);

  /// Inverts the page's brightness but keeps its colours (for the tajweed
  /// mushaf at night: the colours are the tajweed rules). It is [_invert]
  /// followed by a 180° hue rotation, which turns the inverted colours back
  /// (red stays red, green stays green).
  static const _invertKeepHue = ColorFilter.matrix([
    0.4994, -1.2441, -0.1253, 0, 236, //
    -0.3706, -0.3741, -0.1253, 0, 236, //
    -0.3706, -1.2441, 0.7447, 0, 236, //
    0, 0, 0, 1, 0, //
  ]);

  MushafEdition get _edition => widget.edition;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    final page = widget.page;
    if (_pages.isReady(_edition, page)) {
      if (page < MushafPages.pageCount) _pages.prepare(_edition, page + 1);
      return;
    }
    final ok = await _pages.prepare(_edition, page);
    if (mounted) setState(() => _failed = !ok);
    // get the next page ready too, so turning the page doesn't wait
    if (ok && page < MushafPages.pageCount) _pages.prepare(_edition, page + 1);
  }

  @override
  Widget build(BuildContext context) {
    if (!_pages.isReady(_edition, widget.page)) {
      return Stack(
        children: [
          Positioned.fill(child: widget.fallback),
          Positioned(
            top: 4,
            left: 0,
            right: 0,
            child: Center(
              child: _StatusChip(
                edition: _edition,
                failed: _failed,
                onRetry: () {
                  setState(() => _failed = false);
                  _prepare();
                },
              ),
            ),
          ),
        ],
      );
    }
    return FutureBuilder<List<List<MushafVerseBox>>>(
      future: MushafPages.boxes(_edition),
      builder: (context, snap) {
        final boxes = snap.data?[widget.page - 1] ?? const <MushafVerseBox>[];
        return LayoutBuilder(
          builder: (context, c) {
            // the whole page fits on the screen, as wide as it can be
            final ratio = _edition.height / _edition.width;
            var width = c.maxWidth;
            var height = width * ratio;
            if (height > c.maxHeight) {
              height = c.maxHeight;
              width = height / ratio;
            }
            final origin = Offset((c.maxWidth - width) / 2, (c.maxHeight - height) / 2);
            return SingleChildScrollView(
              padding: EdgeInsets.only(bottom: widget.bottomPadding),
              child: SizedBox(
                height: c.maxHeight,
                child: InteractiveViewer(
                  transformationController: widget.zoom,
                  minScale: 1,
                  maxScale: 4,
                  panEnabled: widget.zoomed,
                  child: SizedBox(
                    width: c.maxWidth,
                    height: c.maxHeight,
                    child: Center(
                      child: SizedBox(
                        width: width,
                        height: height,
                        child: _page(context, boxes, width / _edition.width, origin),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Offset? _doubleTapAt;

  /// Double tap: zoom in there, or back out.
  void _toggleZoom() {
    final at = _doubleTapAt;
    if (widget.zoomed || at == null) {
      widget.zoom.value = Matrix4.identity();
      return;
    }
    const s = 2.5;
    widget.zoom.value = Matrix4.identity()
      ..translateByDouble(-at.dx * (s - 1), -at.dy * (s - 1), 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  Widget _page(BuildContext context, List<MushafVerseBox> boxes, double scale, Offset origin) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget image = Image.file(
      _pages.file(_edition, widget.page),
      fit: BoxFit.fill,
      filterQuality: FilterQuality.high,
      gaplessPlayback: true,
    );
    if (dark) {
      image = ColorFiltered(
        colorFilter: _edition == MushafEdition.tajweed ? _invertKeepHue : _invert,
        child: image,
      );
    }

    final lit = <Rect>[
      for (final b in boxes)
        if (b.surah == widget.surah && (b.ayah == widget.selected || b.ayah == widget.playing))
          ...b.rects,
    ];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTapDown: (d) => _doubleTapAt = d.localPosition + origin,
      onDoubleTap: _toggleZoom,
      onTapUp: (d) {
        final point = d.localPosition / scale;
        // the colour key under the text
        final key = _edition.keyTop;
        if (key != null && widget.page > 2 && point.dy > key) {
          showTajweedKey(context);
          return;
        }
        for (final b in boxes) {
          if (!b.contains(point)) continue;
          b.surah == widget.surah ? widget.onSelect(b.ayah) : widget.onOtherSurah(b.surah);
          return;
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          image,
          CustomPaint(
            painter: _HighlightPainter(
              rects: lit,
              scale: scale,
              color: dark ? const Color(0x40C9A24A) : const Color(0x382F8BD0),
            ),
          ),
        ],
      ),
    );
  }
}

class _HighlightPainter extends CustomPainter {
  const _HighlightPainter({required this.rects, required this.scale, required this.color});

  final List<Rect> rects;
  final double scale;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final r in rects) {
      canvas.drawRect(
        Rect.fromLTRB(r.left * scale, r.top * scale, r.right * scale, r.bottom * scale),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HighlightPainter old) =>
      old.color != color || old.scale != scale || !listEquals(old.rects, rects);
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.edition, required this.failed, required this.onRetry});

  final MushafEdition edition;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final allowed = MushafPages.instance.downloadOf(edition) != null;
    final text = failed
        ? (!allowed
            ? context.tr('Mushaf not downloaded · showing text', 'المصحف غير محمّل · يُعرض النص')
            : context.tr('No internet · showing text · tap to retry',
                'لا يوجد اتصال · يُعرض النص · اضغط للمحاولة'))
        : context.tr('Loading the mushaf page…', 'جارٍ تحميل صفحة المصحف…');
    return Material(
      color: p.surface,
      shape: StadiumBorder(side: BorderSide(color: p.border)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: failed && allowed ? onRetry : null,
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

// ------------------------------------------------------- choosing the view

/// Name of a reading view (null = the text view).
String readingViewName(BuildContext context, MushafEdition? e) => switch (e) {
      null => context.tr('Text', 'نص'),
      MushafEdition.hafs => context.tr('Mushaf', 'المصحف'),
      MushafEdition.tajweed => context.tr('Tajweed mushaf', 'مصحف التجويد'),
    };

IconData readingViewIcon(MushafEdition? e) => switch (e) {
      null => Icons.notes_rounded,
      MushafEdition.hafs => Icons.auto_stories_rounded,
      MushafEdition.tajweed => Icons.palette_outlined,
    };

/// Asked the first time a mushaf is chosen.
Future<MushafDownload?> askMushafDownload(BuildContext context, MushafEdition e) {
  final size = context.tr('About ${e.sizeMb} MB', 'حوالي ${toArabicDigits('${e.sizeMb}')} ميجابايت');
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
        title: Text(e == MushafEdition.tajweed
            ? context.tr('Download the tajweed mushaf', 'تحميل مصحف التجويد')
            : context.tr('Download the mushaf', 'تحميل المصحف')),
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
              context.tr('$size, takes a minute or two on Wi-Fi. Then everything works offline.',
                  '$size، يستغرق دقيقة أو دقيقتين على الواي فاي. ثم يعمل كله بدون إنترنت.'),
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

/// Switches the reader to [e] (null = the text view). The first time a
/// mushaf is chosen, asks how to download it. False if the user cancelled.
Future<bool> setReadingView(BuildContext context, MushafEdition? e) async {
  final pages = MushafPages.instance;
  if (e == null) {
    await pages.setView(false);
    return true;
  }
  if (pages.downloadOf(e) == null) {
    final choice = await askMushafDownload(context, e);
    if (choice == null) return false;
    await pages.setDownload(e, choice);
  }
  await pages.setEdition(e);
  await pages.setView(true);
  return true;
}

/// The reader's top-bar button: shows the current view and opens a menu to
/// choose Text, Mushaf or Tajweed mushaf.
class ReadingViewMenu extends StatelessWidget {
  const ReadingViewMenu({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: MushafPages.instance,
      builder: (context, _) {
        final current = MushafPages.instance.shown;
        // (an int, not the edition: PopupMenuButton treats a null value as
        // "nothing chosen")
        return PopupMenuButton<int>(
          tooltip: context.tr('Reading view', 'طريقة العرض'),
          position: PopupMenuPosition.under,
          onSelected: (i) => setReadingView(context, i < 0 ? null : MushafEdition.values[i]),
          itemBuilder: (context) => [
            for (final e in <MushafEdition?>[null, ...MushafEdition.values])
              PopupMenuItem<int>(
                value: e?.index ?? -1,
                child: Row(
                  children: [
                    Icon(readingViewIcon(e), size: 20),
                    const SizedBox(width: 12),
                    Expanded(child: Text(readingViewName(context, e))),
                    if (e == current) Icon(Icons.check_rounded, size: 20, color: scheme.primary),
                  ],
                ),
              ),
          ],
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: p.surface,
              shape: BoxShape.circle,
              border: Border.all(color: p.border),
            ),
            child: Icon(readingViewIcon(current), size: 22, color: scheme.onSurface),
          ),
        );
      },
    );
  }
}

/// Thin progress line while the mushaf being read downloads.
class MushafDownloadBar extends StatelessWidget {
  const MushafDownloadBar({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ListenableBuilder(
      listenable: MushafPages.instance,
      builder: (context, _) {
        final f = MushafPages.instance;
        final e = f.shown;
        if (e == null || !f.downloadingAll(e)) return const SizedBox.shrink();
        final done = f.downloaded(e);
        const total = MushafPages.pageCount;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
          child: Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: done / total,
                    minHeight: 4,
                    backgroundColor: p.border,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                context.tr('${readingViewName(context, e)} $done/$total',
                    '${readingViewName(context, e)} ${context.n(done)}/${context.n(total)}'),
                style: TextStyle(fontSize: 11, color: p.muted),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Settings: Text, Mushaf or Tajweed mushaf in the reader, and the download
/// of the chosen mushaf.
class MushafSettingsTile extends StatelessWidget {
  const MushafSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ListenableBuilder(
      listenable: MushafPages.instance,
      builder: (context, _) {
        final f = MushafPages.instance;
        final e = f.shown;
        const total = MushafPages.pageCount;
        String status = '';
        if (e != null) {
          final done = f.downloaded(e);
          if (f.downloadingAll(e)) {
            status = context.tr('Downloading: $done of $total pages',
                'جارٍ التحميل: ${context.n(done)} من ${context.n(total)} صفحة');
          } else if (f.complete(e)) {
            status = context.tr('The whole mushaf is downloaded and works offline.',
                'المصحف كامل محمّل ويعمل بدون إنترنت.');
          } else {
            status = context.tr('$done of $total pages downloaded',
                'تم تحميل ${context.n(done)} من ${context.n(total)} صفحة');
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                for (final v in <MushafEdition?>[null, ...MushafEdition.values])
                  ButtonSegment(
                    value: v?.index ?? -1,
                    icon: Icon(readingViewIcon(v)),
                    label: Text(
                      v == MushafEdition.tajweed
                          ? context.tr('Tajweed', 'التجويد')
                          : readingViewName(context, v),
                    ),
                  ),
              ],
              selected: {e?.index ?? -1},
              onSelectionChanged: (s) {
                final i = s.first;
                setReadingView(context, i < 0 ? null : MushafEdition.values[i]);
              },
            ),
            const SizedBox(height: 6),
            Text(
              context.tr(
                  'Mushaf shows the pages of the printed Madani mushaf; Tajweed shows them with the tajweed rules in colour.',
                  'المصحف يعرض صفحات مصحف المدينة المطبوع، والتجويد يعرضها بألوان أحكام التجويد.'),
              style: TextStyle(fontSize: 12, color: p.muted),
            ),
            if (e != null) ...[
              const SizedBox(height: 10),
              Text(status, style: TextStyle(fontSize: 13, color: p.muted)),
              if (f.downloadingAll(e)) ...[
                const SizedBox(height: 6),
                LinearProgressIndicator(value: f.downloaded(e) / total, minHeight: 4),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: () => f.cancelDownload(e),
                    child: Text(context.tr('Stop', 'إيقاف')),
                  ),
                ),
              ] else if (!f.complete(e))
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    icon: const Icon(Icons.download_for_offline_rounded),
                    label: Text(context.tr('Download the whole mushaf (about ${e.sizeMb} MB)',
                        'تحميل المصحف كاملًا (حوالي ${toArabicDigits('${e.sizeMb}')} ميجابايت)')),
                    onPressed: () => f.setDownload(e, MushafDownload.all),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

/// The colour key of the tajweed mushaf (Dar al-Ma'arifah), as printed under
/// each page, in a readable size. Colours taken from the page images.
const _tajweedKey = <(Color, String, String)>[
  (Color(0xFF8B1A1A), 'مدّ ٦ حركات لزومًا', 'Madd: 6 counts, necessary'),
  (Color(0xFFDD5919), 'مدّ ٢ أو ٤ أو ٦ جوازًا', 'Madd: 2, 4 or 6 counts, permissible'),
  (Color(0xFFEB2B2F), 'مدّ واجب ٤ أو ٥ حركات', 'Madd: 4 or 5 counts, obligatory'),
  (Color(0xFFF4AA8A), 'مدّ حركتان', 'Madd: 2 counts'),
  (Color(0xFF14A019), 'إخفاء، ومواقع الغنّة (حركتان)', 'Ikhfa (hiding) and ghunna (nasal sound): 2 counts'),
  (Color(0xFF9A9A9A), 'إدغام، وما لا يُلفظ', 'Idgham (merging) and letters not pronounced'),
  (Color(0xFF0B2F55), 'تفخيم الراء', 'Heavy Ra (tafkheem)'),
  (Color(0xFF39ADDD), 'قلقلة', 'Qalqala (echoing sound)'),
];

Future<void> showTajweedKey(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final p = context.palette;
      final arabic = context.isArabic;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr('Tajweed colours', 'ألوان التجويد'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              for (final (color, ar, en) in _tajweedKey)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(color: p.border),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              arabic ? ar : en,
                              textDirection: arabic ? TextDirection.rtl : TextDirection.ltr,
                              style: const TextStyle(fontSize: 16),
                            ),
                            if (!arabic)
                              Text(
                                ar,
                                textDirection: TextDirection.rtl,
                                style: TextStyle(fontSize: 13, color: p.muted),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
