import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/l10n_provider.dart';

class ToothSelector extends StatefulWidget {
  final List<int> selectedTeeth;
  final String mode; // single_or_multiple, range_or_quadrant, single_selection
  final Function(List<int>) onChanged;

  const ToothSelector({
    super.key,
    required this.selectedTeeth,
    required this.onChanged,
    this.mode = 'single_or_multiple',
  });

  @override
  State<ToothSelector> createState() => _ToothSelectorState();
}

class _ToothSelectorState extends State<ToothSelector> {
  late List<int> _currentSelection;

  @override
  void initState() {
    super.initState();
    _currentSelection = List.from(widget.selectedTeeth);
  }

  void _toggleTooth(int fdi) {
    setState(() {
      if (widget.mode == 'single_selection') {
        _currentSelection = [fdi];
      } else {
        if (_currentSelection.contains(fdi)) {
          _currentSelection.remove(fdi);
        } else {
          _currentSelection.add(fdi);
        }
      }
      widget.onChanged(_currentSelection);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16.0, horizontal: 24.0),
        child: Column(
          children: [
            // Right / Left Headers
            Row(
              children: [
                const SizedBox(width: 40), // Offset for vertical divider spacing
                _buildSideHeader(l10n.translate('desc_right')),
                const SizedBox(width: 40), // Spacer for vertical divider
                _buildSideHeader(l10n.translate('desc_left')),
              ],
            ),
            const SizedBox(height: 12),
            
            // Upper Arch
            _buildArchRow(l10n.translate('xr_upper_arch'), 1, 2),
            
            const SizedBox(height: 12),
            
            // Lower Arch
            _buildArchRow(l10n.translate('xr_lower_arch'), 4, 3),
          ],
        ),
      ),
    );
  }

  Widget _buildSideHeader(String text) {
    return SizedBox(
      width: (8 * 40) + (7 * 6), // 8 teeth * 40px + 7 spaces * 6px
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w900,
            color: Colors.indigo.shade900,
            letterSpacing: 2.0,
          ),
        ),
      ),
    );
  }

  Widget _buildArchRow(String label, int q1, int q2) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Arch Label rotated
        RotatedBox(
          quarterTurns: 3,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.grey.shade600,
              letterSpacing: 1.0,
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Quadrant 1
        _buildQuadrant(q1, true),
        // Vertical Divider
        Container(
          width: 2,
          height: 50,
          margin: const EdgeInsets.symmetric(horizontal: 19),
          color: Colors.indigo.withOpacity(0.2),
        ),
        // Quadrant 2
        _buildQuadrant(q2, false),
      ],
    );
  }

  Widget _buildQuadrant(int q, bool isRight) {
    final teeth = List.generate(8, (i) => q * 10 + (8 - i));
    if (!isRight) {
       // Reverse for left side to mirrors
       final leftTeeth = List.generate(8, (i) => q * 10 + (i + 1));
       return _buildQuadrantGrid(leftTeeth);
    }
    return _buildQuadrantGrid(teeth);
  }

  Widget _buildQuadrantGrid(List<int> teeth) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: teeth.map((fdi) {
        final isSelected = _currentSelection.contains(fdi);
        return GestureDetector(
          onTap: () => _toggleTooth(fdi),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: isSelected ? Colors.indigo : Colors.white,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: isSelected ? Colors.indigo : Colors.grey.shade300, width: 2),
              boxShadow: isSelected ? [BoxShadow(color: Colors.indigo.withOpacity(0.3), blurRadius: 4)] : null,
            ),
            alignment: Alignment.center,
            child: Text(
              '${fdi % 10}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: isSelected ? Colors.white : Colors.black87,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class SideSelector extends StatelessWidget {
  final String selectedSide;
  final String mode; // single_side, multi_side
  final Function(String) onChanged;

  const SideSelector({
    super.key,
    required this.selectedSide,
    required this.onChanged,
    this.mode = 'single_side',
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.read<L10nProvider>();
    // Store localized labels vs keys
    final sidesMap = mode == 'single_side' 
      ? {'Left': l10n.translate('desc_left'), 'Right': l10n.translate('desc_right')} 
      : {'Left': l10n.translate('desc_left'), 'Right': l10n.translate('desc_right'), 'Bilateral': l10n.translate('xr_bilateral')};
    
    final keys = sidesMap.keys.toList();
    
    return ToggleButtons(
      isSelected: keys.map((s) => s == selectedSide).toList(),
      onPressed: (index) => onChanged(keys[index]),
      borderRadius: BorderRadius.circular(12),
      selectedColor: Colors.white,
      fillColor: Colors.indigo,
      color: Colors.indigo,
      constraints: const BoxConstraints(minHeight: 45, minWidth: 90),
      children: keys.map((s) => Text(sidesMap[s]!)).toList(),
    );
  }
}

class ArchSelector extends StatelessWidget {
  final String selectedArch;
  final Function(String) onChanged;

  const ArchSelector({
    super.key,
    required this.selectedArch,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.read<L10nProvider>();
    final archesMap = {
      'Maxilla (Upper)': l10n.translate('xr_maxilla'),
      'Mandible (Lower)': l10n.translate('xr_mandible'),
    };
    final keys = archesMap.keys.toList();
    
    return Column(
      children: keys.map((a) {
        final isSelected = a == selectedArch;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8.0),
          child: InkWell(
            onTap: () => onChanged(a),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
              decoration: BoxDecoration(
                color: isSelected ? Colors.indigo.shade50 : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: isSelected ? Colors.indigo : Colors.grey.shade300, width: 2),
              ),
              child: Row(
                children: [
                  Icon(
                    a.contains('Upper') ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    color: isSelected ? Colors.indigo : Colors.grey,
                  ),
                  const SizedBox(width: 16),
                  Text(
                    archesMap[a]!,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: isSelected ? Colors.indigo : Colors.black87,
                    ),
                  ),
                  const Spacer(),
                  if (isSelected) const Icon(Icons.check_circle, color: Colors.indigo),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}
