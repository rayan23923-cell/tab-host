import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/l10n_provider.dart';

class HealthBeautyLoading extends StatefulWidget {
  final String? message;
  const HealthBeautyLoading({super.key, this.message});

  @override
  State<HealthBeautyLoading> createState() => _HealthBeautyLoadingState();
}

class _HealthBeautyLoadingState extends State<HealthBeautyLoading> with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late AnimationController _rotationController;
  late AnimationController _fadeController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..repeat();

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..forward();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _rotationController.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFE0F2F1), // Very light teal
              Colors.white,
              Color(0xFFB2DFDB), // Light teal
            ],
          ),
        ),
        child: Stack(
          children: [
            // Background Decorative Elements
            ...List.generate(5, (index) => _buildFloatingBubble(index)),
            
            Center(
              child: FadeTransition(
                opacity: _fadeController,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Main Animated Icon/Logo
                    ScaleTransition(
                      scale: Tween<double>(begin: 0.9, end: 1.1).animate(
                        CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          RotationTransition(
                            turns: _rotationController,
                            child: CustomPaint(
                              size: const Size(120, 120),
                              painter: FlowerPainter(
                                color: const Color(0xFF00917C), // Emerald primary
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withOpacity(0.2),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black12,
                                  blurRadius: 10,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: const Text(
                              '𒀀𒍪',
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF004D40), // Dark Teal
                                shadows: [
                                  Shadow(
                                    offset: Offset(0, 1),
                                    blurRadius: 2,
                                    color: Colors.white54,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 48),
                    // Clinic Name
                    Text(
                      l10n.clinicName,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w300,
                        letterSpacing: 2,
                        color: Color(0xFF004D40),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Optional Message
                    if (widget.message != null)
                      Text(
                        widget.message!,
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.teal.shade700,
                          letterSpacing: 1.2,
                        ),
                      ),
                    const SizedBox(height: 32),
                    // Small elegant progress line
                    SizedBox(
                      width: 150,
                      child: LinearProgressIndicator(
                        backgroundColor: Colors.teal.withOpacity(0.1),
                        valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF00917C)),
                        borderRadius: BorderRadius.circular(10),
                        minHeight: 2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFloatingBubble(int index) {
    final random = math.Random(index);
    final size = 100.0 + random.nextDouble() * 200;
    return Positioned(
      top: random.nextDouble() * 600,
      left: random.nextDouble() * 400,
      child: Opacity(
        opacity: 0.05,
        child: Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            color: Color(0xFF80CBC4),
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

class FlowerPainter extends CustomPainter {
  final Color color;
  FlowerPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withOpacity(0.6)
      ..style = PaintingStyle.fill;

    final center = Offset(size.width / 2, size.height / 2);
    final petalRadius = size.width / 3;

    for (int i = 0; i < 8; i++) {
      final angle = (i * 45) * math.pi / 180;
      final petalCenter = Offset(
        center.dx + math.cos(angle) * (petalRadius / 1.5),
        center.dy + math.sin(angle) * (petalRadius / 1.5),
      );
      
      canvas.drawCircle(petalCenter, petalRadius / 1.2, paint);
    }
    
    // Center glow
    canvas.drawCircle(
      center, 
      petalRadius / 1.5, 
      Paint()..color = color..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10)
    );
    
    // Core
    canvas.drawCircle(center, petalRadius / 2, Paint()..color = Colors.white.withOpacity(0.8));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
