import 'dart:io';
import 'dart:typed_data';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:dicom_parser/dicom_parser.dart';
import 'package:image/image.dart' as img;
import 'package:azo_clinic/services/dental_ai_service.dart';
import 'package:azo_clinic/services/system_service.dart';
import 'package:azo_clinic/services/clinic_system_api_service.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;
import 'package:azo_clinic/utils/image_utils.dart';

enum ViewerTool { move, pan, measure, label, draw }

class DicomViewerWidget extends StatefulWidget {
  final List<String> paths;
  final int initialIndex;
  final Function(File)? onSave;

  const DicomViewerWidget({super.key, required this.paths, this.initialIndex = 0, this.onSave});

  @override
  State<DicomViewerWidget> createState() => _DicomViewerWidgetState();
}

class _DicomViewerWidgetState extends State<DicomViewerWidget> {
  // Interaction state
  ViewerTool _currentTool = ViewerTool.move;
  final TransformationController _zoomController = TransformationController();
  final GlobalKey _imageKey = GlobalKey();
  final GlobalKey _captureKey = GlobalKey(); // Key for RepaintBoundary
  late int _currentIndex;

  // DICOM Data
  Uint8List? _imageBytes;
  int _sourceRows = 0;
  int _sourceCols = 0;
  Size? _imageSize; // Displayed size
  double _pixelSpacingX = 1.0;
  double _pixelSpacingY = 1.0;
  bool _isLoading = true;
  bool _isAiEnabled = false;
  bool _isAiProcessing = false;
  final DentalAiService _aiService = DentalAiService();
  List<DentalRecognition> _aiRecognitions = [];
  Color _currentColor = Colors.redAccent;
  final Map<int, Matrix4> _viewStates = {};

  // Annotation state
  List<LineMeasurement> _measurements = [];
  List<TextAnnotation> _annotations = [];
  List<SketchAnnotation> _sketches = [];
  
