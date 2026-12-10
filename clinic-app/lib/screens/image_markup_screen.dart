import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:azo_clinic/models/image_markup_data.dart';
import 'package:azo_clinic/utils/image_utils.dart';
import 'package:azo_clinic/services/clinic_system_api_service.dart';
import 'package:path/path.dart' as p;
import 'dart:convert';

class ImageMarkupScreen extends StatefulWidget {
  final String imagePath;

  const ImageMarkupScreen({super.key, required this.imagePath});

  @override
  State<ImageMarkupScreen> createState() => _ImageMarkupScreenState();
}

class DrawnPath {
  final List<Offset?> points;
  final Color color;
  final double width;

  DrawnPath(this.points, this.color, this.width);
}

class ImageLabel {
  Offset anchor; // Point on the image
  Offset labelPosition; // Point where text bubble is
  String text;
  
  ImageLabel(this.anchor, this.labelPosition, this.text);
}

class _ImageMarkupScreenState extends State<ImageMarkupScreen> {
  final GlobalKey _canvasKey = GlobalKey();
  final List<DrawnPath> _paths = [];
  final List<ImageLabel> _labels = [];
  
  Color _currentColor = Colors.red;
  double _strokeWidth = 3.0;
  
  // Tools: draw, label
  String _activeTool = 'draw'; 
  bool _showLabels = true;
  
  // Rotation (0, 1, 2, 3 corresponding to 0, 90, 180, 270)
  int _rotationQuarter = 0; 
  
  // Zoom
  final TransformationController _transformationController = TransformationController();

  @override
  void initState() {
    super.initState();
    _loadMarkup();
  }

