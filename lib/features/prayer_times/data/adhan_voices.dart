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
