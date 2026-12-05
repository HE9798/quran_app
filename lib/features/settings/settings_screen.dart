import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/settings/app_settings.dart';
import '../../core/settings/tr.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_theme.dart';
import '../audio/data/audio_downloads.dart';
import '../companion/companion_tile.dart';
import '../tour/app_tour.dart';
import '../prayer_times/data/prayer_notifications.dart';

/// Settings: appearance, notifications (incl. azkar alarms),
/// companion mode. Adhan settings live on the Prayer page, reciters on the
/// page of each activity (Quran, Hifz, Khatma).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  /// The public copy of docs/privacy-policy.html (Google Sites).
  static final _privacyPolicy =
      Uri.parse('https://sites.google.com/view/werdoftheday-privacy');

  Future<void> _openPrivacyPolicy(BuildContext context) async {
    final ok = await launchUrl(
      _privacyPolicy,
      mode: LaunchMode.externalApplication,
    ).catchError((_) => false);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(
              context.tr('Could not open the browser', 'تعذّر فتح المتصفح')),
        ));
    }
  }

  Future<void> _setNotifications(BuildContext context, bool on) async {
    final settings = AppSettings.instance;
    if (on) {
      final allowed = await PrayerNotifications.instance.requestPermission();
      if (!allowed) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              content: Text(context.tr(
                'Notifications are blocked. Allow them in the phone settings.',
                'الإشعارات محظورة. اسمح بها من إعدادات الهاتف.',
              )),
            ));
        }
        return;
      }
    }
    settings.setNotifications(on);
  }

  /// Azkar alarms need the notification permission too. One switch turns on
  /// all three: morning, evening and the unfinished-azkar reminder.
  Future<void> _setAzkar(BuildContext context, bool on) async {
    final settings = AppSettings.instance;
    if (on) {
      final allowed = await PrayerNotifications.instance.requestPermission();
      if (!allowed) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(
              content: Text(context.tr(
                'Notifications are blocked. Allow them in the phone settings.',
                'الإشعارات محظورة. اسمح بها من إعدادات الهاتف.',
              )),
            ));
        }
        return;
      }
    }
    settings.setAzkarAlarms(on);
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    final p = context.palette;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: context.tr('Back', 'رجوع'),
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () =>
                        context.canPop() ? context.pop() : context.go('/'),
                  ),
                  Expanded(
                    child: Text(
                      context.tr('Settings', 'الإعدادات'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  // ------------------------------------------- appearance
                  _Section(context.tr('Appearance', 'المظهر')),
                  _Card(children: [
                    _Label(context.tr('Language', 'اللغة')),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'en', label: Text('English')),
                        ButtonSegment(value: 'ar', label: Text('العربية')),
                      ],
                      selected: {settings.languageCode},
                      onSelectionChanged: (v) => settings.setLanguage(v.first),
                    ),
                    const _Gap(),
                    _Label(context.tr('Font size', 'حجم الخط')),
                    Row(
                      children: [
                        Text('A', style: TextStyle(fontSize: 14, color: p.muted)),
                        Expanded(
                          child: Slider(
                            min: AppSettings.minFontScale,
                            max: AppSettings.maxFontScale,
                            divisions: 11,
                            value: settings.fontScale,
                            label: '${(settings.fontScale * 100).round()}%',
                            onChanged: settings.setFontScale,
                          ),
                        ),
                        Text('A', style: TextStyle(fontSize: 24, color: p.muted)),
                      ],
                    ),
                    Directionality(
                      textDirection: TextDirection.rtl,
                      child: Text(
                        'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ',
                        style: AppTheme.arabic(size: 22, height: 1.6),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        onPressed: settings.fontScale == 1.0
                            ? null
                            : () => settings.setFontScale(1.0),
                        child: Text(context.tr('Reset', 'إعادة الضبط')),
                      ),
                    ),
                    const _Gap(),
                    _Label(context.tr('Theme', 'المظهر')),
                    SegmentedButton<ThemeMode>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: const Icon(Icons.brightness_auto_rounded),
                          label: Text(context.tr('Device', 'الجهاز')),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: const Icon(Icons.light_mode_rounded),
                          label: Text(context.tr('Light', 'فاتح')),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: const Icon(Icons.dark_mode_rounded),
                          label: Text(context.tr('Dark', 'داكن')),
                        ),
                      ],
                      selected: {settings.themeMode},
                      onSelectionChanged: (v) {
                        final mode = v.first;
                        if (mode == ThemeMode.system) {
                          settings.setFollowDevice(true);
                        } else {
                          settings.setDarkMode(mode == ThemeMode.dark);
                          settings.setFollowDevice(false);
                        }
                      },
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.tr('Device follows your phone\'s light or dark mode.',
                          'خيار الجهاز يتبع الوضع الفاتح أو الداكن في هاتفك.'),
                      style: TextStyle(fontSize: 12, color: context.palette.muted),
                    ),
                  ]),

                  // ----------------------------------------- notifications
                  const SizedBox(height: 20),
                  _Section(context.tr('Notifications', 'الإشعارات')),
                  _Card(children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(context.tr('Notifications', 'الإشعارات')),
                      subtitle: Text(context.tr(
                          'Prayer times and azkar reminders',
                          'تنبيهات الصلاة والأذكار')),
                      value: settings.notifications,
                      onChanged: (v) => _setNotifications(context, v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(context.tr('Vibration', 'الاهتزاز')),
                      subtitle: Text(context.tr('Vibrate when a reminder rings',
                          'اهتزاز عند وصول التنبيه')),
                      value: settings.vibration,
                      onChanged:
                          settings.notifications ? settings.setVibration : null,
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(context.tr('Azkar alarms', 'تنبيهات الأذكار')),
                      subtitle: Text(context.tr(
                          'Morning azkar after Fajr, evening azkar after Asr, '
                              'and a reminder if you have not finished them',
                          'أذكار الصباح بعد الفجر، وأذكار المساء بعد العصر، '
                              'وتذكير إن لم تُكملها')),
                      value: settings.azkarAlarms,
                      onChanged: settings.notifications
                          ? (v) => _setAzkar(context, v)
                          : null,
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text(
                    context.tr(
                      'Times come from Aladhan, based on your location. The '
                      'azkar countdown appears on the prayer card.',
                      'المواقيت من خدمة الأذان حسب موقعك. يظهر العد التنازلي '
                          'للأذكار في بطاقة الصلاة.',
                    ),
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),

                  const SizedBox(height: 20),
                  _Section(context.tr('Companion mode', 'وضع الرفيق')),
                  const _Card(children: [CompanionTile()]),

                  const SizedBox(height: 20),
                  _Section(context.tr('Downloads', 'التنزيلات')),
                  const _Card(children: [_AudioDownloadsTile()]),

                  const SizedBox(height: 20),
                  _Section(context.tr('About', 'حول التطبيق')),
                  _Card(children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.volunteer_activism_outlined),
                      title: Text(context.tr('Credits & sources', 'المصادر والشكر')),
                      subtitle: Text(context.tr('Where the Quran, tafsir, hadith and more come from',
                          'مصادر القرآن والتفسير والحديث وغيرها')),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.go('/settings/credits'),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.tour_outlined),
                      title: Text(context.tr('App tour', 'جولة في التطبيق')),
                      subtitle: Text(context.tr('A quick look at where everything is',
                          'نظرة سريعة على مكان كل شيء')),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: AppTour.instance.start,
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.privacy_tip_outlined),
                      title: Text(context.tr('Privacy policy', 'سياسة الخصوصية')),
                      subtitle: Text(context.tr('What the app keeps and what it sends',
                          'ما يحفظه التطبيق وما يرسله')),
                      trailing: const Icon(Icons.open_in_new_rounded),
                      onTap: () => _openPrivacyPolicy(context),
                    ),
                  ]),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
      );
}

