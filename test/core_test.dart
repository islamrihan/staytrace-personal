import 'dart:convert';
import 'dart:io';
import 'package:test/test.dart';
import 'package:staytrace/core/models.dart';
import 'package:staytrace/core/countries.dart';
import 'package:staytrace/core/reconstruct.dart';
import 'package:staytrace/core/export.dart';
import 'package:staytrace/services/storage.dart';

Observation photo(
  String id,
  String time,
  String? code, {
  String? calendar,
  double? lat,
}) => Observation(
  assetId: id,
  timestampSource: 'synthetic',
  instant: DateTime.parse(time).toUtc(),
  calendarDate: calendar ?? time.substring(0, 10),
  scanOffsetMinutes: 0,
  latitude: lat ?? (code == null ? null : 51.5),
  longitude: code == null ? null : -0.1,
  country: code == 'GB'
      ? 'United Kingdom'
      : code == 'EG'
      ? 'Egypt'
      : code,
  code: code,
  lookupVersion: 'test',
);
TravelData scanData(List<Observation> observations, [TravelData? old]) =>
    (old ?? TravelData()).addScan(
      ScanSnapshot(
        id: 'scan-${old?.scans.length ?? 0}',
        start: '2025-01-01',
        end: '2025-12-31',
        limited: false,
        observationIds: observations.map((o) => o.id).toList(),
      ),
      observations,
    );

