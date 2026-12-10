import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/l10n_provider.dart';
import '../../models/drawing_stroke.dart';
import 'drawing_painter.dart';

enum InteractionMode { draw, label, pan }

class FullscreenAnatomyMap extends StatefulWidget {
  final String sex;
  final AnatomyDrawing drawing;
  final Function(AnatomyDrawing) onDrawingChanged;
  final List<String>? selectedPoints;
  final ValueChanged<List<String>>? onPointsChanged;

  const FullscreenAnatomyMap({
    super.key,
    required this.sex,
    required this.drawing,
    required this.onDrawingChanged,
    this.selectedPoints,
    this.onPointsChanged,
  });

  @override
  State<FullscreenAnatomyMap> createState() => _FullscreenAnatomyMapState();
}

class _FullscreenAnatomyMapState extends State<FullscreenAnatomyMap> {
  late Map<BodyView, List<DrawingStroke>> _strokesMap;
  late Map<BodyView, List<MapLabel>> _labelsMap;
  late List<String> _selectedPoints;
  late BodyView _currentView;
  bool _showMarkings = true;
  InteractionMode _mode = InteractionMode.draw;
  Color _currentColor = Colors.redAccent;
  double _currentWidth = 3.0;
  
  DrawingStroke? _currentStroke;


  @override
  void initState() {
    super.initState();
    _strokesMap = widget.drawing.strokes.map((k, v) => MapEntry(k, List<DrawingStroke>.from(v)));
    _labelsMap = widget.drawing.labels.map((k, v) => MapEntry(k, List<MapLabel>.from(v)));
    _selectedPoints = List.from(widget.selectedPoints ?? []);
    _currentView = widget.drawing.bodyView;
  }

