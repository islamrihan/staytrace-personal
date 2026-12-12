import 'dart:convert';
import 'package:crypto/crypto.dart';

String stableId(String prefix, Object value) =>
    '$prefix-${sha256.convert(utf8.encode(jsonEncode(value))).toString().substring(0, 24)}';
String day(DateTime date) => date.toIso8601String().substring(0, 10);
bool validDay(String value) {
  final parsed = DateTime.tryParse(value);
  return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value) &&
      parsed != null &&
      day(parsed) == value;
}

/// An immutable metadata snapshot. No correction ever mutates this evidence.
class Observation {
  final String id, assetId, timestampSource, calendarDate, lookupVersion;
  final DateTime? instant;
  final int? scanOffsetMinutes;
  final double? latitude, longitude;
  final String? country, code;
  final List<String> issues;
  final String? modifiedAt;
  final bool utcKnown;
  final Map<String, dynamic> rawMetadata;

  Observation({
    required this.assetId,
    required this.timestampSource,
    required this.calendarDate,
    required this.lookupVersion,
    this.instant,
    this.scanOffsetMinutes,
    this.latitude,
    this.longitude,
    this.country,
    this.code,
    this.modifiedAt,
    this.utcKnown = true,
    Map<String, dynamic> rawMetadata = const {},
    List<String> issues = const [],
    String? id,
  }) : rawMetadata = Map.unmodifiable(rawMetadata),
       issues = List.unmodifiable(issues),
       id =
           id ??
           stableId('obs', [
             assetId,
             instant?.toUtc().toIso8601String(),
             calendarDate,
             timestampSource,
             scanOffsetMinutes,
             latitude,
             longitude,
             country,
             code,
             lookupVersion,
             modifiedAt,
             utcKnown,
             rawMetadata,
           ]);

  bool get located =>
      latitude != null &&
      longitude != null &&
      latitude!.isFinite &&
      longitude!.isFinite &&
      latitude!.abs() <= 90 &&
      longitude!.abs() <= 180;
  bool get usable => instant != null && validDay(calendarDate) && code != null;
  Map<String, dynamic> toJson() => {
    'id': id,
    'assetId': assetId,
    'timestampSource': timestampSource,
    'calendarDate': calendarDate,
    'lookupVersion': lookupVersion,
    'instant': instant?.toUtc().toIso8601String(),
    'scanOffsetMinutes': scanOffsetMinutes,
    'latitude': latitude,
    'longitude': longitude,
    'country': country,
    'code': code,
    'issues': issues,
    'modifiedAt': modifiedAt,
    'utcKnown': utcKnown,
    'rawMetadata': rawMetadata,
  };
  factory Observation.fromJson(Map<String, dynamic> j) => Observation(
    id: j['id'],
    assetId: j['assetId'],
    timestampSource: j['timestampSource'],
    calendarDate: j['calendarDate'],
    lookupVersion: j['lookupVersion'],
    instant: j['instant'] == null ? null : DateTime.parse(j['instant']),
    scanOffsetMinutes: j['scanOffsetMinutes'],
    latitude: (j['latitude'] as num?)?.toDouble(),
    longitude: (j['longitude'] as num?)?.toDouble(),
    country: j['country'],
    code: j['code'],
    modifiedAt: j['modifiedAt'],
    utcKnown: j['utcKnown'] ?? true,
    rawMetadata: Map<String, dynamic>.from(j['rawMetadata'] ?? {}),
    issues: List<String>.from(j['issues']),
  );
}

enum DateStatus { observed, estimated, confirmed }

String statusLabel(DateStatus s) => switch (s) {
  DateStatus.observed => 'Observed',
  DateStatus.estimated => 'Estimated',
  DateStatus.confirmed => 'Manually Confirmed',
};

