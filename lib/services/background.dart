import 'dart:convert';
import 'dart:isolate';

import '../core/countries.dart';
import '../core/models.dart';
import '../core/reconstruct.dart';

// Keep isolate closures outside widget/async method scopes. Dart closures can
// capture shared context, including unsendable widget bindings and completers.
// Each entry point here receives only the data needed for its computation.
Future<CountryLookup> decodeCountriesInBackground(String source) =>
    Isolate.run(() => CountryLookup.decode(source));

Future<List<Visit>> reconstructInBackground(TravelData data) =>
    Isolate.run(() => visibleVisits(data));

Future<TravelData> decodeTravelDataInBackground(String source) =>
    Isolate.run(() => TravelData.fromJson(jsonDecode(source)));

Future<String> encodeTravelDataInBackground(TravelData data) =>
    Isolate.run(() => jsonEncode(data.toJson()));
