import 'package:flutter/material.dart';
import '../models/treatment_plan.dart';

class DentalChartWidget extends StatefulWidget {
  final Map<String, String> dentalChart;
  final Map<String, List<String>> dentalSurfaces;
  final Map<String, Map<String, String>> surfaceStatuses;
  final Set<String> teethWithRadiographs;
  final List<String> primaryTeeth;
  final Map<String, String> toothDoctors;
  final List<TreatmentPlan> treatmentPlans;
  final Function(String, String) onToothTap;
  final Function(String, String) onSurfaceTap;
  final Function(String) onRadiographTap;

  final bool isStatic;
  final String? forceView; // "permanent" or "primary"

  const DentalChartWidget({
    Key? key,
    required this.dentalChart,
    required this.dentalSurfaces,
    required this.surfaceStatuses,
    required this.teethWithRadiographs,
    this.primaryTeeth = const [],
    this.toothDoctors = const {},
    this.treatmentPlans = const [],
    required this.onToothTap,
    required this.onSurfaceTap,
    required this.onRadiographTap,
    this.isStatic = false,
    this.forceView,
  }) : super(key: key);

  @override
  State<DentalChartWidget> createState() => _DentalChartWidgetState();
}

class _DentalChartWidgetState extends State<DentalChartWidget> {
  bool _isPrimaryView = false;

