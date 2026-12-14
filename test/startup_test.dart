import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:staytrace/core/models.dart';
import 'package:staytrace/main.dart';
import 'package:staytrace/services/storage.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUp(() async {
    // Cached asset futures belong to the preceding test's fake async zone.
    rootBundle.clear();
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
      final dynamic state = tester.state(find.byType(TravelHome));
      // Allow real isolate/file work, then flush the fake-zone continuations
      // created by initState and platform-channel callbacks on each frame.
      for (var attempt = 0; attempt < 600; attempt++) {
        if (state.ready == true || state.error != null) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      await tester.pump();
      expect(state.error, isNull);
      expect(
        state.ready,
        isTrue,
        reason:
            'lookup loaded: ${state.lookup != null}; '
            'store opened: ${state.store != null}',
      );
      expect(state.loading, isFalse);
      expect(find.text('Entire photo library — all dates'), findsOneWidget);
    });
  }
}