  /// Where markup annotations are persisted. [widget.imagePath] is a real filesystem path for a
  /// not-yet-synced photo, but once `PatientProvider` promotes it to a remote file ref (see
  /// `_promoteToRemoteFile`), it becomes a server URL/path that can't be used as a local file
  /// path directly (and isn't guaranteed to still exist on disk here) — so the sidecar always
  /// lives in this app's own storage, keyed by a filename-safe version of [widget.imagePath].
  Future<File> _markupSidecarFile() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/patient_images/markups');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return File('${dir.path}/$_markupKey.json');
  }

  String get _markupKey => widget.imagePath.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  /// The browser has no app documents folder (path_provider has no web implementation, which is
  /// what made saving fail with MissingPluginException), so there the markup is kept in the
  /// browser's own storage instead.
  Future<String?> _readMarkupJson() async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString('image_markup:$_markupKey');
    }
    final f = await _markupSidecarFile();
    return await f.exists() ? f.readAsString() : null;
  }

  Future<void> _writeMarkupJson(String json) async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('image_markup:$_markupKey', json);
      return;
    }
    await (await _markupSidecarFile()).writeAsString(json);
  }

  Future<void> _loadMarkup() async {
    try {
      final content = await _readMarkupJson();
      if (content != null) {
        final data = ImageMarkupData.fromJson(jsonDecode(content));
        
        setState(() {
          _rotationQuarter = data.rotationQuarter;
          for (var pData in data.paths) {
            _paths.add(DrawnPath(pData.points, Color(pData.colorValue), pData.width));
          }
          for (var lData in data.labels) {
            _labels.add(ImageLabel(lData.anchor, lData.labelPosition, lData.text));
          }
        });
      }
    } catch (e) {
      debugPrint('Error loading markup: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Image'),
        backgroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.black87),
        actions: [
           IconButton(
            icon: Icon(Icons.rotate_right, color: Colors.blue[700]),
            onPressed: () {
              setState(() {
                _rotationQuarter = (_rotationQuarter + 1) % 4;
              });
            },
            tooltip: 'Rotate',
          ),
          IconButton(
            icon: Icon(_showLabels ? Icons.visibility : Icons.visibility_off),
            onPressed: () => setState(() => _showLabels = !_showLabels),
            tooltip: 'Toggle Labels',
          ),
          IconButton(
            icon: const Icon(Icons.undo),
            onPressed: () {
              if (_activeTool == 'draw' && _paths.isNotEmpty) {
                 setState(() => _paths.removeLast());
              } else if (_activeTool == 'label' && _labels.isNotEmpty) {
                 setState(() => _labels.removeLast());
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () => ImageUtils.captureAndShare(_canvasKey, fileName: 'image_markup.png'),
            tooltip: 'Share with Markups',
          ),
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: _saveImage,
          ),
        ],
      ),
      body: Column(
        children: [
          // Toolbar
          Container(
            color: Colors.grey[100],
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                 children: [
                   _buildToolButton('pan', Icons.pan_tool, 'Move'),
                   const SizedBox(width: 16),
                   _buildToolButton('draw', Icons.edit, 'Draw'),
                   const SizedBox(width: 16),
                   _buildToolButton('label', Icons.label, 'Label'),
                 ],
              ),
            ),
          ),
          
          Expanded(
            child: Container(
              color: Colors.black,
              child: Stack(
                children: [
                  InteractiveViewer(
                    transformationController: _transformationController,
                    minScale: 0.1,
                    maxScale: 4.0,
                    boundaryMargin: const EdgeInsets.all(double.infinity),
                    panEnabled: _activeTool == 'pan',
                    scaleEnabled: _activeTool == 'pan',
                    child: _buildCanvas(),
                  ),
                  if (_activeTool == 'draw')
                    Positioned(
                      bottom: 20,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.5),
                            borderRadius: BorderRadius.circular(30),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildColorDot(Colors.red),
                              _buildColorDot(Colors.blue),
                              _buildColorDot(Colors.green),
                              _buildColorDot(Colors.yellow),
                              _buildColorDot(Colors.black),
                              _buildColorDot(Colors.white),
                              const SizedBox(width: 8),
                              Container(
                                height: 24,
                                width: 1,
                                color: Colors.white24,
                              ),
                              const SizedBox(width: 8),
                              _buildStrokeWidthSelector(),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
  
  /// Mirrors `_patientFileImage`'s local-vs-synced check (see `patient_details_screen.dart`):
  /// once a photo is uploaded, `widget.imagePath` becomes a remote file ref, not a real path on
  /// this device, so `Image.file` on it just fails silently and the canvas stays blank.
  Widget _buildBaseImage() {
    if (ClinicSystemApiService.isRemoteFileRef(widget.imagePath)) {
      final api = ClinicSystemApiService();
      return Image.network(
        api.absoluteFileUrl(widget.imagePath),
        headers: api.fileAuthHeaders,
        fit: BoxFit.contain,
        width: 1000,
        height: 1000,
      );
    }
    return Image.file(
      File(widget.imagePath),
      fit: BoxFit.contain,
      width: 1000,
      height: 1000,
    );
  }

  Widget _buildCanvas() {
    return RepaintBoundary(
      key: _canvasKey,
      child: Container(
        width: 1500,
        height: 1500,
        color: Colors.black,
        child: RotatedBox(
          quarterTurns: _rotationQuarter,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 1. Image
              Center(child: _buildBaseImage()),
              
              // 2. Interaction Layer
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: _activeTool == 'draw' ? (details) {
                    setState(() {
                      _paths.add(DrawnPath([details.localPosition], _currentColor, _strokeWidth));
                    });
                  } : null,
                  onPanUpdate: _activeTool == 'draw' ? (details) {
                    if (_paths.isNotEmpty) {
                      setState(() {
                        _paths.last.points.add(details.localPosition);
                      });
                    }
                  } : null,
                  onTapUp: _activeTool == 'label' ? (details) {
                    _addLabel(details.localPosition);
                  } : null,
                  child: CustomPaint(
                    painter: DrawingPainter(_paths),
                    size: Size.infinite,
                  ),
                ),
              ),
              
              // 3. Labels
              if (_showLabels)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: LabelLinePainter(_labels),
                    ),
                  ),
                ),
              
              if (_showLabels)
                 ..._labels.map((label) {
                  return Positioned(
                    left: label.labelPosition.dx,
                    top: label.labelPosition.dy,
                    child: FractionalTranslation(
                      translation: const Offset(0.0, -0.5),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: _activeTool != 'pan' ? (details) {
                          setState(() {
                            label.labelPosition += details.delta;
                          });
                        } : null,
                        onLongPress: () {
                           showDialog(
                             context: context,
                             builder: (ctx) => AlertDialog(
                               title: const Text('Delete Label?'),
                               actions: [
                                 TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('No')),
                                 TextButton(
                                   onPressed: () {
                                     setState(() => _labels.remove(label));
                                     Navigator.pop(ctx);
                                   }, 
                                   child: const Text('Yes', style: TextStyle(color: Colors.red))
                                 ),
                               ],
                             ),
                           );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.9),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.blue, width: 2),
                            boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(label.text, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              const SizedBox(width: 4),
                              const Icon(Icons.drag_handle, size: 14, color: Colors.grey),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
            ],
          ),
        ),
      ),
    );
  }
  
  Widget _buildToolButton(String tool, IconData icon, String label) {
    bool isActive = _activeTool == tool;
    return ChoiceChip(
      label: Row(children: [Icon(icon, size: 16, color: isActive ? Colors.white : Colors.black), const SizedBox(width: 4), Text(label)]),
      selected: isActive,
      onSelected: (val) {
        if (val) setState(() => _activeTool = tool);
      },
      selectedColor: Colors.blue,
      labelStyle: TextStyle(color: isActive ? Colors.white : Colors.black),
    );
  }

  Widget _buildColorDot(Color color) {
    bool isSelected = _currentColor == color;
    return GestureDetector(
      onTap: () => setState(() => _currentColor = color),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: isSelected ? Colors.white : Colors.white24,
            width: isSelected ? 3 : 1,
          ),
          boxShadow: isSelected ? [BoxShadow(color: color.withOpacity(0.5), blurRadius: 4)] : null,
        ),
      ),
    );
  }

  Widget _buildStrokeWidthSelector() {
    return PopupMenuButton<double>(
      initialValue: _strokeWidth,
      onSelected: (val) => setState(() => _strokeWidth = val),
      itemBuilder: (context) => [1.0, 3.0, 5.0, 8.0, 12.0].map((w) => PopupMenuItem(
        value: w,
        child: Row(
          children: [
            Container(width: w, height: w, decoration: const BoxDecoration(color: Colors.black, shape: BoxShape.circle)),
            const SizedBox(width: 12),
            Text('${w.toInt()}px'),
          ],
        ),
      )).toList(),
      child: Container(
        padding: const EdgeInsets.all(4),
        child: const Icon(Icons.line_weight, color: Colors.white, size: 20),
      ),
    );
  }
  
  void _addLabel(Offset anchor) {
    final textController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(scrollable: true, 
        title: const Text('Add Label'),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Enter text (e.g., "Apex")'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (textController.text.isNotEmpty) {
                 setState(() {
                    // Default label pos: 50px to the right and 50px up
                    _labels.add(ImageLabel(
                      anchor, 
                      anchor + const Offset(50, -50), 
                      textController.text,
                    ));
                 });
              }
              Navigator.pop(ctx);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

   Future<void> _saveImage() async {
    try {
      final data = ImageMarkupData(
        paths: _paths.map((p) => DrawnPathData(points: p.points, colorValue: p.color.value, width: p.width)).toList(),
        labels: _labels.map((l) => ImageLabelData(anchor: l.anchor, labelPosition: l.labelPosition, text: l.text)).toList(),
        rotationQuarter: _rotationQuarter,
      );

      await _writeMarkupJson(jsonEncode(data.toJson()));

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      debugPrint('Error saving markup: $e');
      if (mounted) {
         ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to save: $e')));
      }
    }
  }
}