  // Drag/Draw variables
  bool _isAddingRuler = false;
  Offset? _tempStart;
  Offset? _tempEnd;
  List<Offset>? _tempSketch;
  int _activeHandle = -1; // 0=start, 1=end, 2=center/move, 30=sketch move
  String? _selectedId;
  Offset? _screenTouchPos;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _loadDicom();
  }

  @override
  void dispose() {
    _zoomController.dispose();
    super.dispose();
  }

  Future<void> _loadDicom() async {
    setState(() => _isLoading = true);
    try {
      final pathOrUrl = widget.paths[_currentIndex];
      // A synced file's "path" is actually a server-relative URL (see _patientFileImage's own
      // isRemoteFileRef check) — File() can't open that, so fetch its bytes over HTTP instead of
      // reading straight off disk whenever it isn't a local path.
      final Uint8List rawBytes = ClinicSystemApiService.isRemoteFileRef(pathOrUrl)
          ? await () async {
              final api = ClinicSystemApiService();
              final response = await http.get(Uri.parse(api.absoluteFileUrl(pathOrUrl)), headers: api.fileAuthHeaders);
              return response.bodyBytes;
            }()
          : await File(pathOrUrl).readAsBytes();
      final model = await DICOMParser().parseDICOMFile(rawBytes);

      if (model != null) {
        _imageBytes = model.imageBytes;
        
        _pixelSpacingX = 0.1;
        _pixelSpacingY = 0.1;
        try {
          final tags = model.tags as List<dynamic>;
          
          void parseSpacing(dynamic tag) {
            if (tag == null || tag.value == null) return;
            final val = tag.value;
            if (val is List && val.length >= 2) {
              _pixelSpacingY = double.tryParse(val[0].toString()) ?? _pixelSpacingY;
              _pixelSpacingX = double.tryParse(val[1].toString()) ?? _pixelSpacingX;
            } else {
              final s = val.toString().replaceAll(' ', '');
              final parts = s.split(RegExp(r'[\\/]'));
              if (parts.length >= 2) {
                 _pixelSpacingY = double.tryParse(parts[0]) ?? _pixelSpacingY;
                 _pixelSpacingX = double.tryParse(parts[1]) ?? _pixelSpacingX;
              } else if (parts.isNotEmpty) {
                 _pixelSpacingX = _pixelSpacingY = double.tryParse(parts[0]) ?? _pixelSpacingY;
              }
            }
          }

          // LOG ALL TAGS for debugging to identify available spacing metadata
          //
          // NOTE: TagModel (from package:dicom_parser) has no `.tag` property — only `.group`,
          // `.element`, and a getTag() method returning "$group,$element". Every `t.tag` access
          // below used to throw NoSuchMethodError on the very first tag, which the outer catch
          // swallowed silently — aborting spacing/magnification/rows/cols parsing entirely and
          // leaving every measurement to fall back to a hardcoded, physically meaningless
          // 0.1-mm-per-screen-pixel guess (see the early-return in _calculateDistanceMm).
          for (var t in tags) {
            debugPrint('DICOM TAG: ${t.getTag()} = ${t.value}');
          }

          // Search spacing tags in priority order.
          //
          // NOT tags.firstWhere(orElse: () => null): `tags` is cast to List<dynamic> above, but
          // that cast doesn't change the list's actual runtime type (still List<TagModel>), so
          // firstWhere's generated `orElse` parameter type is still `TagModel Function()?` —
          // TagModel is non-nullable, so `() => null` (inferred as `Null Function()`) throws
          // "type '() => Null' is not a subtype of type '(() => TagModel)?'" the moment any tag
          // is missing. That exception was silently swallowed by this block's outer catch,
          // aborting spacing/magnification/rows/cols parsing entirely — the same failure mode as
          // the `t.tag` bug noted below, just one layer deeper. A plain loop sidesteps generics.
          dynamic findTag(String identifier) {
            for (final t in tags) {
              if (t.getTag() == identifier) return t;
            }
            return null;
          }

          parseSpacing(findTag("0028,0030"));
          if (_pixelSpacingX == 0.1) parseSpacing(findTag("0018,1164"));
          if (_pixelSpacingX == 0.1) parseSpacing(findTag("0018,2010"));

          debugPrint('Parsed Spacing: $_pixelSpacingX, $_pixelSpacingY');

          // Apply magnification factor if found (0018,1114)
          final magTag = findTag("0018,1114");
          if (magTag != null && magTag.value != null) {
            final mag = double.tryParse(magTag.value.toString()) ?? 1.0;
            debugPrint('Magnification Tag Found: $mag');
            if (mag > 0 && mag != 1.0) {
              _pixelSpacingX /= mag;
              _pixelSpacingY /= mag;
            }
          }
          
          // Try to get dimensions from the image bytes themselves as a robust fallback
          try {
            final decoded = img.decodeImage(_imageBytes!);
            if (decoded != null) {
              _sourceRows = decoded.height;
              _sourceCols = decoded.width;
            }
          } catch (_) {}

          // Refine with tags if possible
          dynamic findTagWhere(bool Function(dynamic) test) {
            for (final t in tags) {
              if (test(t)) return t;
            }
            return null;
          }
          final rowsTag = findTagWhere((t) => t.getTag() == "0028,0010" || (t.tagDescription as String).contains("Rows"));
          final colsTag = findTagWhere((t) => t.getTag() == "0028,0011" || (t.tagDescription as String).contains("Columns"));
          if (rowsTag != null) _sourceRows = int.tryParse(rowsTag.value.toString()) ?? _sourceRows;
          if (colsTag != null) _sourceCols = int.tryParse(colsTag.value.toString()) ?? _sourceCols;
        } catch (_) {}
        
        setState(() {
          _isLoading = false;
        });
      } else {
        // Fallback for non-DICOM
        _imageBytes = rawBytes;
        try {
          final decoded = img.decodeImage(_imageBytes!);
          if (decoded != null) {
            _sourceRows = decoded.height;
            _sourceCols = decoded.width;
          }
        } catch (_) {}
        _pixelSpacingX = _pixelSpacingY = 0.1; 
        setState(() => _isLoading = false);
      }
      await _aiService.loadModel();
    } catch (e) {
      debugPrint('Error loading DICOM: $e');
      setState(() => _isLoading = false);
    }
  }

  void _zoom(double factor) {
    setState(() {
      final Matrix4 matrix = _zoomController.value.clone();
      matrix.scale(factor);
      _zoomController.value = matrix;
    });
  }

  void _saveCurrentViewState() {
    _viewStates[_currentIndex] = _zoomController.value.clone();
  }

  void _restoreViewState() {
    if (_viewStates.containsKey(_currentIndex)) {
      _zoomController.value = _viewStates[_currentIndex]!;
    } else {
      _zoomController.value = Matrix4.identity();
    }
  }


  void _processAiResults(List<DentalRecognition> results) {
    if (!mounted) return;
    final renderBox = _imageKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) {
        setState(() => _isAiProcessing = false);
        return;
    }

    final size = renderBox.size;
    setState(() {
      for (var rec in results) {
         Color entityColor = rec.color ?? Colors.blueAccent;
         if (rec.color == null) {
            final l = rec.label.toLowerCase();
            if (l.contains('tooth')) entityColor = Colors.greenAccent;
            else if (l.contains('root canal')) entityColor = Colors.white;
            else if (l.contains('root')) entityColor = Colors.orangeAccent;
            else if (l.contains('implant')) entityColor = Colors.blueGrey;
            else if (l.contains('impacted')) entityColor = Colors.cyanAccent;
            else if (l.contains('caries') || l.contains('lesion')) entityColor = Colors.redAccent;
         }

         final center = Offset(rec.rect.center.dx * size.width, rec.rect.center.dy * size.height);
         final defaultOffset = Offset(center.dx < size.width / 2 ? 40 : -40, center.dy < size.height / 2 ? -60 : 60);

         _annotations.add(TextAnnotation(
           id: const Uuid().v4(),
           anchor: center,
           position: center + defaultOffset + rec.labelOffset,
           text: rec.label,
         ));

         List<Offset> points;
         if (rec.polygon != null && rec.polygon!.isNotEmpty) {
           points = rec.polygon!.map((p) => Offset(p.dx * size.width, p.dy * size.height)).toList();
           if (rec.label.toLowerCase().contains('nerve') || rec.label.toLowerCase().contains('canal')) {
              // Open path for nerves - do not close
           } else {
              points.add(points.first); // Close loop for others
           }
         } else {
           final r = rec.rect;
           points = [
             Offset(r.left * size.width, r.top * size.height),
             Offset(r.right * size.width, r.top * size.height),
             Offset(r.right * size.width, r.bottom * size.height),
             Offset(r.left * size.width, r.bottom * size.height),
             Offset(r.left * size.width, r.top * size.height),
           ];
         }

         _sketches.add(SketchAnnotation(
           id: const Uuid().v4(),
           points: points,
           color: entityColor,
         ));
      }
      
      _avoidOverlap();
      _currentTool = ViewerTool.move;
      _isAiProcessing = false;
      _aiRecognitions.clear(); 
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_imageBytes == null) return Scaffold(appBar: AppBar(title: const Text('DICOM Viewer')), body: const Center(child: Text('Failed to load DICOM image')));

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text('Image Viewer (${_currentIndex + 1}/${widget.paths.length})'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: _currentIndex > 0 ? () {
              setState(() {
                _saveCurrentViewState();
                _currentIndex--;
                _restoreViewState();
                _loadDicom();
              });
            } : null,
            tooltip: 'Previous Radiograph',
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: _currentIndex < widget.paths.length - 1 ? () {
              setState(() {
                _saveCurrentViewState();
                _currentIndex++;
                _restoreViewState();
                _loadDicom();
              });
            } : null,
            tooltip: 'Next Radiograph',
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.auto_awesome, color: Colors.blueAccent),
            tooltip: 'AI Tools',
            onSelected: (value) async {
               if (value == 'clear') {
                  setState(() {
                    _measurements.clear();
                    _annotations.clear();
                    _sketches.clear();
                  });
                  return;
               }
               
               setState(() { _isAiEnabled = true; _isAiProcessing = true; _aiRecognitions = []; });
               try {
                 List<DentalRecognition> results = [];
                 if (value == 'general') {
                    results = await _aiService.recognize(_imageBytes!);
                 } else if (value == 'nerve') {
                    results = await _aiService.recognizeNerve(_imageBytes!);
                 } else if (value == 'online') {
                    results = await _aiService.recognizeOnline(_imageBytes!);
                 }
                 _processAiResults(results);
               } catch (e) {
                 if (mounted) setState(() => _isAiProcessing = false);
               }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'general',
                child: Row(children: [Icon(Icons.psychology, color: Colors.blue), SizedBox(width: 8), Text('General Detection')]),
              ),
              const PopupMenuItem(
                value: 'nerve',
                child: Row(children: [Icon(Icons.timeline, color: Colors.purpleAccent), SizedBox(width: 8), Text('Nerve Detection')]),
              ),
              const PopupMenuItem(
                value: 'online',
                child: Row(children: [Icon(Icons.cloud_upload, color: Colors.orangeAccent), SizedBox(width: 8), Text('Online AI')]),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'clear',
                child: Row(children: [Icon(Icons.delete_sweep, color: Colors.red), SizedBox(width: 8), Text('Clear Markups')]),
              ),
            ],
          ),

          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () => ImageUtils.captureAndShare(_captureKey, fileName: 'radiograph_markup.png'),
            tooltip: 'Share with Markups',
          ),
          if (widget.onSave != null)
            IconButton(
              icon: const Icon(Icons.save_alt),
              onPressed: () async {
                final file = await ImageUtils.captureToImage(_captureKey, fileName: 'annotated_radiograph.jpg');
                if (file != null) {
                   widget.onSave!(file);
                   ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Image saved to patient record')));
                }
              },
              tooltip: 'Save to Record',
            ),
        ],
        bottom: _isAiProcessing ? const PreferredSize(
          preferredSize: Size.fromHeight(4),
          child: LinearProgressIndicator(backgroundColor: Colors.transparent, color: Colors.blue),
        ) : null,
      ),
      body: Stack(
        children: [
          Column(
            children: [
              _buildToolBar(),
              Expanded(
                child: InteractiveViewer(
                  transformationController: _zoomController,
                  maxScale: 10.0,
                  minScale: 0.1,
                  // Only the Pan/Zoom tool should let InteractiveViewer's own gesture recognizer
                  // touch the image — otherwise it competes in the same gesture arena as the
                  // GestureDetector below (used to draw rulers, drag handles, place labels, and
                  // sketch), which is what made those tools misfire (the drag either panned/zoomed
                  // the image instead of drawing, or landed at the wrong point). The zoom +/-
                  // buttons still work in any tool since they drive _zoomController directly.
                  panEnabled: _currentTool == ViewerTool.pan,
                  scaleEnabled: _currentTool == ViewerTool.pan,
                  child: Center(
                    child: AbsorbPointer(
                      absorbing: _currentTool == ViewerTool.pan,
                      child: GestureDetector(
                        onScaleStart: (details) {
                          final imgPos = details.localFocalPoint;
                          _screenTouchPos = details.focalPoint;
                          if (_isAddingRuler) {
                            _tempStart = _tempEnd = imgPos;
                            _activeHandle = 1;
                            _lastImgPos = imgPos;
                            return;
                          }
                          if (_currentTool == ViewerTool.move) {
                            _checkHits(imgPos);
                            _lastImgPos = imgPos;
                            return;
                          }
                          if (_currentTool == ViewerTool.draw) _tempSketch = [imgPos];
                        },
                        onScaleUpdate: (details) {
                          final imgPos = details.localFocalPoint;
                          _screenTouchPos = details.focalPoint;
                          if (_isAddingRuler) {
                            setState(() {
                               _tempEnd = imgPos;
                               _lastImgPos = imgPos;
                            });
                            return;
                          }
                          if (_currentTool == ViewerTool.move && _selectedId != null) {
                             _handleMovement(imgPos);
                             // _lastImgPos is updated in _handleMovement
                             return;
                          }
                          setState(() {
                            if (_currentTool == ViewerTool.draw) _tempSketch?.add(imgPos);
                          });
                        },
                        onScaleEnd: (details) {
                          _screenTouchPos = null; // Hide magnifier on lift
                          if (_isAddingRuler) return;
                          if (_currentTool == ViewerTool.draw && _tempSketch != null) {
                            setState(() {
                              _sketches.add(SketchAnnotation(
                                id: const Uuid().v4(), 
                                points: _tempSketch!,
                                color: _currentColor,
                              ));
                              _tempSketch = null;
                            });
                          }
                          _lastImgPos = null;
                          if (_currentTool != ViewerTool.move) {
                             _selectedId = null;
                             _activeHandle = -1;
                          }
                        },
                        onTapDown: (details) {
                          if (_currentTool == ViewerTool.label) {
                             _addLabel(details.localPosition);
                          } else if (_currentTool == ViewerTool.move) {
                              _checkHits(details.localPosition);
                          }
                        },
                        child: Stack(
                          children: [
                            RepaintBoundary(
                              key: _captureKey,
                              child: Stack(
                                key: _imageKey,
                                children: [
                                  Image.memory(_imageBytes!, fit: BoxFit.contain),
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: AdvancedDicomPainter(
                                        measurements: _measurements,
                                        sketches: _sketches,
                                        annotations: _annotations,
                                        tempStart: _tempStart,
                                        tempEnd: _tempEnd,
                                        tempSketch: _tempSketch,
                                        tempColor: _currentColor,
                                        aiRecognitions: _isAiEnabled ? _aiRecognitions : [],
                                        selectedId: _selectedId,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if ((_activeHandle != -1 || _isAddingRuler) && 
              (_currentTool == ViewerTool.measure || _currentTool == ViewerTool.move) && 
              _screenTouchPos != null)
             Positioned(
                left: _screenTouchPos!.dx - 60,
                top: _screenTouchPos!.dy - 170,
                child: Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.blue, width: 2),
                    boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 10)],
                  ),
                  child: ClipOval(
                    child: Stack(
                       children: [
                         // Small view of the image zoomed in
                         Transform.scale(
                           scale: 3.0,
                           alignment: Alignment.center,
                           child: Transform.translate(
                             // Adjust translation to center the point under the finger
                             // The custom translation needs to account for the focal point difference
                             offset: Offset(-(_lastImgPos?.dx ?? 0) + (120 / (2 * 3.0)), -(_lastImgPos?.dy ?? 0) + (120 / (2 * 3.0)) - (110 / 3.0)),
                             child: SizedBox(
                               width: 3000, // Large enough to contain the image
                               height: 3000,
                               child: Stack(
                                  children: [
                                     Image.memory(_imageBytes!, fit: BoxFit.contain),
                                     Positioned.fill(
                                        child: CustomPaint(
                                          painter: AdvancedDicomPainter(
                                            measurements: _measurements,
                                            sketches: _sketches,
                                            annotations: _annotations,
                                            tempStart: _tempStart,
                                            tempEnd: _tempEnd,
                                            tempSketch: _tempSketch,
                                            tempColor: _currentColor,
                                            aiRecognitions: [],
                                            selectedId: _selectedId,
                                          ),
                                        ),
                                     ),
                                  ],
                               ),
                             ),
                           ),
                         ),
                       ],
                    ),
                  ),
                ),
             ),
          Positioned(bottom: 20, right: 20, child: _buildZoomControls()),
        ],
      ),
    );
  }

  Widget _buildToolBar() {
    if (_isAddingRuler) {
      return Container(
        color: Colors.blueGrey[900],
        height: 60,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('Draw the ruler on image', style: TextStyle(color: Colors.white70)),
            const SizedBox(width: 20),
            ElevatedButton(
              onPressed: (_tempStart != null && _tempEnd != null) ? _saveRuler : null,
              style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
              child: const Text('Save'),
            ),
            const SizedBox(width: 10),
            TextButton(
              onPressed: () => setState(() {
                _isAddingRuler = false;
                _tempStart = _tempEnd = null;
                _currentTool = ViewerTool.move;
              }),
              child: const Text('Cancel', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
    }

    if (_currentTool == ViewerTool.draw) {
      return Container(
        color: Colors.grey[900],
        height: 60,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => setState(() => _currentTool = ViewerTool.move)),
            const VerticalDivider(color: Colors.white24, indent: 15, endIndent: 15),
            _colorDot(Colors.redAccent),
            _colorDot(Colors.yellowAccent),
            _colorDot(Colors.greenAccent),
            _colorDot(Colors.blueAccent),
            _colorDot(Colors.white),
          ],
        ),
      );
    }

    return Container(
      color: Colors.grey[900],
      height: 60,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _toolButton(ViewerTool.pan, Icons.pan_tool, 'Pan/Zoom'),
          _toolButton(ViewerTool.move, Icons.open_with, 'Select/Edit'),
          IconButton(
            icon: Icon(Icons.straighten, color: _currentTool == ViewerTool.measure ? Colors.blue : Colors.white),
            onPressed: () => setState(() {
               _currentTool = ViewerTool.measure;
               _isAddingRuler = true;
               _tempStart = _tempEnd = null;
            }),
            tooltip: 'Add Ruler',
          ),
          _toolButton(ViewerTool.label, Icons.label, 'Label'),
          _toolButton(ViewerTool.draw, Icons.gesture, 'Sketch'),
        ],
      ),
    );
  }

  void _saveRuler() {
    if (_tempStart == null || _tempEnd == null) return;
    final dist = _calculateDistanceMm(_tempStart!, _tempEnd!);
    setState(() {
      _measurements.add(LineMeasurement(
        id: const Uuid().v4(),
        start: _tempStart!,
        end: _tempEnd!,
        distanceMm: dist,
      ));
      _tempStart = _tempEnd = null;
      _isAddingRuler = false;
      _currentTool = ViewerTool.move;
    });
  }

  double _calculateDistanceMm(Offset start, Offset end) {
    if (_sourceCols == 0 || _sourceRows == 0) {
       return (end - start).distance * 0.1;
    }
    
    final renderBox = _imageKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return (end - start).distance * 0.1;
    
    final layoutWidth = renderBox.size.width;
    final layoutHeight = renderBox.size.height;
    
    final scale = min(layoutWidth / _sourceCols, layoutHeight / _sourceRows);
    
    final dxSource = (end.dx - start.dx) / scale;
    final dySource = (end.dy - start.dy) / scale;
    
    final distMm = sqrt(pow(dxSource * _pixelSpacingX, 2) + pow(dySource * _pixelSpacingY, 2));
    debugPrint('Calc Distance mm: $distMm (dxSource: $dxSource, spacing: $_pixelSpacingX, scale: $scale)');
    return distMm;
  }

  Widget _toolButton(ViewerTool tool, IconData icon, String tip) {
    return IconButton(
      icon: Icon(icon, color: _currentTool == tool ? Colors.blue : Colors.white),
      onPressed: () => setState(() => _currentTool = tool),
      tooltip: tip,
    );
  }

  Widget _colorDot(Color color) {
    bool isSel = _currentColor == color;
    return GestureDetector(
      onTap: () => setState(() => _currentColor = color),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: isSel ? Colors.white : Colors.white24, width: isSel ? 3 : 1),
          boxShadow: isSel ? [BoxShadow(color: color.withOpacity(0.5), blurRadius: 4)] : null,
        ),
      ),
    );
  }

  Widget _buildZoomControls() {
    return Column(
      children: [
        FloatingActionButton(heroTag: 'zIn', mini: true, backgroundColor: Colors.blueAccent, child: const Icon(Icons.add), onPressed: () => _zoom(1.2)),
        const SizedBox(height: 8),
        FloatingActionButton(heroTag: 'zOut', mini: true, backgroundColor: Colors.blueAccent, child: const Icon(Icons.remove), onPressed: () => _zoom(0.8)),
      ],
    );
  }

  void _checkHits(Offset pos) {
    setState(() {
      _selectedId = null;
      _activeHandle = -1;

      // Check rulers
      for (var m in _measurements) {
        if ((m.start - pos).distance < 25) {
          _selectedId = m.id;
          _activeHandle = 0;
          return;
        }
        if ((m.end - pos).distance < 25) {
          _selectedId = m.id;
          _activeHandle = 1;
          return;
        }
        // Hit test on the line itself (using basic segment distance)
        final lineLen = (m.end - m.start).distance;
        if (lineLen > 0) {
           final dist = ((pos.dx - m.start.dx) * (m.end.dy - m.start.dy) - (pos.dy - m.start.dy) * (m.end.dx - m.start.dx)).abs() / lineLen;
           if (dist < 15) {
             _selectedId = m.id;
             _activeHandle = 2; // Move whole ruler
             return;
           }
        }
      }
      
      // Check labels (reverse to hit top-most first)
      for (var a in _annotations.reversed) {
        // Anchor check
         if ((a.anchor - pos).distance < 30) {
          _selectedId = a.id;
          _activeHandle = 10;
          return;
        }
        // Bubble check
        final textPainter = TextPainter(
          text: TextSpan(text: a.text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
          textDirection: TextDirection.ltr
        )..layout();
        final bubbleRect = Rect.fromLTWH(a.position.dx, a.position.dy, textPainter.width + 16, textPainter.height + 8);
        
        if (bubbleRect.contains(pos)) {
           _selectedId = a.id;
           _activeHandle = 11;
           return;
        }
      }

      // Check Sketches
      for (var s in _sketches.reversed) {
        // Check whole line (for moving)
        bool hit = false;
        for (var p in s.points) {
          if ((p - pos).distance < 20) {
            hit = true;
            break;
          }
        }
        if (hit) {
            _selectedId = s.id;
            _activeHandle = 30; // Move whole sketch
            return;
        }
      }
    });
  }

  Offset? _lastImgPos;

  void _handleMovement(Offset pos) {
    if (_lastImgPos == null) {
      _lastImgPos = pos;
      return;
    }
    final delta = pos - _lastImgPos!;
    _lastImgPos = pos;

    setState(() {
      final mIdx = _measurements.indexWhere((m) => m.id == _selectedId);
      if (mIdx != -1) {
        if (_activeHandle == 0) {
          _measurements[mIdx].start = pos;
        } else if (_activeHandle == 1) {
          _measurements[mIdx].end = pos;
        } else if (_activeHandle == 2) {
          _measurements[mIdx].start += delta;
          _measurements[mIdx].end += delta;
        }
        _measurements[mIdx].distanceMm = _calculateDistanceMm(_measurements[mIdx].start, _measurements[mIdx].end);
        return;
      }

      final aIdx = _annotations.indexWhere((a) => a.id == _selectedId);
      if (aIdx != -1) {
        if (_activeHandle == 10) {
          _annotations[aIdx].anchor = pos;
        } else if (_activeHandle == 11) {
          _annotations[aIdx].position += delta;
        }
        return;
      }

      // AI Labels
      final sIdx = _sketches.indexWhere((s) => s.id == _selectedId);
      if (sIdx != -1) {
        if (_activeHandle == 30) {
           // Move entire sketch
           final s = _sketches[sIdx];
           final newPoints = s.points.map((p) => p + delta).toList();
           _sketches[sIdx] = SketchAnnotation(id: s.id, points: newPoints, color: s.color);
        }
        return;
      }
    });
  }

  void _avoidOverlap() {
    // Simple relaxation to separate labels
    const int iterations = 10;
    const double minDistance = 40.0;
    
    for (int k = 0; k < iterations; k++) {
      for (int i = 0; i < _annotations.length; i++) {
        for (int j = i + 1; j < _annotations.length; j++) {
           final a1 = _annotations[i];
           final a2 = _annotations[j];
           
           final diff = a1.position - a2.position;
           final dist = diff.distance;
           
           if (dist < minDistance && dist > 0.1) {
             final move = diff * ((minDistance - dist) / dist) * 0.5;
             a1.position += move;
             a2.position -= move;
           }
        }
      }
    }
  }

  void _addLabel(Offset pos) async {
     String text = '';
     await showDialog(
       context: context,
       builder: (ctx) => AlertDialog(scrollable: true, 
         title: const Text('Add Label'),
         content: TextField(onChanged: (v) => text = v, autofocus: true, decoration: const InputDecoration(hintText: 'Enter text...')),
         actions: [
           TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
           TextButton(onPressed: () {
             if (text.isNotEmpty) {
               setState(() => _annotations.add(TextAnnotation(
                 id: const Uuid().v4(), 
                 anchor: pos,
                 position: pos + const Offset(40, -40), 
                 text: text,
               )));
             }
             Navigator.pop(ctx);
           }, child: const Text('Add')),
         ],
       ),
     );
  }
}

class LineMeasurement {
  final String id;
  Offset start;
  Offset end;
  double distanceMm;
  LineMeasurement({required this.id, required this.start, required this.end, required this.distanceMm});
}

class TextAnnotation {
  final String id;
  Offset anchor;
  Offset position;
  String text;
  TextAnnotation({required this.id, required this.anchor, required this.position, required this.text});
}

class SketchAnnotation {
  final String id;
  List<Offset> points;
  Color color;
  SketchAnnotation({required this.id, required this.points, required this.color});
}

class AdvancedDicomPainter extends CustomPainter {
  final List<LineMeasurement> measurements;
  final List<SketchAnnotation> sketches;
  final List<TextAnnotation> annotations;
  final Offset? tempStart;
  final Offset? tempEnd;
  final List<Offset>? tempSketch;
  final Color? tempColor;
  final List<DentalRecognition> aiRecognitions;
  final String? selectedId;

  AdvancedDicomPainter({
    required this.measurements,
    required this.sketches,
    required this.annotations,
    this.tempStart,
    this.tempEnd,
    this.tempSketch,
    this.tempColor,
    this.aiRecognitions = const [],
    this.selectedId,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final handlePaint = Paint()..color = Colors.white..style = PaintingStyle.fill;
    final textPainter = TextPainter(textDirection: TextDirection.ltr);

    // AI Overlay
    for (var rec in aiRecognitions) {
       final label = rec.label.toLowerCase();
       Color entityColor = rec.color ?? Colors.blueAccent;
       
       if (rec.color == null) {
         if (label.contains('tooth')) {
           entityColor = Colors.greenAccent;
         } else if (label.contains('root canal')) {
           entityColor = Colors.white;
         } else if (label.contains('root')) {
           entityColor = Colors.orangeAccent;
         } else if (label.contains('implant')) {
           entityColor = Colors.blueGrey;
         } else if (label.contains('impacted')) {
           entityColor = Colors.cyanAccent;
         } else if (label.contains('caries') || label.contains('lesion')) {
           entityColor = Colors.redAccent;
         }
       }

       final isSpecial = label.contains('canal') || label.contains('implant');
       final aiPaint = Paint()..color = entityColor.withOpacity(0.4)..strokeWidth = isSpecial ? 3.0 : 2.0..style = PaintingStyle.stroke;
       final fillPaint = Paint()..color = entityColor.withOpacity(isSpecial ? 0.7 : 0.15)..style = PaintingStyle.fill;
       
       final scaledRect = Rect.fromLTWH(
         rec.rect.left * size.width,
         rec.rect.top * size.height,
         rec.rect.width * size.width,
         rec.rect.height * size.height,
       );

       // Draw Polygon Mask if available
       if (rec.polygon != null && rec.polygon!.isNotEmpty) {
         final path = Path();
         final first = rec.polygon![0];
         path.moveTo(first.dx * size.width, first.dy * size.height);
         for (var i = 1; i < rec.polygon!.length; i++) {
           path.lineTo(rec.polygon![i].dx * size.width, rec.polygon![i].dy * size.height);
         }
         path.close();
         canvas.drawPath(path, fillPaint);
         canvas.drawPath(path, aiPaint);
       } else {
         canvas.drawRect(scaledRect, aiPaint);
       }

       final center = scaledRect.center;
       // Default offset depending on screen position
       final defaultOffset = Offset(
         center.dx < size.width / 2 ? 40 : -40, 
         center.dy < size.height / 2 ? -60 : 60
       );
       final labelPos = center + defaultOffset + rec.labelOffset;

       // Draw Arrow
       _drawCalloutArrow(canvas, labelPos, center, entityColor);

       _drawText(canvas, labelPos, '${rec.label} (${(rec.confidence * 100).toStringAsFixed(0)}%)', textPainter, color: entityColor, isCallout: true);
    }

    // Measurements
    for (var m in measurements) {
      final isSel = m.id == selectedId;
      final mPaint = Paint()..color = isSel ? Colors.cyan : Colors.greenAccent..strokeWidth = isSel ? 2.5 : 1.5..style = PaintingStyle.stroke;
      
      canvas.drawLine(m.start, m.end, mPaint);
      canvas.drawCircle(m.start, 4, handlePaint);
      canvas.drawCircle(m.end, 4, handlePaint);
      _drawText(canvas, m.end, '${m.distanceMm.toStringAsFixed(2)} mm', textPainter);
    }

    // Sketches
    for (var s in sketches) {
      if (s.points.length < 2) continue;
      final isSel = s.id == selectedId;
      final sketchPaint = Paint()..color = isSel ? Colors.cyanAccent : s.color..strokeWidth = isSel ? 3.0 : 2.0..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round;
      
      final path = Path()..moveTo(s.points[0].dx, s.points[0].dy);
      for (var i = 1; i < s.points.length; i++) path.lineTo(s.points[i].dx, s.points[i].dy);
      canvas.drawPath(path, sketchPaint);

    }

    // Labels
    for (var a in annotations) {
      final isSel = a.id == selectedId;
      _drawLabelAnnotation(canvas, a, textPainter, isSel);
    }

    // Current interaction feedback
    if (tempStart != null && tempEnd != null) {
      canvas.drawLine(tempStart!, tempEnd!, Paint()..color = Colors.white..strokeWidth = 2.0);
    }
    if (tempSketch != null && tempSketch!.length > 1) {
      final path = Path()..moveTo(tempSketch![0].dx, tempSketch![0].dy);
      for (var i = 1; i < tempSketch!.length; i++) path.lineTo(tempSketch![i].dx, tempSketch![i].dy);
      canvas.drawPath(path, Paint()..color = tempColor ?? Colors.white..strokeWidth = 2.0..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round);
    }
  }

  void _drawCalloutArrow(Canvas canvas, Offset start, Offset end, Color color) {
    final paint = Paint()..color = color..strokeWidth = 1.5..style = PaintingStyle.stroke;
    
    // Draw the main line
    canvas.drawLine(start, end, paint);
    
    // Draw Arrow Head at 'end'
    final angle = (end - start).direction;
    const arrowSize = 8.0;
    const arrowAngle = 0.5; // radians
    
    final path = Path();
    path.moveTo(end.dx - arrowSize * cos(angle - arrowAngle), end.dy - arrowSize * sin(angle - arrowAngle));
    path.lineTo(end.dx, end.dy);
    path.lineTo(end.dx - arrowSize * cos(angle + arrowAngle), end.dy - arrowSize * sin(angle + arrowAngle));
    
    canvas.drawPath(path, paint);
  }

  void _drawLabelAnnotation(Canvas canvas, TextAnnotation a, TextPainter tp, bool isSelected) {
    final color = isSelected ? Colors.yellow[700]! : Colors.blue[700]!;
    final paint = Paint()..color = color..style = PaintingStyle.fill;
    
    // Anchor
    canvas.drawCircle(a.anchor, 4, paint);
    
    // Text
    tp.text = TextSpan(text: a.text, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold));
    tp.layout();
    
    final bubbleRect = Rect.fromLTWH(a.position.dx, a.position.dy, tp.width + 16, tp.height + 8);
    canvas.drawRRect(RRect.fromRectAndRadius(bubbleRect, const Radius.circular(8)), paint);
    
    // Line
    canvas.drawLine(a.anchor, Offset(bubbleRect.left, bubbleRect.top + bubbleRect.height / 2), Paint()..color = color..strokeWidth = 1.5);
    
    tp.paint(canvas, Offset(bubbleRect.left + 8, bubbleRect.top + 4));
  }

  void _drawText(Canvas canvas, Offset position, String text, TextPainter tp, {Color color = Colors.black87, bool isCallout = false}) {
     tp.text = TextSpan(text: text, style: TextStyle(color: Colors.white, backgroundColor: color.withOpacity(0.8), fontSize: 10, fontWeight: FontWeight.bold));
     tp.layout();
     
     // Center label on position if it's a callout
     final drawPos = isCallout ? position - Offset(tp.width / 2, tp.height / 2) : position + const Offset(2, -14);
     tp.paint(canvas, drawPos);
  }

  @override bool shouldRepaint(covariant AdvancedDicomPainter oldDelegate) => true;
}
