import 'dart:convert';
import 'dart:math' as math;

class CountryMatch {
  final String? name, code;
  final String? issue;
  const CountryMatch(this.name, this.code, [this.issue]);
}

class CountryLookup {
  final String version;
  final List<_Polygon> _polygons;
  final Map<String, List<_Polygon>> _grid = {};
  final List<({String name, String code})> countries;
  final Map<String, String> _names;
  CountryLookup._(this.version, this._polygons, this.countries)
    : _names = {for (final c in countries) c.code: c.name} {
    for (final p in _polygons) {
      // One-degree padding covers the 5km buffer except polar regions, which
      // are deliberately unresolved. Grid is an index, never a classifier.
      for (
        var x = ((p.minX - 1) / 5).floor();
        x <= ((p.maxX + 1) / 5).floor();
        x++
      ) {
        for (
          var y = ((p.minY - 1) / 5).floor();
          y <= ((p.maxY + 1) / 5).floor();
          y++
        ) {
          (_grid['$x,$y'] ??= []).add(p);
        }
      }
    }
  }
  factory CountryLookup.decode(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    final polygons = <_Polygon>[];
    final countries = <({String name, String code})>[];
    for (final f in j['features'] as List) {
      if (f['code'] != null && !countries.any((c) => c.code == f['code'])) {
        countries.add((name: f['name'], code: f['code']));
      }
      for (final p in f['polygons'] as List) {
        polygons.add(
          _Polygon(
            f['name'],
            f['code'],
            f['disputed'] == true,
            (p as List)
                .map(
                  (r) => (r as List)
                      .map(
                        (v) => (
                          (v[0] as num).toDouble(),
                          (v[1] as num).toDouble(),
                        ),
                      )
                      .toList(),
                )
                .toList(),
          ),
        );
      }
    }
    countries.sort((a, b) => a.name.compareTo(b.name));
    return CountryLookup._(j['version'], polygons, countries);
  }

  CountryMatch lookup(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180) {
      return const CountryMatch(null, null, 'Invalid GPS coordinates');
    }
    if (latitude.abs() > 85) {
      return const CountryMatch(null, null, 'Polar location requires review');
    }
    final candidates =
        _grid['${(longitude / 5).floor()},${(latitude / 5).floor()}'] ?? [];
    final matches = <_Polygon>[];
    for (final p in candidates) {
      if (p.nearBoundary(longitude, latitude)) {
        return const CountryMatch(
          null,
          null,
          'Within 5 km of a generalized boundary or coastline',
        );
      }
      if (p.contains(longitude, latitude)) {
        matches.add(p);
      }
    }
    if (matches.length != 1) {
      return const CountryMatch(
        null,
        null,
        'Ocean, unmatched or ambiguous country',
      );
    }
    final match = matches.single;
    if (match.disputed || match.code == null) {
      return const CountryMatch(
        null,
        null,
        'Disputed territory or unsupported ISO code',
      );
    }
    return CountryMatch(_names[match.code] ?? match.name, match.code);
  }
}

class _Polygon {
  final String name;
  final String? code;
  final bool disputed;
  final List<List<(double, double)>> rings;
  late final double minX, minY, maxX, maxY;
  _Polygon(this.name, this.code, this.disputed, this.rings) {
    final points = rings.first;
    minX = points.map((v) => v.$1).reduce(math.min);
    maxX = points.map((v) => v.$1).reduce(math.max);
    minY = points.map((v) => v.$2).reduce(math.min);
    maxY = points.map((v) => v.$2).reduce(math.max);
  }
  bool contains(double x, double y) {
    if (x < minX || x > maxX || y < minY || y > maxY) {
      return false;
    }
    bool inside(List<(double, double)> ring) {
      var result = false;
      for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        final (xi, yi) = ring[i];
        final (xj, yj) = ring[j];
        if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) {
          result = !result;
        }
      }
      return result;
    }

    return inside(rings.first) && !rings.skip(1).any(inside);
  }

  bool nearBoundary(double x, double y) {
    final scaleX = 111.32 * math.cos(y * math.pi / 180);
    if (x < minX - 5 / scaleX ||
        x > maxX + 5 / scaleX ||
        y < minY - 5 / 110.57 ||
        y > maxY + 5 / 110.57) {
      return false;
    }
    for (final ring in rings) {
      for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        final ax = (ring[j].$1 - x) * scaleX, ay = (ring[j].$2 - y) * 110.57;
        final bx = (ring[i].$1 - x) * scaleX, by = (ring[i].$2 - y) * 110.57;
        final dx = bx - ax, dy = by - ay, length = dx * dx + dy * dy;
        final t = length == 0
            ? 0.0
            : (-(ax * dx + ay * dy) / length).clamp(0.0, 1.0);
        if (math.pow(ax + t * dx, 2) + math.pow(ay + t * dy, 2) <= 25) {
          return true;
        }
      }
    }
    return false;
  }
}
