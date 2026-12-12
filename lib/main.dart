import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
// Maintain compatibility with Flutter 3.38–3.50 while Material is extracted.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:share_plus/share_plus.dart';
import 'core/countries.dart';
import 'core/export.dart';
import 'core/models.dart';
import 'core/reconstruct.dart';
import 'services/scanner.dart';
import 'services/storage.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const StayTraceApp());
}

class StayTraceApp extends StatelessWidget {
  const StayTraceApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'StayTrace',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff255c51)),
      useMaterial3: true,
      scaffoldBackgroundColor: const Color(0xfff8f9f7),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
      expansionTileTheme: const ExpansionTileThemeData(
        expansionAnimationStyle: AnimationStyle.noAnimation,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _NoTransition(),
          TargetPlatform.iOS: _NoTransition(),
        },
      ),
    ),
    home: const TravelHome(),
  );
}

class _NoTransition extends PageTransitionsBuilder {
  const _NoTransition();
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

class TravelHome extends StatefulWidget {
  const TravelHome({super.key});
  @override
  State<TravelHome> createState() => _TravelHomeState();
}

class _TravelHomeState extends State<TravelHome> {
  TravelData data = TravelData();
  CountryLookup? lookup;
  LocalStore? store;
  DateTime start = DateTime(DateTime.now().year - 5, 1, 1),
      end = DateTime.now();
  bool loading = true, busy = false, results = false, ready = false;
  String? error;
  PhotoScanner? scanner;
  ScanProgress? progress;
  List<Visit> visits = [];
  int visitPage = 0;
  bool allDates = false;
  @override
  void initState() {
    super.initState();
    initialise();
  }

  @override
  void dispose() {
    scanner?.cancel();
    super.dispose();
  }

  Future<void> initialise() async {
    try {
      final json = await rootBundle.loadString('assets/countries.json');
      lookup = await Isolate.run(() => CountryLookup.decode(json));
      if (Platform.isIOS) {
        await const MethodChannel(
          'staytrace/privacy',
        ).invokeMethod<bool>('excludeBackup');
      }
      final directory = await getApplicationSupportDirectory();
      store = LocalStore(Directory('${directory.path}/travel'));
      final loaded = await store!.load();
      final restoredVisits = await Isolate.run(() => visibleVisits(loaded));
      data = loaded;
      visits = restoredVisits;
      if (data.scans.isNotEmpty) {
        start = DateTime.parse(data.scans.last.start);
        end = DateTime.parse(data.scans.last.end);
        allDates = data.scans.last.allDates;
      }
      results = data.scans.isNotEmpty || visits.isNotEmpty;
      ready = true;
    } catch (e) {
      error =
          'Could not load local data: $e. Existing files have been retained.';
    }
    if (mounted) {
      setState(() => loading = false);
    }
  }

