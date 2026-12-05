import 'dart:ui' show Color;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/settings/app_settings.dart';
import '../../../core/settings/tr.dart' show toArabicDigits;
import '../../athkar/data/athkar_models.dart';
import '../../athkar/data/athkar_progress_store.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/update/app_update.dart';

import 'adhan_player.dart';
import 'adhan_voices.dart';
import 'prayer_countdown_service.dart';
import 'prayer_models.dart';

/// Schedules one phone notification per switched-on prayer for every day we
/// have times for. The notifications are created by the system, so they ring
/// even when the app is closed.
class PrayerNotifications {
  PrayerNotifications._();
  static final instance = PrayerNotifications._();

  static const _askedExactKey = 'asked_exact_alarm_v1';
  static const _maxScheduled = 200; // Android keeps up to 500

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  Future<void> init() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    _ready = true;
  }

  /// Android 13+ asks the user. Returns false when they say no.
  Future<bool> requestPermission() async {
    await init();
    final granted = await _android?.requestNotificationsPermission();
    return granted ?? true;
  }

  /// Notification settings for a prayer, using the chosen adhan voice
  /// (or no sound when the adhan is muted). A channel's sound can't change
  /// after it is created, so every voice has its own channel.
  NotificationDetails _adhanDetails({
    required bool fajr,
    String? voiceId,
    bool? forceSound,
  }) {
    final s = AppSettings.instance;
    final arabic = s.isArabic;
    final vibrate = s.vibration;
    final sound = forceSound ?? s.adhanSound;
    final v = vibrate ? 'v' : 's';

    if (!sound) {
      return NotificationDetails(
        android: AndroidNotificationDetails(
          'prayer_mute_$v',
          arabic ? 'الصلاة (بدون صوت)' : 'Prayer (silent)',
          channelDescription: arabic
              ? 'تنبيه الصلاة بدون صوت الأذان'
              : 'Prayer reminders without the adhan sound',
          importance: Importance.high,
          priority: Priority.high,
          playSound: false,
          enableVibration: vibrate,
        color: _accent,
        largeIcon: _logo,
        ),
      );
    }

    final voice = AdhanVoice.byId(voiceId ?? s.adhanVoice);
    final res = !fajr
        ? voice.regularRes
        : voiceId == null
            ? FajrAdhan.resFor(s.adhanVoice, s.adhanFajr)
            : voice.fajrRes;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        'adhan2_${res}_$v',
        arabic ? 'الأذان · ${voice.arabic}' : 'Adhan · ${voice.english}',
        channelDescription: arabic
            ? 'أذان عند دخول وقت الصلاة'
            : 'The adhan when it is time to pray',
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        sound: RawResourceAndroidNotificationSound(res),
        // plays at the ALARM volume (usually louder than notification volume)
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: vibrate,
        color: _accent,
        largeIcon: _logo,
      ),
    );
  }

  /// Plays [voiceId] now, exactly as it will sound at prayer time (same
  /// player, same volume).
  Future<bool> testAdhan(String voiceId, {required bool fajr}) async {
    if (!await requestPermission()) return false;
    final arabic = AppSettings.instance.isArabic;
    final voice = AdhanVoice.byId(voiceId);
    return AdhanPlayer.test(
      res: fajr ? voice.fajrRes : voice.regularRes,
      title: arabic ? 'تجربة الأذان' : 'Adhan test',
      body: voice.label(arabic),
      accent: _accent,
    );
  }

  /// Plays a Fajr adhan choice now, like [testAdhan].
  Future<bool> testFajrAdhan(FajrAdhan choice) async {
    if (!await requestPermission()) return false;
    final arabic = AppSettings.instance.isArabic;
    return AdhanPlayer.test(
      res: choice.res,
      title: arabic ? 'تجربة أذان الفجر' : 'Fajr adhan test',
      body: choice.label(arabic),
      accent: _accent,
    );
  }

  /// kind 3 = morning list, 4 = evening list
  /// The app's colour on every reminder, so it stands out in the shade:
  /// cream on the light theme, green on the dark one.
  Color get _accent => PrayerCountdownService.appIsDark()
      ? const Color(0xFF12685E)
      : const Color(0xFFF7EBD4);

  /// The app logo shown at the right of each reminder.
  static const _logo = DrawableResourceAndroidBitmap('@mipmap/ic_launcher');

  static int _missedId(DateTime date, AthkarSet set) =>
      60000000 +
      ((date.year % 100) * 10000 + date.month * 100 + date.day) * 10 +
      (set == AthkarSet.morning ? 3 : 4);

  /// A list was finished: remove its pending "unfinished" reminder (today's,
  /// and yesterday's evening one that would ring before tomorrow's Fajr).
  Future<void> cancelMissedReminder(AthkarSet set) async {
    await init();
    final now = DateTime.now();
    await _plugin.cancel(id: _missedId(now, set));
    await _plugin.cancel(id: _missedId(now.subtract(const Duration(days: 1)), set));
  }

  /// Exact alarms allowed ("Alarms & reminders"). Without them Android can
  /// deliver the adhan several minutes late. Always true before Android 12.
  Future<bool> canExact() async {
    await init();
    return await _android?.canScheduleExactNotifications() ?? true;
  }

  /// Opens the phone's "Alarms & reminders" page for this app.
  Future<void> askExact() async {
    await init();
    await _android?.requestExactAlarmsPermission();
  }

  /// Replaces all reminders with the ones for [enabled] prayers.
  Future<void> reschedule(PrayerSchedule schedule, Set<Prayer> enabled) async {
    await init();
    // With the adhan sound on, the app's own player gives the prayer
    // notifications (see adhan_player.dart); they are collected here and
    // always sent, so turning things off also removes the planned ones.
    final adhans = <Map<String, Object>>[];
    // the update prompt waits until after Dhuhr (see app_update.dart)
    try {
      await AppUpdate.saveDhuhrTimes([
        for (final day in schedule.days) ?day.times[Prayer.dhuhr],
      ]);
    } catch (_) {}
    try {
      await _reschedule(schedule, enabled, adhans);
    } finally {
      await AdhanPlayer.schedule(adhans, _accent);
    }
  }

  Future<void> _reschedule(PrayerSchedule schedule, Set<Prayer> enabled,
      List<Map<String, Object>> adhans) async {
    // Only the planned ones: cancelAll() would also remove the notifications
    // on screen, and removing an adhan that is playing stops its sound.
    await _plugin.cancelAllPendingNotifications();
    final settings = AppSettings.instance;
    if (!settings.notifications) return; // master switch is off
    final wantAzkar =
        settings.azkarMorning || settings.azkarEvening || settings.azkarMissed;
    if (enabled.isEmpty && !wantAzkar) return;
    final arabic = settings.isArabic;
    final vibrate = settings.vibration;

    // Exact alarms keep the reminder on the minute. Android 12+ makes the
    // user allow this once in settings; until then we use the inexact mode
    // (can be a few minutes late).
    var mode = AndroidScheduleMode.inexactAllowWhileIdle;
    final android = _android;
    if (android != null) {
      var canExact = await android.canScheduleExactNotifications() ?? false;
      if (!canExact) {
        final prefs = await SharedPreferences.getInstance();
        if (!(prefs.getBool(_askedExactKey) ?? false)) {
          await prefs.setBool(_askedExactKey, true); // ask only once
          await android.requestExactAlarmsPermission();
          canExact = await android.canScheduleExactNotifications() ?? false;
        }
      }
      if (canExact) mode = AndroidScheduleMode.exactAllowWhileIdle;
    }

    // A channel's vibration can't be changed once it exists, so each
    // vibration choice has its own channel.
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        vibrate ? 'prayer_times_vibrate' : 'prayer_times_silent',
        arabic ? 'مواقيت الصلاة' : 'Prayer times',
        channelDescription: arabic
            ? 'تنبيه عند دخول وقت الصلاة'
            : 'Reminders when it is time to pray',
        importance: Importance.high,
        priority: Priority.high,
        enableVibration: vibrate,
        color: _accent,
        largeIcon: _logo,
      ),
    );
    // Fajr has its own adhan; sunrise is not a prayer, so it keeps the
    // normal phone sound.
    final regularDetails = _adhanDetails(fajr: false);
    final fajrDetails = _adhanDetails(fajr: true);
    final azkarDetails = NotificationDetails(
      android: AndroidNotificationDetails(
        vibrate ? 'azkar_vibrate' : 'azkar_silent',
        arabic ? 'الأذكار' : 'Azkar',
        channelDescription: arabic
            ? 'تنبيه أذكار الصباح والمساء'
            : 'Morning and evening azkar reminders',
        importance: Importance.high,
        priority: Priority.high,
        enableVibration: vibrate,
        color: _accent,
        largeIcon: _logo,
      ),
    );

    final now = DateTime.now();
    var count = 0;
    for (final day in schedule.days) {
      for (final prayer in Prayer.values) {
        if (!enabled.contains(prayer)) continue;
        final time = day.times[prayer];
        if (time == null || !time.isAfter(now)) continue;
        if (count >= _maxScheduled) return;

        // unique id per day + prayer, e.g. 26 11 10 + index
        final id = ((day.date.year % 100) * 10000 +
                day.date.month * 100 +
                day.date.day) *
            10 +
            prayer.index;

        final title = arabic ? prayer.arabic : prayer.english;
        final body = prayer == Prayer.sunrise
            ? (arabic ? 'الشمس تشرق الآن' : 'The sun is rising')
            : (arabic
                ? 'حان وقت صلاة ${prayer.arabic}'
                : "It's time for ${prayer.english} prayer");
        if (prayer != Prayer.sunrise && settings.adhanSound) {
          final voice = AdhanVoice.byId(settings.adhanVoice);
          adhans.add({
            'id': id,
            'at': time.millisecondsSinceEpoch,
            'title': title,
            'body': body,
            'res': prayer == Prayer.fajr
                ? FajrAdhan.resFor(settings.adhanVoice, settings.adhanFajr)
                : voice.regularRes,
          });
          count++;
          continue;
        }
        await _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: time,
          notificationDetails: prayer == Prayer.sunrise
              ? details
              : (prayer == Prayer.fajr ? fajrDetails : regularDetails),
          androidScheduleMode: mode,
        );
        count++;
      }

      // ---- azkar: 10 minutes after the window opens, with its end time.
      // morning = Fajr -> Sunrise, evening = Asr -> Maghrib
      Future<void> azkar(int kind, Prayer from, Prayer to, bool morning) async {
        final start = day.times[from];
        final end = day.times[to];
        if (start == null || end == null) return;
        var at = start.add(const Duration(minutes: 10));
        if (!at.isBefore(end)) at = start; // very short window
        if (!at.isAfter(now) || count >= _maxScheduled) return;
        final id = 50000000 +
            ((day.date.year % 100) * 10000 +
                    day.date.month * 100 +
                    day.date.day) *
                10 +
            kind;
        final until = arabic
            ? toArabicDigits(
                '${end.hour % 12 == 0 ? 12 : end.hour % 12}:${end.minute.toString().padLeft(2, '0')} ${end.hour < 12 ? 'ص' : 'م'}')
            : formatClock(end);
        await _plugin.zonedSchedule(
          id: id,
          title: morning
              ? (arabic ? 'أذكار الصباح' : 'Morning azkar')
              : (arabic ? 'أذكار المساء' : 'Evening azkar'),
          body: arabic
              ? 'حان وقت الأذكار · متاحة حتى $until'
              : "It's time for your azkar · until $until",
          scheduledDate: at,
          notificationDetails: azkarDetails,
          androidScheduleMode: mode,
        );
        count++;
      }

      // ---- unfinished azkar, 30 minutes before the OTHER list opens:
      //   morning azkar -> 30 min before the evening azkar (Asr)
      //   evening azkar -> 30 min before the next morning azkar (next Fajr)
      // Skipped when the list is already finished.
      Future<void> missed(AthkarSet set, tz.TZDateTime? opens) async {
        if (opens == null) return;
        final at = opens.subtract(const Duration(minutes: 30));
        if (!at.isAfter(now) || count >= _maxScheduled) return;
        final isToday = day.date.year == now.year &&
            day.date.month == now.month &&
            day.date.day == now.day;
        if (isToday && AthkarProgressStore.instance.isDoneToday(set)) return;
        final morning = set == AthkarSet.morning;
        await _plugin.zonedSchedule(
          id: _missedId(day.date, set),
          title: morning
              ? (arabic ? 'أذكار الصباح لم تكتمل' : 'Morning azkar not finished')
              : (arabic ? 'أذكار المساء لم تكتمل' : 'Evening azkar not finished'),
          body: morning
              ? (arabic
                  ? 'أكمل أذكار الصباح قبل أن تبدأ أذكار المساء.'
                  : 'Finish your morning azkar before the evening ones begin.')
              : (arabic
                  ? 'أكمل أذكار المساء قبل أن تبدأ أذكار الصباح.'
                  : 'Finish your evening azkar before the morning ones begin.'),
          scheduledDate: at,
          notificationDetails: azkarDetails,
          androidScheduleMode: mode,
        );
        count++;
      }

      if (settings.azkarMissed) {
        await missed(AthkarSet.morning, day.times[Prayer.asr]);
        final i = schedule.days.indexOf(day);
        final nextFajr = i + 1 < schedule.days.length
            ? schedule.days[i + 1].times[Prayer.fajr]
            : null;
        await missed(AthkarSet.evening, nextFajr);
      }

      if (settings.azkarMorning) {
        await azkar(1, Prayer.fajr, Prayer.sunrise, true);
      }
      if (settings.azkarEvening) {
        await azkar(2, Prayer.asr, Prayer.maghrib, false);
      }
    }
  }
}