  @override
  Widget build(BuildContext context) {
    if (widget.isStatic) {
       final showPermanent = widget.forceView == null || widget.forceView == 'permanent';
       final showPrimary = widget.forceView == null || widget.forceView == 'primary';
       
       return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showPermanent) ...[
              Center(child: _buildSectionHeader('Permanent Teeth')),
              const SizedBox(height: 8),
              _buildPermanentTeeth(context),
            ],
            if (showPermanent && showPrimary) const SizedBox(height: 24),
            if (showPrimary) ...[
              Center(child: _buildSectionHeader('Primary Teeth')),
              const SizedBox(height: 8),
              _buildPrimaryTeeth(context),
            ],
          ],
       );
    }
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Permanent (32)'), icon: Icon(Icons.shield_outlined)),
                ButtonSegment(value: true, label: Text('Primary (20)'), icon: Icon(Icons.child_care)),
              ],
              selected: {_isPrimaryView},
              onSelectionChanged: (val) => setState(() => _isPrimaryView = val.first),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Center(child: _buildSectionHeader(_isPrimaryView ? 'Primary Dental Chart' : 'Permanent Dental Chart')),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _isPrimaryView ? _buildPrimaryTeeth(context) : _buildPermanentTeeth(context),
        ),
      ],
    );
  }

  Widget _buildSectionHeader(String title) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.black87),
      ),
    );
  }

  Widget _buildPermanentTeeth(BuildContext context) {
    return Stack(
      children: [
        // Background Bands
        Positioned.fill(
          child: Column(
            children: [
              // Upper Root Area (covers full root space)
              Expanded(
                flex: 90,
                child: Container(color: Colors.blue.withOpacity(0.1)),
              ),
              // Upper Crown Area
              Expanded(
                flex: 30,
                child: Container(color: Colors.orange.withOpacity(0.1)),
              ),
              // Gap between upper and lower
              Expanded(
                flex: 140, 
                child: Container(color: Colors.orange.withOpacity(0.1)),
              ),
              // Lower Crown Area
              Expanded(
                flex: 30,
                child: Container(color: Colors.orange.withOpacity(0.1)),
              ),
              // Lower Root Area (covers full root space)
              Expanded(
                flex: 90,
                child: Container(color: Colors.blue.withOpacity(0.1)),
              ),
            ],
          ),
        ),
        
        // Chart Content
        IntrinsicHeight(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // RIGHT SIDE OF PATIENT (Left on screen)
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _buildQuadrant(context, [18, 17, 16, 15, 14, 13, 12, 11], isUpper: true),
                  const SizedBox(height: 140), // Decreased spacing slightly
                  _buildQuadrant(context, [48, 47, 46, 45, 44, 43, 42, 41], isUpper: false),
                ],
              ),
              
              // Continuous Vertical Separator
              Container(
                 width: 20,
                 alignment: Alignment.center,
                 child: const VerticalDivider(
                  color: Colors.black54,
                  thickness: 2,
                  width: 2, // Width of the line itself
                  indent: 0,
                  endIndent: 0,
                ),
              ),
              
              // LEFT SIDE OF PATIENT (Right on screen)
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                   _buildQuadrant(context, [21, 22, 23, 24, 25, 26, 27, 28], isUpper: true),
                   const SizedBox(height: 140), // Decreased spacing slightly
                   _buildQuadrant(context, [31, 32, 33, 34, 35, 36, 37, 38], isUpper: false),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }


  Widget _buildPrimaryTeeth(BuildContext context) {
    return Stack(
      children: [
        // Background Bands (similar to permanent but maybe adjusted)
        Positioned.fill(
          child: Column(
            children: [
              Expanded(flex: 90, child: Container(color: Colors.blue.withOpacity(0.05))),
              Expanded(flex: 30, child: Container(color: Colors.orange.withOpacity(0.05))),
              Expanded(flex: 140, child: Container(color: Colors.orange.withOpacity(0.05))),
              Expanded(flex: 30, child: Container(color: Colors.orange.withOpacity(0.05))),
              Expanded(flex: 90, child: Container(color: Colors.blue.withOpacity(0.05))),
            ],
          ),
        ),
        
        IntrinsicHeight(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // RIGHT SIDE OF PATIENT
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _buildQuadrant(context, [55, 54, 53, 52, 51], isUpper: true),
                  const SizedBox(height: 140),
                  _buildQuadrant(context, [85, 84, 83, 82, 81], isUpper: false),
                ],
              ),
              
              Container(
                 width: 20,
                 alignment: Alignment.center,
                 child: const VerticalDivider(color: Colors.black54, thickness: 2),
              ),
              
              // LEFT SIDE OF PATIENT
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                   _buildQuadrant(context, [61, 62, 63, 64, 65], isUpper: true),
                   const SizedBox(height: 140),
                   _buildQuadrant(context, [71, 72, 73, 74, 75], isUpper: false),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
  Widget _buildQuadrant(BuildContext context, List<int> toothIds, {required bool isUpper}) {
    return Row(
      crossAxisAlignment: isUpper ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: toothIds.map((id) => _buildTooth(context, id.toString(), isUpper: isUpper)).toList(),
    );
  }

  Widget _buildTooth(BuildContext context, String id, {required bool isUpper}) {
    final status = widget.dentalChart[id] ?? 'healthy';
    final hasSurfaces = widget.dentalSurfaces[id]?.isNotEmpty ?? false;
    final hasRadiograph = widget.teethWithRadiographs.contains(id);
    
    // Check if there are treatment plans for this tooth
    final toothPlans = widget.treatmentPlans.where((p) => p.toothIds.contains(id)).toList();
    final hasPlans = toothPlans.isNotEmpty;
    
    // Highlight if changed (not healthy or has surfaces)
    final isChanged = status != 'healthy' || hasSurfaces || hasPlans;
    
    final position = int.parse(id) % 10;

    Color color;
    switch (status) {
      case 'decayed': color = Colors.red; break;
      case 'filled': color = Colors.blue; break;
      case 'missing': color = Colors.grey; break;
      case 'crowned': color = Colors.purple; break;
      case 'bridge': color = Colors.orange; break;
      case 'implant': color = Colors.teal; break;
      case 'non_vital': color = Colors.grey.shade400; break;
      case 'root_canal': color = Colors.brown; break;
      default: color = Colors.green;
    }

     final isPrimary = widget.primaryTeeth.contains(id);
    final Size toothSize = isPrimary ? const Size(30, 90) : const Size(40, 120);

    return GestureDetector(
      onTap: () => widget.onToothTap(id, status),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: Colors.transparent,
          boxShadow: hasPlans ? [BoxShadow(color: Colors.blue.withOpacity(0.3), blurRadius: 8, spreadRadius: 1)] : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isUpper) ...[
              // LOWER TEETH: Surface -> Tooth -> Number -> Doctor
              _buildSurfaceSelector(context, id, isChanged),
              const SizedBox(height: 4),
              if (status != 'missing')
                Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: toothSize, 
                      painter: ToothPainter(
                        color: color,
                        status: status,
                        position: position,
                        isPrimary: isPrimary,
                        isUpper: isUpper,
                      ),
                    ),
                    if (hasPlans)
                      Positioned(
                        bottom: 0,
                        child: Icon(Icons.assignment_turned_in, size: 14, color: Colors.blue.shade900),
                      ),
                  ],
                )
              else
                SizedBox(width: toothSize.width, height: toothSize.height),
              _buildToothNumber(context, id, hasRadiograph, isChanged),
              _buildDoctorAvatar(context, id, isUpper: false),
             
            ] else ...[
              // UPPER TEETH: Doctor -> Number -> Tooth -> Surface
              _buildDoctorAvatar(context, id, isUpper: true),
              _buildToothNumber(context, id, hasRadiograph, isChanged),
              if (status != 'missing')
                Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: toothSize,
                      painter: ToothPainter(
                        color: color,
                        status: status,
                        position: position,
                        isPrimary: isPrimary,
                        isUpper: isUpper,
                      ),
                    ),
                    if (hasPlans)
                      Positioned(
                        top: 0,
                        child: Icon(Icons.assignment_turned_in, size: 14, color: Colors.blue.shade900),
                      ),
                  ],
                )
              else
                SizedBox(width: toothSize.width, height: toothSize.height),
              const SizedBox(height: 4),
              _buildSurfaceSelector(context, id, isChanged),
            ],
          ],
        ),
      ),
    );
  }

  String _getToothLabel(String toothId) {
    final id = int.tryParse(toothId) ?? 0;
    if (id >= 51 && id <= 85) {
      // Primary teeth mapping: 1->A, 2->B, 3->C, 4->D, 5->E
      final position = id % 10;
      if (position >= 1 && position <= 5) {
        return String.fromCharCode(64 + position); // 1->A, 2->B, etc.
      }
    }
    return toothId;
  }

  Widget _buildToothNumber(BuildContext context, String toothId, bool hasRadiograph, bool isChanged) {
     final displayLabel = _getToothLabel(toothId);
     return GestureDetector(
      onTap: () {
        if (hasRadiograph) {
          widget.onRadiographTap(toothId);
        }
      },
       child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2), // Slightly padding
        margin: const EdgeInsets.symmetric(vertical: 2),
        decoration: BoxDecoration(
          color: Colors.transparent,
          border: isChanged ? Border.all(color: Colors.red, width: 1) : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasRadiograph)
              const Padding(
                padding: EdgeInsets.only(right: 2.0),
                child: Icon(Icons.image, size: 12, color: Colors.blue),
              ),
            Text(
              displayLabel,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: isChanged ? Colors.red.shade800 : Colors.grey[700],
              ),
            ),
          ],
        ),
      ),
     );
  }

  Widget _buildSurfaceSelector(BuildContext context, String toothId, bool isChanged) {
    final selectedSurfaces = widget.dentalSurfaces[toothId] ?? [];
    final toothStatuses = widget.surfaceStatuses[toothId] ?? {};
    
    return SizedBox(
      width: 32,
      height: 32,
      child: CustomPaint(
        painter: SurfacePainter(
          selectedSurfaces: selectedSurfaces,
          surfaceStatuses: toothStatuses,
        ),
        child: GestureDetector(
           onTapUp: (details) {
            final boxSize = 32.0;
            final center = boxSize / 2;
            final dx = details.localPosition.dx;
            final dy = details.localPosition.dy;
            
            // Determine which zone was tapped
            // Center square (Occlusal) - approx 10x10 in middle
            if (dx >= center - 6 && dx <= center + 6 && dy >= center - 6 && dy <= center + 6) {
              widget.onSurfaceTap(toothId, 'O');
              return;
            }

            // Top Triangle (Buccal)
            if (dy < center - 6 && (dx - center).abs() < (center - dy)) {
              widget.onSurfaceTap(toothId, 'B');
              return;
            }

            // Bottom Triangle (Lingual)
            if (dy > center + 6 && (dx - center).abs() < (dy - center)) {
              widget.onSurfaceTap(toothId, 'L');
              return;
            }

            // Left Triangle (Mesial/Distal depending on quadrant, fixed as M for visual Left)
            if (dx < center - 6 && (dy - center).abs() < (center - dx)) {
              widget.onSurfaceTap(toothId, 'M'); 
              return;
            }

            // Right Triangle (Distal/Mesial depending on quadrant, fixed as D for visual right)
            if (dx > center + 6 && (dy - center).abs() < (dx - center)) {
              widget.onSurfaceTap(toothId, 'D'); 
              return;
            }
          },
        ),
      ),
    );
  }

  Widget _buildDoctorAvatar(BuildContext context, String toothId, {required bool isUpper}) {
    final doctorName = widget.toothDoctors[toothId];
    final hasDoctor = doctorName != null && doctorName.isNotEmpty;

    final avatar = GestureDetector(
       onTap: hasDoctor ? () {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
               title: const Text("Treating Doctor"),
               content: Text("Doctor: Dr. $doctorName"),
               actions: [
                 TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("OK"))
               ],
            ),
          );
       } : null,
       child: CircleAvatar(
         radius: 8, 
         backgroundColor: hasDoctor ? Colors.blue.shade900 : Colors.transparent,
         child: hasDoctor ? Text(
           doctorName[0].toUpperCase(),
           style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
         ) : null,
       ),
    );

    final line = Container(
      width: 1, 
      height: 12, 
      color: hasDoctor ? Colors.grey[400] : Colors.transparent,
    );

     return Column(
      mainAxisSize: MainAxisSize.min,
      children: isUpper ? [avatar, line] : [line, avatar],
    );
  }

}

