# Bundled geographic data and native templates

The standalone Windows/browser version bundles **exifr 7.1.3**, by Mike Kovařík, under the MIT license. Source: https://github.com/MikeKovarik/exifr. Distribution: https://cdn.jsdelivr.net/npm/exifr@7.1.3/dist/full.umd.js. The full license is in `desktop/vendor/EXIFR_LICENSE.txt` and embedded in `StayTrace.html`. No CDN is contacted when running the app.

Natural Earth v5.1.2, 1:10m admin-0 countries and disputed-area masks. All original coordinates are retained without additional simplification. The bundled JSON keeps ISO_A2, falling back to ISO_A2_EH when it contains a two-letter code. The user-assigned XK code is excluded. Regions without a supported ISO assignment remain unresolved. Names for shared codes use the first parent-country feature in this pinned source.

- Countries: https://raw.githubusercontent.com/nvkelso/natural-earth-vector/v5.1.2/geojson/ne_10m_admin_0_countries.geojson
- Countries source SHA-256: `239eec57ac17f100a11e2536cffc56752c318b50ae765b0918ff7aab4ce8f255`
- Disputes: https://raw.githubusercontent.com/nvkelso/natural-earth-vector/v5.1.2/geojson/ne_10m_admin_0_disputed_areas.geojson
- Disputes source SHA-256: `9cafef8b7dfb6b164dc58f218f981f4ace9f716f6c03795d4c62d1ac9f3d50f5`
- License: public domain. https://www.naturalearthdata.com/about/terms-of-use/
- Scale and de facto boundary policy: https://www.naturalearthdata.com/downloads/10m-cultural-vectors/

Dataset provenance is also embedded in `assets/countries.json`. Geometry is indexed locally; it does not call a geocoding service. The buffer is an application review policy, not an accuracy guarantee from Natural Earth. Disputed-area masks supplement country-level disputed flags; the dataset is not a complete legal gazetteer of claims.

Android/iOS project scaffolds and default launcher assets come from Flutter 3.50.3, revision `493b58a7f990b9f69491a0116208c713946ece77`, and flutter_template_images 5.0.0, under Flutter's BSD-3-Clause licensing. See https://github.com/flutter/flutter/blob/3.50.3/LICENSE and https://pub.dev/packages/flutter_template_images/license.

The Gradle 8.13 wrapper files are supplied under Apache-2.0: https://github.com/gradle/gradle/tree/v8.13.0 and https://github.com/gradle/gradle/blob/v8.13.0/LICENSE.

Dependency licenses remain those of their publishers; resolved versions are recorded in `pubspec.lock`. Flutter's license registry makes package notices available through its standard license support.
