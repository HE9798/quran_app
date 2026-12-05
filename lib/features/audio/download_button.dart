import 'package:material_ui/material_ui.dart';

import '../../core/settings/tr.dart';
import 'data/audio_downloads.dart';
import 'data/reciter.dart';

/// Downloads [surah] in [reciter]'s voice to listen without internet, shows
/// the progress, and removes it again.
///
/// [compact]: a round icon (the surah list); otherwise a labelled button
/// (the player).
class AudioDownloadButton extends StatelessWidget {
  const AudioDownloadButton({
    super.key,
    required this.reciter,
    required this.surah,
    this.compact = true,
  });

  final Reciter reciter;
  final int surah;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    // a partial recording without this surah: nothing to download
    if (!reciter.has(surah)) return const SizedBox.shrink();
    final downloads = AudioDownloads.instance;
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) {
        final done = downloads.isDownloaded(reciter.id, surah);
        final progress = downloads.progress(reciter.id, surah);
        final waiting = downloads.isWaiting(reciter.id, surah);
        final scheme = Theme.of(context).colorScheme;

        final VoidCallback onPressed;
        final String tip;
        if (done) {
          tip = context.tr('Downloaded. Tap to remove', 'تم التنزيل. اضغط للحذف');
          onPressed = () => _confirmDelete(context);
        } else if (progress != null) {
          tip = context.tr('Stop downloading', 'إيقاف التنزيل');
          onPressed = () => downloads.cancel(reciter.id, surah);
        } else {
          tip = context.tr('Download to listen offline', 'تنزيل للاستماع دون إنترنت');
          onPressed = () => _start(context);
        }

        final ring = SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            backgroundColor: scheme.primary.withValues(alpha: 0.2),
            // waiting in line: spinning; downloading: how far it is
            value: waiting ? null : (progress ?? 0).clamp(0.04, 1.0),
          ),
        );

        if (compact) {
          return IconButton(
            tooltip: tip,
            onPressed: onPressed,
            style: IconButton.styleFrom(fixedSize: const Size(40, 40)),
            icon: progress != null
                ? ring
                : Icon(
                    done ? Icons.download_done_rounded : Icons.download_rounded,
                    size: 22,
                    color: done ? scheme.primary : null,
                  ),
          );
        }

        final label = done
            ? context.tr('Downloaded', 'تم التنزيل')
            : progress == null
                ? context.tr('Download', 'تنزيل')
                : waiting
                    ? context.tr('Waiting…', 'في الانتظار…')
                    : context.digits('${(progress * 100).round()}%');
        return OutlinedButton.icon(
          onPressed: onPressed,
          style: done || progress != null
              ? OutlinedButton.styleFrom(
                  foregroundColor: scheme.primary,
                  side: BorderSide(color: scheme.primary),
                )
              : null,
          icon: progress != null
              ? ring
              : Icon(done ? Icons.download_done_rounded : Icons.download_rounded),
          label: Text(label),
        );
      },
    );
  }

  Future<void> _start(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = context.tr(
      "Couldn't download the surah. Check your internet connection and try again.",
      'تعذّر تنزيل السورة. تحقق من اتصالك بالإنترنت ثم حاول مرة أخرى.',
    );
    final downloads = AudioDownloads.instance;
    final ok = await downloads.download(reciter, surah);
    // a failure, not a stop by the user (a stopped one isn't in line anymore
    // either, but then nothing is shown)
    if (!ok && !downloads.wasCancelled(reciter.id, surah)) {
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.tr('Remove the download?', 'حذف التنزيل؟')),
        content: Text(c.tr(
          'This surah will need the internet again to play in this voice.',
          'ستحتاج هذه السورة إلى الإنترنت مرة أخرى لتشغيلها بهذا الصوت.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(c.tr('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(c.tr('Remove', 'حذف')),
          ),
        ],
      ),
    );
    if (yes == true) await AudioDownloads.instance.delete(reciter.id, surah);
  }
}
