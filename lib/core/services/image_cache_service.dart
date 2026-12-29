import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:tsiwa_mahber/core/services/image_cache_store_stub.dart'
    if (dart.library.io) 'package:tsiwa_mahber/core/services/image_cache_store_io.dart'
    as store;
import 'package:tsiwa_mahber/core/utils/image_url_helper.dart';

/// Persistent two-level (memory + disk) cache for remote images such as
/// Tsiwa Mahber profile pictures.
class ImageCacheService {
  ImageCacheService._();

  static final ImageCacheService instance = ImageCacheService._();

  static const int _maxMemoryEntries = 60;
  static const Duration _revalidateAfter = Duration(days: 7);
  static const Duration _requestTimeout = Duration(seconds: 15);

  final LinkedHashMap<String, Uint8List> _memoryCache = LinkedHashMap();
  final Map<String, Future<Uint8List?>> _inFlight = {};
  final Set<String> _revalidating = {};
  final http.Client _client = http.Client();

  /// Computes a deterministic, filesystem-safe cache key for [url].
  ///
  /// Normalizes supported sharing links (e.g. Google Drive) first so
  /// equivalent URLs share the same cache entry.
  static String cacheKeyFor(String url) {
    final directUrl = ImageUrlHelper.toDirectUrl(url.trim());
    // Two independent 32-bit hashes using small multipliers so arithmetic
    // stays exact across both native Dart VM and Dart Web (53-bit JS numbers).
    var h1 = 5381;
    var h2 = 0;
    for (final unit in directUrl.codeUnits) {
      h1 = (((h1 << 5) + h1) ^ unit) & 0xffffffff;
      h2 = ((h2 * 131) + unit) & 0xffffffff;
    }
    final part1 = h1.toRadixString(16).padLeft(8, '0');
    final part2 = h2.toRadixString(16).padLeft(8, '0');
    return 'img_${part1}_${part2}_${directUrl.length}';
  }

  /// Synchronously returns cached bytes if already loaded in memory.
  Uint8List? getMemoryCached(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    final key = cacheKeyFor(trimmed);
    final bytes = _memoryCache.remove(key);
    if (bytes != null) {
      // Refresh insertion order (LRU).
      _memoryCache[key] = bytes;
    }
    return bytes;
  }

  /// Loads image bytes from memory cache, then disk cache, and finally
  /// from the network if not yet cached.
  Future<Uint8List?> getImageBytes(
    String url, {
    bool forceRefresh = false,
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;

    final directUrl = ImageUrlHelper.toDirectUrl(trimmed);
    final key = cacheKeyFor(directUrl);

    if (!forceRefresh) {
      final inMemory = getMemoryCached(directUrl);
      if (inMemory != null) return inMemory;
    }

    final existingRequest = _inFlight[key];
    if (existingRequest != null && !forceRefresh) {
      return existingRequest;
    }

    final future = _load(key, directUrl, forceRefresh: forceRefresh);
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    }
  }

  Future<Uint8List?> _load(
    String key,
    String directUrl, {
    required bool forceRefresh,
  }) async {
    if (!forceRefresh) {
      final diskEntry = await store.readDiskImage(key);
      if (diskEntry != null) {
        _putMemory(key, diskEntry.bytes);
        final age = DateTime.now().difference(diskEntry.modifiedAt);
        if (age > _revalidateAfter) {
          unawaited(_revalidateInBackground(key, directUrl));
        }
        return diskEntry.bytes;
      }
    }

    final downloaded = await _download(directUrl);
    if (downloaded != null) {
      _putMemory(key, downloaded);
      await store.writeDiskImage(key, downloaded);
    }
    return downloaded;
  }

  Future<void> _revalidateInBackground(String key, String directUrl) async {
    if (!_revalidating.add(key)) return;
    try {
      final fresh = await _download(directUrl);
      if (fresh != null) {
        _putMemory(key, fresh);
        await store.writeDiskImage(key, fresh);
      }
    } finally {
      _revalidating.remove(key);
    }
  }

  Future<Uint8List?> _download(String directUrl) async {
    final uri = Uri.tryParse(directUrl);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) return null;

    try {
      final response = await _client.get(uri).timeout(_requestTimeout);
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }
      final contentType =
          (response.headers['content-type'] ?? '').toLowerCase();
      // Reject non-image error/login pages (e.g. private Google Drive links).
      if (contentType.isNotEmpty &&
          !contentType.startsWith('image/') &&
          !contentType.startsWith('application/octet-stream')) {
        return null;
      }
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  void _putMemory(String key, Uint8List bytes) {
    _memoryCache.remove(key);
    _memoryCache[key] = bytes;
    while (_memoryCache.length > _maxMemoryEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
  }

  /// Removes a single URL from both memory and disk caches.
  Future<void> evict(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    final key = cacheKeyFor(trimmed);
    _memoryCache.remove(key);
    await store.deleteDiskImage(key);
  }

  /// Clears all cached images from memory and disk.
  Future<void> clearCache() async {
    _memoryCache.clear();
    await store.clearDiskImages();
  }
}