  void notify(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<bool> persist(TravelData next) async {
    try {
      final nextVisits = await Isolate.run(() => visibleVisits(next));
      await store!.save(next);
      if (mounted) {
        setState(() {
          data = next;
          visits = nextVisits;
          visitPage = 0;
        });
      }
      return true;
    } catch (e) {
      notify('Could not save changes: $e. Previous results retained.');
      return false;
    }
  }

  Future<void> scan() async {
    if (!allDates && start.isAfter(end)) {
      notify('Start date must be on or before end date.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      progress = null;
    });
    scanner = PhotoScanner();
    try {
      final scanned = await scanner!.scan(start, end, lookup!, (p) {
        if (mounted) {
          setState(() => progress = p);
        }
      }, allDates: allDates);
      if (mounted) {
        setState(() => scanner = null);
      }
      final evidenceDays =
          scanned.observations
              .map((o) => o.calendarDate)
              .where(validDay)
              .toList()
            ..sort();
      final snapshot = ScanSnapshot(
        id: stableId('scan', DateTime.now().toUtc().toIso8601String()),
        start: allDates
            ? (evidenceDays.isEmpty ? '1900-01-01' : evidenceDays.first)
            : day(start),
        end: allDates
            ? (evidenceDays.isEmpty ? day(DateTime.now()) : evidenceDays.last)
            : day(end),
        limited: scanned.limited,
        allDates: allDates,
        observationIds: scanned.observations.map((o) => o.id).toList(),
      );
      if (await persist(data.addScan(snapshot, scanned.observations))) {
        if (mounted) {
          setState(() => results = true);
        }
      }
    } on ScanCancelled {
      notify('Scan cancelled. Previous results retained.');
    } catch (e) {
      if (mounted) {
        setState(() => error = 'Scan could not finish: $e');
      }
    } finally {
      scanner = null;
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> pickDate(bool isStart) async {
    final date = await showDatePicker(
      context: context,
      initialDate: isStart ? start : end,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );
    if (date != null && mounted) {
      setState(() {
        if (isStart) {
          start = date;
        } else {
          end = date;
        }
      });
    }
  }

  Future<void> changeReviews(
    List<Visit> remove,
    List<Visit> add,
    String action,
  ) async {
    setState(() => busy = true);
    await persist(data.replaceReviews(remove, add, action));
    if (mounted) {
      setState(() => busy = false);
    }
  }

  Future<void> edit([Visit? visit]) async {
    final dates =
        visit?.evidenceIds
            .map((id) => data.observations[id]!.calendarDate)
            .toList() ??
        <String>[];
    dates.sort();
    final edited = await showDialog<Visit>(
      context: context,
      builder: (_) => EditVisitDialog(
        visit: visit,
        lookup: lookup!,
        observedStart: dates.isEmpty ? null : dates.first,
        observedEnd: dates.isEmpty ? null : dates.last,
      ),
    );
    if (edited != null) {
      await changeReviews(visit == null ? [] : [visit], [
        edited,
      ], 'Edit/confirm visit');
    }
  }

  Future<void> split(Visit visit) async {
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(visit.end),
      firstDate: DateTime.parse(visit.start).add(const Duration(days: 1)),
      lastDate: DateTime.parse(visit.end),
      helpText: 'First day of the second record (estimated)',
    );
    if (date == null) {
      return;
    }
    await changeReviews(
      [visit],
      splitVisit(visit, day(date), data),
      'Split visit',
    );
  }

  Future<void> merge(Visit a, Visit b) async {
    await changeReviews(
      [a, b],
      [mergeVisits(a, b)],
      'Merge adjacent same-country records',
    );
  }

  Future<void> export(BuildContext buttonContext) async {
    setState(() => busy = true);
    try {
      final temp = await getTemporaryDirectory();
      final exportDir = await Directory(
        '${temp.path}/staytrace-export',
      ).create(recursive: true);
      final history = File('${exportDir.path}/travel-history.csv');
      final observations = File(
        '${exportDir.path}/supporting-observations.csv',
      );
      final backup = File('${exportDir.path}/evidence-and-corrections.json');
      await history.writeAsBytes([
        0xef,
        0xbb,
        0xbf,
        ...utf8.encode(historyCsv(visits, data)),
      ], flush: true);
      await observations.writeAsBytes([
        0xef,
        0xbb,
        0xbf,
        ...utf8.encode(observationsCsv(visits, data)),
      ], flush: true);
      await backup.writeAsString(jsonEncode(data.toJson()), flush: true);
      if (!buttonContext.mounted) {
        return;
      }
      final box = buttonContext.findRenderObject() as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(history.path, mimeType: 'text/csv'),
            XFile(observations.path, mimeType: 'text/csv'),
            XFile(backup.path, mimeType: 'application/json'),
          ],
          title: 'StayTrace evidence and reviewed history',
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (e) {
      notify('Export failed: $e');
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('StayTrace'),
      actions: [
        if (!loading && ready)
          TextButton(
            onPressed: busy ? null : () => setState(() => results = !results),
            child: Text(results ? 'Scan photos' : 'View results'),
          ),
      ],
    ),
    body: SafeArea(
      child: loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    if (error != null)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(error!),
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => PhotoManager.openSetting(),
                                child: const Text('Open photo permissions'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (ready)
                      if (results) ...resultsView() else ...scanView(),
                  ],
                ),
              ),
            ),
    ),
  );
  List<Widget> scanView() => [
    Text(
      'Reconstruct your travel history',
      style: Theme.of(context).textTheme.headlineSmall,
    ),
    const SizedBox(height: 8),
    const Text(
      'Choose a period to review GPS observations from accessible photos. Processing stays on this device.',
    ),
    const SizedBox(height: 24),
    SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: const Text('Entire photo library — all dates'),
      subtitle: const Text(
        'Scan every accessible photo, including photos with missing dates. Full library access must be allowed in iPhone permissions.',
      ),
      value: allDates,
      onChanged: busy ? null : (value) => setState(() => allDates = value),
    ),
    const SizedBox(height: 12),
    Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        OutlinedButton.icon(
          onPressed: busy || allDates ? null : () => pickDate(true),
          icon: const Icon(Icons.calendar_today_outlined),
          label: Text('Start date: ${day(start)}'),
        ),
        OutlinedButton.icon(
          onPressed: busy || allDates ? null : () => pickDate(false),
          icon: const Icon(Icons.calendar_today_outlined),
          label: Text('End date: ${day(end)}'),
        ),
      ],
    ),
    const SizedBox(height: 20),
    const Text(
      'Photo dates can be edited or imported. The original capture timezone may be unknown. '
      'A photo does not confirm who travelled or continuous residence. Missing periods remain unknown.',
    ),
    const SizedBox(height: 16),
    FilledButton.icon(
      onPressed: busy ? null : scan,
      icon: const Icon(Icons.photo_library_outlined),
      label: Text(
        allDates
            ? 'Scan entire accessible library'
            : 'Scan photos in date range',
      ),
    ),
    if (busy) ...[
      const SizedBox(height: 20),
      LinearProgressIndicator(
        value: progress == null || progress!.total == 0
            ? null
            : (progress!.analysed / progress!.total).clamp(0.0, 1.0),
      ),
      const SizedBox(height: 8),
      Text(
        progress == null
            ? 'Requesting photo access…'
            : '${progress!.analysed} / ${progress!.total} analysed · ${progress!.gps} with GPS · ${progress!.resolved} country matches',
      ),
      TextButton(
        onPressed: scanner == null ? null : () => scanner?.cancel(),
        child: Text(scanner == null ? 'Saving results…' : 'Cancel scan'),
      ),
    ],
    const SizedBox(height: 24),
    const Text(
      'Limited access produces an incomplete history. No images are decoded or uploaded. '
      'You can save reviewed results and export files through the system share sheet.',
    ),
  ];
  List<Widget> resultsView() {
    final active = data.active;
    final unresolved = active.where((o) => !o.usable).length;
    final firstRow = visitPage * 50 < visits.length ? visitPage * 50 : 0;
    final lastRow = firstRow + 50 < visits.length
        ? firstRow + 50
        : visits.length;
    return [
      Text(
        'Country observations',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 8),
      const Text(
        'Start and end are first and last observed photo dates unless individually confirmed. '
        'Actual arrival, departure and presence between photos remain unknown. This is not official immigration verification.',
      ),
      if (data.scans.isNotEmpty) ...[
        if (data.scans.last.allDates)
          const Text(
            'Scan mode: entire accessible photo library, all dates. The dates below span dated evidence; missing dates remain unresolved.',
          ),
        const SizedBox(height: 12),
        Text(
          '${data.scans.last.start} to ${data.scans.last.end} · ${active.length} photos · '
          '${active.where((o) => o.located).length} with GPS · $unresolved unresolved',
        ),
        const Text(
          'Library contents can change during scanning. Duplicate content and shared photos require review.',
        ),
        if (data.reviews.isNotEmpty)
          const Text(
            'Reviewed records from earlier scan periods are also retained below.',
          ),
        if (data.scans.last.limited)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'Limited photo access — this history is incomplete.',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        if (data.scans.last.limited)
          TextButton(
            onPressed: busy
                ? null
                : () async {
                    await PhotoManager.presentLimited(type: RequestType.image);
                    notify('Selection updated. Scan again to refresh results.');
                  },
            child: const Text('Manage selected photos'),
          ),
        if (data.scans.last.limited)
          TextButton(
            onPressed: busy ? null : () => PhotoManager.openSetting(),
            child: const Text('Open settings to allow full photo access'),
          ),
      ],
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [
          Builder(
            builder: (buttonContext) => FilledButton.icon(
              onPressed: busy ? null : () => export(buttonContext),
              icon: const Icon(Icons.ios_share),
              label: const Text('Export CSV + evidence'),
            ),
          ),
          OutlinedButton.icon(
            onPressed: busy ? null : () => edit(),
            icon: const Icon(Icons.add),
            label: const Text('Add missing trip'),
          ),
        ],
      ),
      const SizedBox(height: 18),
      if (visits.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'No usable country observations. Dates with no evidence remain unknown. You can insert a trip using independent records.',
          ),
        ),
      if (visits.isNotEmpty)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            showCheckboxColumn: false,
            columnSpacing: 24,
            columns: const [
              DataColumn(label: Text('Start date')),
              DataColumn(label: Text('End date')),
              DataColumn(label: Text('Country')),
              DataColumn(label: Text('Date status')),
            ],
            rows: [
              for (var i = firstRow; i < lastRow; i++)
                DataRow(
                  onSelectChanged: busy ? null : (_) => details(visits[i], i),
                  cells: [
                    DataCell(Text(visits[i].start)),
                    DataCell(Text(visits[i].end)),
                    DataCell(Text(visits[i].country)),
                    DataCell(Text(visits[i].dateStatus)),
                  ],
                ),
            ],
          ),
        ),
      if (visits.isNotEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Tap a row to inspect evidence, edit or confirm dates. Swipe the table sideways for more columns.',
          ),
        ),
      const SizedBox(height: 16),
      ...gapWidgets(),
      if (visits.length > 50)
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Records ${firstRow + 1}–$lastRow of ${visits.length}'),
            TextButton(
              onPressed: busy || firstRow == 0
                  ? null
                  : () => setState(() => visitPage--),
              child: const Text('Previous'),
            ),
            TextButton(
              onPressed: busy || lastRow == visits.length
                  ? null
                  : () => setState(() => visitPage++),
              child: const Text('Next'),
            ),
          ],
        ),
      ExpansionTile(
        title: Text('Supporting observations (${active.length})'),
        subtitle: const Text('Includes missing GPS and unresolved metadata'),
        children: [
          SizedBox(
            height: 320,
            child: ListView.builder(
              itemCount: active.length,
              itemBuilder: (_, i) => observationTile(active[i]),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> gapWidgets() {
    final observations = data.active.where((o) => o.usable).toList()
      ..sort((a, b) => a.instant!.compareTo(b.instant!));
    final gaps = <String>[];
    if (data.scans.isNotEmpty) {
      final s = data.scans.last;
      if (observations.isEmpty) {
        gaps.add('${s.start} to ${s.end}: no reliable country observations');
      } else {
        gaps.add(
          '${s.start} to ${observations.first.calendarDate}: arrival/presence unknown before first observation',
        );
        for (var i = 1; i < observations.length; i++) {
          final a = observations[i - 1], b = observations[i];
          if (a.code != b.code ||
              b.instant!.difference(a.instant!) > const Duration(days: 30)) {
            gaps.add(
              '${a.calendarDate} (${a.code}) → ${b.calendarDate} (${b.code}): '
              'travel date and intervening presence unknown from photos alone; see reviewed dates',
            );
          }
        }
        gaps.add(
          '${observations.last.calendarDate} to ${s.end}: departure/presence unknown after last observation',
        );
      }
    }
    return [
      ExpansionTile(
        title: Text('Unknown boundaries and evidence gaps (${gaps.length})'),
        children: [
          SizedBox(
            height: 240,
            child: ListView.builder(
              itemCount: gaps.length,
              itemBuilder: (_, i) => ListTile(title: Text(gaps[i])),
            ),
          ),
          const ListTile(
            title: Text(
              'Same-country photo ranges also contain unobserved time. '
              'Confirm dates in the corresponding row using tickets, passports or other records when available.',
            ),
          ),
        ],
      ),
    ];
  }

  Widget observationTile(Observation o) => ExpansionTile(
    title: Text(
      '${o.calendarDate.isEmpty ? 'Unknown date' : o.calendarDate} · ${o.country ?? 'Unresolved'}',
    ),
    subtitle: Text(o.id),
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: SelectableText(
          'Asset: ${o.assetId}\nUTC: ${o.instant?.toIso8601String() ?? 'Unknown'}\n'
          'GPS: ${o.latitude ?? 'Unknown'}, ${o.longitude ?? 'Unknown'}\n'
          'Source: ${o.timestampSource}\nScan offset: ${o.scanOffsetMinutes} minutes; capture timezone unknown\n'
          'Boundary data: ${o.lookupVersion}\n${o.issues.join('\n')}',
        ),
      ),
    ],
  );
  Future<void> details(Visit v, int index) async {
    final evidence = v.evidenceIds.map((id) => data.observations[id]!).toList()
      ..sort((a, b) => a.calendarDate.compareTo(b.calendarDate));
    final next = index + 1 < visits.length ? visits[index + 1] : null;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${v.country} · ${v.start} to ${v.end}'),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Record: ${v.id}\nDate status: ${v.dateStatus}\nRecord reviewed: ${v.verified ? 'Yes' : 'No'}\n'
                  'Supporting geotagged photos: ${evidence.length}\n'
                  'First photo: ${evidence.isEmpty ? 'None' : evidence.first.calendarDate}\n'
                  'Last photo: ${evidence.isEmpty ? 'None' : evidence.last.calendarDate}\n'
                  'Confidence: metadata observations only; no personal-presence score.',
                ),
                const SizedBox(height: 12),
                Text(v.issues.join('\n\n')),
                if (v.notes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text('Notes: ${v.notes}'),
                  ),
                const SizedBox(height: 12),
                for (final o in evidence.take(50)) observationTile(o),
                if (evidence.length > 50)
                  const Text(
                    'First 50 shown. The CSV includes all supporting observations.',
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          if (v.start != v.end)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'split'),
              child: const Text('Split'),
            ),
          if (next != null && next.code == v.code)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'merge'),
              child: const Text('Merge with next'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'edit'),
            child: const Text('Edit / confirm'),
          ),
        ],
      ),
    );
    if (!mounted) {
      return;
    }
    if (action == 'edit') {
      await edit(v);
    }
    if (action == 'split') {
      await split(v);
    }
    if (action == 'merge') {
      await merge(v, next!);
    }
  }
}

