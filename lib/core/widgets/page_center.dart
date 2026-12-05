import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Drop-in replacement for `Center` around a width-constrained page body.
///
/// On desktop (and desktop browsers) the automatic scrollbar is drawn next
/// to the constrained scrollable, i.e. glued to the content column. This
/// widget hides it and draws the scrollbar on the right edge of the page
/// instead, like a regular web page, and lets the mouse wheel scroll the
/// page from the empty side gutters too.
///
/// Meant for pages with a single main vertical scrollable.
class PageCenter extends StatefulWidget {
  const PageCenter({required this.child, super.key});

  final Widget child;

  @visibleForTesting
  static const Key thumbKey = ValueKey<String>('page-center-thumb');

  static bool get _isDesktop => switch (defaultTargetPlatform) {
    TargetPlatform.windows ||
    TargetPlatform.macOS ||
    TargetPlatform.linux => true,
    _ => false,
  };

  @override
  State<PageCenter> createState() => _PageCenterState();
}

class _PageCenterState extends State<PageCenter> {
  static const double _thickness = 8;
  static const double _hoverThickness = 10;
  static const double _minThumb = 36;
  static const double _edgePadding = 4;

  BuildContext? _scrollContext;
  ScrollMetrics? _metrics;
  bool _hovering = false;
  bool _dragging = false;

  ScrollPosition? get _position {
    final BuildContext? context = _scrollContext;
    if (context == null || !context.mounted) return null;
    return Scrollable.maybeOf(context)?.position;
  }

  bool _accepts(BuildContext? context, ScrollMetrics metrics, int depth) {
    if (depth != 0 || metrics.axis != Axis.vertical || context == null) {
      return false;
    }
    // Multiline text fields scroll on their own; they are not the page.
    return context.findAncestorWidgetOfExactType<EditableText>() == null;
  }

  void _track(BuildContext context, ScrollMetrics metrics) {
    void apply() {
      if (!mounted) return;
      setState(() {
        _scrollContext = context;
        _metrics = metrics;
      });
    }

    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    final ScrollPosition? position = _position;
    if (position == null) return;
    // The scrollable under the pointer registers first and wins; this only
    // takes effect on the empty gutters.
    GestureBinding.instance.pointerSignalResolver.register(event, (
      PointerSignalEvent e,
    ) {
      final ScrollPosition? pos = _position;
      if (pos == null) return;
      pos.pointerScroll((e as PointerScrollEvent).scrollDelta.dy);
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget centered = Center(child: widget.child);
    if (!PageCenter._isDesktop) return centered;

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (ScrollMetricsNotification n) {
        if (_accepts(n.context, n.metrics, n.depth)) {
          _track(n.context, n.metrics);
        }
        return false;
      },
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (ScrollUpdateNotification n) {
          if (_accepts(n.context, n.metrics, n.depth)) {
            _track(n.context!, n.metrics);
          }
          return false;
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerSignal: _onPointerSignal,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final Widget? thumb = _buildThumb(context, constraints.maxHeight);
              return Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(context)
                          .copyWith(scrollbars: false),
                      child: centered,
                    ),
                  ),
                  ?thumb,
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget? _buildThumb(BuildContext context, double viewportHeight) {
    final ScrollMetrics? metrics = _metrics;
    if (metrics == null ||
        !metrics.hasContentDimensions ||
        !viewportHeight.isFinite ||
        viewportHeight <= _minThumb) {
      return null;
    }
    final double maxExtent = metrics.maxScrollExtent;
    final double minExtent = metrics.minScrollExtent;
    final double totalRange = maxExtent - minExtent;
    if (totalRange <= 0.5) return null;

    final double trackHeight = math.max(1, viewportHeight - _edgePadding * 2);
    final double totalContent = totalRange + metrics.viewportDimension;
    final double rawThumbHeight = totalContent > 0
        ? trackHeight * (metrics.viewportDimension / totalContent)
        : _minThumb;
    final double thumbHeight = rawThumbHeight.clamp(
      math.min(_minThumb, trackHeight),
      trackHeight,
    );
    final double movableTrack = math.max(0, trackHeight - thumbHeight);
    final double fraction = ((metrics.pixels - minExtent) / totalRange).clamp(
      0.0,
      1.0,
    );
    final double thumbTop = _edgePadding + movableTrack * fraction;

    final bool active = _hovering || _dragging;
    final Color onSurface = Theme.of(context).colorScheme.onSurface;
    final Color thumbColor = onSurface.withValues(alpha: active ? 0.55 : 0.32);
    final double width = active ? _hoverThickness : _thickness;

    return Positioned(
      right: 2,
      top: thumbTop,
      width: width + 4,
      height: thumbHeight,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: (_) => setState(() => _dragging = true),
          onVerticalDragEnd: (_) => setState(() => _dragging = false),
          onVerticalDragCancel: () => setState(() => _dragging = false),
          onVerticalDragUpdate: (DragUpdateDetails d) {
            final ScrollPosition? pos = _position;
            if (pos == null || movableTrack <= 0) return;
            final double deltaPixels = (d.delta.dy / movableTrack) * totalRange;
            pos.jumpTo(
              (pos.pixels + deltaPixels).clamp(
                pos.minScrollExtent,
                pos.maxScrollExtent,
              ),
            );
          },
          child: Align(
            alignment: Alignment.centerRight,
            child: AnimatedContainer(
              key: PageCenter.thumbKey,
              duration: const Duration(milliseconds: 120),
              width: width,
              height: thumbHeight,
              decoration: BoxDecoration(
                color: thumbColor,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
