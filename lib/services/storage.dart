import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import '../core/models.dart';

/// New generations are committed by rename. A failed save never removes the
/// preceding generation. Corruption is surfaced, never silently reset to empty.
class LocalStore {
  final Directory directory;
  LocalStore(this.directory);
  Future<List<File>> _files() async {
    if (!await directory.exists()) {
      return [];
    }
    final files = await directory
        .list()
        .where(
          (e) =>
              e is File && RegExp(r'[/\\]travel-\d+\.json$').hasMatch(e.path),
        )
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  Future<TravelData> load() async {
    final files = await _files();
    if (files.isEmpty) {
      return TravelData();
    }
    final text = await files.first.readAsString();
    return Isolate.run(() => TravelData.fromJson(jsonDecode(text)));
  }

  Future<void> save(TravelData data) async {
    await directory.create(recursive: true);
    final text = await Isolate.run(() => jsonEncode(data.toJson()));
    final name =
        '${directory.path}${Platform.pathSeparator}travel-${DateTime.now().microsecondsSinceEpoch}.json';
    final pending = File('$name.pending');
    await pending.writeAsString(text, flush: true);
    await pending.rename(name);
    final files = await _files();
    // Exact files returned by this store; never recursive deletion.
    for (final file in files.skip(2)) {
      try {
        await file.delete();
      } on FileSystemException {
        // The new generation is already committed. Retaining an older local
        // backup must not report a successful commit as a failed save.
      }
    }
  }
}
