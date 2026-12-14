import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:staytrace/core/models.dart';
import 'package:staytrace/main.dart';
import 'package:staytrace/services/storage.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('staytrace-startup-');
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => directory.path,
    );
  });

  tearDown(() async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      null,
    );
    await directory.delete(recursive: true);
  });

  for (final saved in [false, true]) {
    testWidgets('startup completes with saved data: $saved', (tester) async {
      if (saved) {
        await tester.runAsync(() async {
          await LocalStore(
            Directory('${directory.path}/travel'),
          ).save(TravelData());
        });
      }
      await tester.pumpWidget(const StayTraceApp());
      // Real isolate work must run outside the widget test's fake async zone.
      await tester.runAsync(() async {
        final dynamic state = tester.state(find.byType(TravelHome));
        for (var attempt = 0; attempt < 600; attempt++) {
          if (state.ready == true || state.error != null) {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
      await tester.pump();
      final dynamic state = tester.state(find.byType(TravelHome));
      expect(state.error, isNull);
      expect(state.ready, isTrue);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Entire photo library — all dates'), findsOneWidget);
    });
  }
}
