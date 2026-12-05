import 'dart:io' show Platform;

import 'package:in_app_update/in_app_update.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../settings/app_settings.dart';

/// Asks the user to update when a newer version is on Google Play.
///
///  - at most once a day: the first time the app is opened (or brought back)
///    after today's Dhuhr time; 1 pm when the prayer times aren't known yet
///  - Google's own "update available" prompt (the flexible kind): the user
///    can say no and keep using this version; asked again the next day
///  - if they say yes, it downloads while they use the app, then a bar at the
///    bottom offers to restart into the new version
///
/// Only works when the app was installed from Google Play; otherwise the
/// check fails quietly.
class AppUpdate {
  AppUpdate._();
  static final instance = AppUpdate._();

  /// Today's and the coming days' Dhuhr times (ms since epoch), saved when
  /// the prayer reminders are planned.
  static const dhuhrTimesKey = 'update_dhuhr_times_v1';
  static const _askedOnKey = 'update_asked_on_v1'; // "2026-12-05"

  /// Given to the MaterialApp, for the "restart to update" bar.
  final messengerKey = GlobalKey<ScaffoldMessengerState>();

  bool _busy = false;

  /// Checks now and every time the app comes back to the screen.
  void start() {
    if (!Platform.isAndroid) return;
    AppLifecycleListener(
      onResume: check,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => check());
  }

  static Future<void> saveDhuhrTimes(Iterable<DateTime> times) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(dhuhrTimesKey, [
      for (final t in times) t.millisecondsSinceEpoch.toString(),
    ]);
  }

  static String _day(DateTime t) =>
      '${t.year}-${t.month.toString().padLeft(2, '0')}-'
      '${t.day.toString().padLeft(2, '0')}';

  /// Today's Dhuhr, or 1 pm when it isn't saved.
  static DateTime _askAfter(SharedPreferences prefs, DateTime now) {
    final today = _day(now);
    for (final s in prefs.getStringList(dhuhrTimesKey) ?? const <String>[]) {
      final ms = int.tryParse(s);
      if (ms == null) continue;
      final t = DateTime.fromMillisecondsSinceEpoch(ms);
      if (_day(t) == today) return t;
    }
    return DateTime(now.year, now.month, now.day, 13);
  }

  Future<void> check() async {
    if (_busy) return;
    _busy = true;
    try {
      final info = await InAppUpdate.checkForUpdate();
      // downloaded earlier but not restarted yet: offer it again
      if (info.installStatus == InstallStatus.downloaded) {
        _offerRestart();
        return;
      }
      if (info.updateAvailability != UpdateAvailability.updateAvailable ||
          !info.flexibleUpdateAllowed) {
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      if (prefs.getString(_askedOnKey) == _day(now)) return; // asked today
      if (now.isBefore(_askAfter(prefs, now))) return; //      before Dhuhr
      await prefs.setString(_askedOnKey, _day(now));
      // completes once the new version has downloaded
      final result = await InAppUpdate.startFlexibleUpdate();
      if (result == AppUpdateResult.success) _offerRestart();
    } catch (_) {
      // not installed from Play, no internet, ...: try again next time
    } finally {
      _busy = false;
    }
  }

  void _offerRestart() {
    final messenger = messengerKey.currentState;
    if (messenger == null) return;
    final arabic = AppSettings.instance.isArabic;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(arabic
            ? 'تم تنزيل التحديث. أعد التشغيل لتثبيته.'
            : 'The update has downloaded. Restart to install it.'),
        duration: const Duration(days: 1), // stays until tapped or closed
        showCloseIcon: true,
        action: SnackBarAction(
          label: arabic ? 'إعادة التشغيل' : 'Restart',
          onPressed: () => InAppUpdate.completeFlexibleUpdate().ignore(),
        ),
      ),
    );
  }
}
