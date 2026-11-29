import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../../core/settings/tr.dart';
import '../../../core/theme/app_palette.dart';
import '../data/surah.dart';
import 'mushaf_pages.dart';

/// One page of the printed Madani mushaf, as the page image (frame, top bar,
/// hizb markers and all). Tapping a verse selects it (the reader then opens
/// the tafsir/translation panel), like in the text view; the selected and the
/// recited verse are highlighted. At night the page's colours are inverted.
///
/// Until the page's image is on the phone (page-by-page download without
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
  final _pages = MushafPages.instance;
  bool _failed = false;

  /// Inverts the page (white paper -> near black, black ink -> near white).
  static const _night = ColorFilter.matrix([
    -0.87, 0, 0, 0, 236, //
    0, -0.87, 0, 0, 236, //
    0, 0, -0.87, 0, 236, //
    0, 0, 0, 1, 0, //
  ]);

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    if (_pages.isReady(widget.page)) {
      if (widget.page < MushafPages.pageCount) _pages.prepare(widget.page + 1);
      return;
    }
    final ok = await _pages.prepare(widget.page);
    if (mounted) setState(() => _failed = !ok);
    // get the next page ready too, so turning the page doesn't wait
    if (ok && widget.page < MushafPages.pageCount) _pages.prepare(widget.page + 1);
  }

  @override
  Widget build(BuildContext context) {
    if (!_pages.isReady(widget.page)) {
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
    return FutureBuilder<List<List<MushafVerseBox>>>(
      future: MushafPages.boxes(),
      builder: (context, snap) {
        final boxes = snap.data?[widget.page - 1] ?? const <MushafVerseBox>[];
        return LayoutBuilder(
          builder: (context, c) {
            // the whole page fits on the screen, as wide as it can be
            const ratio = MushafPages.imageHeight / MushafPages.imageWidth;
            var width = c.maxWidth;
            var height = width * ratio;
            if (height > c.maxHeight) {
              height = c.maxHeight;
              width = height / ratio;
            }
            return SingleChildScrollView(
              padding: EdgeInsets.only(bottom: widget.bottomPadding),
              child: SizedBox(
                height: c.maxHeight,
                child: Center(
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: _page(context, boxes, width / MushafPages.imageWidth),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _page(BuildContext context, List<MushafVerseBox> boxes, double scale) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    Widget image = Image.file(
      _pages.file(widget.page),
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
    );
    if (dark) image = ColorFiltered(colorFilter: _night, child: image);

    final lit = <Rect>[
      for (final b in boxes)
        if (b.surah == widget.surah && (b.ayah == widget.selected || b.ayah == widget.playing))
          ...b.rects,
    ];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        final point = d.localPosition / scale;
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
  const _StatusChip({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fonts = MushafPages.instance;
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
              context.tr('About 55 MB, takes a minute or two on Wi-Fi. Then everything works offline.',
                  'حوالي ٥٥ ميجابايت، يستغرق دقيقة أو دقيقتين على الواي فاي. ثم يعمل كله بدون إنترنت.'),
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
  final fonts = MushafPages.instance;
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
      listenable: MushafPages.instance,
      builder: (context, _) {
        final f = MushafPages.instance;
        if (!f.view || !f.downloadingAll) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
          child: Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: f.downloaded / MushafPages.pageCount,
                    minHeight: 4,
                    backgroundColor: p.border,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                context.tr('Mushaf ${f.downloaded}/${MushafPages.pageCount}',
                    'المصحف ${context.n(f.downloaded)}/${context.n(MushafPages.pageCount)}'),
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
      listenable: MushafPages.instance,
      builder: (context, _) {
        final f = MushafPages.instance;
        final total = MushafPages.pageCount;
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
                    label: Text(context.tr('Download the whole mushaf (about 55 MB)',
                        'تحميل المصحف كاملًا (حوالي ٥٥ ميجابايت)')),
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
