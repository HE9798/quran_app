import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';

/// Shown every time the app opens: at start, and when it comes back after
/// being in the background (main.dart). Uses the current theme (the phone's
/// light/dark mode by default) and the app's colours.
///
/// It moves on by itself after [_duration]. A thin bar fills meanwhile, so it
/// never looks stuck; a tap anywhere skips it.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, this.back = false});

  /// Shown on top of the page the user left: go back to it, not Home.
  final bool back;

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
        })
        ..forward();

  bool _left = false;

  void _next() {
    if (_left || !mounted) return;
    _left = true;
    if (widget.back && context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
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
      onTap: _next,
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

                    // English
                    Text(
                      _english,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.6,
                        color: p.muted,
                      ),
                    ),
                    const SizedBox(height: 40),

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