class SurfacePainter extends CustomPainter {
  final List<String> selectedSurfaces;
  final Map<String, String> surfaceStatuses;

  SurfacePainter({required this.selectedSurfaces, this.surfaceStatuses = const {}});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.width / 2;
    final paint = Paint()..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.grey[400]!
      ..strokeWidth = 1.0;

    Color _getSurfaceColor(String surface) {
      final status = surfaceStatuses[surface];
      if (status == 'decayed') return Colors.red;
      if (status == 'filled') return Colors.blue;
      if (status == 'healthy') return Colors.green.shade200;
      return selectedSurfaces.contains(surface) ? Colors.orange.shade200 : Colors.grey[200]!;
    }

    // --- Occlusal (Center Square) ---
    final occlusalRect = Rect.fromCenter(center: Offset(center, center), width: 12, height: 12);
    paint.color = _getSurfaceColor('O');
    canvas.drawRect(occlusalRect, paint);
    canvas.drawRect(occlusalRect, borderPaint);

    // --- Buccal (Top Triangle) ---
    final buccalPath = Path()
      ..moveTo(center - 6, center - 6)
      ..lineTo(center + 6, center - 6)
      ..lineTo(center, 0)
      ..close();
    paint.color = _getSurfaceColor('B');
    canvas.drawPath(buccalPath, paint);
    canvas.drawPath(buccalPath, borderPaint);

