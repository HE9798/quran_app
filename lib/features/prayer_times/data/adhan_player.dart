import 'package:flutter/services.dart';

import '../../../core/settings/app_settings.dart';

/// The adhan is played by the app itself (android/.../AdhanPlayer.kt), so it
/// can have its own volume: a notification sound always plays at the phone's
/// full alarm volume. This sends it the planned adhans and the settings.
class AdhanPlayer {
  AdhanPlayer._();

  static const _channel = MethodChannel('werd/adhan');

  static Map<String, Object> _settings(Color accent) {
    final s = AppSettings.instance;
    final ar = s.isArabic;
    return {
      'volume': s.adhanVolume,
      'vibrate': s.vibration,
      'accent': accent.toARGB32(),
      'strings': {
        'channel': ar ? 'الأذان' : 'Adhan',
        'channel_desc':
            ar ? 'أذان عند دخول وقت الصلاة' : 'The adhan when it is time to pray',
        'stop': ar ? 'إيقاف' : 'Stop',
        'stop_hint': ar
            ? 'اضغط زر الصوت أو اقلب الهاتف على وجهه للإيقاف'
            : 'Press a volume button or turn the phone face down to stop',
      },
    };
  }

  /// Replaces every planned adhan. Each event: {id, at (ms), title, body, res}.
  static Future<void> schedule(
      List<Map<String, Object>> events, Color accent) async {
    try {
      await _channel.invokeMethod('schedule', {
        ..._settings(accent),
        'events': events,
      });
    } catch (_) {}
  }

  /// Sends the new volume; the planned adhans use it from now on.
  static Future<void> setVolume(double volume) async {
    try {
      await _channel.invokeMethod('settings', {'volume': volume});
    } catch (_) {}
  }

  /// Plays [res] now, exactly as it will sound at prayer time.
  static Future<bool> test({
    required String res,
    required String title,
    required String body,
    required Color accent,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('test', {
        ..._settings(accent),
        'id': 99999,
        'title': title,
        'body': body,
        'res': res,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stop() async {
    try {
      await _channel.invokeMethod('stop');
    } catch (_) {}
  }
}
