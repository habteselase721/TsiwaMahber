import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:tsiwa_mahber/core/services/image_cache_service.dart';
import 'package:tsiwa_mahber/core/theme/app_theme.dart';
import 'package:tsiwa_mahber/core/utils/image_url_helper.dart';

/// Displays a network image backed by [ImageCacheService] (memory + disk cache)
/// on mobile/desktop platforms, with a clean fallback to [Image.network] on web.
class CachedNetworkImageView extends StatefulWidget {
  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final Widget? placeholder;
  final Widget? errorWidget;

  const CachedNetworkImageView({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.placeholder,
    this.errorWidget,
  });

  @override
  State<CachedNetworkImageView> createState() => _CachedNetworkImageViewState();
}

class _CachedNetworkImageViewState extends State<CachedNetworkImageView> {
  Uint8List? _bytes;
  bool _loading = false;
  bool _failed = false;
  String _activeUrl = '';

  @override
  void initState() {
    super.initState();
    _resolveImage();
  }

  @override
  void didUpdateWidget(covariant CachedNetworkImageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url.trim() != widget.url.trim()) {
      _resolveImage();
    }
  }

  void _resolveImage() {
    final trimmed = widget.url.trim();
    _activeUrl = trimmed;

    if (kIsWeb || trimmed.isEmpty) {
      _bytes = null;
      _loading = false;
      _failed = trimmed.isEmpty;
      return;
    }

    final memoryBytes = ImageCacheService.instance.getMemoryCached(trimmed);
    if (memoryBytes != null) {
      _bytes = memoryBytes;
      _loading = false;
      _failed = false;
      return;
    }

    _bytes = null;
    _loading = true;
    _failed = false;

    ImageCacheService.instance.getImageBytes(trimmed).then((bytes) {
      if (!mounted || _activeUrl != trimmed) return;
      setState(() {
        _bytes = bytes;
        _loading = false;
        _failed = bytes == null;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final content = _buildContent();
    if (widget.borderRadius != null) {
      return ClipRRect(
        borderRadius: widget.borderRadius!,
        child: content,
      );
    }
    return content;
  }

  Widget _buildContent() {
    final trimmed = widget.url.trim();
    if (trimmed.isEmpty) {
      return widget.errorWidget ?? _defaultPlaceholder();
    }

    if (kIsWeb) {
      return Image.network(
        ImageUrlHelper.toDirectUrl(trimmed),
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (context, error, stackTrace) =>
            widget.errorWidget ?? _defaultPlaceholder(),
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return widget.placeholder ?? _defaultPlaceholder();
        },
      );
    }

    final bytes = _bytes;
    if (bytes != null) {
      return Image.memory(
        bytes,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) {
          ImageCacheService.instance.evict(trimmed);
          return widget.errorWidget ?? _defaultPlaceholder();
        },
      );
    }

    if (_loading) {
      return widget.placeholder ?? _defaultPlaceholder();
    }

    if (_failed) {
      return widget.errorWidget ?? _defaultPlaceholder();
    }

    return widget.placeholder ?? _defaultPlaceholder();
  }

  Widget _defaultPlaceholder() {
    final iconSize =
        ((widget.width ?? widget.height ?? 48) * 0.5).clamp(16.0, 40.0);
    return Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.15),
        borderRadius: widget.borderRadius,
      ),
      child: Icon(
        Icons.church,
        color: AppTheme.primary,
        size: iconSize,
      ),
    );
  }
}
