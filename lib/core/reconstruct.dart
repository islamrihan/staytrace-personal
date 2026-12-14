import 'models.dart';

/// Groups consecutive known-country observations, regardless of photo gaps.
/// A range summarises evidence; continuity, entry and exit remain unconfirmed.
List<Visit> reconstruct(List<Observation> input, {int longGapDays = 30}) {
  final sorted = {for (final o in input) o.id: o}.values.toList()
    ..sort((a, b) {
      if (a.instant == null) {
        return b.instant == null ? a.id.compareTo(b.id) : 1;
      }
      if (b.instant == null) {
        return -1;
      }
      final order = a.instant!.compareTo(b.instant!);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
  final dayCountries = <String, Set<String>>{};
  final instantCountries = <DateTime, Set<String>>{};
  for (final o in sorted.where((o) => o.usable)) {
    (dayCountries[o.calendarDate] ??= {}).add(o.code!);
    (instantCountries[o.instant!] ??= {}).add(o.code!);
  }
  final visits = <Visit>[];
  var group = <Observation>[];
  var groupIssues = <String>{};
  void flush() {
    if (group.isEmpty) {
      return;
    }
    final dates = group.map((o) => o.calendarDate).toList()..sort();
    final issues = <String>{
      'Photo evidence alone leaves arrival and departure unknown and does not prove continuous presence.',
      'GPS metadata does not establish who travelled.',
      ...group.expand((o) => o.issues),
      ...groupIssues,
      if (group.length == 1) 'Single observation: sparse evidence',
      if (group.any((o) => dayCountries[o.calendarDate]!.length > 1))
        'Multiple countries observed on the same calendar day; review travel and timestamps',
      if (group.any((o) => instantCountries[o.instant!]!.length > 1))
        'Contradictory countries at the same instant; review timestamps and photo ownership',
    };
    visits.add(
      Visit(
        id: stableId('visit', group.first.id),
        start: dates.first,
        end: dates.last,
        country: group.first.country!,
        code: group.first.code!,
        evidenceIds: group.map((o) => o.id).toList(),
        issues: issues.toList(),
      ),
    );
    group = [];
    groupIssues = {};
  }

  Observation? previous;
  for (final o in sorted) {
    if (!o.usable) {
      // Keep unresolved evidence separate; it neither assigns a country nor
      // establishes a transition between the surrounding known observations.
      if (group.isNotEmpty && o.instant != null) {
        groupIssues.add(
          'Unresolved photo evidence: country or date unknown; no country assigned to these photos',
        );
      }
      continue;
    }
    final gap = previous?.instant == null
        ? Duration.zero
        : o.instant!.difference(previous!.instant!);
    if (group.isNotEmpty && group.last.code != o.code) {
      flush();
    }
    if (group.isNotEmpty && gap > Duration(days: longGapDays)) {
      groupIssues.add(
        'Long gap between supporting photos (more than $longGapDays days); continuous presence is unconfirmed',
      );
    }
    group.add(o);
    previous = o;
  }
  flush();
  return visits;
}

/// Reviewed records survive even when an asset disappears, permissions change,
/// or metadata changes. New versions of their assets are not silently reassigned.
List<Visit> visibleVisits(TravelData data) {
  final claimedAssets = <String>{};
  for (final v in data.reviews) {
    for (final id in v.evidenceIds) {
      final o = data.observations[id];
      if (o != null) {
        claimedAssets.add(o.assetId);
      }
    }
  }
  final activeIds = data.active.map((o) => o.id).toSet();
  // Reconstruct before filtering to avoid joining visits across reviewed stays.
  final generated = <Visit>[];
  for (final v in reconstruct(data.active)) {
    var chunk = <Observation>[];
    void flushChunk() {
      generated.addAll(
        reconstruct(chunk).map(
          (part) => part.copy(issues: {...v.issues, ...part.issues}.toList()),
        ),
      );
      chunk = [];
    }

    for (final id in v.evidenceIds) {
      final observation = data.observations[id]!;
      if (claimedAssets.contains(observation.assetId)) {
        flushChunk();
      } else {
        chunk.add(observation);
      }
    }
    flushChunk();
  }
  final reviewed = data.reviews.map(
    (v) => v.copy(
      issues: {
        ...v.issues,
        if (v.evidenceIds.any((id) => !activeIds.contains(id)))
          'Evidence absent or changed in latest scan. Original evidence and corrections retained.',
      }.toList(),
    ),
  );
  final result = [...reviewed, ...generated]
    ..sort((a, b) {
      final c = a.start.compareTo(b.start);
      return c == 0 ? a.id.compareTo(b.id) : c;
    });
  final overlapping = <String>{};
  Visit? furthest;
  for (final visit in result) {
    if (furthest != null && visit.start.compareTo(furthest.end) <= 0) {
      overlapping.addAll([furthest.id, visit.id]);
    }
    if (furthest == null || visit.end.compareTo(furthest.end) > 0) {
      furthest = visit;
    }
  }
  return result
      .map(
        (v) => v.copy(
          issues: {
            ...v.issues,
            if (overlapping.contains(v.id))
              'Overlapping calendar ranges require review',
          }.toList(),
        ),
      )
      .toList();
}

List<Visit> splitVisit(Visit visit, String firstDayOfSecond, TravelData data) {
  if (!validDay(firstDayOfSecond) ||
      firstDayOfSecond.compareTo(visit.start) <= 0 ||
      firstDayOfSecond.compareTo(visit.end) > 0) {
    throw ArgumentError('Split must fall after start and on/before end.');
  }
  final before = day(
    DateTime.parse(firstDayOfSecond).subtract(const Duration(days: 1)),
  );
  Visit part(
    String suffix,
    String start,
    String end,
    List<String> ids,
    DateStatus a,
    DateStatus b,
  ) => Visit(
    id: stableId('split', [visit.id, firstDayOfSecond, suffix]),
    start: start,
    end: end,
    country: visit.country,
    code: visit.code,
    reviewed: true,
    startStatus: a,
    endStatus: b,
    evidenceIds: ids,
    notes: visit.notes,
    issues: [
      ...visit.issues,
      'Manual split boundary is estimated until confirmed',
    ],
  );
  return [
    part(
      'a',
      visit.start,
      before,
      visit.evidenceIds
          .where(
            (id) =>
                data.observations[id]!.calendarDate.compareTo(
                  firstDayOfSecond,
                ) <
                0,
          )
          .toList(),
      visit.startStatus,
      DateStatus.estimated,
    ),
    part(
      'b',
      firstDayOfSecond,
      visit.end,
      visit.evidenceIds
          .where(
            (id) =>
                data.observations[id]!.calendarDate.compareTo(
                  firstDayOfSecond,
                ) >=
                0,
          )
          .toList(),
      DateStatus.estimated,
      visit.endStatus,
    ),
  ];
}

Visit mergeVisits(Visit a, Visit b) {
  if (a.code != b.code) {
    throw ArgumentError('Only matching countries can be merged.');
  }
  final first = a.start.compareTo(b.start) <= 0 ? a : b;
  final last = a.end.compareTo(b.end) >= 0 ? a : b;
  return Visit(
    id: stableId('merge', [a.id, b.id]),
    start: first.start,
    end: last.end,
    country: a.country,
    code: a.code,
    reviewed: true,
    startStatus: first.startStatus,
    endStatus: last.endStatus,
    evidenceIds: {...a.evidenceIds, ...b.evidenceIds}.toList(),
    notes: [a.notes, b.notes].where((s) => s.isNotEmpty).join('\n'),
    issues: {
      ...a.issues,
      ...b.issues,
      'Manually merged; continuity remains unproven',
    }.toList(),
  );
}
