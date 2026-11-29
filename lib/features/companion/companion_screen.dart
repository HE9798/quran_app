import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/settings/tr.dart';
import '../../core/theme/app_palette.dart';
import 'companion_sprite.dart';
import 'companion_tile.dart';
import 'data/companion_store.dart';

/// The companion's own page: who it is, its options (show again, lock
/// screen, reset; the on/off switch is in Settings). For now the companion
/// only gives reminders (and its bubbles): prayer check-in, the streak, coins and the wardrobe come in
/// a future update, so they are only listed here as "Coming soon", with
/// nothing to tap. (The full sections are in git history, before this change.)
class CompanionScreen extends StatefulWidget {
  const CompanionScreen({super.key});

  @override
  State<CompanionScreen> createState() => _CompanionScreenState();
}

class _CompanionScreenState extends State<CompanionScreen> {
  final _store = CompanionStore.instance;

  @override
  void initState() {
    super.initState();
    _store.refreshState();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 20, 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: context.tr('Back', 'رجوع'),
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () => context.canPop() ? context.pop() : context.go('/'),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    context.tr('Companion', 'الرفيق'),
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  _hero(context, p),
                  const SizedBox(height: 14),
                  _card(
                    context,
                    p,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: const Material(
                      type: MaterialType.transparency,
                      child: CompanionTile.options(),
                    ),
                  ),
                  for (final (en, ar) in const [
                    ('Prayer check-in', 'تسجيل الصلوات'),
                    ('Streak', 'الأيام المتتالية'),
                    ('How to earn coins', 'كيف تكسب العملات'),
                    ('Wardrobe', 'الخزانة'),
                  ]) ...[
                    const SizedBox(height: 14),
                    _soon(context, p, context.tr(en, ar)),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _card(BuildContext context, AppPalette p, {required Widget child, EdgeInsets? padding}) {
    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: child,
    );
  }

  /// A section that comes in a future update: its title, and "Coming soon"
  /// in red under it.
  Widget _soon(BuildContext context, AppPalette p, String title) {
    return _card(
      context,
      p,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            context.tr('Coming soon', 'قريبًا'),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ hero
  Widget _hero(BuildContext context, AppPalette p) {
    final scheme = Theme.of(context).colorScheme;
    return _card(
      context,
      p,
      child: Row(
        children: [
          CompanionSprite(type: _store.type, height: 120),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _store.displayName(context.isArabic),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  context.tr('Together for ${_store.daysTogether} days',
                      'معًا منذ ${context.n(_store.daysTogether)} يوم'),
                  style: TextStyle(fontSize: 13, color: p.muted),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(Icons.monetization_on_rounded, color: scheme.primary, size: 30),
                    const SizedBox(width: 8),
                    Text(
                      context.n(_store.coins),
                      style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
                Text(
                  context.tr('${_store.earnedToday} earned today · ${_store.lifetime} in total',
                      'اليوم ${context.n(_store.earnedToday)} · الإجمالي ${context.n(_store.lifetime)}'),
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
