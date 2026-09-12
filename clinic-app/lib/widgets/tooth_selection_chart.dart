import 'package:flutter/material.dart';
import 'dart:math' as math;

class ToothSelectionChart extends StatefulWidget {
  final bool isMultiSelect;
  final List<String> selectedTeeth;
  final void Function(List<String>)? onSelectionChanged;
  final bool showAllOption;

  const ToothSelectionChart({
    super.key,
    this.isMultiSelect = false,
    required this.selectedTeeth,
    this.onSelectionChanged,
    this.showAllOption = false,
  });

  @override
  State<ToothSelectionChart> createState() => _ToothSelectionChartState();
}

class _ToothSelectionChartState extends State<ToothSelectionChart> {
  bool _isPrimaryView = false;

  void _onToothTap(String toothId) {
    List<String> newSelection = List.from(widget.selectedTeeth);
    if (widget.isMultiSelect) {
      if (newSelection.contains(toothId)) {
        newSelection.remove(toothId);
      } else {
        newSelection.add(toothId);
      }
    } else {
      newSelection = [toothId];
    }
    widget.onSelectionChanged?.call(newSelection);
  }

  void _selectAll() {
    final List<int> permanentTeeth = [
      18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28,
      48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38
    ];
    final List<int> primaryTeeth = [
      55, 54, 53, 52, 51, 61, 62, 63, 64, 65,
      85, 84, 83, 82, 81, 71, 72, 73, 74, 75
    ];
    
    final List<int> target = _isPrimaryView ? primaryTeeth : permanentTeeth;
    widget.onSelectionChanged?.call(target.map((e) => e.toString()).toList());
  }

  void _selectAllBoth() {
    final List<int> allTeeth = [
      18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28,
      48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38,
      55, 54, 53, 52, 51, 61, 62, 63, 64, 65,
      85, 84, 83, 82, 81, 71, 72, 73, 74, 75
    ];
    widget.onSelectionChanged?.call(allTeeth.map((e) => e.toString()).toList());
  }

