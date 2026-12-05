import 'package:material_ui/material_ui.dart';

import '../../core/settings/tr.dart';
import 'data/reciter.dart';

/// What to tell the user when a recitation couldn't play.
String audioErrorText(BuildContext context, Object? error) {
  if (error is SurahNotRecorded) {
    final r = error.reciter;
    final note = r.partialNote(context.isArabic) ?? '';
    return context.tr(
      "${r.englishName}'s recording doesn't have this surah ($note). Choose another reciter for it.",
      'تسجيل ${r.name} لا يشمل هذه السورة ($note). اختر قارئًا آخر لها.',
    );
  }
  return context.tr(
    "Couldn't play the recitation. Check your internet connection and try again. Downloaded surahs play without internet.",
    'تعذّر تشغيل التلاوة. تحقق من اتصالك بالإنترنت ثم حاول مرة أخرى. السور المنزّلة تعمل دون إنترنت.',
  );
}
