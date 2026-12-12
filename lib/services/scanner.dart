import 'package:photo_manager/photo_manager.dart';
import '../core/countries.dart';
import '../core/models.dart';

class ScanCancelled implements Exception {}

class ScanProgress {
  final int analysed, gps, resolved, total;
  const ScanProgress(this.analysed, this.gps, this.resolved, this.total);
}

class ScanResult {
  final List<Observation> observations;
  final bool limited;
  const ScanResult(this.observations, this.limited);
}

class PhotoScanner {
  bool _cancelled = false;
  void cancel() => _cancelled = true;
  void _check() {
    if (_cancelled) {
      throw ScanCancelled();
    }
  }

  static const permission = PermissionRequestOption(
    androidPermission: AndroidPermission(
      type: RequestType.image,
      mediaLocation: true,
    ),
  );
  Future<ScanResult> scan(
    DateTime start,
    DateTime end,
    CountryLookup lookup,
    void Function(ScanProgress) onProgress, {
    bool allDates = false,
  }) async {
    _cancelled = false;
    final access = await PhotoManager.requestPermissionExtend(
      requestOption: permission,
    );
    _check();
    if (!access.hasAccess) {
      throw StateError(
        'Photo access was denied. Enable it in system settings.',
      );
    }
    final filter = FilterOptionGroup(
      createTimeCond: DateTimeCond(
        ignore: allDates,
        min: DateTime(start.year, start.month, start.day),
        max: DateTime(
          end.year,
          end.month,
          end.day + 1,
        ).subtract(const Duration(milliseconds: 1)),
      ),
      updateTimeCond: DateTimeCond(
        min: DateTime(1900),
        max: DateTime.now(),
        ignore: true,
      ),
      orders: [const OrderOption(type: OrderOptionType.createDate, asc: true)],
    );
    final total = await PhotoManager.getAssetCount(
      type: RequestType.image,
      filterOption: filter,
    );
    final observations = <Observation>[];
    final seen = <String>{};
    var analysed = 0, gps = 0, resolved = 0;
    onProgress(ScanProgress(0, 0, 0, total));
    for (var page = 0; ; page++) {
      _check();
      final assets = await PhotoManager.getAssetListPaged(
        page: page,
        pageCount: 200,
        type: RequestType.image,
        filterOption: filter,
      );
      _check();
      if (assets.isEmpty) {
        break;
      }
      for (final asset in assets) {
        _check();
        if (!seen.add(asset.id)) {
          continue;
        }
        final issues = <String>[
          'Library creation date; original EXIF capture date and timezone not verified',
          'Calendar day uses scan-device timezone; compare original local travel dates',
          'Imported/shared photo ownership and duplicates not verified',
        ];
        DateTime? date;
        double? lat, lon;
        try {
          final candidate = asset.createDateTime;
          if (candidate.millisecondsSinceEpoch <= 0 ||
              candidate.isAfter(DateTime.now().add(const Duration(days: 1)))) {
            issues.add('Invalid or implausible library timestamp');
          } else {
            date = candidate;
          }
        } catch (_) {
          issues.add('Library timestamp unavailable');
        }
        CountryMatch match = const CountryMatch(null, null);
        try {
          final coordinates = await asset.latlngAsync();
          if (coordinates != null) {
            lat = coordinates.latitude;
            lon = coordinates.longitude;
            match = lookup.lookup(lat, lon);
            if (lat.isFinite &&
                lon.isFinite &&
                lat.abs() <= 90 &&
                lon.abs() <= 180) {
              gps++;
            } else if (!lat.isFinite || !lon.isFinite) {
              issues.add('Invalid non-finite GPS: $lat, $lon');
              lat = null;
              lon = null;
            }
          } else {
            issues.add('GPS absent or inaccessible');
          }
        } catch (_) {
          issues.add(
            'GPS inaccessible, removed asset or metadata read failure',
          );
        }
        _check();
        if (match.issue != null) {
          issues.add(match.issue!);
        }
        if (match.code != null) {
          resolved++;
        }
        final local = date?.toLocal();
        if (local != null && (local.hour < 2 || local.hour >= 22)) {
          issues.add(
            'Near midnight in scan timezone: observed calendar day needs review',
          );
        }
        observations.add(
          Observation(
            assetId: asset.id,
            timestampSource:
                'photo_manager library createDateTime (not verified EXIF)',
            calendarDate: local == null ? '' : day(local),
            instant: date?.toUtc(),
            scanOffsetMinutes: local?.timeZoneOffset.inMinutes,
            latitude: lat,
            longitude: lon,
            country: match.name,
            code: match.code,
            lookupVersion: lookup.version,
            modifiedAt: asset.modifiedDateTime.toUtc().toIso8601String(),
            issues: issues,
          ),
        );
        analysed++;
        onProgress(ScanProgress(analysed, gps, resolved, total));
        await Future<void>.delayed(Duration.zero);
      }
      if (assets.length < 200) {
        break;
      }
    }
    // Library may change during pagination. Never claim the scan is complete
    // merely because the number processed happens to equal the initial count.
    final finalAccess = await PhotoManager.getPermissionState(
      requestOption: permission,
    );
    _check();
    if (!finalAccess.hasAccess) {
      throw StateError(
        'Photo permission changed during scanning. Please rescan.',
      );
    }
    return ScanResult(
      observations,
      access == PermissionState.limited ||
          finalAccess == PermissionState.limited,
    );
  }
}