class Visit {
  final String id, start, end, country, code, notes;
  final DateStatus startStatus, endStatus;
  final bool reviewed, verified;
  final List<String> evidenceIds, issues;
  Visit({
    required this.id,
    required this.start,
    required this.end,
    required this.country,
    required this.code,
    this.notes = '',
    this.startStatus = DateStatus.observed,
    this.endStatus = DateStatus.observed,
    this.reviewed = false,
    this.verified = false,
    List<String> evidenceIds = const [],
    List<String> issues = const [],
  }) : evidenceIds = List.unmodifiable(evidenceIds),
       issues = List.unmodifiable(issues) {
    if (!validDay(start) || !validDay(end) || start.compareTo(end) > 0) {
      throw ArgumentError(
        'Dates must be valid ISO days, with start on or before end.',
      );
    }
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(code) || country.trim().isEmpty) {
      throw ArgumentError(
        'A country and two-letter country code are required.',
      );
    }
  }
  String get dateStatus => startStatus == endStatus
      ? statusLabel(startStatus)
      : 'Start: ${statusLabel(startStatus)}; End: ${statusLabel(endStatus)}';
  Visit copy({
    String? start,
    String? end,
    String? country,
    String? code,
    String? notes,
    DateStatus? startStatus,
    DateStatus? endStatus,
    bool? reviewed,
    bool? verified,
    List<String>? evidenceIds,
    List<String>? issues,
  }) => Visit(
    id: id,
    start: start ?? this.start,
    end: end ?? this.end,
    country: country ?? this.country,
    code: code ?? this.code,
    notes: notes ?? this.notes,
    startStatus: startStatus ?? this.startStatus,
    endStatus: endStatus ?? this.endStatus,
    reviewed: reviewed ?? this.reviewed,
    verified: verified ?? this.verified,
    evidenceIds: evidenceIds ?? this.evidenceIds,
    issues: issues ?? this.issues,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'start': start,
    'end': end,
    'country': country,
    'code': code,
    'notes': notes,
    'startStatus': startStatus.name,
    'endStatus': endStatus.name,
    'reviewed': reviewed,
    'verified': verified,
    'evidenceIds': evidenceIds,
    'issues': issues,
  };
  factory Visit.fromJson(Map<String, dynamic> j) => Visit(
    id: j['id'],
    start: j['start'],
    end: j['end'],
    country: j['country'],
    code: j['code'],
    notes: j['notes'],
    startStatus: DateStatus.values.byName(j['startStatus']),
    endStatus: DateStatus.values.byName(j['endStatus']),
    reviewed: j['reviewed'],
    verified: j['verified'],
    evidenceIds: List<String>.from(j['evidenceIds']),
    issues: List<String>.from(j['issues']),
  );
}

class ScanSnapshot {
  final String id, start, end;
  final bool limited, allDates;
  final List<String> observationIds;
  ScanSnapshot({
    required this.id,
    required this.start,
    required this.end,
    required this.limited,
    this.allDates = false,
    required List<String> observationIds,
  }) : observationIds = List.unmodifiable(observationIds);
  Map<String, dynamic> toJson() => {
    'id': id,
    'start': start,
    'end': end,
    'limited': limited,
    'allDates': allDates,
    'observationIds': observationIds,
  };
  factory ScanSnapshot.fromJson(Map<String, dynamic> j) => ScanSnapshot(
    id: j['id'],
    start: j['start'],
    end: j['end'],
    limited: j['limited'],
    allDates: j['allDates'] ?? false,
    observationIds: List<String>.from(j['observationIds']),
  );
}

class TravelData {
  final Map<String, Observation> observations;
  final List<ScanSnapshot> scans;
  final List<Visit> reviews;
  final List<Map<String, dynamic>> edits;
  TravelData({
    Map<String, Observation> observations = const {},
    List<ScanSnapshot> scans = const [],
    List<Visit> reviews = const [],
    List<Map<String, dynamic>> edits = const [],
  }) : observations = Map.unmodifiable(observations),
       scans = List.unmodifiable(scans),
       reviews = List.unmodifiable(reviews),
       edits = List.unmodifiable(edits);
  List<Observation> get active => scans.isEmpty
      ? []
      : scans.last.observationIds.map((id) => observations[id]!).toList();
  TravelData addScan(ScanSnapshot scan, List<Observation> fresh) => TravelData(
    observations: {...observations, for (final o in fresh) o.id: o},
    scans: [...scans, scan],
    reviews: reviews,
    edits: edits,
  );
  TravelData replaceReviews(
    List<Visit> remove,
    List<Visit> add,
    String action,
  ) => TravelData(
    observations: observations,
    scans: scans,
    reviews: [
      ...reviews.where((v) => !remove.any((r) => r.id == v.id)),
      ...add,
    ],
    edits: [
      ...edits,
      {
        'at': DateTime.now().toUtc().toIso8601String(),
        'action': action,
        'before': remove.map((v) => v.toJson()).toList(),
        'after': add.map((v) => v.toJson()).toList(),
      },
    ],
  );
  Map<String, dynamic> toJson() => {
    'schema': 1,
    'observations': observations.values.map((o) => o.toJson()).toList(),
    'scans': scans.map((s) => s.toJson()).toList(),
    'reviews': reviews.map((v) => v.toJson()).toList(),
    'edits': edits,
  };
  factory TravelData.fromJson(Map<String, dynamic> j) {
    if (j['schema'] != 1) {
      throw const FormatException('Unsupported data version');
    }
    final os = (j['observations'] as List).map((v) => Observation.fromJson(v));
    return TravelData(
      observations: {for (final o in os) o.id: o},
      scans: (j['scans'] as List).map((s) => ScanSnapshot.fromJson(s)).toList(),
      reviews: (j['reviews'] as List).map((v) => Visit.fromJson(v)).toList(),
      edits: List<Map<String, dynamic>>.from(j['edits']),
    );
  }
}
