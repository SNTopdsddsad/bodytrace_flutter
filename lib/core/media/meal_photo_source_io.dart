import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

bool get hasAndroidPickerRecovery => Platform.isAndroid;

Future<void> releasePhotoSources(List<XFile> files) async {
  if (files.isEmpty || !(Platform.isAndroid || Platform.isIOS)) return;
  try {
    // The iOS plugins use NSTemporaryDirectory, distinct from Library/Caches.
    final root = Platform.isIOS
        ? Directory.systemTemp
        : await getTemporaryDirectory();
    await removePickerCopies(root, files, android: Platform.isAndroid);
  } on FileSystemException {
    // The OS may have already reclaimed the temporary directory.
  }
}

Future<void> removePickerCopies(
  Directory root,
  List<XFile> files, {
  required bool android,
}) async {
  final cache = await root.resolveSymbolicLinks();
  for (final source in files) {
    try {
      final file = File(source.path);
      if (!file.isAbsolute || !await file.exists()) continue;
      final resolved = await file.resolveSymbolicLinks();
      final prefix = '$cache${Platform.pathSeparator}';
      if (!resolved.startsWith(prefix)) continue;
      final parts = resolved
          .substring(prefix.length)
          .split(Platform.pathSeparator);
      final galleryCopy =
          android &&
          parts.length == 2 &&
          Uuid.isValidUUID(fromString: parts.first);
      final owned = android
          ? galleryCopy ||
                (parts.length == 1 &&
                    RegExp(r'^CAP[0-9-]+\.jpg$').hasMatch(parts.last))
          : (parts.length == 1 && parts.last.startsWith('image_picker_')) ||
                (parts.length == 3 &&
                    parts[0] == 'camera' &&
                    parts[1] == 'pictures' &&
                    parts[2].startsWith('CAP_'));
      if (!owned) continue;
      final copy = File(resolved);
      await copy.delete();
      if (galleryCopy) await copy.parent.delete(); // Only if empty.
    } on FileSystemException {
      continue;
    }
  }
}
