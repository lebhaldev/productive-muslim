import 'dart:convert';

import 'package:http/http.dart' as http;

import '../db/database.dart';
import 'quran_client.dart';

/// One ayah of a surah as AlQuran Cloud sends it: the Arabic exactly as
/// received, and the translation if one was asked for.
typedef MushafAyah = ({int number, String arabic, String? translation});

/// A whole surah for the Quran text reader.
class MushafSurah {
  const MushafSurah({
    required this.number,
    required this.englishName,
    required this.ayahs,
    required this.textEdition,
    this.translationEdition,
    this.translator,
  });

  final int number;
  final String englishName;
  final List<MushafAyah> ayahs;

  /// AlQuran Cloud edition of the Arabic, e.g. `quran-uthmani`.
  final String textEdition;

  /// AlQuran Cloud edition of the translation, e.g. `en.sahih`.
  final String? translationEdition;

  /// The translator's name as the edition gives it, for the credit line.
  final String? translator;

  Map<String, Object?> toJson() => {
    'number': number,
    'englishName': englishName,
    'textEdition': textEdition,
    'translationEdition': translationEdition,
    'translator': translator,
    'ayahs': [
      for (final a in ayahs)
        {'n': a.number, 'ar': a.arabic, 'tr': a.translation},
    ],
  };

  factory MushafSurah.fromJson(Map<String, dynamic> j) => MushafSurah(
    number: j['number'] as int,
    englishName: j['englishName'] as String,
    textEdition: j['textEdition'] as String,
    translationEdition: j['translationEdition'] as String?,
    translator: j['translator'] as String?,
    ayahs: [
      for (final a in (j['ayahs'] as List).cast<Map>())
        (
          number: a['n'] as int,
          arabic: a['ar'] as String,
          translation: a['tr'] as String?,
        ),
    ],
  );
}

/// The Arabic text edition: Tanzil's Uthmani text, Hafs an Asim.
const mushafTextEdition = 'quran-uthmani';

/// The AlQuran Cloud edition for the app's translation, or null when the
/// translation is not served by AlQuran Cloud (the reader then shows Arabic
/// only).
String? alQuranCloudTranslation(Translation t) => switch (t) {
  Translation.sahih => 'en.sahih',
  Translation.khattab => null,
};

/// Fetches whole surahs from AlQuran Cloud and keeps each one on the phone
/// after the first load, so it opens offline later. The text is stored and
/// shown exactly as received: never trimmed, normalised or edited.
class MushafClient {
  MushafClient(this._http, this._db, this._now);
  final http.Client _http;
  final AppDatabase _db;
  final DateTime Function() _now;

  /// Day key the surahs are cached under (left out of backups, like all
  /// content caches).
  static const cacheDay = 'mushaf';

  static String cacheKind(int surah, String text, String? translation) =>
      'surah:$surah:$text:${translation ?? '-'}';

  /// Surah [number] with [translation] (an AlQuran Cloud edition or null).
  /// From the phone if it was loaded before; otherwise from AlQuran Cloud.
  Future<MushafSurah> surah(int number, {String? translation}) async {
    final kind = cacheKind(number, mushafTextEdition, translation);
    final cached = await _db.cachedContent(cacheDay, kind);
    if (cached != null) {
      try {
        return MushafSurah.fromJson(
          jsonDecode(cached.payload) as Map<String, dynamic>,
        );
      } catch (_) {
        // A damaged copy: fetch again below.
      }
    }
    final editions = [mushafTextEdition, ?translation].join(',');
    final body = await _get(
      Uri.parse(
        'https://api.alquran.cloud/v1/surah/$number/editions/$editions',
      ),
    );
    final MushafSurah s;
    try {
      s = parse(body, translation);
    } catch (_) {
      throw ContentSourceException(
        QuranClient.alQuranCloud,
        'unexpected response',
      );
    }
    await _db.putContent(cacheDay, kind, jsonEncode(s.toJson()), _now());
    return s;
  }

  Future<Map<String, dynamic>> _get(Uri uri) async {
    final http.Response res;
    try {
      res = await _http.get(uri).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ContentSourceException(QuranClient.alQuranCloud, 'no connection');
    }
    if (res.statusCode != 200) {
      throw ContentSourceException(
        QuranClient.alQuranCloud,
        'HTTP ${res.statusCode}',
      );
    }
    try {
      return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw ContentSourceException(
        QuranClient.alQuranCloud,
        'unexpected response',
      );
    }
  }

  /// Parses `/v1/surah/{n}/editions/quran-uthmani[,{translation}]`.
  static MushafSurah parse(Map<String, dynamic> body, String? translation) {
    final raw = body['data'];
    final data = (raw is List ? raw : [raw]).cast<Map<String, dynamic>>();
    Map<String, dynamic> byEdition(String id) =>
        data.firstWhere((d) => (d['edition'] as Map)['identifier'] == id);
    final ar = byEdition(mushafTextEdition);
    final tr = translation == null ? null : byEdition(translation);
    final trByNumber = {
      if (tr != null)
        for (final a in (tr['ayahs'] as List).cast<Map>())
          a['numberInSurah'] as int: a['text'] as String,
    };
    final ayahs = [
      for (final a in (ar['ayahs'] as List).cast<Map>())
        (
          number: a['numberInSurah'] as int,
          // Verbatim: the text is kept exactly as AlQuran Cloud sends it.
          arabic: a['text'] as String,
          translation: trByNumber[a['numberInSurah'] as int],
        ),
    ];
    if (ayahs.isEmpty) throw const FormatException('no ayahs');
    return MushafSurah(
      number: ar['number'] as int,
      englishName: ar['englishName'] as String,
      ayahs: ayahs,
      textEdition: mushafTextEdition,
      translationEdition: translation,
      translator: tr == null
          ? null
          : (tr['edition'] as Map)['englishName'] as String?,
    );
  }
}
