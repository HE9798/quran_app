/// The adhan voices the user can choose for prayer notifications.
///
/// Android can only play a notification sound from a file inside the app, so
/// these recordings are bundled in android/app/src/main/res/raw/. They come
/// from the public Kiwifu/adhan-mp3 collection on GitHub. A voice with its
/// own Fajr recording (it contains «الصلاة خير من النوم») uses it; the others
/// use the Makkah Fajr adhan at Fajr, so that phrase is never missing.
class AdhanVoice {
  const AdhanVoice(this.id, this.arabic, this.english, {this.ownFajr = true});

  final String id;
  final String arabic;
  final String english;

  /// Has its own Fajr recording. If not, Fajr uses the Makkah one.
  final bool ownFajr;

  /// Android raw resource names (no extension).
  String get regularRes => 'adhan_$id';
  String get fajrRes => ownFajr ? 'adhan_${id}_fajr' : 'adhan_makkah_fajr';

  String label(bool isArabic) => isArabic ? arabic : english;

  static const all = [
    AdhanVoice('makkah', 'الحرم المكي · علي ملا', 'Makkah · Ali Mala'),
    AdhanVoice('madinah', 'الحرم المدني', 'Madinah · Al-Haram Al-Madani'),
    AdhanVoice('alafasy', 'مشاري راشد العفاسي', 'Mishary Alafasy'),
    AdhanVoice('abdulbasit', 'عبد الباسط عبد الصمد', 'Abdulbasit Abdusamad'),
    AdhanVoice('kuwait', 'أذان الكويت', 'Kuwait'),
    AdhanVoice('tubar', 'نصر الدين طوبار', 'Nasr al-Din Tubar'),
    AdhanVoice('minshawi', 'محمد صديق المنشاوي', 'Mohamed Siddiq El-Minshawi', ownFajr: false),
    AdhanVoice('rifaat', 'محمد رفعت', 'Muhammad Rifaat', ownFajr: false),
    AdhanVoice('banna', 'محمود علي البنا', 'Mahmoud Ali Al-Banna', ownFajr: false),
    AdhanVoice('ismail', 'مصطفى إسماعيل', 'Mustafa Ismail', ownFajr: false),
  ];

  static const defaultId = 'makkah';

  static AdhanVoice byId(String id) =>
      all.firstWhere((v) => v.id == id, orElse: () => all.first);
}

/// The adhan played at Fajr, chosen in its own list ("Fajr adhan"): every
/// voice's Fajr recording, [extra] (recordings that exist only as a Fajr
/// adhan), or the adhan voice's regular adhan ([regularId]). Until the user
/// picks one, the adhan voice's own Fajr recording.
class FajrAdhan {
  const FajrAdhan(this.id, this.arabic, this.english, this.res);

  final String id;
  final String arabic;
  final String english;

  /// Android raw resource name (no extension).
  final String res;

  String label(bool isArabic) => isArabic ? arabic : english;

  /// Fajr-only recordings. Alafasy (2): a second Fajr recording of his,
  /// from a TV broadcast, the music before it cut off.
  static const extra = [
    FajrAdhan('alafasy_2', 'مشاري راشد العفاسي (٢)', 'Mishary Alafasy (2)',
        'adhan_fajr_alafasy_2'),
  ];

  /// The choice "the adhan voice's regular adhan" (without «الصلاة خير من
  /// النوم»), for those who prefer the same voice at every prayer.
  static const regularId = 'regular';

  /// Every choice: the voices that have their own Fajr recording, then
  /// [extra].
  static List<FajrAdhan> get all => [
        for (final v in AdhanVoice.all)
          if (v.ownFajr) FajrAdhan(v.id, v.arabic, v.english, v.fajrRes),
        ...extra,
      ];

  /// Null for '' ("same as the adhan voice") or an id that no longer exists.
  static FajrAdhan? byId(String id) {
    if (id.isEmpty) return null;
    for (final f in all) {
      if (f.id == id) return f;
    }
    return null;
  }

  /// The Fajr adhan for these settings: the one chosen, or, never chosen,
  /// the adhan voice's own Fajr recording (Makkah for a voice without one).
  static FajrAdhan current(String voiceId, String fajrId) {
    final voice = AdhanVoice.byId(voiceId);
    if (fajrId == regularId) {
      return FajrAdhan(regularId, '${voice.arabic} · الأذان العادي',
          '${voice.english} · regular adhan', voice.regularRes);
    }
    final chosen = byId(fajrId);
    if (chosen != null) return chosen;
    return byId(voice.ownFajr ? voice.id : 'makkah')!;
  }

  /// The recording to play at Fajr for these settings.
  static String resFor(String voiceId, String fajrId) =>
      current(voiceId, fajrId).res;
}
