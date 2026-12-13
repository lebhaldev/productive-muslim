import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nurday/data/places/mosques.dart';
import 'package:nurday/features/places/mosques_screen.dart';

import 'helpers.dart';

void main() {
  const lat = 51.5074, lon = -0.1278;

  test('parses nodes and ways with centres, nearest first', () {
    final list = parseOverpass(fixture('overpass_mosques.json'), lat, lon);
    expect(list.map((m) => '${m.osmType}/${m.osmId}'), [
      'way/2002',
      'node/1003',
      'node/1001',
    ]);
    expect(list.first.name, isNull);
    expect(list[1].name, 'Fixture Mosque Near');
    expect(list.first.distanceM, inInclusiveRange(150, 250));
    expect(list.last.distanceM, inInclusiveRange(4000, 4500));
  });

  test('query asks for Muslim places of worship, rounded position', () {
    final q = MosqueClient.query(51.507412, -0.127812, 5000);
    expect(q, contains('["amenity"="place_of_worship"]["religion"="muslim"]'));
    expect(q, contains('node['));
    expect(q, contains('way['));
    expect(q, contains('(around:5000,51.507,-0.128)'));
    expect(q, contains('out center'));
    expect(q, isNot(contains('51.5074')));
  });

  test('widens to 15 km when fewer than five are within 5 km', () async {
    final asked = <String>[];
    final client = MosqueClient(
      MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.headers['User-Agent'], 'Nurday/1.2 (Android app)');
        asked.add(req.bodyFields['data']!);
        return http.Response(fixture('overpass_mosques.json'), 200);
      }),
    );
    final r = await client.nearby(lat, lon);
    expect(r.radiusM, 15000);
    expect(r.mosques, hasLength(3));
    expect(asked, hasLength(2));
    expect(asked.first, contains('around:5000'));
    expect(asked.last, contains('around:15000'));
  });

  test('errors say offline, busy or failed', () async {
    Future<MosqueError> kind(http.Client c) async {
      try {
        await MosqueClient(c).within(lat, lon, 5000);
      } on MosqueSearchException catch (e) {
        return e.kind;
      }
      fail('no error');
    }

    expect(
      await kind(MockClient((_) async => throw const SocketException('x'))),
      MosqueError.offline,
    );
    expect(
      await kind(MockClient((_) async => http.Response('', 429))),
      MosqueError.busy,
    );
    expect(
      await kind(MockClient((_) async => http.Response('<html>', 200))),
      MosqueError.failed,
    );
  });

  test('map links: geo with a label, and an openstreetmap.org page', () {
    const m = Mosque(osmType: 'way', osmId: 2002, lat: 51.508, lon: -0.125);
    final geo = m.geoUri('Fixture Mosque & Hall');
    expect(geo.scheme, 'geo');
    expect(
      geo.toString(),
      'geo:51.508000,-0.125000?q=51.508000,-0.125000'
      '(Fixture%20Mosque%20%26%20Hall)',
    );
    expect(m.webUri.toString(), 'https://www.openstreetmap.org/way/2002');
  });

  test('distances read in metres, then kilometres', () {
    expect(formatDistance(4), '10 m');
    expect(formatDistance(234), '230 m');
    expect(formatDistance(1234), '1.2 km');
    expect(formatDistance(12345), '12 km');
  });
}
