import 'package:material_ui/material_ui.dart';

import '../../core/settings/app_settings.dart';
import '../../core/settings/tr.dart';
import '../../core/theme/app_palette.dart';
import 'data/adhan_player.dart';
import 'data/adhan_voices.dart';
import 'data/prayer_notifications.dart';

/// Prayer page: every adhan setting in one card, next to the prayer
/// reminder switches: adhan sound on/off, the adhan voice and its volume.
class AdhanSettingsCard extends StatelessWidget {
  const AdhanSettingsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final settings = AppSettings.instance;

    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final on = settings.notifications;
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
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
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: Icon(Icons.volume_up_rounded, color: p.onPrimarySoft),
                  title: Text(context.tr('Adhan sound', 'صوت الأذان')),
                  subtitle: Text(context.tr(
                      'Turn off to mute prayer notifications',
                      'أوقفه لكتم إشعارات الصلاة')),
                  value: settings.adhanSound,
                  onChanged: on ? settings.setAdhanSound : null,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: on && settings.adhanSound,
                  leading: Icon(Icons.record_voice_over_rounded,
                      color: p.onPrimarySoft),
                  title: Text(context.tr('Adhan voice', 'صوت المؤذن')),
                  subtitle: Text(
                    AdhanVoice.byId(settings.adhanVoice).label(context.isArabic),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showAdhanVoiceSheet(context),
                ),
                _AdhanVolume(enabled: on && settings.adhanSound),
                if (!on)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      context.tr(
                        'Notifications are off in Settings.',
                        'الإشعارات متوقفة من الإعدادات.',
                      ),
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Bottom sheet: pick the adhan voice (separate from the Quran reciter) and
/// listen to it as a real notification.
Future<void> showAdhanVoiceSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => ListenableBuilder(
      listenable: AppSettings.instance,
      builder: (context, _) {
        final s = AppSettings.instance;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('Adhan voice', 'صوت المؤذن'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  context.tr(
                    'Used for prayer notifications only. It does not change the Quran reciter.',
                    'للإشعارات فقط، ولا يغيّر قارئ القرآن.',
                  ),
                  style: TextStyle(fontSize: 12, color: context.palette.muted),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                for (final v in AdhanVoice.all)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      s.adhanVoice == v.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: s.adhanVoice == v.id
                          ? Theme.of(context).colorScheme.primary
                          : context.palette.muted,
                    ),
                    title: Text(v.label(context.isArabic)),
                    subtitle: v.ownFajr
                        ? null
                        : Text(context.tr('Fajr: the Makkah Fajr adhan',
                            'الفجر: أذان الفجر من الحرم المكي')),
                    onTap: () => s.setAdhanVoice(v.id),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () => _testAdhan(context, v.id, true),
                          child: Text(context.tr('Fajr', 'الفجر')),
                        ),
                        IconButton(
                          tooltip: context.tr('Listen', 'استمع'),
                          icon: const Icon(Icons.play_circle_outline_rounded),
                          onPressed: () => _testAdhan(context, v.id, false),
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
    ),
  );
}

Future<void> _testAdhan(BuildContext context, String id, bool fajr) async {
  final ok = await PrayerNotifications.instance.testAdhan(id, fajr: fajr);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(context.tr('Allow notifications to hear the adhan.',
          'اسمح بالإشعارات لتسمع الأذان.')),
    ));
  }
}

/// The adhan's own volume, a share of the phone's alarm volume. The play
/// button lets the user hear it at that volume.
class _AdhanVolume extends StatefulWidget {
  const _AdhanVolume({required this.enabled});
  final bool enabled;

  @override
  State<_AdhanVolume> createState() => _AdhanVolumeState();
}

class _AdhanVolumeState extends State<_AdhanVolume> {
  double? _dragging; // the value while the thumb is held

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final settings = AppSettings.instance;
    final value = _dragging ?? settings.adhanVolume;
    final percent = (value * 100).round();
    final color = widget.enabled ? p.onPrimarySoft : p.muted;

    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.volume_down_rounded, color: color),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('Adhan volume', 'مستوى صوت الأذان'),
                      style: TextStyle(
                        fontSize: 16,
                        color: widget.enabled ? null : p.muted,
                      ),
                    ),
                    Text(
                      context.tr("$percent% of the phone's alarm volume",
                          '${context.n(percent)}٪ من صوت المنبّه في الهاتف'),
                      style: TextStyle(fontSize: 13, color: p.muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.tr('Listen', 'استمع'),
                icon: const Icon(Icons.play_circle_outline_rounded),
                onPressed: widget.enabled
                    ? () => _testAdhan(context, settings.adhanVoice, false)
                    : null,
              ),
            ],
          ),
          Slider(
            min: AppSettings.minAdhanVolume,
            max: 1,
            divisions: 9,
            value: value,
            label: context.tr('$percent%', '${context.n(percent)}٪'),
            onChanged: widget.enabled
                ? (v) => setState(() => _dragging = v)
                : null,
            onChangeEnd: widget.enabled
                ? (v) {
                    setState(() => _dragging = null);
                    settings.setAdhanVolume(v);
                    AdhanPlayer.setVolume(settings.adhanVolume);
                  }
                : null,
          ),
        ],
      ),
    );
  }
}
