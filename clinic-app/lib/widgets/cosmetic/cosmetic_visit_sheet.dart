import 'package:flutter/material.dart';
import '../../models/cosmetic_service.dart';
import '../../models/drawing_stroke.dart';
import '../../providers/cosmetic_provider.dart';
import '../../providers/l10n_provider.dart';
import 'face_map_widget.dart';
import 'anatomy_map_widget.dart';
import 'package:provider/provider.dart';
import '../../providers/permission_provider.dart';
import '../../services/clinic_system_api_service.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_cropper/image_cropper.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

/// Renders a before/after photo whether [path] is still only on local device storage or has
/// been uploaded to clinic-system — mirrors `_patientFileImage` in patient_details_screen.dart.
Widget _visitImage(String path, {double? width, double? height, BoxFit? fit}) {
  if (ClinicSystemApiService.isRemoteFileRef(path)) {
    final api = ClinicSystemApiService();
    return Image.network(api.absoluteFileUrl(path), width: width, height: height, fit: fit, headers: api.fileAuthHeaders);
  }
  return Image.file(File(path), width: width, height: height, fit: fit);
}

class CosmeticVisitSheet extends StatefulWidget {
  final CosmeticSession session;
  final CosmeticProvider provider;
  final String patientSex;
  final CosmeticVisit? existingVisit;

  const CosmeticVisitSheet({
    super.key,
    required this.session,
    required this.provider,
    this.patientSex = 'female',
    this.existingVisit,
  });

  @override
  State<CosmeticVisitSheet> createState() => _CosmeticVisitSheetState();
}

class _CosmeticVisitSheetState extends State<CosmeticVisitSheet> {
  final _formKey = GlobalKey<FormState>();
  final _paymentUSDController = TextEditingController();
  final _notesController = TextEditingController();
  final _strokeCountController = TextEditingController();
  final _staffNameController = TextEditingController();
  late AnatomyDrawing _anatomyDrawing;
  late DateTime _selectedDate;
  TimeOfDay? _startTime;
  TimeOfDay? _endTime;
  String? _selectedStaffId;
  final List<String> _beforeImages = [];
  final List<String> _afterImages = [];
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.existingVisit?.date ?? DateTime.now();
    _paymentUSDController.text = widget.existingVisit?.paymentUSD.toString() ?? '';
    _notesController.text = widget.existingVisit?.notes ?? '';
    _strokeCountController.text = widget.existingVisit?.strokeCount?.toString() ?? '';
    _staffNameController.text = widget.existingVisit?.staffName ?? '';
    _selectedStaffId = widget.existingVisit?.staffId;
    _startTime = widget.existingVisit?.startTime;
    _endTime = widget.existingVisit?.endTime;
    _beforeImages.addAll(widget.existingVisit?.beforeImagePaths ?? []);
    _afterImages.addAll(widget.existingVisit?.afterImagePaths ?? []);

    // Inherit anatomy type from session if drawing exists
    AnatomyType type = AnatomyType.face;
    if (widget.session is LaserSession && (widget.session as LaserSession).anatomyDrawing != null) {
      type = (widget.session as LaserSession).anatomyDrawing!.anatomyType;
    } else if (widget.session is BotoxSession && (widget.session as BotoxSession).anatomyDrawing != null) {
      type = (widget.session as BotoxSession).anatomyDrawing!.anatomyType;
    } else if (widget.session is FillerSession && (widget.session as FillerSession).anatomyDrawing != null) {
      type = (widget.session as FillerSession).anatomyDrawing!.anatomyType;
    } else if (widget.session is SkinCareSession && (widget.session as SkinCareSession).anatomyDrawing != null) {
      type = (widget.session as SkinCareSession).anatomyDrawing!.anatomyType;
    }
    
