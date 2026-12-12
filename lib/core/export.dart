import 'dart:convert';
import 'models.dart';

// Quoting handles commas/newlines; prefix spreadsheet formulas in all textual
// cells, including asset identifiers and user notes. UTF-8 BOM added by writer.
String csv(List<List<Object?>> rows) {
  final content = rows
      .map(
        (row) => row
            .map((value) {
              var text = value?.toString() ?? '';
              if (value is String &&
                  RegExp(r'^\s*[=+@\-\t\r]').hasMatch(text)) {
                text = "'$text";
              }
              return '"${text.replaceAll('"', '""')}"';
            })
            .join(','),
      )
      .join('\r\n');
  return '$content\r\n';
}

String historyCsv(List<Visit> visits, TravelData data) => csv([
  [
    'Record ID',
    'Start Date',
    'End Date',
    'Country',
    'Country Code',
    'Date Status',
    'Supporting Photo Count',
    'Notes',
    'Start Date Status',
    'End Date Status',
    'Verified',
    'Observation IDs',
  ],
  for (final v in visits)
    [
      v.id,
      v.start,
      v.end,
      v.country,
      v.code,
      v.dateStatus,
      v.evidenceIds.length,
      [
        v.notes,
        'Observed dates are first/last photo dates, not entry/exit. '
            'Unconfirmed boundaries remain unknown.',
        ...v.issues,
        if (data.scans.isNotEmpty && data.scans.last.limited)
          'Limited photo access: incomplete evidence',
      ].where((s) => s.isNotEmpty).join(' | '),
      statusLabel(v.startStatus),
      statusLabel(v.endStatus),
      v.verified,
      v.evidenceIds.join(';'),
    ],
]);

String observationsCsv(List<Visit> visits, TravelData data) {
  final links = <String, List<String>>{};
  for (final v in visits) {
    for (final id in v.evidenceIds) {
      (links[id] ??= []).add(v.id);
    }
  }
  final active = data.active.map((o) => o.id).toSet();
  final ids = {...active, ...links.keys};
  final rows = ids.map((id) => data.observations[id]!).toList()
    ..sort(
      (a, b) => (a.instant?.toIso8601String() ?? '').compareTo(
        b.instant?.toIso8601String() ?? '',
      ),
    );
  return csv([
    [
      'Observation ID',
      'Record IDs',
      'Local Asset Reference',
      'Timestamp UTC',
      'Observed Calendar Date',
      'Timestamp Source',
      'Scan Device UTC Offset Minutes',
      'Original Capture Timezone',
      'Latitude',
      'Longitude',
      'Country',
      'Country Code',
      'Boundary Dataset',
      'Issues',
      'Present In Latest Scan',
      'Asset Modified At',
      'Ordering Timestamp (not necessarily UTC)',
      'UTC Known',
      'Raw Metadata JSON',
    ],
    for (final o in rows)
      [
        o.id,
        links[o.id]?.join(';') ?? '',
        o.assetId,
        o.utcKnown ? o.instant?.toUtc().toIso8601String() : null,
        o.calendarDate,
        o.timestampSource,
        o.scanOffsetMinutes,
        o.rawMetadata['OffsetTimeOriginal'] ?? 'Unknown',
        o.latitude,
        o.longitude,
        o.country,
        o.code,
        o.lookupVersion,
        o.issues.join(' | '),
        active.contains(o.id),
        o.modifiedAt,
        o.instant?.toIso8601String(),
        o.utcKnown,
        jsonEncode(o.rawMetadata),
      ],
  ]);
}
