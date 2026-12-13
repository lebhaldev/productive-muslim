import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:math' as math;

import 'package:http/http.dart' as http;

/// A mosque from OpenStreetMap (a node, or a way with its centre).
class Mosque {
  const Mosque({
    required this.osmType,
    required this.osmId,
    required this.lat,
    required this.lon,
    this.name,
    this.distanceM = 0,
  });

  /// `node` or `way`.
  final String osmType;
  final int osmId;
  final double lat;
  final double lon;

  /// Null when OpenStreetMap has no name for it.
  final String? name;

  /// From where the search was made, in metres.
  final double distanceM;

  /// Opens the place in the maps app of the phone, with its name as the label.
  Uri geoUri(String label) {
    final at = '${lat.toStringAsFixed(6)},${lon.toStringAsFixed(6)}';
    return Uri.parse('geo:$at?q=$at(${Uri.encodeComponent(label)})');
  }

  /// The place on openstreetmap.org, when no maps app takes geo: links.
  Uri get webUri => Uri.https('www.openstreetmap.org', '/$osmType/$osmId');
}

/// Why a search failed, so the screen can say something useful.
enum MosqueError { offline, busy, failed }

class MosqueSearchException implements Exception {
  const MosqueSearchException(this.kind);
  final MosqueError kind;
  @override
  String toString() => 'Mosque search failed (${kind.name})';
}

/// Great-circle distance in metres.
double distanceMetres(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLon = rad(lon2 - lon1);
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

/// Finds mosques near a point with the Overpass API (OpenStreetMap data,
/// ODbL). Called only when the user asks; nothing runs in the background.
class MosqueClient {
  MosqueClient(this._http);
  final http.Client _http;

  static const endpoint = 'https://overpass-api.de/api/interpreter';

  /// Names the app, with no personal data (Overpass asks for one).
  static const userAgent = 'Nurday/1.2 (Android app)';

  static const nearRadiusM = 5000;
  static const wideRadiusM = 15000;

  /// Fewer than this within [nearRadiusM] and the search widens.
  static const enough = 5;

  /// Overpass query for mosques within [radiusM] of a point. The point is
  /// rounded to about 100 m, so the exact position never leaves the phone.
  static String query(double lat, double lon, int radiusM) {
    final at =
        '(around:$radiusM,${lat.toStringAsFixed(3)},${lon.toStringAsFixed(3)})';
    const tags = '["amenity"="place_of_worship"]["religion"="muslim"]';
    return '[out:json][timeout:25];'
        '(node$tags$at;way$tags$at;);'
        'out center tags;';
  }

  /// Mosques within 5 km, or 15 km when fewer than five are that close,
  /// nearest first.
  Future<({List<Mosque> mosques, int radiusM})> nearby(
    double lat,
    double lon,
  ) async {
    final near = await within(lat, lon, nearRadiusM);
    if (near.length >= enough) return (mosques: near, radiusM: nearRadiusM);
    final wide = await within(lat, lon, wideRadiusM);
    return (mosques: wide, radiusM: wideRadiusM);
  }

  Future<List<Mosque>> within(double lat, double lon, int radiusM) async {
    final http.Response res;
    try {
      res = await _http
          .post(
            Uri.parse(endpoint),
            headers: const {
              'User-Agent': userAgent,
              'Accept': 'application/json',
            },
            body: {'data': query(lat, lon, radiusM)},
          )
          .timeout(const Duration(seconds: 30));
    } on SocketException {
      throw const MosqueSearchException(MosqueError.offline);
    } on http.ClientException {
      throw const MosqueSearchException(MosqueError.offline);
    } on TimeoutException {
      throw const MosqueSearchException(MosqueError.busy);
    }
    if (res.statusCode == 429 || res.statusCode == 504) {
      throw const MosqueSearchException(MosqueError.busy);
    }
    if (res.statusCode != 200) {
      throw const MosqueSearchException(MosqueError.failed);
    }
    try {
      return parseOverpass(utf8.decode(res.bodyBytes), lat, lon);
    } catch (_) {
      throw const MosqueSearchException(MosqueError.failed);
    }
  }
}

/// Reads an Overpass JSON answer; nearest first.
List<Mosque> parseOverpass(String body, double fromLat, double fromLon) {
  final json = jsonDecode(body) as Map<String, dynamic>;
  final out = <Mosque>[];
  final seen = <String>{};
  for (final e in (json['elements'] as List? ?? const [])) {
    final m = e as Map<String, dynamic>;
    final type = m['type'] as String?;
    final id = (m['id'] as num?)?.toInt();
    final center = m['center'] as Map<String, dynamic>?;
    final lat = ((m['lat'] ?? center?['lat']) as num?)?.toDouble();
    final lon = ((m['lon'] ?? center?['lon']) as num?)?.toDouble();
    if (type == null || id == null || lat == null || lon == null) continue;
    if (!seen.add('$type/$id')) continue;
    final tags = (m['tags'] as Map?)?.cast<String, dynamic>() ?? const {};
    final name = (tags['name'] as String?)?.trim();
    out.add(
      Mosque(
        osmType: type,
        osmId: id,
        lat: lat,
        lon: lon,
        name: name == null || name.isEmpty ? null : name,
        distanceM: distanceMetres(fromLat, fromLon, lat, lon),
      ),
    );
  }
  out.sort((a, b) => a.distanceM.compareTo(b.distanceM));
  return out;
}
