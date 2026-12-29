import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

class DiskCachedImage {
  final Uint8List bytes;
  final DateTime modifiedAt;

  const DiskCachedImage({
    required this.bytes,
    required this.modifiedAt,
  });
}

Directory? _cacheDir;

Future<Directory> _getCacheDir() async {
  final existing = _cacheDir;
  if (existing != null && await existing.exists()) {
    return existing;
  }
  final supportDir = await getApplicationSupportDirectory();
  final dir = Directory('${supportDir.path}${Platform.pathSeparator}image_cache');
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  _cacheDir = dir;
  return dir;
}

Future<File> _fileForKey(String key) async {
  final dir = await _getCacheDir();
  return File('${dir.path}${Platform.pathSeparator}$key.img');
}

Future<DiskCachedImage?> readDiskImage(String key) async {
  try {
    final file = await _fileForKey(key);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    final modifiedAt = await file.lastModified();
    return DiskCachedImage(bytes: bytes, modifiedAt: modifiedAt);
  } catch (_) {
    return null;
  }
}

Future<void> writeDiskImage(String key, Uint8List bytes) async {
  if (bytes.isEmpty) return;
  try {
    final file = await _fileForKey(key);
    final tempFile = File('${file.path}.tmp');
    await tempFile.writeAsBytes(bytes, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tempFile.rename(file.path);
  } catch (_) {
    // Ignore disk write failures; the image remains available in memory.
  }
}

Future<void> deleteDiskImage(String key) async {
  try {
    final file = await _fileForKey(key);
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {
    // Ignore disk delete failures.
  }
}

Future<void> clearDiskImages() async {
  try {
    final dir = await _getCacheDir();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    _cacheDir = null;
  } catch (_) {
    // Ignore disk clear failures.
  }
}
