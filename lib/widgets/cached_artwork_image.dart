import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/services/artwork_cache_service.dart';

/// Cover/poster image backed by [ArtworkCacheService] (memory + disk
/// cache, browser UA/Referer, URL-variant retry). Shows [fallback]
/// while loading or after every variant failed; keeps the previous
/// image on screen when [url] changes so lists do not flicker back
/// to the placeholder.
class CachedArtworkImage extends StatefulWidget {
  const CachedArtworkImage({
    super.key,
    required this.url,
    required this.fallback,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.cacheWidth,
  });

  final String? url;
  final Widget fallback;
  final double? width;
  final double? height;
  final BoxFit fit;
  final int? cacheWidth;

  @override
  State<CachedArtworkImage> createState() => _CachedArtworkImageState();
}

class _CachedArtworkImageState extends State<CachedArtworkImage> {
  Uint8List? _bytes;
  String? _loadedFor;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CachedArtworkImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _load();
  }

  Future<void> _load() async {
    final url = widget.url;
    if (url == null || url.isEmpty) {
      if (mounted && _bytes != null) setState(() => _bytes = null);
      _loadedFor = url;
      return;
    }
    final bytes = await ArtworkCacheService.instance.load(url);
    if (!mounted || widget.url != url) return;
    setState(() {
      // Keep the previous cover if the new one failed entirely.
      if (bytes != null || _loadedFor == null) _bytes = bytes;
      _loadedFor = url;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return widget.fallback;
    return Image.memory(
      bytes,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      cacheWidth: widget.cacheWidth,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => widget.fallback,
    );
  }
}
