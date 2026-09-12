import 'dart:math' as math;
import 'package:flutter/material.dart';

class SumerianLoadingWidget extends StatefulWidget {
  final double size;
  final Color? color;

  const SumerianLoadingWidget({super.key, this.size = 50.0, this.color});

  @override
  State<SumerianLoadingWidget> createState() => _SumerianLoadingWidgetState();
}

class _SumerianLoadingWidgetState extends State<SumerianLoadingWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Sumerian Teal Palette from Logo
    final primaryColor = widget.color ?? const Color(0xFF2E8B7B); // Teal
    final secondaryColor = const Color(0xFF8FD8D2); // Light Aqua

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return CustomPaint(
            painter: _SumerianCirclePainter(
              progress: _controller.value,
              primaryColor: primaryColor,
              secondaryColor: secondaryColor,
            ),
          );
        },
      ),
    );
  }
}

class _SumerianCirclePainter extends CustomPainter {
  final double progress;
  final Color primaryColor;
  final Color secondaryColor;

  _SumerianCirclePainter({
    required this.progress,
    required this.primaryColor,
    required this.secondaryColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    
    // Outer ring (Static or slow rotate)
    final outerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..color = secondaryColor.withOpacity(0.3);
      
    canvas.drawCircle(center, radius, outerPaint);

    // Inner rotating arcs (Cuneiform-ish wedges)
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.square // Sharp edges for Cuneiform style
      ..color = primaryColor;

    final startAngle = 2 * math.pi * progress;
    final sweepAngle = 2 * math.pi * 0.6; // 60% circle
    
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 5),
      startAngle,
      sweepAngle,
      false,
      arcPaint
    );

    // Ornament points
    final pointPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = secondaryColor;

    // A small satellite dot
    final satelliteAngle = -2 * math.pi * progress * 1.5;
    final satX = center.dx + (radius * 0.6) * math.cos(satelliteAngle);
    final satY = center.dy + (radius * 0.6) * math.sin(satelliteAngle);
    
    // Draw an 8-pointed star shape (simplified) at center or satellite
    // Let's draw a small star at the satellite position
    _drawStar(canvas, Offset(satX, satY), 4, pointPaint);
  }
  
  void _drawStar(Canvas canvas, Offset center, double size, Paint paint) {
    final path = Path();
    for (int i = 0; i < 8; i++) {
       double angle = (i * 45) * math.pi / 180;
       double r = (i % 2 == 0) ? size : size / 2;
       double x = center.dx + r * math.cos(angle);
       double y = center.dy + r * math.sin(angle);
       if (i == 0) path.moveTo(x, y);
       else path.lineTo(x, y);
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SumerianCirclePainter oldDelegate) => true;
}