  void _clearAll() {
  void _clearAll() {
    widget.onSelectionChanged?.call([]);
  }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Adult'), icon: Icon(Icons.person)),
                ButtonSegment(value: true, label: Text('Child'), icon: Icon(Icons.child_care)),
              ],
              selected: {_isPrimaryView},
              onSelectionChanged: (val) => setState(() => _isPrimaryView = val.first),
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
            ),
            if (widget.isMultiSelect && widget.showAllOption)
              Wrap(
                spacing: 4,
                children: [
                   TextButton(
                    onPressed: _selectAll, 
                    child: Text(_isPrimaryView ? 'All Primary' : 'All Adult', style: const TextStyle(fontSize: 11))
                   ),
                   TextButton(
                    onPressed: _selectAllBoth, 
                    child: const Text('All Both', style: TextStyle(fontSize: 11))
                   ),
                   TextButton(
                    onPressed: _clearAll, 
                    child: const Text('Clear', style: TextStyle(fontSize: 11))
                   ),
                ],
              ),
          ],
        ),
      ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
            child: _isPrimaryView ? _buildPrimaryTeeth() : _buildPermanentTeeth(),
          ),
        ),
      ],
    );
  }

  Widget _buildPermanentTeeth() {
    return Row(
      children: [
        _buildQuadrant([18, 17, 16, 15, 14, 13, 12, 11], [48, 47, 46, 45, 44, 43, 42, 41]),
        const VerticalDivider(width: 20, color: Colors.grey),
        _buildQuadrant([21, 22, 23, 24, 25, 26, 27, 28], [31, 32, 33, 34, 35, 36, 37, 38]),
      ],
    );
  }

  Widget _buildPrimaryTeeth() {
    return Row(
      children: [
        _buildQuadrant([55, 54, 53, 52, 51], [85, 84, 83, 82, 81]),
        const VerticalDivider(width: 20, color: Colors.grey),
        _buildQuadrant([61, 62, 63, 64, 65], [71, 72, 73, 74, 75]),
      ],
    );
  }

  Widget _buildQuadrant(List<int> upper, List<int> lower) {
    return Column(
      children: [
        Row(
          children: upper.map((id) => _buildToothWidget(id.toString(), true)).toList(),
        ),
        const SizedBox(height: 12),
        Row(
          children: lower.map((id) => _buildToothWidget(id.toString(), false)).toList(),
        ),
      ],
    );
  }

  Widget _buildToothWidget(String id, bool isUpper) {
    final isSelected = widget.selectedTeeth.contains(id);
    return GestureDetector(
      onTap: () => _onToothTap(id),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: isSelected ? Colors.blue.withOpacity(0.15) : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: isSelected ? Colors.blue : Colors.transparent, width: 1),
        ),
        child: Column(
          children: [
            if (!isUpper) Text(_getToothLabel(id), style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold)),
            CustomPaint(
              size: const Size(32, 45),
              painter: ToothPainter(
                toothId: id,
                isSelected: isSelected,
              ),
            ),
            if (isUpper) Text(_getToothLabel(id), style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  String _getToothLabel(String toothId) {
    final id = int.tryParse(toothId) ?? 0;
    if (id >= 51 && id <= 85) {
      final position = id % 10;
      if (position >= 1 && position <= 5) {
        return String.fromCharCode(64 + position);
      }
    }
    return toothId;
  }
}

class ToothPainter extends CustomPainter {
  final String toothId;
  final bool isSelected;

  ToothPainter({required this.toothId, required this.isSelected});

  @override
  void paint(Canvas canvas, Size size) {
    final id = int.tryParse(toothId) ?? 0;
    final isUpper = (id >= 11 && id <= 28) || (id >= 51 && id <= 65);
    final isPrimary = id >= 51;
    final position = id % 10;
    
    final paint = Paint()
      ..color = isSelected ? Colors.blue.shade300 : Colors.white
      ..style = PaintingStyle.fill;
      
    final borderPaint = Paint()
      ..color = isSelected ? Colors.blue.shade900 : Colors.grey.shade400
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final groovePaint = Paint()
      ..color = Colors.grey.withOpacity(0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5;

    double crownHeight = size.height * 0.35; // Better proportion
    double rootHeight = size.height * 0.65;
    double crownY = isUpper ? rootHeight : 0;
    double rootY = isUpper ? 0 : crownHeight;

    Path crownPath = Path();
    Path groovesPath = Path();
    Path rootPath = Path();

    double w = size.width;
    double h = crownHeight;
    double y = crownY;

    if (position <= 2) {
      // --- Incisors ---
      crownPath.moveTo(w * 0.25, y + (isUpper ? 0 : h)); // Neck
      crownPath.lineTo(w * 0.15, y + (isUpper ? h : 0)); // Edge
      crownPath.lineTo(w * 0.85, y + (isUpper ? h : 0)); // Edge
      crownPath.lineTo(w * 0.75, y + (isUpper ? 0 : h)); // Neck
      crownPath.quadraticBezierTo(w * 0.5, y + (isUpper ? h * -0.1 : h * 1.1), w * 0.25, y + (isUpper ? 0 : h));
      crownPath.close();

      groovesPath.moveTo(w * 0.4, y + (isUpper ? h * 0.3 : h * 0.7));
      groovesPath.lineTo(w * 0.4, y + (isUpper ? h * 0.7 : h * 0.3));
    } else if (position == 3) {
      // --- Canines ---
      crownPath.moveTo(w * 0.3, y + (isUpper ? 0 : h)); 
      crownPath.lineTo(w * 0.15, y + (isUpper ? h * 0.6 : h * 0.4)); 
      crownPath.lineTo(w * 0.5, y + (isUpper ? h : 0)); // Cusp
      crownPath.lineTo(w * 0.85, y + (isUpper ? h * 0.6 : h * 0.4));
      crownPath.lineTo(w * 0.7, y + (isUpper ? 0 : h));
      crownPath.quadraticBezierTo(w * 0.5, y + (isUpper ? h * -0.15 : h * 1.15), w * 0.3, y + (isUpper ? 0 : h));
      crownPath.close();
    } else if (position <= 5) {
      // --- Premolars ---
      crownPath.addOval(Rect.fromLTWH(w * 0.1, y, w * 0.8, h));
      groovesPath.moveTo(w * 0.3, y + h * 0.5);
      groovesPath.lineTo(w * 0.7, y + h * 0.5);
    } else {
      // --- Molars ---
      crownPath.moveTo(w * 0.1, y + h * 0.2);
      crownPath.quadraticBezierTo(w * 0.5, y, w * 0.9, y + h * 0.2);
      crownPath.lineTo(w * 0.95, y + h * 0.8);
      crownPath.quadraticBezierTo(w * 0.5, y + h, w * 0.05, y + h * 0.8);
      crownPath.close();

      groovesPath.moveTo(w * 0.2, y + h * 0.3);
      groovesPath.lineTo(w * 0.8, y + h * 0.3);
      groovesPath.moveTo(w * 0.5, y + h * 0.3);
      groovesPath.lineTo(w * 0.5, y + h * 0.7);
    }

    // --- Roots ---
    double visualRootLen = rootHeight * 0.95;
    double rootNeckY = isUpper ? rootHeight : crownHeight;
    double rootTipY = isUpper ? (rootHeight - visualRootLen) : (crownHeight + visualRootLen);

    if (position <= 3 || (position <= 5 && !isUpper)) {
      // Single Root
      rootPath.moveTo(w * 0.3, rootNeckY);
      rootPath.quadraticBezierTo(w * 0.5, rootTipY, w * 0.7, rootNeckY);
    } else if (position <= 5 || (!isUpper && position >= 6)) {
      // Double Root
      rootPath.moveTo(w * 0.25, rootNeckY);
      rootPath.quadraticBezierTo(w * 0.35, rootTipY, w * 0.45, rootNeckY);
      rootPath.moveTo(w * 0.55, rootNeckY);
      rootPath.quadraticBezierTo(w * 0.65, rootTipY, w * 0.75, rootNeckY);
    } else {
      // Triple Root (Upper Molars)
      rootPath.moveTo(w * 0.15, rootNeckY);
      rootPath.quadraticBezierTo(w * 0.25, rootTipY, w * 0.35, rootNeckY);
      rootPath.moveTo(w * 0.45, rootNeckY);
      rootPath.quadraticBezierTo(w * 0.5, rootTipY * 0.8, w * 0.55, rootNeckY);
      rootPath.moveTo(w * 0.65, rootNeckY);
      rootPath.quadraticBezierTo(w * 0.75, rootTipY, w * 0.85, rootNeckY);
    }

    canvas.drawPath(rootPath, paint);
    canvas.drawPath(rootPath, borderPaint);
    canvas.drawPath(crownPath, paint);
    canvas.drawPath(crownPath, borderPaint);
    canvas.drawPath(groovesPath, groovePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
