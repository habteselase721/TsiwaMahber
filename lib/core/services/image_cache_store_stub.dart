import 'dart:typed_data';

class DiskCachedImage {
  final Uint8List bytes;
  final DateTime modifiedAt;

  const DiskCachedImage({
    required this.bytes,
    required this.modifiedAt,
  });
}

Future<DiskCachedImage?> readDiskImage(String key) async => null;

Future<void> writeDiskImage(String key, Uint8List bytes) async {}

Future<void> deleteDiskImage(String key) async {}

Future<void> clearDiskImages() async {}