class _Gap extends StatelessWidget {
  const _Gap();
  @override
  Widget build(BuildContext context) => const SizedBox(height: 12);
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      // list tiles draw their tap ripple on this, above the card's colour
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}

/// How many surahs are downloaded for offline listening, the space they
/// take, and a button to remove them all.
class _AudioDownloadsTile extends StatefulWidget {
  const _AudioDownloadsTile();

  @override
  State<_AudioDownloadsTile> createState() => _AudioDownloadsTileState();
}

class _AudioDownloadsTileState extends State<_AudioDownloadsTile> {
  final _downloads = AudioDownloads.instance;
  int? _bytes;
  int _counted = -1;

  @override
  void initState() {
    super.initState();
    _downloads.addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    _downloads.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (_downloads.count == _counted) return;
    _counted = _downloads.count;
    _downloads.bytesUsed().then((b) {
      if (mounted) setState(() => _bytes = b);
    });
    if (mounted) setState(() {});
  }

  String _size(BuildContext context, int bytes) {
    final mb = bytes / (1024 * 1024);
    final text = mb >= 1024
        ? '${(mb / 1024).toStringAsFixed(1)} ${context.tr('GB', 'غيغابايت')}'
        : '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} ${context.tr('MB', 'ميغابايت')}';
    return context.digits(text);
  }

  Future<void> _deleteAll() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.tr('Remove all downloads?', 'حذف كل التنزيلات؟')),
        content: Text(c.tr(
          'Every downloaded surah, in every voice, will need the internet again.',
          'ستحتاج كل السور المنزّلة، بكل الأصوات، إلى الإنترنت مرة أخرى.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(c.tr('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(c.tr('Remove all', 'حذف الكل')),
          ),
        ],
      ),
    );
    if (yes == true) await _downloads.deleteAll();
  }

  @override
  Widget build(BuildContext context) {
    final count = _downloads.count;
    final bytes = _bytes;
    final subtitle = count == 0
        ? context.tr(
            'None yet. Tap the download button next to a surah to listen without internet.',
            'لا يوجد بعد. اضغط زر التنزيل بجانب السورة لتستمع دون إنترنت.')
        : context.digits(context.tr(
            '$count ${count == 1 ? 'surah' : 'surahs'}${bytes == null ? '' : ' · ${_size(context, bytes)}'}',
            '$count ${count == 2 ? 'سورتان' : count <= 10 && count > 2 ? 'سور' : 'سورة'}${bytes == null ? '' : ' · ${_size(context, bytes)}'}'));
    return ListTile(
      leading: const Icon(Icons.download_for_offline_outlined),
      title: Text(context.tr('Downloaded recitations', 'التلاوات المنزّلة')),
      subtitle: Text(subtitle),
      trailing: count == 0
          ? null
          : TextButton(
              onPressed: _deleteAll,
              child: Text(context.tr('Remove all', 'حذف الكل')),
            ),
    );
  }
}
