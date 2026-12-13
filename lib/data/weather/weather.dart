import 'dart:convert';

import 'package:http/http.dart' as http;

import '../db/database.dart';

/// Weather snapshot, stored in Celsius and converted for display.
class Weather {
  const Weather({
    required this.nowC,
    required this.hiC,
    required this.loC,
    required this.code,
    required this.place,
    this.windKmh,
    this.lat,
    this.lon,
    this.countryCode,
  });

  final double nowC;
  final double hiC;
  final double loC;
  final int code;
  final String place;

  /// Wind speed at 10 m; null in snapshots saved before 1.1.
  final double? windKmh;

  /// Where the forecast is for; also used for prayer times and Qibla.
  final double? lat;
  final double? lon;

  /// ISO country code from geocoding, used to suggest a prayer method.
  final String? countryCode;

  String get condition => conditionLabel(code);

  Map<String, dynamic> toJson() => {
    'nowC': nowC,
    'hiC': hiC,
    'loC': loC,
    'code': code,
    'place': place,
    'windKmh': windKmh,
    'lat': lat,
    'lon': lon,
    'countryCode': countryCode,
  };

  factory Weather.fromJson(Map<String, dynamic> j) => Weather(
    nowC: (j['nowC'] as num).toDouble(),
    hiC: (j['hiC'] as num).toDouble(),
    loC: (j['loC'] as num).toDouble(),
    code: j['code'] as int,
    place: j['place'] as String,
    windKmh: (j['windKmh'] as num?)?.toDouble(),
    lat: (j['lat'] as num?)?.toDouble(),
    lon: (j['lon'] as num?)?.toDouble(),
    countryCode: j['countryCode'] as String?,
  );
}

/// WMO weather codes as used by Open-Meteo.
String conditionLabel(int code) {
  if (code == 0) return 'Clear';
  if (code <= 2) return 'Light cloud';
  if (code == 3) return 'Overcast';
  if (code <= 48) return 'Fog';
  if (code <= 57) return 'Drizzle';
  if (code <= 67) return 'Rain';
  if (code <= 77) return 'Snow';
  if (code <= 82) return 'Showers';
  if (code <= 86) return 'Snow showers';
  return 'Thunderstorm';
}

/// The design's eight icon groups (design 2026-10-26, section 12).
enum WeatherKind {
  clear,
  partlyCloudy,
  cloudy,
  fog,
  rain,
  snow,
  thunder,
  windy,
}

/// Open-Meteo weather_code to icon group; wind of 40 km/h or more shows
/// as windy unless there is rain, snow or thunder.
WeatherKind weatherKind(int code, {double? windKmh}) {
  final kind = switch (code) {
    0 => WeatherKind.clear,
    1 || 2 => WeatherKind.partlyCloudy,
    3 => WeatherKind.cloudy,
    45 || 48 => WeatherKind.fog,
    >= 51 && <= 67 || >= 80 && <= 82 => WeatherKind.rain,
    >= 71 && <= 77 || 85 || 86 => WeatherKind.snow,
    >= 95 && <= 99 => WeatherKind.thunder,
    _ => WeatherKind.cloudy,
  };
  final wet = const {
    WeatherKind.rain,
    WeatherKind.snow,
    WeatherKind.thunder,
  }.contains(kind);
  return (windKmh ?? 0) >= 40 && !wet ? WeatherKind.windy : kind;
}

/// One geocoding result, e.g. London, England, United Kingdom.
class CityOption {
  const CityOption({
    required this.name,
    required this.lat,
    required this.lon,
    this.region,
    this.country,
    this.countryCode,
  });

  final String name;
  final double lat;
  final double lon;
  final String? region;
  final String? country;
  final String? countryCode;

  String get label => [name, ?region, ?country].join(', ');

  factory CityOption.fromJson(Map<String, dynamic> j) => CityOption(
    name: j['name'] as String,
    lat: (j['latitude'] as num).toDouble(),
    lon: (j['longitude'] as num).toDouble(),
    region: j['admin1'] as String?,
    country: j['country'] as String?,
    countryCode: j['country_code'] as String?,
  );
}

String formatTemp(double c, {required bool fahrenheit}) =>
    '${(fahrenheit ? c * 9 / 5 + 32 : c).round()}°';

class WeatherState {
  const WeatherState({this.weather, this.fetchedAt, this.error});
  final Weather? weather;
  final DateTime? fetchedAt;
  final String? error;
}

/// Open-Meteo forecast and geocoding (no key). Location is only sent here (TR-8).
class WeatherService {
  WeatherService(this._http, this.db, this.now);
  final http.Client _http;
  final AppDatabase db;
  final DateTime Function() now;

