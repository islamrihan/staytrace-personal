import 'dart:io';
import 'package:test/test.dart';
import 'package:staytrace/core/countries.dart';
import 'package:staytrace/core/file_observation.dart';
import 'package:staytrace/core/export.dart';
import 'package:staytrace/core/models.dart';
import 'package:staytrace/core/reconstruct.dart';

void main() {
  late CountryLookup lookup;
  setUpAll(
    () => lookup = CountryLookup.decode(
      File('assets/countries.json').readAsStringSync(),
    ),
  );
  Map<String, dynamic> file(Map<String, dynamic> metadata) => {
    'reference': 'test/IMG_0001.HEIC',
    'size': 1000,
    'modifiedAt': '2026-12-01T12:00:00Z',
    'metadata': metadata,
  };
  test('EXIF original capture time retains raw values and unknown UTC', () {
    final o = fileObservation(
      file({
        'DateTimeOriginal': '2025:03:01 23:30:00',
        'latitude': 51.5074,
        'longitude': -0.1278,
      }),
      lookup,
    );
    expect(o.calendarDate, '2025-03-01');
    expect(o.code, 'GB');
    expect(o.utcKnown, isFalse);
    expect(o.scanOffsetMinutes, isNull);
    expect(o.rawMetadata['DateTimeOriginal'], '2025:03:01 23:30:00');
    expect(o.issues.join(), contains('timezone unknown'));
    final data = TravelData().addScan(
      ScanSnapshot(
        id: 'test',
        start: '2025-01-01',
        end: '2025-12-31',
        limited: true,
        observationIds: [o.id],
      ),
      [o],
    );
    final export = observationsCsv(visibleVisits(data), data);
    expect(export, contains('"test/IMG_0001.HEIC","","2025-03-01"'));
    expect(export, contains('UTC Known'));
  });
  test(
    'explicit EXIF offset produces correct UTC without changing observed day',
    () {
      final o = fileObservation(
        file({
          'DateTimeOriginal': '2025:03:02 00:30:00',
          'OffsetTimeOriginal': '+03:00',
          'latitude': 30.0444,
          'longitude': 31.2357,
        }),
        lookup,
      );
      expect(o.calendarDate, '2025-03-02');
      expect(o.utcKnown, isTrue);
      expect(o.instant!.toIso8601String(), '2025-03-01T21:30:00.000Z');
    },
  );
  test(
    'file modification and digitization dates never replace missing capture date',
    () {
      final o = fileObservation(
        file({
          'CreateDate': '2025:03:01 12:00:00',
          'latitude': 51.5074,
          'longitude': -0.1278,
        }),
        lookup,
      );
      expect(o.instant, isNull);
      expect(o.calendarDate, '');
      expect(o.usable, isFalse);
      expect(o.modifiedAt, '2026-12-01T12:00:00Z');
    },
  );
  test('invalid EXIF calendar dates and future dates remain unresolved', () {
    for (final date in [
      '2025:02:30 12:00:00',
      '2025:01:01 25:00:00',
      '2999:01:01 12:00:00',
    ]) {
      expect(
        fileObservation(file({'DateTimeOriginal': date}), lookup).usable,
        isFalse,
      );
    }
  });
  test('no GPS is never assigned a country; read failures retained', () {
    final o = fileObservation({
      ...file({'DateTimeOriginal': '2025:03:01 12:00:00'}),
      'error': 'Unreadable EXIF',
    }, lookup);
    expect(o.country, isNull);
    expect(o.issues.join(), contains('Unreadable EXIF'));
    expect(Observation.fromJson(o.toJson()).rawMetadata, o.rawMetadata);
  });
  test(
    'older saved observations still load without the new provenance fields',
    () {
      final o = fileObservation(
        file({'DateTimeOriginal': '2025:03:01 12:00:00'}),
        lookup,
      );
      final old = o.toJson()
        ..remove('utcKnown')
        ..remove('rawMetadata');
      expect(Observation.fromJson(old).utcKnown, isTrue);
    },
  );
}