class DrawingPainter extends CustomPainter {
  final List<DrawnPath> paths;

  DrawingPainter(this.paths);

  @override
  void paint(Canvas canvas, Size size) {
    for (final drawnPath in paths) {
      final paint = Paint()
        ..color = drawnPath.color
        ..strokeCap = StrokeCap.round
        ..strokeWidth = drawnPath.width
        ..style = PaintingStyle.stroke
        ..isAntiAlias = true;
        
      if (drawnPath.points.isEmpty) continue;

      final path = Path();
      path.moveTo(drawnPath.points[0]!.dx, drawnPath.points[0]!.dy);
      
      for (int i = 1; i < drawnPath.points.length; i++) {
        if (drawnPath.points[i] != null) {
           path.lineTo(drawnPath.points[i]!.dx, drawnPath.points[i]!.dy);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(DrawingPainter oldDelegate) => true;
}

class LabelLinePainter extends CustomPainter {
  final List<ImageLabel> labels;
  
  LabelLinePainter(this.labels);
  
  @override
  void paint(Canvas canvas, Size size) {
     final paint = Paint()
       ..color = Colors.blue
       ..strokeWidth = 2.0
       ..style = PaintingStyle.stroke;
       
     final dotPaint = Paint()
       ..color = Colors.blue
       ..style = PaintingStyle.fill;
       
     for (var label in labels) {
         // Draw line from Anchor to Label Position (adjusted for bubble offset)
         // Since labelPosition is top-left of bubble (or center-left based on implementation), we aim there.
         // In Positioned, we used FractionalTranslation(-0.0, -0.5), so it aligns vertically centered-left.
         // Let's assume the "connection point" on the bubble is (labelPosition.dx, labelPosition.dy).
         
         canvas.drawCircle(label.anchor, 4, dotPaint);
         canvas.drawLine(label.anchor, label.labelPosition, paint);
     }
  }
  
  @override
  bool shouldRepaint(LabelLinePainter oldDelegate) => true;
}
