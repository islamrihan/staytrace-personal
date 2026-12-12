import 'countries.dart';
import 'models.dart';

/// File metadata is not a Photos-library asset. Retain the relative path and
/// source tags. Never use filesystem modification time as a capture date.
Observation fileObservation(Map<String, dynamic> file, CountryLookup lookup) {
  final raw = Map<String, dynamic>.from(file['metadata'] ?? {});
  final issues = <String>[
    'Selected file copies only; completeness of the iPhone library is unknown',
    'GPS metadata does not prove who travelled; shared photos and duplicates need review',
  ];
  final stamp = raw['DateTimeOriginal']?.toString();
  DateTime? instant;
  var calendar = '', utcKnown = false;
  final offset = raw['OffsetTimeOriginal']?.toString().trim();
  final match = stamp == null
      ? null
      : RegExp(
          r'^(\d{4})[:\-](\d{2})[:\-](\d{2})[ T](\d{2}):(\d{2}):(\d{2})',
        ).firstMatch(stamp);
  if (match != null) {
    final date = '${match[1]}-${match[2]}-${match[3]}';
    final time = '${match[4]}:${match[5]}:${match[6]}';
    if (validDay(date) &&
        int.parse(match[4]!) < 24 &&
        int.parse(match[5]!) < 60 &&
        int.parse(match[6]!) < 60) {
      calendar = date;
      if (offset != null &&
          RegExp(r'^[+-](?:0\d|1[0-4]):[0-5]\d$').hasMatch(offset) &&
          !(offset.substring(1, 3) == '14' && offset.substring(4) != '00')) {
        instant = DateTime.tryParse('${date}T$time$offset')?.toUtc();
        utcKnown = instant != null;
      }
      if (instant == null) {
        // A UTC-shaped value is used only to sort floating EXIF wall times.
        // It is explicitly not an observed UTC instant and is never exported
        // as one. The unmodified EXIF date and offset remain in rawMetadata.
        instant = DateTime.parse('${date}T${time}Z');
        issues.add(
          'Capture timezone unknown. Ordering uses floating EXIF wall time, not a verified UTC instant.',
        );
      }
      if (int.parse(match[4]!) < 2 || int.parse(match[4]!) >= 22) {
        issues.add(
          'Near midnight: check travel date and timezone against independent records',
        );
      }
      if (date.compareTo(day(DateTime.now())) > 0) {
        issues.add('Future capture date is implausible and requires review');
        instant = null;
      }
    }
  }
  if (instant == null) {
    issues.add(
      'Original capture date missing or invalid. File modification date was not substituted.',
    );
  }
  if (file['error'] != null) {
    issues.add('Metadata could not be read: ${file['error']}');
  }
  final lat = (raw['latitude'] as num?)?.toDouble(),
      lon = (raw['longitude'] as num?)?.toDouble();
  var country = const CountryMatch(null, null, 'GPS metadata missing');
  if (lat != null && lon != null) {
    country = lookup.lookup(lat, lon);
  }
  if (country.issue != null) {
    issues.add(country.issue!);
  }
  return Observation(
    assetId: file['reference'],
    timestampSource: 'EXIF DateTimeOriginal in selected file',
    calendarDate: calendar,
    instant: instant,
    utcKnown: utcKnown,
    lookupVersion: lookup.version,
    latitude: lat?.isFinite == true ? lat : null,
    longitude: lon?.isFinite == true ? lon : null,
    country: country.name,
    code: country.code,
    modifiedAt: file['modifiedAt'],
    rawMetadata: {
      ...raw,
      'fileSize': file['size'],
      'relativePath': file['reference'],
    },
    issues: issues,
  );
}
