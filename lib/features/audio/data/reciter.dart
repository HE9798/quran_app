import 'package:flutter/foundation.dart';

/// A reciter (sheikh). [id] is the audio edition on Al-Quran Cloud,
/// e.g. "ar.alafasy", or for the reciters of [extra] our own id ("ea.…").
@immutable
class Reciter {
  const Reciter({
    required this.id,
    required this.name,
    required this.englishName,
    this.everyAyah,
    this.missing = const {},
  });

  final String id;
  final String name; //        Arabic: مشاري راشد العفاسي
  final String englishName; // Mishary Rashid Alafasy

  /// The folder of this reciter on EveryAyah (everyayah.com), for reciters
  /// Al-Quran Cloud doesn't have. Null: the audio comes from Al-Quran Cloud.
  final String? everyAyah;

  /// Surahs this reciter's recording doesn't have (a partial recording).
  final Set<int> missing;

  bool has(int surah) => !missing.contains(surah);

  /// "Surahs 1–2, 46–114" for a partial recording, else null.
  String? partialNote(bool arabic) {
    if (missing.isEmpty) return null;
    // the surahs it has, as ranges
    final ranges = <String>[];
    int? start;
    for (var s = 1; s <= 115; s++) {
      final ok = s <= 114 && has(s);
      if (ok && start == null) start = s;
      if (!ok && start != null) {
        final a = arabic ? _ar(start) : '$start';
        final b = arabic ? _ar(s - 1) : '${s - 1}';
        ranges.add(start == s - 1 ? a : '$a–$b');
        start = null;
      }
    }
    return arabic ? 'السور ${ranges.join('، ')} فقط' : 'Surahs ${ranges.join(', ')} only';
  }

  static String _ar(int n) =>
      n.toString().split('').map((d) => '٠١٢٣٤٥٦٧٨٩'[int.parse(d)]).join();

  /// Two letters for the round avatar: "MA".
  String get initials {
    final words = englishName
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && RegExp(r'[A-Za-z]').hasMatch(w[0]))
        .toList();
    if (words.isEmpty) return '؟';
    if (words.length == 1) return words.first[0].toUpperCase();
    return (words.first[0] + words[1][0]).toUpperCase();
  }

  /// Name in the chosen language (falls back to the other if one is empty).
  String displayName(bool arabic) {
    final value = arabic ? name : englishName;
    return value.trim().isNotEmpty ? value : (arabic ? englishName : name);
  }

  /// Letters for the round avatar in the chosen language.
  String initialsFor(bool arabic) {
    if (!arabic) return initials;
    final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return initials;
    // skip the article: الأخضر gives أ, not ا (إا looked like "!!")
    String first(String w) => w.startsWith('ال') && w.length > 2 ? w[2] : w[0];
    return words.length == 1 ? first(words.first) : first(words.first) + first(words[1]);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'englishName': englishName,
      };

  /// The saved reciter. One of [extra] comes back with its source and gaps
  /// (only the id, name and English name are saved).
  factory Reciter.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    for (final r in extra) {
      if (r.id == id) return r;
    }
    return Reciter(
      id: id,
      name: (json['name'] ?? '') as String,
      englishName: (json['englishName'] ?? '') as String,
    );
  }

  @override
  bool operator ==(Object other) => other is Reciter && other.id == id;

  @override
  int get hashCode => id.hashCode;

  /// Used when the list cannot be downloaded (no internet the first time).
  static const alafasy = Reciter(
    id: 'ar.alafasy',
    name: 'مشاري راشد العفاسي',
    englishName: 'Mishary Rashid Alafasy',
  );

  static const minshawi = Reciter(
    id: 'ar.minshawi',
    name: 'محمد صديق المنشاوي',
    englishName: 'Mohamed Siddiq El-Minshawi',
  );

  /// Reciters added to the ones Al-Quran Cloud lists (asked for by users):
  /// El-Minshawi is on Al-Quran Cloud but missing from its list; the others
  /// come from EveryAyah.
  static const extra = <Reciter>[
    minshawi,
    Reciter(
      id: 'ea.minshawi_mujawwad',
      name: 'محمد صديق المنشاوي (المجوّد)',
      englishName: 'Mohamed Siddiq El-Minshawi (Mujawwad)',
      everyAyah: 'Minshawy_Mujawwad_64kbps',
    ),
    Reciter(
      id: 'ea.banna',
      name: 'محمود علي البنا',
      englishName: 'Mahmoud Ali Al-Banna',
      everyAyah: 'mahmoud_ali_al_banna_32kbps',
    ),
    Reciter(
      id: 'ea.mustafa_ismail',
      name: 'مصطفى إسماعيل',
      englishName: 'Mustafa Ismail',
      everyAyah: 'Mustafa_Ismail_48kbps',
      // the recording has surahs 1–2 and 46–114 (74 and 78 are missing a
      // few verses, so they are left out too)
      missing: {
        3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, //
        22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, //
        39, 40, 41, 42, 43, 44, 45, 74, 78,
      },
    ),
  ];

  /// The order at the top of the list (the rest follow in the API's order);
  /// also the list used when it cannot be downloaded.
  static const fallbackList = <Reciter>[
    alafasy,
    Reciter(
      id: 'ar.husary',
      name: 'محمود خليل الحصري',
      englishName: 'Mahmoud Khalil Al-Husary',
    ),
    ...extra,
    Reciter(
      id: 'ar.hudhaify',
      name: 'علي بن عبد الرحمن الحذيفي',
      englishName: 'Ali Al-Hudhaify',
    ),
    Reciter(
      id: 'ar.muhammadjibreel',
      name: 'محمد جبريل',
      englishName: 'Muhammad Jibreel',
    ),
  ];

  static Reciter? byId(String id) {
    for (final r in fallbackList) {
      if (r.id == id) return r;
    }
    return null;
  }
}

/// The surah a reciter's (partial) recording doesn't have.
class SurahNotRecorded implements Exception {
  const SurahNotRecorded(this.reciter);
  final Reciter reciter;
}

/// Number of verses of each surah (1–114), to build the EveryAyah addresses.
const ayahCounts = <int>[
  7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, //
  111, 110, 98, 135, 112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73, //
  54, 45, 83, 182, 88, 75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60, //
  49, 62, 55, 78, 96, 29, 22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52, //
  44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19, //
  26, 30, 20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, //
  6, 3, 5, 4, 5, 6,
];