class EditVisitDialog extends StatefulWidget {
  final Visit? visit;
  final CountryLookup lookup;
  final String? observedStart, observedEnd;
  const EditVisitDialog({
    super.key,
    this.visit,
    required this.lookup,
    this.observedStart,
    this.observedEnd,
  });
  @override
  State<EditVisitDialog> createState() => _EditVisitDialogState();
}

class _EditVisitDialogState extends State<EditVisitDialog> {
  late final TextEditingController start, end, notes;
  late DateStatus startStatus, endStatus;
  late String code;
  bool verified = false;
  String? error;
  @override
  void initState() {
    super.initState();
    final v = widget.visit;
    start = TextEditingController(text: v?.start ?? day(DateTime.now()));
    end = TextEditingController(text: v?.end ?? day(DateTime.now()));
    notes = TextEditingController(text: v?.notes ?? '');
    startStatus = v?.startStatus ?? DateStatus.estimated;
    endStatus = v?.endStatus ?? DateStatus.estimated;
    code = v?.code ?? 'GB';
    verified = v?.verified ?? false;
  }

  @override
  void dispose() {
    start.dispose();
    end.dispose();
    notes.dispose();
    super.dispose();
  }

  void save() {
    try {
      final v = widget.visit;
      if (startStatus == DateStatus.observed &&
              start.text != widget.observedStart ||
          endStatus == DateStatus.observed && end.text != widget.observedEnd) {
        throw ArgumentError(
          'Changed dates must be marked Estimated or explicitly Manually Confirmed.',
        );
      }
      final country = widget.lookup.countries.firstWhere((c) => c.code == code);
      final next = Visit(
        id:
            v?.id ??
            stableId('manual', DateTime.now().toUtc().toIso8601String()),
        start: start.text,
        end: end.text,
        country: country.name,
        code: code,
        startStatus: startStatus,
        endStatus: endStatus,
        notes: notes.text,
        reviewed: true,
        verified: verified,
        evidenceIds: v?.evidenceIds ?? [],
        issues: {
          ...?v?.issues,
          if (v == null) 'Manual record: no supporting photo evidence',
          if (v != null && v.code != code)
            'Country manually corrected; original classifications retained',
        }.toList(),
      );
      Navigator.pop(context, next);
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  Widget statusField(
    String label,
    DateStatus status,
    void Function(DateStatus) change,
  ) => DropdownButtonFormField<DateStatus>(
    key: ValueKey('$label-${status.name}'),
    initialValue: status,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: DateStatus.values
        .map((s) => DropdownMenuItem(value: s, child: Text(statusLabel(s))))
        .toList(),
    onChanged: (s) => setState(() => change(s!)),
  );
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.visit == null ? 'Add missing trip' : 'Review country record',
    ),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Confirm actual arrival/departure only if known. Otherwise retain observed dates or label your estimate. '
              'Reviewing a record does not confirm its dates.',
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: code,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Country'),
              items: widget.lookup.countries
                  .map(
                    (c) => DropdownMenuItem(
                      value: c.code,
                      child: Text('${c.name} (${c.code})'),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => code = v!),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: start,
              decoration: const InputDecoration(
                labelText: 'Start date (YYYY-MM-DD)',
              ),
              onChanged: (_) {
                if (startStatus == DateStatus.observed) {
                  setState(() => startStatus = DateStatus.estimated);
                }
              },
            ),
            const SizedBox(height: 12),
            statusField(
              'Start date status',
              startStatus,
              (s) => startStatus = s,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: end,
              decoration: const InputDecoration(
                labelText: 'End date (YYYY-MM-DD)',
              ),
              onChanged: (_) {
                if (endStatus == DateStatus.observed) {
                  setState(() => endStatus = DateStatus.estimated);
                }
              },
            ),
            const SizedBox(height: 12),
            statusField('End date status', endStatus, (s) => endStatus = s),
            const SizedBox(height: 12),
            TextField(
              controller: notes,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Notes / independent evidence (optional)',
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: verified,
              onChanged: (v) => setState(() => verified = v!),
              title: const Text('Mark record as reviewed / verified'),
            ),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: save, child: const Text('Save review')),
    ],
  );
}
