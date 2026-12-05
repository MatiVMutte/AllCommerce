import 'dart:math' as math;

import 'package:all_commerce/core/theme/app_tokens.dart';
import 'package:all_commerce/core/utils/snackbar.dart';
import 'package:all_commerce/features/auth/presentation/view_models/auth_providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// "o" divider + "Continuar con Google" button for login/register.
/// Hidden on platforms without an OAuth return path (desktop).
class GoogleSignInSection extends ConsumerWidget {
  const GoogleSignInSection({super.key});

  static bool get isSupported =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  Future<void> _signIn(BuildContext context, WidgetRef ref) async {
    final bool ok = await ref
        .read(authControllerProvider.notifier)
        .signInWithGoogle();
    if (ok || !context.mounted) return;
    final Object? error = ref.read(authControllerProvider).error;
    if (error != null) showErrorSnackBar(context, error);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!isSupported) return const SizedBox.shrink();
    final AppTokens tokens = context.tokens;
    final bool loading = ref.watch(authControllerProvider).isLoading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: <Widget>[
              Expanded(child: Divider(color: tokens.border)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'o',
                  style: TextStyle(fontSize: 13, color: tokens.textSecondary),
                ),
              ),
              Expanded(child: Divider(color: tokens.border)),
            ],
          ),
        ),
        OutlinedButton(
          onPressed: loading ? null : () => _signIn(context, ref),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const CustomPaint(
                size: Size.square(20),
                painter: _GoogleLogoPainter(),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  'Continuar con Google',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: tokens.textPrimary),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  const _GoogleLogoPainter();

  static const Color _blue = Color(0xFF4285F4);
  static const Color _red = Color(0xFFEA4335);
  static const Color _yellow = Color(0xFFFBBC05);
  static const Color _green = Color(0xFF34A853);

  @override
  void paint(Canvas canvas, Size size) {
    final double stroke = size.width * 0.2;
    final Rect ring = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    void arc(Color color, double startDeg, double sweepDeg) {
      canvas.drawArc(
        ring,
        startDeg * math.pi / 180,
        sweepDeg * math.pi / 180,
        false,
        paint..color = color,
      );
    }

    arc(_red, 195, 120);
    arc(_yellow, 150, 45);
    arc(_green, 45, 105);
    arc(_blue, 0, 45);
    canvas.drawRect(
      Rect.fromLTWH(
        size.width / 2,
        (size.height - stroke) / 2,
        size.width / 2,
        stroke,
      ),
      Paint()..color = _blue,
    );
  }

  @override
  bool shouldRepaint(_GoogleLogoPainter oldDelegate) => false;
}
