import 'dart:typed_data';

import 'package:all_commerce/core/theme/app_tokens.dart';
import 'package:all_commerce/core/widgets/app_network_image.dart';
import 'package:flutter/material.dart';

/// Full-screen, zoomable preview of a network image, gallery or memory image.
/// Tap outside or on the close button to dismiss.
Future<void> showImagePreview(
  BuildContext context, {
  String? imageUrl,
  Uint8List? imageBytes,
  List<String>? gallery,
  int initialIndex = 0,
  String? title,
}) {
  final List<String> urls = gallery != null && gallery.isNotEmpty
      ? gallery
      : (imageUrl != null && imageUrl.isNotEmpty
            ? <String>[imageUrl]
            : const <String>[]);
  if (urls.isEmpty && imageBytes == null) return Future<void>.value();

  return showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (BuildContext context) => _ImagePreviewDialog(
      urls: urls,
      imageBytes: imageBytes,
      initialIndex: initialIndex,
      title: title,
    ),
  );
}

class _ImagePreviewDialog extends StatefulWidget {
  const _ImagePreviewDialog({
    required this.urls,
    required this.imageBytes,
    required this.initialIndex,
    required this.title,
  });

  final List<String> urls;
  final Uint8List? imageBytes;
  final int initialIndex;
  final String? title;

  @override
  State<_ImagePreviewDialog> createState() => _ImagePreviewDialogState();
}

class _ImagePreviewDialogState extends State<_ImagePreviewDialog> {
  late final PageController _pageController;
  late int _index;

  @override
  void initState() {
    super.initState();
    final int maxIdx = widget.urls.isEmpty ? 0 : widget.urls.length - 1;
    _index = widget.initialIndex.clamp(0, maxIdx);
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goTo(int next) {
    if (widget.urls.length <= 1) return;
    _pageController.animateToPage(
      next.clamp(0, widget.urls.length - 1),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildZoomable(Widget image) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: InteractiveViewer(
        maxScale: 5,
        child: Center(
          child: GestureDetector(onTap: () {}, child: image),
        ),
      ),
    );
  }

  Widget _buildNetworkImage(String url) {
    return AppNetworkImage(
      imageUrl: url,
      fit: BoxFit.contain,
      placeholder: const Center(
        child: CircularProgressIndicator(color: Colors.white),
      ),
      errorBuilder: (_) => const Icon(
        Icons.broken_image_outlined,
        color: Colors.white54,
        size: 56,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hasMultiple = widget.urls.length > 1;
    return Dialog.fullscreen(
      backgroundColor: Colors.transparent,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: widget.imageBytes != null
                ? _buildZoomable(
                    Image.memory(widget.imageBytes!, fit: BoxFit.contain),
                  )
                : hasMultiple
                ? PageView.builder(
                    controller: _pageController,
                    itemCount: widget.urls.length,
                    onPageChanged: (int i) => setState(() => _index = i),
                    itemBuilder: (BuildContext context, int i) =>
                        _buildZoomable(_buildNetworkImage(widget.urls[i])),
                  )
                : _buildZoomable(_buildNetworkImage(widget.urls.first)),
          ),
          if (hasMultiple && _index > 0)
            Positioned(
              left: 12,
              top: 0,
              bottom: 0,
              child: Center(
                child: IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black54,
                    foregroundColor: Colors.white,
                  ),
                  tooltip: 'Foto anterior',
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: () => _goTo(_index - 1),
                ),
              ),
            ),
          if (hasMultiple && _index < widget.urls.length - 1)
            Positioned(
              right: 12,
              top: 0,
              bottom: 0,
              child: Center(
                child: IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black54,
                    foregroundColor: Colors.white,
                  ),
                  tooltip: 'Foto siguiente',
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: () => _goTo(_index + 1),
                ),
              ),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: <Widget>[
                  IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                    ),
                    tooltip: 'Cerrar',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  if (widget.title != null &&
                      widget.title!.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        widget.title!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  if (hasMultiple)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${_index + 1} / ${widget.urls.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small rounded product photo; tapping it opens [showImagePreview].
/// Shows a neutral placeholder when there is no photo.
class ProductThumb extends StatelessWidget {
  const ProductThumb({
    required this.imageUrl,
    this.title,
    this.size = 44,
    this.radius = 10,
    super.key,
  });

  final String? imageUrl;
  final String? title;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final AppTokens tokens = context.tokens;
    final String? url = imageUrl;
    final Widget placeholder = ColoredBox(
      color: tokens.surfaceMuted,
      child: Icon(
        Icons.image_outlined,
        size: size * 0.45,
        color: tokens.textTertiary,
      ),
    );
    final Widget box = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: url == null || url.isEmpty
            ? placeholder
            : AppNetworkImage(
                imageUrl: url,
                placeholder: placeholder,
                errorBuilder: (_) => placeholder,
              ),
      ),
    );
    if (url == null || url.isEmpty) return box;
    return Tooltip(
      message: 'Ver foto',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => showImagePreview(context, imageUrl: url, title: title),
          child: box,
        ),
      ),
    );
  }
}
