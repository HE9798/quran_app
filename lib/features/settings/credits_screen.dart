import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/settings/tr.dart';
import '../../core/theme/app_palette.dart';

/// Settings > Credits & sources: where everything in the app comes from.
/// (The app itself is anonymous: no developer names here, on purpose.)
/// When a new source is added to the app, add it here too.
class CreditsScreen extends StatelessWidget {
  const CreditsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: context.tr('Back', 'رجوع'),
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => context.canPop() ? context.pop() : context.go('/settings'),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                context.tr('Credits & sources', 'المصادر والشكر'),
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.3),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            context.tr(
              'Werd of the Day is a free charity app. Everything in it comes from the sources below. May Allah reward everyone who made them.',
              'ورد اليوم تطبيق خيري مجاني، وكل ما فيه من المصادر التالية. جزى الله خيرًا كل من عمل عليها.',
            ),
            style: TextStyle(fontSize: 14, color: p.muted, height: 1.5),
          ),
        ),
        for (final section in _sections) ...[
          const SizedBox(height: 18),
          _SectionTitle(context.tr(section.en, section.ar)),
          _Card(
            children: [
              for (final c in section.items) _Credit(c),
            ],
          ),
        ],
        const SizedBox(height: 18),
        _Card(
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.description_outlined),
              title: Text(context.tr('Open-source licences', 'تراخيص البرمجيات مفتوحة المصدر')),
              subtitle: Text(context.tr(
                  'The app is built with Flutter and open-source packages',
                  'التطبيق مبني بـ Flutter وحزم برمجية مفتوحة المصدر')),
              trailing: Icon(Icons.chevron_right_rounded, color: p.muted),
              onTap: () => showLicensePage(
                context: context,
                applicationName: context.tr('Werd of the Day', 'ورد اليوم'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// One source: what it is used for, and where it comes from.
class _C {
  const _C(this.en, this.ar, this.fromEn, this.fromAr);
  final String en, ar, fromEn, fromAr;
}

class _S {
  const _S(this.en, this.ar, this.items);
  final String en, ar;
  final List<_C> items;
}

const _sections = <_S>[
  _S('The Quran', 'القرآن الكريم', [
    _C(
      'Quran text (Uthmani script)',
      'نص القرآن (الرسم العثماني)',
      'Tanzil Project (tanzil.net), through Al-Quran Cloud (alquran.cloud)',
      'مشروع تنزيل (tanzil.net)، عبر Al-Quran Cloud (alquran.cloud)',
    ),
    _C(
      'Mushaf pages',
      'صفحات المصحف',
      'The Madinah Mushaf by the King Fahd Glorious Quran Printing Complex. Page images from the Quran project of King Saud University (quran.ksu.edu.sa)',
      'مصحف المدينة النبوية من مجمع الملك فهد لطباعة المصحف الشريف. صور الصفحات من مشروع المصحف بجامعة الملك سعود (quran.ksu.edu.sa)',
    ),
    _C(
      'Tajweed mushaf pages',
      'صفحات مصحف التجويد',
      'The colour-coded tajweed mushaf (Dar al-Ma\'arifah). Page images from the Quran project of King Saud University (quran.ksu.edu.sa)',
      'مصحف التجويد الملوّن (دار المعرفة). صور الصفحات من مشروع المصحف بجامعة الملك سعود (quran.ksu.edu.sa)',
    ),
    _C(
      'Recitations',
      'التلاوات',
      'The reciters named in the app. Audio from Al-Quran Cloud (Islamic Network), and for El-Minshawi (Mujawwad), Al-Banna and Mustafa Ismail from EveryAyah (everyayah.com)',
      'القرّاء المذكورون في التطبيق. الصوتيات من Al-Quran Cloud (Islamic Network)، ولتلاوات المنشاوي (المجوّد) والبنا ومصطفى إسماعيل من EveryAyah (everyayah.com)',
    ),
    _C(
      'Adhan recordings',
      'تسجيلات الأذان',
      'The muezzins named in the app. Recordings from the adhan-mp3 collection by Kiwifu (github.com/Kiwifu/adhan-mp3)',
      'المؤذنون المذكورون في التطبيق. التسجيلات من مجموعة adhan-mp3 من Kiwifu (github.com/Kiwifu/adhan-mp3)',
    ),
  ]),
  _S('Tafsir and translation', 'التفسير والترجمة', [
    _C(
      'Al-Tafsir al-Muyassar, Tafsir al-Jalalayn',
      'التفسير الميسر، تفسير الجلالين',
      'Al-Muyassar by the King Fahd Glorious Quran Printing Complex. Both through Al-Quran Cloud',
      'الميسر من إعداد مجمع الملك فهد لطباعة المصحف الشريف. وكلاهما عبر Al-Quran Cloud',
    ),
    _C(
      'Saheeh International (English)',
      'ترجمة صحيح إنترناشيونال (الإنجليزية)',
      'Saheeh International, through Al-Quran Cloud',
      'صحيح إنترناشيونال، عبر Al-Quran Cloud',
    ),
    _C(
      'Other tafsirs and translations',
      'التفاسير والترجمات الأخرى',
      'Ibn Kathir, al-Sa\'di, al-Tabari, al-Qurtubi, al-Baghawi, al-Wasit and the translations in the list: each by the author named in the app, through the Quran.com API (Quran Foundation)',
      'ابن كثير، والسعدي، والطبري، والقرطبي، والبغوي، والوسيط، والترجمات في القائمة: كلٌّ لمؤلفه المذكور في التطبيق، عبر واجهة Quran.com (Quran Foundation)',
    ),
  ]),
  _S('Hadith', 'الحديث', [
    _C(
      'Sahih al-Bukhari, Sahih Muslim, Nawawi\'s Forty, Hadith Qudsi',
      'صحيح البخاري، صحيح مسلم، الأربعون النووية، الأحاديث القدسية',
      'hadith-api by fawazahmed0 (github.com/fawazahmed0/hadith-api)',
      'hadith-api من fawazahmed0 (github.com/fawazahmed0/hadith-api)',
    ),
  ]),
  _S('Athkar and duas', 'الأذكار والأدعية', [
    _C(
      'Morning and evening athkar',
      'أذكار الصباح والمساء',
      'Hisn al-Muslim by Sa\'id ibn Wahf al-Qahtani (hisnmuslim.com), and azkar-api by nawafalqari (GitHub)',
      'حصن المسلم للشيخ سعيد بن وهف القحطاني (hisnmuslim.com)، وazkar-api من nawafalqari (GitHub)',
    ),
    _C(
      'Duas from the Quran and the Sunnah',
      'أدعية من القرآن والسنة',
      'The verses from the Tanzil text, the hadith from hadith-api (fawazahmed0)',
      'الآيات من نص مشروع تنزيل، والأحاديث من hadith-api (fawazahmed0)',
    ),
  ]),
  _S('Hajj and Umrah', 'الحج والعمرة', [
    _C(
      'The rites, step by step',
      'المناسك خطوة بخطوة',
      'Following the known manasik guides (Sheikh Ibn Baz, al-Tahqiq wal-Idah; the pilgrim\'s guide). Supplications from Hisn al-Muslim; evidence from Sahih al-Bukhari and Sahih Muslim',
      'وفق كتب المناسك المعروفة (التحقيق والإيضاح للشيخ ابن باز، ودليل الحاج والمعتمر). الأدعية من حصن المسلم، والأدلة من صحيحي البخاري ومسلم',
    ),
  ]),
  _S('Prayer times and tools', 'مواقيت الصلاة والأدوات', [
    _C(
      'Prayer times',
      'مواقيت الصلاة',
      'AlAdhan API (aladhan.com, Islamic Network)',
      'واجهة الأذان AlAdhan (aladhan.com، Islamic Network)',
    ),
    _C(
      'Place names',
      'أسماء الأماكن',
      'Your phone\'s location service',
      'خدمة الموقع في هاتفك',
    ),
    _C(
      'Qibla direction and Hijri calendar',
      'اتجاه القبلة والتقويم الهجري',
      'Calculated on your phone. The Hijri date uses the standard calculated calendar, so it can differ by a day from the moon sighting',
      'تُحسب على هاتفك. التاريخ الهجري بالتقويم الحسابي المعتاد، لذا قد يختلف يومًا عن رؤية الهلال',
    ),
  ]),
  _S('Fonts', 'الخطوط', [
    _C(
      'Amiri (Arabic) and Plus Jakarta Sans',
      'أميري (العربي) وPlus Jakarta Sans',
      'Amiri by Khaled Hosny, Plus Jakarta Sans by Tokotype. Both under the SIL Open Font License, through Google Fonts',
      'أميري لخالد حسني، وPlus Jakarta Sans من Tokotype. كلاهما برخصة SIL Open Font License، عبر Google Fonts',
    ),
  ]),
];

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      ),
    );
  }
}

class _Credit extends StatelessWidget {
  const _Credit(this.c);
  final _C c;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.tr(c.en, c.ar), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(context.tr(c.fromEn, c.fromAr), style: TextStyle(fontSize: 13, color: p.muted, height: 1.45)),
        ],
      ),
    );
  }
}