  void _addLabel(Offset position) async {
    final TextEditingController controller = TextEditingController();
    final String? text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(scrollable: true, 
        title: Text(Provider.of<L10nProvider>(context, listen: false).translate('add_label_title')),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(hintText: Provider.of<L10nProvider>(context, listen: false).translate('enter_text_hint')),
          autofocus: true,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(Provider.of<L10nProvider>(context, listen: false).translate('cancel'))),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(Provider.of<L10nProvider>(context, listen: false).translate('add')),
          ),
        ],
      ),
    );

    if (text != null && text.isNotEmpty) {
      setState(() {
        _labelsMap[_currentView]!.add(MapLabel(
          position: position,
          text: text,
          color: _currentColor,
        ));
        _selectedPoints.add(text);
      });
      widget.onPointsChanged?.call(_selectedPoints);
      _notifyChanges();
    }
  }


  void _notifyChanges() {
    widget.onDrawingChanged(widget.drawing.copyWith(
      strokes: _strokesMap,
      labels: _labelsMap,
      bodyView: _currentView,
    ));
  }

  String _getImagePath() {
    final bool isFace = widget.drawing.anatomyType == AnatomyType.face;
    if (isFace) {
      return widget.sex.toLowerCase() == 'male' 
          ? 'assets/images/cosmetic/male_face_anatomy.png'
          : 'assets/images/cosmetic/female_face_anatomy.png';
    } else {
      final viewStr = _currentView.name;
      return widget.sex.toLowerCase() == 'male' 
          ? 'assets/images/cosmetic/male_body_$viewStr.png'
          : 'assets/images/cosmetic/female_body_$viewStr.png';
    }
  }

  @override
  Widget build(BuildContext context) {

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          '${widget.sex.toUpperCase()} ${widget.drawing.anatomyType.name.toUpperCase()} - ${_currentView.name.toUpperCase()}',
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          if (widget.drawing.anatomyType == AnatomyType.fullBody)
            PopupMenuButton<BodyView>(
              icon: const Icon(Icons.unfold_more, color: Colors.white),
              onSelected: (v) {
                setState(() => _currentView = v);
                _notifyChanges();
              },
              itemBuilder: (context) => BodyView.values.map((v) => PopupMenuItem(
                value: v,
                child: Text(v.name.toUpperCase()),
              )).toList(),
            ),
          IconButton(
            icon: Icon(_showMarkings ? Icons.visibility : Icons.visibility_off, color: Colors.white),
            onPressed: () => setState(() => _showMarkings = !_showMarkings),
            tooltip: Provider.of<L10nProvider>(context, listen: false).translate('toggle_markings_tooltip'),
          ),
          IconButton(
            icon: const Icon(Icons.undo, color: Colors.white),
            onPressed: () {
              if (_strokesMap[_currentView]!.isNotEmpty) {
                setState(() => _strokesMap[_currentView]!.removeLast());
                _notifyChanges();
              }
            },
            tooltip: Provider.of<L10nProvider>(context, listen: false).translate('undo_tooltip'),
          ),
          IconButton(
            icon: const Icon(Icons.layers_clear, color: Colors.redAccent),
            onPressed: () {
              setState(() {
                _strokesMap[_currentView]!.clear();
                _labelsMap[_currentView]!.clear();
                _selectedPoints.clear();
              });
              widget.onPointsChanged?.call([]);
              _notifyChanges();
            },
            tooltip: Provider.of<L10nProvider>(context, listen: false).translate('clear_all_tooltip'),
          ),
        ],
      ),
      body: Stack(
        children: [
          InteractiveViewer(
            maxScale: 5.0,
            panEnabled: _mode == InteractionMode.pan,
            scaleEnabled: _mode == InteractionMode.pan,
            child: Center(
              child: AspectRatio(
                aspectRatio: widget.drawing.anatomyType == AnatomyType.face ? 1.0 : 0.5,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return Stack(
                      children: [
                        Image.asset(
                          _getImagePath(),
                          fit: BoxFit.contain,
                          width: constraints.maxWidth,
                          height: constraints.maxHeight,
                          errorBuilder: (context, error, stackTrace) => Container(
                            color: Colors.white10,
                            child: const Center(child: Icon(Icons.image_not_supported, color: Colors.white)),
                          ),
                        ),
                        if (_showMarkings) ...[
                          CustomPaint(
                            painter: DrawingPainter(strokes: _strokesMap[_currentView]!),
                            size: Size(constraints.maxWidth, constraints.maxHeight),
                          ),
                          ..._labelsMap[_currentView]!.map((label) => Positioned(
                            left: label.position.dx * constraints.maxWidth,
                            top: label.position.dy * constraints.maxHeight,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                label.text,
                                style: TextStyle(
                                  color: label.color,
                                  fontSize: label.fontSize,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          )),
                        ],
                        if (_mode != InteractionMode.pan)
                          GestureDetector(
                            onPanStart: (details) {
                              if (_mode == InteractionMode.draw) {
                                setState(() {
                                  _currentStroke = DrawingStroke(
                                    points: [Offset(
                                      details.localPosition.dx / constraints.maxWidth,
                                      details.localPosition.dy / constraints.maxHeight,
                                    )],
                                    color: _currentColor,
                                    strokeWidth: _currentWidth,
                                  );
                                  _strokesMap[_currentView]!.add(_currentStroke!);
                                });
                              }
                            },
                            onPanUpdate: (details) {
                              if (_mode == InteractionMode.draw && _currentStroke != null) {
                                setState(() {
                                  final List<Offset> points = List.from(_currentStroke!.points);
                                  points.add(Offset(
                                    details.localPosition.dx / constraints.maxWidth,
                                    details.localPosition.dy / constraints.maxHeight,
                                  ));
                                  _currentStroke = DrawingStroke(
                                    points: points,
                                    color: _currentColor,
                                    strokeWidth: _currentWidth,
                                  );
                                  _strokesMap[_currentView]![_strokesMap[_currentView]!.length - 1] = _currentStroke!;
                                });
                              }
                            },
                            onPanEnd: (_) {
                              if (_mode == InteractionMode.draw) {
                                _currentStroke = null;
                                _notifyChanges();
                              }
                            },
                            onTapUp: (details) {
                              if (_mode == InteractionMode.label) {
                                _addLabel(Offset(
                                  details.localPosition.dx / constraints.maxWidth,
                                  details.localPosition.dy / constraints.maxHeight,
                                ));
                              }
                            },
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          
          Positioned(
            bottom: 40,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(230),
                borderRadius: BorderRadius.circular(30),
                boxShadow: [
                  BoxShadow(color: Colors.black26, blurRadius: 10, offset: const Offset(0, 5)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_mode == InteractionMode.draw) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          const Icon(Icons.line_weight, size: 16, color: Colors.grey),
                          Expanded(
                            child: Slider(
                              value: _currentWidth,
                              min: 1.0,
                              max: 15.0,
                              divisions: 14,
                              onChanged: (v) => setState(() => _currentWidth = v),
                              activeColor: _currentColor,
                            ),
                          ),
                          Text(
                            '${_currentWidth.toInt()}${Provider.of<L10nProvider>(context).translate("pts_suffix")}',
                            style: const TextStyle(fontSize: 10, color: Colors.grey, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, color: Colors.black12),
                  ],
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _ToolbarAction(
                        icon: Icons.zoom_in_sharp,
                        label: Provider.of<L10nProvider>(context).translate('zoom_pan_label'),
                        isSelected: _mode == InteractionMode.pan,
                        onTap: () => setState(() => _mode = InteractionMode.pan),
                        activeColor: Colors.blueAccent,
                      ),
                      _ToolbarAction(
                        icon: Icons.gesture,
                        label: Provider.of<L10nProvider>(context).translate('draw_label'),
                        isSelected: _mode == InteractionMode.draw,
                        onTap: () => setState(() => _mode = InteractionMode.draw),
                      ),
                      _ToolbarAction(
                        icon: Icons.title,
                        label: Provider.of<L10nProvider>(context).translate('label_mode_label'),
                        isSelected: _mode == InteractionMode.label,
                        onTap: () => setState(() => _mode = InteractionMode.label),
                      ),
                      const VerticalDivider(width: 12),
                      if (_mode == InteractionMode.draw || _mode == InteractionMode.label)
                        ...[Colors.redAccent, Colors.blueAccent, Colors.greenAccent, Colors.amberAccent].map((color) => 
                          GestureDetector(
                            onTap: () => setState(() => _currentColor = color),
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _currentColor == color ? Colors.black : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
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

class _ToolbarAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final Color? activeColor;

  const _ToolbarAction({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSelected ? (activeColor ?? Colors.teal) : Colors.grey;
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 24),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(color: color, fontSize: 10, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
        ],
      ),
    );
  }
}

