import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/settings/tr.dart';
import '../../core/theme/app_palette.dart';
import 'overlay_tile.dart';
import 'target_tile.dart';
import 'tasbeeh_widget.dart';

/// Tools > Tasbeeh button: the floating Tasbeeh button that stays on top of
/// other apps. Turn it on or off, choose when the slider fills, reset the
/// counter.
class TasbeehScreen extends StatelessWidget {
  const TasbeehScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: context.tr('Back', 'رجوع'),
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => context.canPop() ? context.pop() : context.go('/tools'),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                context.tr('Tasbeeh button', 'زر التسبيح'),
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.3),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.border),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const OverlayTile(),
                const TargetTile(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.tr('Reset the counter', 'تصفير العداد')),
                  subtitle: Text(context.tr(
                      'Sets the count and the combo back to zero',
                      'يعيد العدّ والكومبو إلى الصفر')),
                  trailing: const Icon(Icons.restart_alt_rounded),
                  onTap: () => _reset(context),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _reset(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Reset the counter?', 'تصفير العداد؟')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Reset', 'تصفير')),
          ),
        ],
      ),
    );
    if (yes == true) await TasbeehWidget.reset();
  }
}
