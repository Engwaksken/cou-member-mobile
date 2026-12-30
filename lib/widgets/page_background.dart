import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// Light church graphics behind every screen: sun rays, small crosses, and hills with a church,
/// or the picture an administrator uploaded for the app ([BackgroundPicture]).
/// The same picture as the website's (assets/img/bg-*.svg there).
class PageBackground extends StatelessWidget {
  const PageBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final picture = Theme.of(context).extension<BackgroundPicture>();
    const graphics = CustomPaint(painter: _BackgroundPainter(), size: Size.infinite);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(child: RepaintBoundary(child: picture?.image == null ? graphics : _uploaded(picture!, graphics))),
        child,
      ],
    );
  }
}

/// The uploaded picture under a veil of the background colour. A picture that cannot be opened gives [fallback].
Widget _uploaded(BackgroundPicture picture, Widget fallback) => Image(
  image: picture.image!,
  fit: BoxFit.cover,
  width: double.infinity,
  height: double.infinity,
  gaplessPlayback: true,
  excludeFromSemantics: true,
  errorBuilder: (context, error, stackTrace) => fallback,
  frameBuilder: (context, child, frame, loadedAtOnce) => ColoredBox(
    color: AppColors.background,
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(color: AppColors.background.withValues(alpha: picture.fade)),
      child: child,
    ),
  ),
);

/// The administrator's background picture, carried by the theme so every page changes with it.
@immutable
class BackgroundPicture extends ThemeExtension<BackgroundPicture> {
  const BackgroundPicture(this.image, this.fade);

  final ImageProvider? image;
  final double fade;

  @override
  BackgroundPicture copyWith({ImageProvider? image, double? fade}) => BackgroundPicture(image ?? this.image, fade ?? this.fade);

  @override
  BackgroundPicture lerp(BackgroundPicture? other, double t) => other == null || t < .5 ? this : other;

  @override
  bool operator ==(Object other) => other is BackgroundPicture && other.image == image && other.fade == fade;

  @override
  int get hashCode => Object.hash(image, fade);
}

class _BackgroundPainter extends CustomPainter {
  const _BackgroundPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = AppColors.background);
    _crosses(canvas, size);
    _rays(canvas, size);
    _hills(canvas, size);
  }

  void _crosses(Canvas canvas, Size size) {
    final paint = Paint()..color = AppColors.purple.withValues(alpha: .07);
    void cross(double x, double y) {
      canvas.drawRect(Rect.fromLTWH(x + 10, y, 5, 37), paint);
      canvas.drawRect(Rect.fromLTWH(x, y + 11, 25, 5), paint);
    }

    for (var y = 0.0; y < size.height; y += 180) {
      for (var x = 0.0; x < size.width; x += 180) {
        cross(x + 32, y + 24);
        cross(x + 122, y + 114);
        canvas.drawCircle(Offset(x + 134, y + 44), 4, paint);
        canvas.drawCircle(Offset(x + 44, y + 134), 4, paint);
      }
    }
  }

  void _rays(Canvas canvas, Size size) {
    final centre = Offset(size.width, 0);
    final radius = math.min(520.0, size.width * .95);
    final rays = Path();
    for (var i = 0; i < 13; i++) {
      final from = (88 + i * 7.8) * math.pi / 180;
      final to = from + 3.4 * math.pi / 180;
      rays
        ..moveTo(centre.dx, centre.dy)
        ..lineTo(centre.dx + radius * math.cos(from), radius * math.sin(from))
        ..lineTo(centre.dx + radius * math.cos(to), radius * math.sin(to))
        ..close();
    }
    canvas.drawPath(
      rays,
      Paint()
        ..shader = RadialGradient(colors: [AppColors.gold.withValues(alpha: .4), AppColors.gold.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: centre, radius: radius)),
    );
    canvas.drawCircle(centre, radius * .24, Paint()..color = AppColors.gold.withValues(alpha: .2));
    canvas.drawCircle(centre, radius * .15, Paint()..color = AppColors.gold.withValues(alpha: .28));
  }

  void _hills(Canvas canvas, Size size) {
    // Drawn on a 1600 x 340 board, at least 1100 wide so the church keeps its size on phones.
    final scale = math.max(size.width, 1100) / 1600;
    canvas
      ..save()
      ..translate((size.width - 1600 * scale) / 2, size.height - 340 * scale)
      ..scale(scale);
    Paint fill(int colour) => Paint()..color = Color(colour);
    final back = fill(0xFFDDD3F0);
    final church = fill(0xFFCFC1EA);

    canvas.drawPath(
      Path()
        ..moveTo(0, 190)
        ..cubicTo(220, 90, 420, 110, 640, 170)
        ..cubicTo(860, 230, 1060, 260, 1260, 180)
        ..cubicTo(1460, 100, 1520, 110, 1600, 140)
        ..lineTo(1600, 350)
        ..lineTo(0, 350)
        ..close(),
      back,
    );
    canvas
      ..drawPath(Path()..addPolygon(const [Offset(985, 240), Offset(985, 143), Offset(1037, 103), Offset(1089, 143), Offset(1089, 240)], true), church)
      ..drawPath(Path()..addPolygon(const [Offset(1016, 122), Offset(1016, 66), Offset(1037, 32), Offset(1058, 66), Offset(1058, 122)], true), church)
      ..drawRect(const Rect.fromLTWH(1034, 6, 6, 32), church)
      ..drawRect(const Rect.fromLTWH(1025, 16, 24, 6), church)
      ..drawPath(Path()..addPolygon(const [Offset(1089, 160), Offset(1163, 160), Offset(1185, 205), Offset(1185, 240), Offset(1089, 240)], true), church);
    for (final (x, y, w, h) in const [(1025.0, 168.0, 24.0, 50.0), (1031.0, 74.0, 12.0, 18.0), (1108.0, 178.0, 12.0, 18.0), (1136.0, 178.0, 12.0, 18.0)]) {
      canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTWH(x, y, w, h), topLeft: Radius.circular(w / 2), topRight: Radius.circular(w / 2)), back);
    }
    canvas
      ..drawPath(
        Path()
          ..moveTo(0, 260)
          ..cubicTo(260, 180, 480, 200, 760, 240)
          ..cubicTo(1040, 280, 1320, 250, 1600, 190)
          ..lineTo(1600, 350)
          ..lineTo(0, 350)
          ..close(),
        fill(0xFFD8CCEE),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_BackgroundPainter oldDelegate) => false;
}

/// The platform's usual page change, with [PageBackground] behind every page.
class BackgroundPageTransitions extends PageTransitionsBuilder {
  const BackgroundPageTransitions(this.inner);

  final PageTransitionsBuilder inner;

  static final theme = PageTransitionsTheme(
    builders: {for (final MapEntry(:key, :value) in const PageTransitionsTheme().builders.entries) key: BackgroundPageTransitions(value)},
  );

  @override
  Duration get transitionDuration => inner.transitionDuration;

  @override
  Duration get reverseTransitionDuration => inner.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition => inner.delegatedTransition;

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) =>
      inner.buildTransitions(route, context, animation, secondaryAnimation, PageBackground(child: child));
}
