import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Translates vertical mouse-wheel scrolling into horizontal movement for a
/// nested `Axis.horizontal` scrollable so desktop users can scroll horizontal
/// strips (categories, zones, thumbnails) with a standard mouse wheel.
class HorizontalWheelArea extends StatefulWidget {
  const HorizontalWheelArea({required this.child, super.key});

  final Widget child;

  @override
  State<HorizontalWheelArea> createState() => _HorizontalWheelAreaState();
}

class _HorizontalWheelAreaState extends State<HorizontalWheelArea> {
  BuildContext? _horizontalContext;

  ScrollPosition? get _position {
    final BuildContext? ctx = _horizontalContext;
    if (ctx == null || !ctx.mounted) return null;
    return Scrollable.maybeOf(ctx)?.position;
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final ScrollPosition? pos = _position;
    if (pos == null || pos.maxScrollExtent <= pos.minScrollExtent) return;
    final double delta = event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs()
        ? event.scrollDelta.dx
        : event.scrollDelta.dy;
    if (delta == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (
      PointerSignalEvent _,
    ) {
      final ScrollPosition? current = _position;
      if (current == null) return;
      current.pointerScroll(delta);
    });
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (ScrollMetricsNotification n) {
        if (n.metrics.axis == Axis.horizontal) {
          _horizontalContext = n.context;
        }
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification n) {
          if (n.metrics.axis == Axis.horizontal && n.context != null) {
            _horizontalContext = n.context;
          }
          return false;
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerSignal: _onPointerSignal,
          child: widget.child,
        ),
      ),
    );
  }
}