    _anatomyDrawing = widget.existingVisit?.anatomyDrawing ?? AnatomyDrawing(anatomyType: type);
  }

  @override
  void dispose() {
    _paymentUSDController.dispose();
    _notesController.dispose();
    _strokeCountController.dispose();
    _staffNameController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _selectedDate = picked);
  }

  Future<void> _pickTime(bool isStart) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: (isStart ? _startTime : _endTime) ?? TimeOfDay.now(),
    );
    if (picked != null) {
      setState(() {
        if (isStart) {
          _startTime = picked;
        } else {
          _endTime = picked;
        }
      });
    }
  }

  Future<void> _pickImages(bool isBefore) async {
    final List<XFile>? images = await _picker.pickMultiImage();
    if (images != null && images.isNotEmpty) {
      setState(() {
        if (isBefore) {
          _beforeImages.addAll(images.map((img) => img.path));
        } else {
          _afterImages.addAll(images.map((img) => img.path));
        }
      });
    }
  }

  /// Persists newly-picked images to app storage, then uploads each one to clinic-system under
  /// the parent session ([kind] `"before"`|`"after"`) so it's visible from other devices too —
  /// a path already saved locally, or already a server URL from a previous save, is left as-is.
  Future<List<String>> _persistImages(List<String> paths, String kind) async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/cosmetic_images');
    if (!await dir.exists()) await dir.create(recursive: true);

    final List<String> savedPaths = [];
    for (var path in paths) {
      if (ClinicSystemApiService.isRemoteFileRef(path) || path.contains('cosmetic_images')) {
        savedPaths.add(path); // Already persisted/uploaded
        continue;
      }
      final file = File(path);
      final fileName = '${DateTime.now().millisecondsSinceEpoch}_${p.basename(path)}';
      final savedFile = await file.copy('${dir.path}/$fileName');
      final url = await widget.provider.uploadSessionImage(widget.session.id, kind, savedFile);
      savedPaths.add(url ?? savedFile.path);
    }
    return savedPaths;
  }

  Future<File?> _cropImage(File imageFile) async {
    final croppedFile = await ImageCropper().cropImage(
      sourcePath: imageFile.path,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: Provider.of<L10nProvider>(context, listen: false).translate('edit_photo'),
          toolbarColor: Colors.teal,
          toolbarWidgetColor: Colors.white,
          initAspectRatio: CropAspectRatioPreset.original,
          lockAspectRatio: false,
          aspectRatioPresets: [
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.square,
            CropAspectRatioPreset.ratio3x2,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio16x9
          ],
        ),
        IOSUiSettings(
          title: Provider.of<L10nProvider>(context, listen: false).translate('edit_photo'),
          aspectRatioPresets: [
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.square,
            CropAspectRatioPreset.ratio3x2,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio16x9
          ],
        ),
      ],
    );
    return croppedFile != null ? File(croppedFile.path) : null;
  }

  void _showImagePreview(String path, Function(String?) onUpdate) {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setStatePreview) {
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.all(12),
            child: Stack(
              alignment: Alignment.center,
              children: [
                InteractiveViewer(
                  child: _visitImage(path),
                ),
                Positioned(
                  top: 10,
                  right: 10,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.crop_rotate, color: Colors.white, size: 30),
                        style: IconButton.styleFrom(backgroundColor: Colors.black54),
                        onPressed: () async {
                          final cropped = await _cropImage(File(path));
                          if (cropped != null) {
                            onUpdate(cropped.path);
                            // Update local preview state if needed, or close and reopen?
                            // Simple way: close dialog and let parent update
                            Navigator.pop(ctx);
                          }
                        },
                      ),
                      const SizedBox(width: 12),
                      IconButton(
                        icon: const Icon(Icons.delete, color: Colors.red, size: 30),
                        style: IconButton.styleFrom(backgroundColor: Colors.white),
                        onPressed: () {
                          onUpdate(null); // Signal delete
                          Navigator.pop(ctx);
                        },
                      ),
                      const SizedBox(width: 12),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white, size: 30),
                        style: IconButton.styleFrom(backgroundColor: Colors.black54),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final double maxPayment = widget.session.remainingUSD + (widget.existingVisit?.paymentUSD ?? 0);

    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        left: 24,
        right: 24,
        top: 24,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.existingVisit == null 
                  ? Provider.of<L10nProvider>(context).translate('add_visit_to').replaceFirst('{type}', widget.session.type.name.toUpperCase())
                  : Provider.of<L10nProvider>(context).translate('edit_visit_title'),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.teal),
              ),
              const SizedBox(height: 20),

              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: _pickDate,
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: Provider.of<L10nProvider>(context).translate('visit_date_label'),
                          prefixIcon: const Icon(Icons.calendar_today),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(_selectedDate.toString().split(' ')[0]),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              
              TextFormField(
                controller: _paymentUSDController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: Provider.of<L10nProvider>(context).translate('payment_usd_label'),
                  prefixIcon: const Icon(Icons.money),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  helperText: '${Provider.of<L10nProvider>(context).translate("max_available").replaceFirst("{amount}", maxPayment.toStringAsFixed(1))}',
                  helperStyle: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) return null;
                  final p = double.tryParse(value);
                  if (p == null) return Provider.of<L10nProvider>(context, listen: false).translate('invalid_number');
                  if (p > maxPayment) return Provider.of<L10nProvider>(context, listen: false).translate('excess_payment').replaceFirst('{amount}', maxPayment.toStringAsFixed(1));
                  if (p < 0) return Provider.of<L10nProvider>(context, listen: false).translate('negative_not_allowed');
                  return null;
                },
              ),
              const SizedBox(height: 16),
              
              if (widget.session is LaserSession) ...[
                TextFormField(
                  controller: _strokeCountController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: Provider.of<L10nProvider>(context).translate('stroke_count_label'),
                    prefixIcon: const Icon(Icons.bolt),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    helperText: Provider.of<L10nProvider>(context).translate('max_allowed_for').replaceFirst('{machine}', (widget.session as LaserSession).machine).replaceFirst('{val}', widget.provider.getMaxStrokes((widget.session as LaserSession).machine).toString()),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) return null;
                    final s = int.tryParse(value);
                    if (s == null) return 'Invalid number';
                    final max = widget.provider.getMaxStrokes((widget.session as LaserSession).machine);
                    if (max > 0 && s > max) return Provider.of<L10nProvider>(context, listen: false).translate('exceeds_limit').replaceFirst('{val}', max.toString());
                    return null;
                  },
                ),
                const SizedBox(height: 16),
              ],

              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _pickTime(true),
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: Provider.of<L10nProvider>(context).translate('start_time_label'),
                          prefixIcon: const Icon(Icons.access_time),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(_startTime?.format(context) ?? Provider.of<L10nProvider>(context).translate('select_label')),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: () => _pickTime(false),
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: Provider.of<L10nProvider>(context).translate('end_time_label'),
                          prefixIcon: const Icon(Icons.access_time_filled),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(_endTime?.format(context) ?? Provider.of<L10nProvider>(context).translate('select_label')),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              Consumer<PermissionProvider>(
                builder: (context, permission, child) {
                  final staffUsers = permission.users.where((u) => 
                    u.defaultRole != UserRole.admin && u.defaultRole != UserRole.doctor
                  ).toList();
                  
                  return DropdownButtonFormField<String>(
                    value: _selectedStaffId,
                    decoration: InputDecoration(
                      labelText: Provider.of<L10nProvider>(context).translate('select_staff_label'),
                      prefixIcon: const Icon(Icons.person_search),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: [
                      DropdownMenuItem(value: null, child: Text(Provider.of<L10nProvider>(context).translate('no_staff_assigned'))),
                      ...staffUsers.map((u) => DropdownMenuItem(
                        value: u.id,
                        child: Text(u.username),
                      )),
                    ],
                    onChanged: (val) {
                      setState(() {
                        _selectedStaffId = val;
                        if (val != null) {
                          _staffNameController.text = staffUsers.firstWhere((u) => u.id == val).username;
                        } else {
                          _staffNameController.text = '';
                        }
                      });
                    },
                  );
                },
              ),
              const SizedBox(height: 16),

              Text(Provider.of<L10nProvider>(context).translate('treatment_images_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal)),
              const SizedBox(height: 8),
              _buildImageSection(Provider.of<L10nProvider>(context).translate('before_label'), _beforeImages, true),
              const SizedBox(height: 8),
              _buildImageSection(Provider.of<L10nProvider>(context).translate('after_label'), _afterImages, false),
              const SizedBox(height: 16),
              
              Text(Provider.of<L10nProvider>(context).translate('anatomical_landmarks_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal)),
              const SizedBox(height: 8),
              AnatomyMapWidget(
                selectedPoints: const [],
                sex: widget.patientSex,
                drawing: _anatomyDrawing,
                onDrawingChanged: (d) => setState(() => _anatomyDrawing = d),
                onPointsChanged: (_) {},
              ),
              
              const SizedBox(height: 16),
              TextFormField(
                controller: _notesController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: Provider.of<L10nProvider>(context).translate('visit_notes_label'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 24),
              
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: () {
                    if (_formKey.currentState!.validate()) {
                      _saveVisit();
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.teal,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                    widget.existingVisit == null 
                      ? Provider.of<L10nProvider>(context).translate('add_visit_action') 
                      : Provider.of<L10nProvider>(context).translate('update_visit_action'), 
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImageSection(String title, List<String> paths, bool isBefore) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
            IconButton(
              icon: const Icon(Icons.add_a_photo, color: Colors.teal, size: 20),
              onPressed: () => _pickImages(isBefore),
            ),
          ],
        ),
        if (paths.isEmpty)
          Text(Provider.of<L10nProvider>(context).translate('no_images_uploaded'), style: const TextStyle(fontSize: 12, color: Colors.grey, fontStyle: FontStyle.italic))
        else
          SizedBox(
            height: 80,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: paths.length,
              itemBuilder: (context, index) {
                final path = paths[index];
                return Padding(
                  padding: const EdgeInsets.only(right: 8.0),
                  child: GestureDetector(
                    onTap: () => _showImagePreview(path, (newPath) {
                      setState(() {
                         if (newPath == null) {
                           paths.removeAt(index);
                         } else {
                           paths[index] = newPath;
                         }
                      });
                    }),
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: _visitImage(path, width: 80, height: 80, fit: BoxFit.cover),
                        ),
                        // Add an overlay icon to indicate editability? 
                        // Or just clean view. User asked for "preview image to cropping".
                        // Let's keep it clean but maybe a small icon corner?
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
                            child: const Icon(Icons.zoom_in, color: Colors.white, size: 14),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Future<void> _saveVisit() async {
    final paymentUSD = double.tryParse(_paymentUSDController.text) ?? 0.0;
    final paymentIQD = paymentUSD * widget.provider.exchangeRate;

    final visit = CosmeticVisit(
      id: widget.existingVisit?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
      date: _selectedDate,
      anatomyDrawing: _anatomyDrawing,
      selectedPoints: const [],
      paymentUSD: paymentUSD,
      paymentIQD: paymentIQD,
      notes: _notesController.text,
      strokeCount: int.tryParse(_strokeCountController.text),
      startTime: _startTime,
      endTime: _endTime,
      staffName: _staffNameController.text,
      staffId: _selectedStaffId,
      beforeImagePaths: await _persistImages(_beforeImages, 'before'),
      afterImagePaths: await _persistImages(_afterImages, 'after'),
    );
    if (!mounted) return;

    if (widget.existingVisit != null) {
      widget.provider.removeVisitFromSession(widget.session.id, widget.existingVisit!.id);
    }
    
    widget.provider.addVisitToSession(widget.session.id, visit);
    Navigator.pop(context);
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(Provider.of<L10nProvider>(context, listen: false).translate('visit_saved_successfully').replaceFirst('{action}', widget.existingVisit == null ? Provider.of<L10nProvider>(context, listen: false).translate('created') : Provider.of<L10nProvider>(context, listen: false).translate('updated'))),
        backgroundColor: Colors.green,
      ),
    );
  }
}
