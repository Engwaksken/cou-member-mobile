import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Pages kept on the phone so they still open without internet, until the user signs out.
abstract class OfflineStore {
  Future<Map<String, dynamic>?> read(String key);
  Future<void> write(String key, Map<String, dynamic> value);
  Future<void> clear();
}

/// Keeps each page as a file in the app's private folder, which other apps cannot open.
class FileOfflineStore implements OfflineStore {
  FileOfflineStore({Future<Directory> Function()? folder}) : _parent = folder ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _parent;

  /// One thing at a time, in order, so a page being saved can never land after a sign-out cleared the folder.
  Future<void> _last = Future.value();

  Future<T?> _run<T>(Future<T?> Function(Directory folder) work) {
    final result = _last.then((_) async {
      try {
        return await work(Directory('${(await _parent()).path}/offline_pages'));
      } catch (e) {
        // Offline pages are an extra: the app works as before when the phone cannot keep them.
        debugPrint('Offline pages: $e');
        return null;
      }
    });
    _last = result;
    return result;
  }

  File _file(Directory folder, String key) => File('${folder.path}/${Uri.encodeComponent(key)}.json');

  @override
  Future<Map<String, dynamic>?> read(String key) => _run((folder) async {
        final file = _file(folder, key);
        if (!await file.exists()) return null;
        return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      });

  @override
  Future<void> write(String key, Map<String, dynamic> value) => _run<void>((folder) async {
        await folder.create(recursive: true);
        await _file(folder, key).writeAsString(jsonEncode(value), flush: true);
      });

  @override
  Future<void> clear() => _run<void>((folder) async {
        if (await folder.exists()) await folder.delete(recursive: true);
      });
}