  /// A snapshot younger than this is shown without asking Open-Meteo again.
  static const fresh = Duration(minutes: 30);

  /// Returns the cached snapshot when it is recent and for the same place,
  /// fresh weather when online, otherwise the last snapshot for this place.
  Future<WeatherState> load({
    String? city,
    double? lat,
    double? lon,
    String? placeName,
    String? countryCode,
  }) async {
    bool samePlace(Weather w) {
      if (lat != null && lon != null) {
        // Same spot and same name (a place named since is fetched again).
        return w.place == (placeName ?? 'My location') &&
            w.lat != null &&
            w.lon != null &&
            (w.lat! - lat).abs() < 0.01 &&
            (w.lon! - lon).abs() < 0.01;
      }
      if (city != null && city.trim().isNotEmpty) {
        // Typed text is geocoded; the snapshot keeps the found name.
        final typed = city.trim().toLowerCase();
        final found = w.place.trim().toLowerCase();
        return typed == found || typed.startsWith('$found,');
      }
      return true;
    }

    final recent = await _cached(samePlace);
    if (recent != null &&
        recent.fetchedAt != null &&
        now().difference(recent.fetchedAt!).abs() < fresh) {
      return recent;
    }
    try {
      double la, lo;
      String place;
      String? country;
      if (lat != null && lon != null) {
        la = lat;
        lo = lon;
        place = placeName ?? 'My location';
        country = countryCode;
      } else if (city != null && city.trim().isNotEmpty) {
        final geo = await _get(
          Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
            'name': city.trim(),
            'count': '1',
          }),
        );
        final results = (geo['results'] as List?) ?? const [];
        if (results.isEmpty) {
          return WeatherState(error: 'City "$city" not found');
        }
        final r = results.first as Map<String, dynamic>;
        la = (r['latitude'] as num).toDouble();
        lo = (r['longitude'] as num).toDouble();
        place = r['name'] as String;
        country = r['country_code'] as String?;
      } else {
        return await _cachedOr('Set a city in Settings', samePlace);
      }
      final body = await _get(
        Uri.https('api.open-meteo.com', '/v1/forecast', {
          'latitude': '$la',
          'longitude': '$lo',
          'current': 'temperature_2m,weather_code,wind_speed_10m',
          'daily': 'temperature_2m_max,temperature_2m_min',
          'timezone': 'auto',
          'forecast_days': '1',
        }),
      );
      final w = parseForecast(
        body,
        place,
        lat: la,
        lon: lo,
        countryCode: country,
      );
      final at = now();
      await db.putWeather(place, jsonEncode(w.toJson()), at);
      return WeatherState(weather: w, fetchedAt: at);
    } catch (_) {
      return _cachedOr('Open-Meteo could not be reached', samePlace);
    }
  }

  /// City suggestions while typing (Open-Meteo geocoding, no key).
  Future<List<CityOption>> searchCities(String query) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    final geo = await _get(
      Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': q,
        'count': '6',
      }),
    );
    return [
      for (final r in (geo['results'] as List?) ?? const [])
        CityOption.fromJson(r as Map<String, dynamic>),
    ];
  }

  /// The cached snapshot if [matches] its place (a snapshot for the
  /// previous city must not show under a new one).
  Future<WeatherState?> _cached(bool Function(Weather) matches) async {
    try {
      final c = await db.cachedWeather();
      if (c == null) return null;
      final w = Weather.fromJson(jsonDecode(c.payload) as Map<String, dynamic>);
      if (!matches(w)) return null;
      return WeatherState(weather: w, fetchedAt: c.fetchedAt);
    } catch (_) {
      return null;
    }
  }

  Future<WeatherState> _cachedOr(
    String error,
    bool Function(Weather) matches,
  ) async => await _cached(matches) ?? WeatherState(error: error);

  Future<Map<String, dynamic>> _get(Uri uri) async {
    final res = await _http.get(uri).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  static Weather parseForecast(
    Map<String, dynamic> body,
    String place, {
    double? lat,
    double? lon,
    String? countryCode,
  }) {
    final current = body['current'] as Map<String, dynamic>;
    final daily = body['daily'] as Map<String, dynamic>;
    return Weather(
      nowC: (current['temperature_2m'] as num).toDouble(),
      hiC: ((daily['temperature_2m_max'] as List).first as num).toDouble(),
      loC: ((daily['temperature_2m_min'] as List).first as num).toDouble(),
      code: current['weather_code'] as int,
      place: place,
      windKmh: (current['wind_speed_10m'] as num?)?.toDouble(),
      lat: lat,
      lon: lon,
      countryCode: countryCode,
    );
  }
}