void main() {
  test(
    'full-library scan mode survives backup and retains undated evidence',
    () {
      final undated = Observation(
        assetId: 'undated',
        timestampSource: 'library',
        calendarDate: '',
        lookupVersion: 'test',
        latitude: 51.5,
        longitude: -0.1,
        country: 'United Kingdom',
        code: 'GB',
      );
      final data = TravelData().addScan(
        ScanSnapshot(
          id: 'full',
          start: '1900-01-01',
          end: '2026-12-12',
          limited: false,
          allDates: true,
          observationIds: [undated.id],
        ),
        [undated],
      );
      final restored = TravelData.fromJson(
        jsonDecode(jsonEncode(data.toJson())),
      );
      expect(restored.scans.single.allDates, isTrue);
      expect(restored.active.single.id, undated.id);
      expect(visibleVisits(restored), isEmpty);
    },
  );
  test('older date-range scan snapshots remain compatible', () {
    final old = {
      'id': 'old',
      'start': '2025-01-01',
      'end': '2025-12-31',
      'limited': true,
      'observationIds': <String>[],
    };
    expect(ScanSnapshot.fromJson(old).allDates, isFalse);
  });
  test(
    'long gap warning uses elapsed time without splitting the country range',
    () {
      final result = reconstruct([
        photo('a', '2025-01-01T12:00:00Z', 'GB'),
        photo('b', '2025-01-31T12:00:01Z', 'GB'),
      ]);
      expect(result.length, 1);
      expect(result.single.issues.join(), contains('Long gap'));
      expect(result.single.dateStatus, 'Observed');
      final exact = reconstruct([
        photo('a', '2025-01-01T12:00:00Z', 'GB'),
        photo('b', '2025-01-31T12:00:00Z', 'GB'),
      ]);
      expect(exact.single.issues.join(), isNot(contains('Long gap')));
    },
  );
  test(
    'overlap detection marks nested ranges and leaves separated records clear',
    () {
      Visit record(String id, String start, String end) => Visit(
        id: id,
        start: start,
        end: end,
        country: 'United Kingdom',
        code: 'GB',
        reviewed: true,
        startStatus: DateStatus.estimated,
        endStatus: DateStatus.estimated,
      );
      final data = TravelData(
        reviews: [
          record('a', '2025-01-01', '2025-01-20'),
          record('b', '2025-01-02', '2025-01-03'),
          record('c', '2025-01-10', '2025-01-11'),
          record('d', '2025-02-01', '2025-02-02'),
        ],
      );
      final visits = visibleVisits(data);
      expect(
        visits
            .take(3)
            .every((v) => v.issues.any((i) => i.contains('Overlapping'))),
        isTrue,
      );
      expect(visits.last.issues.any((i) => i.contains('Overlapping')), isFalse);
    },
  );
  test('original offset is retained as distinct evidence provenance', () {
    final a = photo('a', '2025-03-01T12:00:00Z', 'GB');
    final b = Observation(
      assetId: a.assetId,
      timestampSource: a.timestampSource,
      calendarDate: a.calendarDate,
      instant: a.instant,
      lookupVersion: a.lookupVersion,
      latitude: a.latitude,
      longitude: a.longitude,
      country: a.country,
      code: a.code,
      scanOffsetMinutes: 60,
    );
    expect(a.id, isNot(b.id));
  });
  test(
    'reviewed evidence does not bridge new groups across a reviewed stay',
    () {
      final a = photo('a', '2025-03-01T12:00:00Z', 'GB');
      final b = photo('b', '2025-03-02T12:00:00Z', 'GB');
      final c = photo('c', '2025-03-03T12:00:00Z', 'GB');
      var data = scanData([b]);
      final v = visibleVisits(data).single;
      data = data.replaceReviews([v], [v.copy(reviewed: true)], 'review');
      data = scanData([a, b, c], data);
      final visits = visibleVisits(data);
      expect(visits.length, 3);
      expect(visits.every((v) => v.evidenceIds.length == 1), isTrue);
    },
  );
  test(
    'CSV preserves negative numeric GPS values without formula escaping',
    () {
      expect(
        csv([
          [-0.1278, '-formula'],
        ]),
        contains('"-0.1278","\'-formula"'),
      );
    },
  );
  late CountryLookup lookup;
  setUpAll(() {
    lookup = CountryLookup.decode(
      File('assets/countries.json').readAsStringSync(),
    );
  });
  test('country choices have unique ISO codes despite overseas geometry', () {
    expect(lookup.countries.any((c) => c.code == 'XK'), isFalse);
    expect(
      lookup.countries.map((c) => c.code).toSet().length,
      lookup.countries.length,
    );
    expect(lookup.countries.singleWhere((c) => c.code == 'FR').name, 'France');
  });
  test(
    'known inland coordinates identify countries using bundled boundaries',
    () {
      expect(lookup.lookup(51.5074, -0.1278).code, 'GB');
      expect(lookup.lookup(30.0444, 31.2357).code, 'EG');
      expect(lookup.lookup(39.9334, 32.8597).code, 'TR');
      expect(lookup.lookup(48.8566, 2.3522).code, 'FR');
      expect(lookup.lookup(-15.79, -47.88).code, 'BR');
    },
  );
  test('oceans, invalid GPS and border points are unresolved', () {
    expect(lookup.lookup(0, 0).code, isNull);
    expect(lookup.lookup(double.nan, 30).code, isNull);
    expect(lookup.lookup(91, 0).code, isNull);
    expect(lookup.lookup(49, -110).code, isNull);
    expect(lookup.lookup(51.129, 1.313).code, isNull); // Dover coastal buffer
  });
  test('polygon holes and multi-polygons do not fill lakes or oceans', () {
    final fixture = CountryLookup.decode(
      jsonEncode({
        'version': 'fixture',
        'features': [
          {
            'name': 'Test',
            'code': 'TT',
            'disputed': false,
            'polygons': [
              [
                [
                  [0, 0],
                  [10, 0],
                  [10, 10],
                  [0, 10],
                  [0, 0],
                ],
                [
                  [4, 4],
                  [6, 4],
                  [6, 6],
                  [4, 6],
                  [4, 4],
                ],
              ],
              [
                [
                  [20, 0],
                  [30, 0],
                  [30, 10],
                  [20, 10],
                  [20, 0],
                ],
              ],
            ],
          },
        ],
      }),
    );
    expect(fixture.lookup(2, 2).code, 'TT');
    expect(fixture.lookup(5, 5).code, isNull);
    expect(fixture.lookup(2, 22).code, 'TT');
    expect(fixture.lookup(2, 15).code, isNull);
  });
  test('chronological ordering and consecutive country observations', () {
    final a = photo('a', '2025-03-01T12:00:00Z', 'GB');
    final b = photo('b', '2025-03-10T12:00:00Z', 'GB');
    final result = reconstruct([b, a, a]);
    expect(result.length, 1);
    expect(result.single.start, '2025-03-01');
    expect(result.single.end, '2025-03-10');
    expect(result.single.evidenceIds.length, 2);
    expect(result.single.dateStatus, 'Observed');
  });
  test('multiple visits to the same country stay separate', () {
    final result = reconstruct([
      photo('a', '2025-03-01T12:00:00Z', 'GB'),
      photo('b', '2025-03-13T12:00:00Z', 'EG'),
      photo('c', '2025-03-25T12:00:00Z', 'GB'),
    ]);
    expect(result.map((v) => v.code), ['GB', 'EG', 'GB']);
    expect(result[0].end, '2025-03-01');
    expect(result[1].start, '2025-03-13');
    expect(
      result.every(
        (v) =>
            v.startStatus == DateStatus.observed &&
            v.endStatus == DateStatus.observed,
      ),
      isTrue,
    );
    expect(
      result.first.issues.join(),
      contains('arrival and departure unknown'),
    );
  });
  test('May to September Italy evidence forms one row before another country', () {
    final observations = [
      photo('a', '2022-05-03T12:00:00Z', 'IT'),
      photo('b', '2022-07-15T12:00:00Z', 'IT'),
      photo('c', '2022-09-20T12:00:00Z', 'IT'),
      photo('d', '2022-10-01T12:00:00Z', 'GB'),
      photo('e', '2022-12-01T12:00:00Z', 'IT'),
    ];
    final data = scanData(observations.reversed.toList());
    final result = visibleVisits(data);
    expect(result.map((v) => v.code), ['IT', 'GB', 'IT']);
    expect(result.first.start, '2022-05-03');
    expect(result.first.end, '2022-09-20');
    expect(result.first.evidenceIds.length, 3);
    expect(result.first.dateStatus, 'Observed');
    expect(result.first.issues.join(), contains('Long gap'));
    expect(historyCsv(result, data), contains('"2022-05-03","2022-09-20"'));
    for (final id in result.first.evidenceIds) {
      expect(observationsCsv(result, data), contains(id));
    }
  });
  test('missing GPS does not split or acquire the surrounding country', () {
    final unknown = photo('b', '2025-01-02T12:00:00Z', null);
    final result = reconstruct([
      photo('a', '2025-01-01T12:00:00Z', 'GB'),
      unknown,
      photo('c', '2025-01-03T12:00:00Z', 'GB'),
    ]);
    expect(result.length, 1);
    expect(result.single.evidenceIds.length, 2);
    expect(result.single.evidenceIds, isNot(contains(unknown.id)));
    expect(result.single.issues.join(), contains('Unresolved photo evidence'));
    expect(unknown.code, isNull);
    expect(reconstruct([photo('b', '2025-01-02T12:00:00Z', null)]), isEmpty);
  });
  test(
    'timezone instants sort correctly without discarding recorded calendar date',
    () {
      final a = photo('a', '2025-03-02T00:30:00+03:00', 'EG');
      final b = photo('b', '2025-03-01T23:30:00Z', 'GB');
      final result = reconstruct([b, a]);
      expect(result.first.code, 'EG');
      expect(result.first.start, '2025-03-02');
      expect(a.instant!.toIso8601String(), '2025-03-01T21:30:00.000Z');
      expect(Observation.fromJson(a.toJson()).calendarDate, '2025-03-02');
    },
  );
  test('same-day contradictory country observations and overlaps flagged', () {
    final data = scanData([
      photo('a', '2025-03-01T12:00:00Z', 'GB'),
      photo('b', '2025-03-01T12:00:00Z', 'EG'),
    ]);
    final result = visibleVisits(data);
    expect(result.length, 2);
    expect(
      result.every(
        (v) => v.issues.any((i) => i.contains('Multiple countries')),
      ),
      isTrue,
    );
    expect(
      result.every((v) => v.issues.any((i) => i.contains('Overlapping'))),
      isTrue,
    );
  });
  test(
    'manual confirmed dates survive changed metadata and removed assets',
    () {
      final original = photo('asset', '2025-03-01T12:00:00Z', 'GB');
      var data = scanData([original]);
      final visit = visibleVisits(data).single;
      final corrected = visit.copy(
        start: '2025-02-28',
        startStatus: DateStatus.confirmed,
        reviewed: true,
        verified: true,
        notes: 'Ticket',
      );
      data = data.replaceReviews([visit], [corrected], 'confirm');
      data = scanData([photo('asset', '2025-03-02T12:00:00Z', 'EG')], data);
      expect(visibleVisits(data).single.start, '2025-02-28');
      expect(visibleVisits(data).single.startStatus, DateStatus.confirmed);
      expect(
        visibleVisits(data).single.issues.join(),
        contains('absent or changed'),
      );
      expect(data.observations[original.id]!.code, 'GB');
      data = scanData([], data);
      expect(visibleVisits(data).single.notes, 'Ticket');
      final restored = TravelData.fromJson(
        jsonDecode(jsonEncode(data.toJson())),
      );
      expect(visibleVisits(restored).single.start, '2025-02-28');
      expect(restored.edits.single['action'], 'confirm');
    },
  );
  test('split/merge retain evidence and never confirm invented boundaries', () {
    final data = scanData([
      photo('a', '2025-03-01T12:00:00Z', 'GB'),
      photo('b', '2025-03-10T12:00:00Z', 'GB'),
    ]);
    final visit = visibleVisits(data).single;
    final split = splitVisit(visit, '2025-03-05', data);
    expect(split.first.endStatus, DateStatus.estimated);
    expect(split.last.startStatus, DateStatus.estimated);
    expect(
      split.expand((v) => v.evidenceIds).toSet(),
      visit.evidenceIds.toSet(),
    );
    final merged = mergeVisits(split.first, split.last);
    expect(merged.evidenceIds.length, 2);
    expect(merged.verified, isFalse);
  });
  test('CSV quotes notes, guards formulas, preserves IDs and date meaning', () {
    var data = scanData([photo('=asset', '2025-03-01T12:00:00Z', 'GB')]);
    final v = visibleVisits(
      data,
    ).single.copy(notes: '=SUM(1,2)\n"quoted"', reviewed: true);
    data = data.replaceReviews([], [v], 'notes');
    final csv = historyCsv([v], data);
    expect(csv, contains('"Start Date"'));
    expect(csv, contains('"2025-03-01"'));
    expect(csv, contains("\"'=SUM(1,2)\n\"\"quoted\"\""));
    expect(csv, contains('not entry/exit'));
    expect(csv, contains(v.id));
    final observations = observationsCsv([v], data);
    expect(observations, contains(v.evidenceIds.single));
    expect(observations, contains(v.id));
    expect(observations, contains("\"'=asset\""));
    expect(observations, contains('Original Capture Timezone'));
  });
  test('invalid dates and reversed records rejected', () {
    expect(validDay('2025-02-30'), isFalse);
    expect(
      () => Visit(
        id: 'a',
        start: '2025-03-02',
        end: '2025-03-01',
        country: 'UK',
        code: 'GB',
      ),
      throwsArgumentError,
    );
  });
  test('atomic persistence roundtrip and corruption detection', () async {
    final temp = await Directory.systemTemp.createTemp('staytrace-test-');
    try {
      final store = LocalStore(temp);
      final data = scanData([photo('a', '2025-03-01T12:00:00Z', 'GB')]);
      await store.save(data);
      expect((await store.load()).active.single.id, data.active.single.id);
      await store.save(scanData([], data));
      expect((await store.load()).observations.length, 1);
      final files =
          await temp
                .list()
                .where((f) => f.path.endsWith('.json'))
                .cast<File>()
                .toList()
            ..sort((a, b) => b.path.compareTo(a.path));
      await files.first.writeAsString('broken');
      await expectLater(store.load(), throwsFormatException);
    } finally {
      await temp.delete(recursive: true);
    }
  });
}
