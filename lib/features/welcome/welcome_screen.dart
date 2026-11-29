import 'package:material_ui/material_ui.dart';

import '../../core/settings/app_settings.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';

/// Shown every time the app opens: at start, and when it comes back after
/// being in the background. It is a cover drawn over the app ([WelcomeCover]),
/// not a page, so showing it never changes where the user is. Uses the
/// current theme (the phone's light/dark mode by default) and the app's
/// colours.
///
/// It moves on by itself after [_duration]. A thin bar fills meanwhile, so it
/// never looks stuck; a tap anywhere skips it.
///
/// On a new install it first asks for the app's language (Arabic or English);
/// the timer starts once it is chosen. It can be changed later in Settings.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.onDone});

  /// Called once, when the timer ends or the user taps.
  final VoidCallback onDone;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 3500);

  late final AnimationController _progress =
      AnimationController(vsync: this, duration: _duration)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _next();
        });

  /// New install: the language is asked before the timer starts.
  bool _asking = !AppSettings.instance.languageChosen;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    if (!_asking) _progress.forward();
  }

  void _choose(String code) {
    AppSettings.instance.setLanguage(code);
    setState(() => _asking = false);
    _progress.forward();
  }

  void _next() {
    if (_left || !mounted) return;
    _left = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  static const _arabic = 'هذا التطبيق صدقة جارية، لا تنسونا من صالح دعائكم';
  static const _english =
      'This app is an ongoing charity (sadaqah jariyah). Please keep us in your prayers.';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final scheme = Theme.of(context).colorScheme;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _asking ? null : _next,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // logo
                    ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: Image.asset(
                        'assets/logo/logo.png',
                        width: 150,
                        height: 150,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.menu_book_rounded,
                          size: 96,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 36),

                    // Arabic
                    Directionality(
                      textDirection: TextDirection.rtl,
                      child: Text(
                        _arabic,
                        textAlign: TextAlign.center,
                        style: AppTheme.arabic(size: 26, height: 1.9),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      width: 48,
                      height: 3,
                      decoration: BoxDecoration(
                        color: p.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // English (left to right even when the app is in Arabic)
                    Text(
                      _english,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.6,
                        color: p.muted,
                      ),
                    ),
                    const SizedBox(height: 40),

                    if (_asking)
                      _LanguageChoice(onChoose: _choose)
                    else
                      // fills while the message is read, then the app opens
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: SizedBox(
                          width: 120,
                          height: 3,
                          child: AnimatedBuilder(
                            animation: _progress,
                            builder: (_, _) => LinearProgressIndicator(
                              value: _progress.value,
                              backgroundColor: p.border,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// New install: Arabic or English. Both lines are shown in both languages,
/// since the user hasn't chosen yet.
class _LanguageChoice extends StatelessWidget {
  const _LanguageChoice({required this.onChoose});

  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget button(String code, String label, TextStyle style) => SizedBox(
      width: double.infinity,
      height: 54,
      child: FilledButton.tonal(
        onPressed: () => onChoose(code),
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Text(label, style: style),
      ),
    );

    return Column(
      children: [
        Text(
          'اختر لغة التطبيق · Choose the app language',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: p.muted,
          ),
        ),
        const SizedBox(height: 14),
        button(
          'ar',
          'العربية',
          AppTheme.arabic(
            size: 20,
            height: 1.2,
          ).copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        button(
          'en',
          'English',
          const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 12),
        Text(
          'يمكنك تغييرها لاحقاً من الإعدادات\nYou can change it later in Settings',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, height: 1.6, color: p.muted),
        ),
      ],
    );
  }
}

/// The welcome message over the whole app. [visible] starts true (the app
/// just opened); main.dart sets it again when the app comes back from the
/// background.
class WelcomeCover extends StatelessWidget {
  const WelcomeCover({super.key, required this.child});

  final Widget child;

  static final visible = ValueNotifier<bool>(true);

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (context, show, _) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            // appears at once, fades out
            transitionBuilder: (child, animation) => show
                ? child
                : FadeTransition(opacity: animation, child: child),
            child: show
                ? WelcomeScreen(
                    key: UniqueKey(),
                    onDone: () => visible.value = false,
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}