    // --- Lingual (Bottom Triangle) ---
    final lingualPath = Path()
      ..moveTo(center - 6, center + 6)
      ..lineTo(center + 6, center + 6)
      ..lineTo(center, size.height)
      ..close();
    paint.color = _getSurfaceColor('L');
    canvas.drawPath(lingualPath, paint);
    canvas.drawPath(lingualPath, borderPaint);

    // --- Mesial (Left Triangle) --- (Using 'M' for visual Left)
    final mesialPath = Path()
      ..moveTo(center - 6, center - 6)
      ..lineTo(center - 6, center + 6)
      ..lineTo(0, center)
      ..close();
    paint.color = _getSurfaceColor('M');
    canvas.drawPath(mesialPath, paint);
    canvas.drawPath(mesialPath, borderPaint);

    // --- Distal (Right Triangle) --- (Using 'D' for visual Right)
    final distalPath = Path()
      ..moveTo(center + 6, center - 6)
      ..lineTo(center + 6, center + 6)
      ..lineTo(size.width, center)
      ..close();
    paint.color = _getSurfaceColor('D');
    canvas.drawPath(distalPath, paint);
    canvas.drawPath(distalPath, borderPaint);
  }

  @override
  bool shouldRepaint(covariant SurfacePainter oldDelegate) {
    return oldDelegate.selectedSurfaces != selectedSurfaces ||
           oldDelegate.surfaceStatuses != surfaceStatuses;
  }
}

class ToothPainter extends CustomPainter {
  final Color color;
  final String status;
  final int position;
  final bool isPrimary;
  final bool isUpper;

  ToothPainter({
    required this.color,
    required this.status,
    required this.position,
    required this.isPrimary,
    required this.isUpper,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withOpacity(0.15)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    final groovePaint = Paint()
      ..color = color.withOpacity(0.4)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    final rootColor = Colors.grey[400]!;
    final rootPaint = Paint()
      ..color = rootColor.withOpacity(0.1)
      ..style = PaintingStyle.fill;
    final rootBorderPaint = Paint()
      ..color = rootColor.withOpacity(0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    Path crownPath = Path();
    Path rootPath = Path();
    Path groovesPath = Path();

    double crownHeight = size.height * 0.25; // Shorter crown
    double rootHeight = size.height * 0.75;  // Longer root
    
    // Adjust y coordinates based on upper/lower
    double crownY = isUpper ? rootHeight : 0;
    double rootY = isUpper ? 0 : crownHeight;

    // --- Crown Drawing ---
    double w = size.width;
    double h = crownHeight;
    double y = crownY;

    if (position <= 2) {
      // --- Incisors ---
      crownPath.moveTo(w * 0.25, y + (isUpper ? 0 : h)); // Cervical 
      crownPath.lineTo(w * 0.15, y + (isUpper ? h : 0)); // Incisal Edge
      crownPath.lineTo(w * 0.85, y + (isUpper ? h : 0)); // Incisal Edge
      crownPath.lineTo(w * 0.75, y + (isUpper ? 0 : h)); // Cervical
      crownPath.quadraticBezierTo(w * 0.5, y + (isUpper ? h * -0.1 : h * 1.1), w * 0.25, y + (isUpper ? 0 : h));
      crownPath.close();

      groovesPath.moveTo(w * 0.35, y + (isUpper ? h * 0.8 : h * 0.2));
      groovesPath.lineTo(w * 0.35, y + (isUpper ? h * 0.4 : h * 0.6));
      groovesPath.moveTo(w * 0.65, y + (isUpper ? h * 0.8 : h * 0.2));
      groovesPath.lineTo(w * 0.65, y + (isUpper ? h * 0.4 : h * 0.6));

    } else if (position == 3) {
      // --- Canines ---
      crownPath.moveTo(w * 0.25, y + (isUpper ? 0 : h)); // Cervical Left
      crownPath.lineTo(w * 0.1, y + (isUpper ? h * 0.6 : h * 0.4)); // Distal Bulge
      crownPath.lineTo(w * 0.5, y + (isUpper ? h : 0)); // Cusp Tip
      crownPath.lineTo(w * 0.9, y + (isUpper ? h * 0.6 : h * 0.4)); // Mesial Bulge
      crownPath.lineTo(w * 0.75, y + (isUpper ? 0 : h)); // Cervical Right
      crownPath.quadraticBezierTo(w * 0.5, y + (isUpper ? h * -0.15 : h * 1.15), w * 0.25, y + (isUpper ? 0 : h));
      crownPath.close();
      
      groovesPath.moveTo(w * 0.5, y + (isUpper ? h * 0.2 : h * 0.8));
      groovesPath.lineTo(w * 0.5, y + (isUpper ? h * 0.8 : h * 0.2));

    } else if (position <= 5) {
      // --- Premolars ---
      crownPath.addOval(Rect.fromLTWH(w * 0.1, y, w * 0.8, h));
      
      // Central Groove
      groovesPath.moveTo(w * 0.3, y + h * 0.5);
      groovesPath.lineTo(w * 0.7, y + h * 0.5);
      groovesPath.moveTo(w * 0.3, y + h * 0.5); groovesPath.lineTo(w * 0.25, y + h * 0.3);
      groovesPath.moveTo(w * 0.3, y + h * 0.5); groovesPath.lineTo(w * 0.25, y + h * 0.7);
      groovesPath.moveTo(w * 0.7, y + h * 0.5); groovesPath.lineTo(w * 0.75, y + h * 0.3);
      groovesPath.moveTo(w * 0.7, y + h * 0.5); groovesPath.lineTo(w * 0.75, y + h * 0.7);

    } else {
      // --- Molars ---
      crownPath.moveTo(0, y + h * 0.2);
      crownPath.quadraticBezierTo(w * 0.25, y, w * 0.5, y + h * 0.1);
      crownPath.quadraticBezierTo(w * 0.75, y, w, y + h * 0.2);
      crownPath.lineTo(w, y + h * 0.8);
      crownPath.quadraticBezierTo(w * 0.75, y + h, w * 0.5, y + h * 0.9);
      crownPath.quadraticBezierTo(w * 0.25, y + h, 0, y + h * 0.8);
      crownPath.close();

      groovesPath.moveTo(w * 0.2, y + h * 0.3);
      groovesPath.lineTo(w * 0.5, y + h * 0.5);
      groovesPath.lineTo(w * 0.8, y + h * 0.3);
      groovesPath.moveTo(w * 0.5, y + h * 0.5);
      groovesPath.lineTo(w * 0.5, y + h * 0.8);
      groovesPath.moveTo(w * 0.2, y + h * 0.7);
      groovesPath.lineTo(w * 0.3, y + h * 0.6);
      groovesPath.moveTo(w * 0.8, y + h * 0.7);
      groovesPath.lineTo(w * 0.7, y + h * 0.6);
    }

    // --- Root Drawing ---
    // Reduced visual length further to match "decrease length of implant"
    double visualRootLen = rootHeight * 0.90; // Increased back to 0.90 based on feedback
    double rootStart = isUpper ? crownY : rootY;
    double rootTipY = isUpper ? (rootHeight - visualRootLen) : (rootY + visualRootLen);
    double rootConnectionY = isUpper ? rootHeight : rootY; // The neck
    
    // Adjust logic to correctly paint root starting from neck (which is at `rootConnectionY` based on `crownY`)
    // Actually `crownY` IS `rootHeight` for Upper.
    // Upper: Y=0..rootHeight (Root space). Y=rootHeight..Height (Crown space).
    // So neck is at `rootHeight` (max Y of root space).
    // Lower: Y=0..crownHeight (Crown Space). Y=crownHeight..Height (Root Space).
    // So neck is at `crownHeight` (min Y of root space).
    // My previous `rootConnectionY` logic was: `isUpper ? rootHeight : rootY` (where rootY=crownHeight) -> CORRECT.
    // My `rootTipY`:
    // Upper: `0` is top. We want it to end at `rootHeight - visualRootLen`. (e.g. 100 - 80 = 20). Yes.
    // Lower: `rootHeight` (length) + `rootY`. (e.g. at 30 + 80 = 110). Yes.

    // Correct Visual Depth calculation
    // Since we use quadraticBezierTo with the control point at rootTipY, the curve only reaches halfway to rootTipY (at t=0.5).
    // To make Implants and Endo lines match the visual length of the root, we must target this halfway point.
    double effectiveTipY = (rootConnectionY + rootTipY) / 2;
    
    // For implants, we might want them slightly longer than the exact middle to look robust, 
    // but the user asked to "make it same length of root".
    // Let's stick strictly to effectiveTipY or slightly past it (offsets) to ensure alignment.
    
    if (status == 'implant') {
      // Implant Logic
      final screwFillPaint = Paint()
        ..color = Colors.grey[400]!
        ..style = PaintingStyle.fill;
        
      final screwBorderPaint = Paint()
        ..color = Colors.blueGrey[800]!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;

      double startY = rootConnectionY; 
      double endY = effectiveTipY; // Use reduced length
      double offset = isUpper ? -2.0 : 2.0;
      startY += offset;

      double width = 10.0;
      double centerX = size.width / 2;
      double direction = isUpper ? -1.0 : 1.0; 
      
      Path screwPath = Path();
      
      // Head
      double headHeight = 4.0;
      double headWidth = 14.0;
      Rect headRect = Rect.fromCenter(
          center: Offset(centerX, startY + (direction * headHeight/2)), 
          width: headWidth, 
          height: headHeight
      );
      screwPath.addRect(headRect);
      
      // Threaded Body
      double bodyStartY = startY + (direction * headHeight);
      double bodyEndY = endY; 
      double currentY = bodyStartY;
      double threadStep = 6.0;
      
      List<Offset> leftNodes = [];
      List<Offset> rightNodes = [];
      
      bool continueLoop = true;
      while (continueLoop) {
         if (isUpper) { if (currentY <= bodyEndY) break; } 
         else { if (currentY >= bodyEndY) break; }
         
         leftNodes.add(Offset(centerX - width/2, currentY)); 
         leftNodes.add(Offset(centerX - width/2 - 2, currentY + (direction * threadStep/2))); 
         
         rightNodes.add(Offset(centerX + width/2, currentY));
         rightNodes.add(Offset(centerX + width/2 + 2, currentY + (direction * threadStep/2)));
         
         currentY += (direction * threadStep);
      }
      
      screwPath.moveTo(centerX - width/2, bodyStartY);
      for (var pt in leftNodes) screwPath.lineTo(pt.dx, pt.dy);
      screwPath.lineTo(centerX, endY + (direction * 2)); 
      for (var pt in rightNodes.reversed) screwPath.lineTo(pt.dx, pt.dy);
      screwPath.lineTo(centerX + width/2, bodyStartY);
      screwPath.close();

      canvas.drawPath(screwPath, screwFillPaint);
      canvas.drawPath(screwPath, screwBorderPaint);
      canvas.drawLine(Offset(centerX - 4, startY + (direction * headHeight/2)), Offset(centerX + 4, startY + (direction * headHeight/2)), screwBorderPaint);

    } else {
      // Natural Root Paths
      // ... (Keep existing Bezier logic, as it defines the visual standard) ...
      if (position <= 3 || (position <= 5 && isPrimary)) {
        // Single Root
        rootPath.moveTo(size.width * 0.3, rootConnectionY);
        rootPath.quadraticBezierTo(size.width * 0.5, rootTipY, size.width * 0.7, rootConnectionY);
      } else if (position <= 5 || (position >= 6 && !isUpper)) {
        // Double Root
        rootPath.moveTo(size.width * 0.2, rootConnectionY);
        rootPath.quadraticBezierTo(size.width * 0.3, rootTipY, size.width * 0.45, rootConnectionY);
        rootPath.moveTo(size.width * 0.55, rootConnectionY);
        rootPath.quadraticBezierTo(size.width * 0.7, rootTipY, size.width * 0.8, rootConnectionY);
      } else {
        // Triple Root
        rootPath.moveTo(size.width * 0.15, rootConnectionY);
        rootPath.quadraticBezierTo(size.width * 0.25, rootTipY, size.width * 0.35, rootConnectionY);
        rootPath.moveTo(size.width * 0.4, rootConnectionY);
        rootPath.quadraticBezierTo(size.width * 0.5, rootTipY, size.width * 0.6, rootConnectionY);
        rootPath.moveTo(size.width * 0.65, rootConnectionY);
        rootPath.quadraticBezierTo(size.width * 0.75, rootTipY, size.width * 0.85, rootConnectionY);
      }
      
      canvas.drawPath(rootPath, rootPaint);
      canvas.drawPath(rootPath, rootBorderPaint);
    }
    
    // Draw Crown
    canvas.drawPath(crownPath, paint);
    canvas.drawPath(crownPath, borderPaint);
    canvas.drawPath(groovesPath, groovePaint);
    
    // Status Overlays
    if (status == 'non_vital') {
       final canalPaint = Paint()
         ..color = Colors.grey[700]!
         ..style = PaintingStyle.stroke
         ..strokeWidth = 2.0;
       
       double centerX = size.width / 2;
       double displayTipY = effectiveTipY; // Use the shortened tip

       if (position <= 3 || (position <= 5 && isPrimary)) {
         canvas.drawLine(Offset(centerX, rootConnectionY), Offset(centerX, displayTipY), canalPaint);
         canvas.drawCircle(Offset(centerX, displayTipY), 4, Paint()..color = Colors.red.withOpacity(0.6));
         canvas.drawCircle(Offset(centerX, displayTipY), 2.5, Paint()..color = Colors.yellow.withOpacity(0.4));
         
       } else if (position <= 5 || (position >= 6 && !isUpper)) {
         // Double 
         double lX = size.width * 0.3; // Approximate centers from bezier above
         double rX = size.width * 0.7; // 0.2-0.45 mid ~0.32, but 0.3 is close enough visually
         // Adjust X to match bezier peaks roughly: P=0.2, C=0.3, P=0.45 -> Peak X at 0.3 + ..
         // Let's stick to simple X offsets, user cares about length.
         
         canvas.drawLine(Offset(lX, rootConnectionY), Offset(lX, displayTipY), canalPaint);
         canvas.drawLine(Offset(rX, rootConnectionY), Offset(rX, displayTipY), canalPaint);
         canvas.drawCircle(Offset(lX, displayTipY), 4, Paint()..color = Colors.red.withOpacity(0.6));
         canvas.drawCircle(Offset(rX, displayTipY), 4, Paint()..color = Colors.red.withOpacity(0.6));
         
       } else {
         // Triple
         double lX = size.width * 0.25; // Matching approx Bezier control points
         double mX = size.width * 0.5;
         double rX = size.width * 0.75;
           canvas.drawLine(Offset(lX, rootConnectionY), Offset(lX, displayTipY), canalPaint);
           canvas.drawLine(Offset(mX, rootConnectionY), Offset(mX, displayTipY), canalPaint);
           canvas.drawLine(Offset(rX, rootConnectionY), Offset(rX, displayTipY), canalPaint);
           canvas.drawCircle(Offset(lX, displayTipY), 3, Paint()..color = Colors.red.withOpacity(0.6));
           canvas.drawCircle(Offset(mX, displayTipY), 3, Paint()..color = Colors.red.withOpacity(0.6));
           canvas.drawCircle(Offset(rX, displayTipY), 3, Paint()..color = Colors.red.withOpacity(0.6));
       }
    }
    
    if (status == 'root_canal') {
       final canalPaint = Paint()
         ..color = Colors.brown // Bold brown line
         ..style = PaintingStyle.stroke
         ..strokeWidth = 3.5;
       
       double centerX = size.width / 2;
       double displayTipY = effectiveTipY;

       if (position <= 3 || (position <= 5 && isPrimary)) {
         canvas.drawLine(Offset(centerX, rootConnectionY), Offset(centerX, displayTipY), canalPaint);
       } else if (position <= 5 || (position >= 6 && !isUpper)) {
         double lX = size.width * 0.3;
         double rX = size.width * 0.7;
         canvas.drawLine(Offset(lX, rootConnectionY), Offset(lX, displayTipY), canalPaint);
         canvas.drawLine(Offset(rX, rootConnectionY), Offset(rX, displayTipY), canalPaint);
       } else {
         double lX = size.width * 0.25;
         double mX = size.width * 0.5;
         double rX = size.width * 0.75;
         canvas.drawLine(Offset(lX, rootConnectionY), Offset(lX, displayTipY), canalPaint);
         canvas.drawLine(Offset(mX, rootConnectionY), Offset(mX, displayTipY), canalPaint);
         canvas.drawLine(Offset(rX, rootConnectionY), Offset(rX, displayTipY), canalPaint);
       }
    }
    
    if (status == 'to_be_extracted') {
      final xPaint = Paint()
        ..color = Colors.red
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawLine(Offset(0, crownY), Offset(size.width, crownY + crownHeight), xPaint);
      canvas.drawLine(Offset(size.width, crownY), Offset(0, crownY + crownHeight), xPaint);
    } else if (color != Colors.green && color != Colors.grey && status != 'implant' && status != 'non_vital') {
       // Generic status dot
       canvas.drawCircle(Offset(size.width/2, crownY + crownHeight/2), 3, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
