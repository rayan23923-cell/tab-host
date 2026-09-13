import 'package:flutter/material.dart';
import '../../models/cosmetic_service.dart';
import '../../models/drawing_stroke.dart';
import '../../providers/cosmetic_provider.dart';
import '../../services/clinic_system_api_service.dart';
import 'face_map_widget.dart';
import 'anatomy_map_widget.dart';
import 'cosmetic_settings_widgets.dart';
import 'package:provider/provider.dart';
import '../../providers/l10n_provider.dart';
import '../../providers/cost_provider.dart';
import '../../models/cost.dart';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import '../../screens/image_comparison_screen.dart';
import '../qr_scanner_dialog.dart';

/// Renders a before/after photo whether [path] is still only on local device storage or has
/// been uploaded to clinic-system — mirrors `_patientFileImage` in patient_details_screen.dart.
Widget _sessionImage(String path, {double? width, double? height, BoxFit? fit}) {
  if (ClinicSystemApiService.isRemoteFileRef(path)) {
    final api = ClinicSystemApiService();
    return Image.network(api.absoluteFileUrl(path), width: width, height: height, fit: fit, headers: api.fileAuthHeaders);
  }
  return Image.file(File(path), width: width, height: height, fit: fit);
}

class CosmeticSessionSheet extends StatefulWidget {
  final CosmeticServiceType type;
  final CosmeticProvider provider;
  final String patientId;
  final String patientSex;
  final CosmeticSession? existingSession;

  const CosmeticSessionSheet({
    super.key, 
    required this.type, 
    required this.provider,
    required this.patientId,
    this.patientSex = 'female',
    this.existingSession,
  });

  @override
  State<CosmeticSessionSheet> createState() => _CosmeticSessionSheetState();
}

class _CosmeticSessionSheetState extends State<CosmeticSessionSheet> {
  final _formKey = GlobalKey<FormState>();
  final _priceUSDController = TextEditingController();
  final _notesController = TextEditingController();
  
  // Laser fields
  String _selectedArea = 'Full Body';
  String _selectedMachine = 'Candela';
  double _fluence = 10.0;
  double _pulseDuration = 10.0;
  double _spotSize = 10.0;
  final String _pulseType = 'Alexandrite';
  final _maxStrokesController = TextEditingController();
  final _deviceSettingsController = TextEditingController();
  String? _selectedRoom;
  String? _selectedWavelength;
  List<double> _availableSpotSizes = [10.0, 15.0, 20.0];
  List<String> _availableWavelengths = [];
  
  // Botox fields
  String _botoxBrand = 'Allergan';
  final Map<String, int> _botoxAreas = {};
  final _unitController = TextEditingController();
  String _selectedBotoxArea = 'Forehead';
  
  // Filler fields
  double _fillerVolume = 1.0;
  String _fillerBrand = 'Juvederm';
  final _batchController = TextEditingController();
  List<String> _injectionPoints = [];
  
  // Skin Care fields
  String _treatmentType = 'Hydrafacial';
  String? _cocktail;

  // Image fields
  List<String> _beforeImages = [];
  List<String> _afterImages = [];
  final ImagePicker _picker = ImagePicker();

  // No InFiller fields anymore
  
  // Anatomy Drawing
  late AnatomyDrawing _anatomyDrawing;

  @override
  void initState() {
    super.initState();
    if (widget.existingSession != null) {
      final s = widget.existingSession!;
      _priceUSDController.text = s.priceUSD.toString();
      _notesController.text = s.notes ?? '';
      
      if (s is LaserSession) {
        _selectedArea = s.area;
        _selectedMachine = s.machine;
        _fluence = s.fluence;
        _pulseDuration = s.pulseDuration;
        _spotSize = s.spotSize;
        _maxStrokesController.text = s.maxStrokes.toString();
        _deviceSettingsController.text = s.deviceSettings ?? '';
        _anatomyDrawing = s.anatomyDrawing ?? AnatomyDrawing(anatomyType: AnatomyType.face);
      } else if (s is BotoxSession) {
        _botoxBrand = s.brand;
        _botoxAreas.addAll(s.areas);
        _anatomyDrawing = s.anatomyDrawing ?? AnatomyDrawing(anatomyType: AnatomyType.face);
      } else if (s is FillerSession) {
        _fillerVolume = s.volume;
        _fillerBrand = s.brand;
        _batchController.text = s.batchNumber;
        _injectionPoints = List.from(s.injectionPoints);
        _anatomyDrawing = s.anatomyDrawing ?? AnatomyDrawing(anatomyType: AnatomyType.face);
      } else if (s is SkinCareSession) {
        _treatmentType = s.treatmentType;
        _cocktail = s.cocktail;
        _treatmentType = s.treatmentType;
        _cocktail = s.cocktail;
        _anatomyDrawing = AnatomyDrawing(anatomyType: AnatomyType.face);
      }
      _beforeImages = List.from(s.beforeImagePaths);
      _afterImages = List.from(s.afterImagePaths);
    } else {
      // Set defaults from provider for new sessions
      _botoxBrand = widget.provider.botoxBrands.isNotEmpty ? widget.provider.botoxBrands.first : 'Allergan';
      _fillerBrand = widget.provider.fillerBrands.isNotEmpty ? widget.provider.fillerBrands.first : 'Juvederm';
      _treatmentType = widget.provider.skinCareTreatments.isNotEmpty ? widget.provider.skinCareTreatments.first : 'Hydrafacial';
      _anatomyDrawing = AnatomyDrawing(anatomyType: AnatomyType.face);
      
      if (widget.type == CosmeticServiceType.laser) {
        _loadLaserDefaults();
      }
    }
  }

  void _loadLaserDefaults() {
    final defaults = widget.provider.getPatientLaserSettings(widget.patientId, _selectedMachine);
    if (defaults != null) {
      setState(() {
        _fluence = defaults['fluence'] ?? 10.0;
        _pulseDuration = defaults['pulseDuration'] ?? 10.0;
        _spotSize = defaults['spotSize'] ?? 10.0;
        _selectedWavelength = defaults['wavelength'] as String?;
        final machineData = widget.provider.allMachineSettings[_selectedMachine];
        if (machineData != null) {
          _maxStrokesController.text = machineData.maxStrokes.toString();
          _availableSpotSizes = machineData.supportedSpotSizes;
          _availableWavelengths = machineData.wavelengths;
          _selectedRoom ??= machineData.defaultRoom;
          
          if (_selectedWavelength == null || !_availableWavelengths.contains(_selectedWavelength)) {
            _selectedWavelength = _availableWavelengths.isNotEmpty ? _availableWavelengths.first : null;
          }
          if (!_availableSpotSizes.contains(_spotSize)) {
            _spotSize = _availableSpotSizes.isNotEmpty ? _availableSpotSizes.first : 10.0;
          }
        }
      });
    } else {
      setState(() {
        final machineData = widget.provider.allMachineSettings[_selectedMachine];
        if (machineData != null) {
          _maxStrokesController.text = machineData.maxStrokes.toString();
          _availableSpotSizes = machineData.supportedSpotSizes;
          _availableWavelengths = machineData.wavelengths;
          _selectedRoom ??= machineData.defaultRoom;
          _selectedWavelength ??= _availableWavelengths.isNotEmpty ? _availableWavelengths.first : null;
        }
      });
    }
  }

  @override
  void dispose() {
    _priceUSDController.dispose();
    _notesController.dispose();
    _batchController.dispose();
    _unitController.dispose();
    _maxStrokesController.dispose();
    _deviceSettingsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = Provider.of<L10nProvider>(context);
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
              Row(
                children: [
                  Icon(_getServiceIcon(), color: Colors.teal, size: 28),
                  const SizedBox(width: 12),
                  Text(
                    widget.existingSession != null 
                        ? l10n.translate('edit_cosmetic_session').replaceFirst('{type}', widget.type.name.toUpperCase()) 
                        : l10n.translate('new_cosmetic_session').replaceFirst('{type}', widget.type.name.toUpperCase()),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              
              // Common fields
              TextFormField(
                controller: _priceUSDController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: l10n.translate('price_usd_label'),
                  prefixIcon: const Icon(Icons.attach_money),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  helperText: l10n.translate('iqd_equivalent').replaceFirst('{amount}', _calculateIQD()),
                ),
                validator: (v) => v == null || v.isEmpty ? l10n.translate('required_field') : null,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              
              // Type-specific fields
              ..._buildTypeSpecificFields(l10n),
              
              const SizedBox(height: 16),
              TextFormField(
                controller: _notesController,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: l10n.translate('notes_optional'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 24),

              // Image Sections
              _buildImageSection(l10n, 'Before', _beforeImages),
              const SizedBox(height: 16),
              _buildImageSection(l10n, 'After', _afterImages),
              
              if (_beforeImages.isNotEmpty && _afterImages.isNotEmpty) ...[
                const SizedBox(height: 16),
                Center(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => ImageComparisonScreen(
                        beforeImagePath: _beforeImages.last,
                        afterImagePath: _afterImages.last,
                      )));
                    },
                    icon: const Icon(Icons.compare),
                    label: const Text('Compare Before/After'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.indigo,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: _saveSession,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.teal,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                    widget.existingSession != null ? l10n.translate('update_session_btn') : l10n.translate('create_session_btn'), 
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

  List<Widget> _buildTypeSpecificFields(L10nProvider l10n) {
    switch (widget.type) {
      case CosmeticServiceType.laser:
        return [
          DropdownButtonFormField<String>(
            value: _selectedArea,
            decoration: InputDecoration(
              labelText: l10n.translate('area_label'),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            items: ['Full Body', 'Face', 'Bikini', 'Beard'].map((a) => DropdownMenuItem(value: a, child: Text(a))).toList(),
            onChanged: (v) {
              setState(() {
                _selectedArea = v!;
                // Update anatomy type based on area
                final newType = (v == 'Face' || v == 'Beard') ? AnatomyType.face : AnatomyType.fullBody;
                if (_anatomyDrawing.anatomyType != newType) {
                  _anatomyDrawing = _anatomyDrawing.copyWith(anatomyType: newType);
                }
              });
            },
          ),
          const SizedBox(height: 16),
          Consumer<CosmeticProvider>(
            builder: (context, provider, child) {
              final machines = provider.allMachineSettings.values.toList();
              // Sort to keep order consistent
              machines.sort((a, b) => a.name.compareTo(b.name));
              
              return DropdownButtonFormField<String>(
                value: machines.any((m) => m.name == _selectedMachine) ? _selectedMachine : null,
                decoration: InputDecoration(
                  labelText: l10n.translate('machine_label'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                items: machines.map((m) {
                  final isUnavailable = m.status != MachineStatus.active;
                  return DropdownMenuItem(
                    value: m.name,
                    enabled: !isUnavailable,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(m.name, style: TextStyle(color: isUnavailable ? Colors.grey : null)),
                        if (isUnavailable)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: m.status == MachineStatus.maintenance ? Colors.orange : Colors.red,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              l10n.translate('status_${m.status.name}').toUpperCase(),
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                            ),
                          ),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (v) {
                  if (v != null) {
                    setState(() => _selectedMachine = v);
                    if (widget.existingSession == null) {
                      _loadLaserDefaults();
                    }
                  }
                },
                validator: (v) {
                  if (v == null) return 'Please select a machine';
                  final machine = provider.allMachineSettings[v];
                  if (machine != null && machine.status != MachineStatus.active) {
                    return l10n.translate('machine_unavailable_error').replaceFirst('{status}', l10n.translate('status_${machine.status.name}'));
                  }
                  return null;
                },
              );
            },
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (_availableWavelengths.isNotEmpty)
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedWavelength,
                    decoration: InputDecoration(
                      labelText: l10n.translate('wavelength_label'),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: _availableWavelengths.map((w) => DropdownMenuItem(value: w, child: Text(w))).toList(),
                    onChanged: (v) => setState(() => _selectedWavelength = v),
                  ),
                ),
              if (_availableWavelengths.isNotEmpty) const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<double>(
                  value: _availableSpotSizes.contains(_spotSize) ? _spotSize : (_availableSpotSizes.isNotEmpty ? _availableSpotSizes.first : null),
                  decoration: InputDecoration(
                    labelText: l10n.translate('spot_size_label').split(':')[0],
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: _availableSpotSizes.map((s) => DropdownMenuItem(value: s, child: Text('${s}mm'))).toList(),
                  onChanged: (v) => setState(() => _spotSize = v ?? 10.0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(l10n.translate('fluence_label').replaceFirst('{val}', _fluence.toStringAsFixed(1))),
              ),
              Expanded(
                flex: 2,
                child: Slider(
                  value: _fluence,
                  min: 5,
                  max: 40,
                  divisions: 70,
                  onChanged: (v) => setState(() => _fluence = v),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Text(l10n.translate('duration_label').replaceFirst('{val}', _pulseDuration.toStringAsFixed(1))),
              ),
              Expanded(
                flex: 2,
                child: Slider(
                  value: _pulseDuration,
                  min: 1,
                  max: 100,
                  divisions: 99,
                  onChanged: (v) => setState(() => _pulseDuration = v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _maxStrokesController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: l10n.translate('max_strokes_label'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: TextFormField(
                  controller: _deviceSettingsController,
                  decoration: InputDecoration(
                    labelText: l10n.translate('device_settings_label'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(l10n.translate('treatment_areas_mapping'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal)),
          const SizedBox(height: 8),
          AnatomyMapWidget(
            selectedPoints: const [],
            sex: widget.patientSex,
            drawing: _anatomyDrawing,
            onDrawingChanged: (d) => setState(() => _anatomyDrawing = d),
            onPointsChanged: (_) {},
          ),
        ];
      
      case CosmeticServiceType.botox:
        return [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _botoxBrand,
                  decoration: InputDecoration(
                    labelText: l10n.translate('brand_label'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: widget.provider.botoxBrands.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
                  onChanged: (v) => setState(() => _botoxBrand = v!),
                ),
              ),
              IconButton(onPressed: () => _openServiceSettings(context), icon: const Icon(Icons.settings, size: 20)),
            ],
          ),
          const SizedBox(height: 16),
          Text(l10n.translate('treatment_areas_mapping'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal)),
          const SizedBox(height: 8),
          AnatomyMapWidget(
            selectedPoints: const [],
            sex: widget.patientSex,
            drawing: _anatomyDrawing,
            onDrawingChanged: (d) => setState(() => _anatomyDrawing = d),
            onPointsChanged: (_) {},
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 8),
          Text(l10n.translate('units_per_area'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  value: _selectedBotoxArea,
                  decoration: InputDecoration(
                    labelText: l10n.translate('area_name'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: ['forehead', 'glabella', 'crows_feet', 'bunny_lines', 'masseter', 'gummy_smile', 'lip_flip', 'marionette', 'neck_bands'].map((a) => DropdownMenuItem(value: a, child: Text(l10n.translate(a)))).toList(),
                  onChanged: (v) => setState(() => _selectedBotoxArea = v!),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  controller: _unitController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: l10n.translate('units'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle, color: Colors.teal),
                onPressed: () {
                  if (_unitController.text.isNotEmpty) {
                    setState(() {
                      _botoxAreas[_selectedBotoxArea] = int.parse(_unitController.text);
                      _unitController.clear();
                    });
                  }
                },
              ),
            ],
          ),
          if (_botoxAreas.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: _botoxAreas.entries.map((e) => Chip(
                label: Text('${l10n.translate(e.key)}: ${e.value}'),
                onDeleted: () => setState(() => _botoxAreas.remove(e.key)),
                backgroundColor: Colors.teal.shade50,
                deleteIconColor: Colors.red,
              )).toList(),
            ),
          ],
        ];
      
      case CosmeticServiceType.filler:
        return [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<double>(
                  value: _fillerVolume,
                  decoration: InputDecoration(
                    labelText: l10n.translate('volume_label'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: [0.5, 1.0, 1.5, 2.0].map((v) => DropdownMenuItem(value: v, child: Text(l10n.translate('unit_ml').replaceFirst('{val}', v.toString())))).toList(),
                  onChanged: (v) => setState(() => _fillerVolume = v!),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _fillerBrand,
                  decoration: InputDecoration(
                    labelText: 'Brand',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: widget.provider.fillerBrands.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
                  onChanged: (v) => setState(() => _fillerBrand = v!),
                ),
              ),
              IconButton(onPressed: () => _openServiceSettings(context), icon: const Icon(Icons.settings, size: 20)),
            ],
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _batchController,
            decoration: InputDecoration(
              labelText: l10n.translate('batch_number_label'),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              suffixIcon: IconButton(
                icon: const Icon(Icons.qr_code_scanner),
                onPressed: () async {
                  final code = await showDialog<String>(
                    context: context,
                    builder: (context) => const QRScannerDialog(),
                  );
                  if (code != null) {
                    setState(() => _batchController.text = code);
                  }
                },
              ),
            ),
            validator: (v) => v == null || v.isEmpty ? l10n.translate('required_legal_compliance') : null,
          ),
          const SizedBox(height: 16),
          Text(l10n.translate('injection_points_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal)),
          const SizedBox(height: 8),
          AnatomyMapWidget(
            selectedPoints: _injectionPoints,
            sex: widget.patientSex,
            drawing: _anatomyDrawing,
            onDrawingChanged: (d) => setState(() => _anatomyDrawing = d),
            onPointsChanged: (points) => setState(() => _injectionPoints = points),
          ),
        ];

      
      case CosmeticServiceType.skinCare:
        return [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _treatmentType,
                  decoration: InputDecoration(
                    labelText: l10n.translate('treatment_type_label'),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  items: widget.provider.skinCareTreatments.map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
                  onChanged: (v) => setState(() => _treatmentType = v!),
                ),
              ),
              IconButton(onPressed: () => _openServiceSettings(context), icon: const Icon(Icons.settings, size: 20)),
            ],
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            value: _cocktail ?? 'None',
            decoration: InputDecoration(
              labelText: l10n.translate('cocktail_serums_label'),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            items: ['None', ...widget.provider.skinCareSerums].map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
            onChanged: (v) => setState(() => _cocktail = v == 'None' ? null : v),
          ),
          const SizedBox(height: 16),
          Text(l10n.translate('treatment_areas_mapping'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.teal)),
          const SizedBox(height: 8),
          AnatomyMapWidget(
            selectedPoints: _injectionPoints, // Using shared point list
            sex: widget.patientSex,
            drawing: _anatomyDrawing,
            onDrawingChanged: (d) => setState(() => _anatomyDrawing = d),
            onPointsChanged: (points) => setState(() => _injectionPoints = points),
          ),
        ];
    }
  }

  Widget _buildImageSection(L10nProvider l10n, String title, List<String> images) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('$title Images', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            TextButton.icon(
              onPressed: () async {
                final XFile? image = await _picker.pickImage(source: ImageSource.camera);
                if (image != null) {
                  setState(() {
                    images.add(image.path);
                  });
                }
              },
              icon: const Icon(Icons.add_a_photo, size: 16),
              label: const Text('Add Photo'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (images.isEmpty)
          Container(
            height: 80,
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.grey[100],
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.grey[300]!),
            ),
            child: const Center(child: Text('No images added', style: TextStyle(color: Colors.grey))),
          )
        else
          SizedBox(
            height: 100,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: images.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                return Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: _sessionImage(images[index], width: 100, height: 100, fit: BoxFit.cover),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: GestureDetector(
                        onTap: () => setState(() => images.removeAt(index)),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close, size: 14, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }

  IconData _getServiceIcon() {
    switch (widget.type) {
      case CosmeticServiceType.laser: return Icons.bolt;
      case CosmeticServiceType.botox: return Icons.face;
      case CosmeticServiceType.filler: return Icons.opacity;
      case CosmeticServiceType.skinCare: return Icons.auto_awesome;
    }
  }

  String _calculateIQD() {
    final usd = double.tryParse(_priceUSDController.text) ?? 0;
    final iqd = usd * widget.provider.exchangeRate;
    return iqd.toStringAsFixed(0);
  }

  Future<void> _saveSession() async {
    final l10n = Provider.of<L10nProvider>(context, listen: false);
    if (!_formKey.currentState!.validate()) return;
    
    final priceUSD = double.parse(_priceUSDController.text);
    final priceIQD = priceUSD * widget.provider.exchangeRate;
    
    CosmeticSession session;
    
    switch (widget.type) {
      case CosmeticServiceType.laser:
        session = LaserSession(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          patientId: widget.patientId,
          date: DateTime.now(),
          priceIQD: priceIQD,
          priceUSD: priceUSD,
          doctorId: 'current_doctor',
          notes: _notesController.text,
          area: _selectedArea,
          machine: _selectedMachine,
          fluence: _fluence,
          pulseDuration: _pulseDuration,
          spotSize: _spotSize,
          pulseType: _pulseType,
          maxStrokes: int.tryParse(_maxStrokesController.text) ?? 0,
          deviceSettings: _deviceSettingsController.text,
          room: _selectedRoom,
          wavelength: _selectedWavelength,
          anatomyDrawing: _anatomyDrawing,
          injectionPoints: const [],
          visits: widget.existingSession?.visits,
          beforeImagePaths: _beforeImages,
          afterImagePaths: _afterImages,
        );
        // Save patient-specific defaults
        widget.provider.updatePatientLaserSettings(widget.patientId, _selectedMachine, {
          'fluence': _fluence,
          'pulseDuration': _pulseDuration,
          'spotSize': _spotSize,
          'wavelength': _selectedWavelength,
        });
        break;
      
      case CosmeticServiceType.botox:
        session = BotoxSession(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          patientId: widget.patientId,
          date: DateTime.now(),
          priceIQD: priceIQD,
          priceUSD: priceUSD,
          doctorId: 'current_doctor',
          notes: _notesController.text,
          brand: _botoxBrand,
          areas: Map<String, int>.from(_botoxAreas),
          anatomyDrawing: _anatomyDrawing,
          visits: widget.existingSession?.visits,
          beforeImagePaths: _beforeImages,
          afterImagePaths: _afterImages,
        );
        break;
      
      case CosmeticServiceType.filler:
        session = FillerSession(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          patientId: widget.patientId,
          date: DateTime.now(),
          priceIQD: priceIQD,
          priceUSD: priceUSD,
          doctorId: 'current_doctor',
          notes: _notesController.text,
          volume: _fillerVolume,
          batchNumber: _batchController.text,
          injectionPoints: List<String>.from(_injectionPoints),
          brand: _fillerBrand,
          anatomyDrawing: _anatomyDrawing,
          visits: widget.existingSession?.visits,
          beforeImagePaths: _beforeImages,
          afterImagePaths: _afterImages,
        );
        break;

      
      case CosmeticServiceType.skinCare:
        session = SkinCareSession(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          patientId: widget.patientId,
          date: DateTime.now(),
          priceIQD: priceIQD,
          priceUSD: priceUSD,
          doctorId: 'current_doctor',
          notes: _notesController.text,
          treatmentType: _treatmentType,
          cocktail: _cocktail,
          anatomyDrawing: _anatomyDrawing,
          injectionPoints: List<String>.from(_injectionPoints),
          visits: widget.existingSession?.visits,
          beforeImagePaths: _beforeImages,
          afterImagePaths: _afterImages,
        );
        break;
    }
    
    if (widget.existingSession != null) {
      session = _reconstructSession(session, id: widget.existingSession!.id);
    }

    // Any freshly-picked before/after photo is still a local device path — upload it now that
    // the session's final id is settled, so it's visible from other devices too.
    final uploadedBefore = await _uploadPickedImages(session.id, 'before', session.beforeImagePaths);
    final uploadedAfter = await _uploadPickedImages(session.id, 'after', session.afterImagePaths);
    session = _reconstructSession(session, beforeImagePaths: uploadedBefore, afterImagePaths: uploadedAfter);
    if (!mounted) return;

    if (widget.existingSession != null) {
      widget.provider.updateSession(session);
    } else {
      widget.provider.addSession(session);

      // Auto-create Cost record for new sessions
      if (priceUSD > 0) {
        context.read<CostProvider>().addCost(Cost(
          id: DateTime.now().millisecondsSinceEpoch.toString() + "_cos",
          patientId: widget.patientId,
          serviceName: "Cosmetic: ${widget.type.name.toUpperCase()}",
          totalAmount: priceUSD, // Using USD as the primary cost unit here
          paidAmount: priceUSD, // Usually paid immediately in cosmetic
          date: DateTime.now(),
          department: 'Cosmetic',
          doctorId: 'current_doctor',
          isDevice: widget.type == CosmeticServiceType.laser,
          isMaterial: widget.type != CosmeticServiceType.laser,
        ));
      }
    }

    Navigator.pop(context);
    
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.translate('session_saved_successfully').replaceFirst('{type}', widget.type.name.toUpperCase()).replaceFirst('{action}', widget.existingSession != null ? l10n.translate('updated') : l10n.translate('created'))),
        backgroundColor: Colors.green,
      ),
    );
  }

  /// Rebuilds [s] as the same concrete subtype with [id]/[beforeImagePaths]/[afterImagePaths]
  /// swapped in where given (every other field carried over unchanged) — used both to restore
  /// an edited session's original id, and to promote just-uploaded images' local paths to their
  /// server URLs once `uploadSessionImage` returns (see `_uploadPickedImages`).
  CosmeticSession _reconstructSession(
    CosmeticSession s, {
    String? id,
    List<String>? beforeImagePaths,
    List<String>? afterImagePaths,
  }) {
    final newId = id ?? s.id;
    final before = beforeImagePaths ?? s.beforeImagePaths;
    final after = afterImagePaths ?? s.afterImagePaths;
    if (s is LaserSession) {
      return LaserSession(
        id: newId, patientId: s.patientId, date: s.date, priceIQD: s.priceIQD, priceUSD: s.priceUSD,
        doctorId: s.doctorId, notes: s.notes, area: s.area, machine: s.machine, fluence: s.fluence,
        pulseDuration: s.pulseDuration, spotSize: s.spotSize,
        pulseType: s.pulseType, isPackageSession: s.isPackageSession,
        maxStrokes: s.maxStrokes, deviceSettings: s.deviceSettings,
        room: s.room, wavelength: s.wavelength,
        anatomyDrawing: s.anatomyDrawing, injectionPoints: s.injectionPoints,
        visits: s.visits, paidIQD: s.paidIQD, paidUSD: s.paidUSD,
        beforeImagePaths: before, afterImagePaths: after,
      );
    } else if (s is BotoxSession) {
      return BotoxSession(
        id: newId, patientId: s.patientId, date: s.date, priceIQD: s.priceIQD, priceUSD: s.priceUSD,
        doctorId: s.doctorId, notes: s.notes, brand: s.brand, areas: s.areas,
        isRetouch: s.isRetouch, originalSessionId: s.originalSessionId, anatomyDrawing: s.anatomyDrawing,
        visits: s.visits, paidIQD: s.paidIQD, paidUSD: s.paidUSD,
        beforeImagePaths: before, afterImagePaths: after,
      );
    } else if (s is FillerSession) {
      return FillerSession(
        id: newId, patientId: s.patientId, date: s.date, priceIQD: s.priceIQD, priceUSD: s.priceUSD,
        doctorId: s.doctorId, notes: s.notes, volume: s.volume, batchNumber: s.batchNumber,
        injectionPoints: s.injectionPoints, brand: s.brand, anatomyDrawing: s.anatomyDrawing,
        visits: s.visits, paidIQD: s.paidIQD, paidUSD: s.paidUSD,
        beforeImagePaths: before, afterImagePaths: after,
      );
    } else {
      return SkinCareSession(
        id: newId, patientId: s.patientId, date: s.date, priceIQD: s.priceIQD, priceUSD: s.priceUSD,
        doctorId: s.doctorId, notes: s.notes, treatmentType: (s as SkinCareSession).treatmentType,
        cocktail: s.cocktail, isPackageSession: s.isPackageSession,
        anatomyDrawing: s.anatomyDrawing, injectionPoints: s.injectionPoints,
        visits: s.visits, paidIQD: s.paidIQD, paidUSD: s.paidUSD,
        beforeImagePaths: before, afterImagePaths: after,
      );
    }
  }

  /// Uploads every not-yet-remote entry of [paths] (tagged [kind], `"before"`|`"after"`) to
  /// clinic-system under [sessionId], returning a same-shaped list with each successfully
  /// uploaded path replaced by the server's URL — entries that fail (offline, etc.) or are
  /// already remote are left as-is.
  Future<List<String>> _uploadPickedImages(String sessionId, String kind, List<String> paths) async {
    final result = <String>[];
    for (final path in paths) {
      if (ClinicSystemApiService.isRemoteFileRef(path)) {
        result.add(path);
        continue;
      }
      final url = await widget.provider.uploadSessionImage(sessionId, kind, File(path));
      result.add(url ?? path);
    }
    return result;
  }

  void _openServiceSettings(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => DefaultTabController(
        length: 4,
        initialIndex: widget.type.index,
        child: AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          title: const Text('Settings'),
          content: SizedBox(
            width: MediaQuery.of(context).size.width,
            height: MediaQuery.of(context).size.height * 0.6,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const TabBar(
                  isScrollable: true,
                  labelColor: Colors.teal,
                  unselectedLabelColor: Colors.grey,
                  indicatorColor: Colors.teal,
                  tabs: [
                    Tab(text: 'Laser'),
                    Tab(text: 'Botox'),
                    Tab(text: 'Filler'),
                    Tab(text: 'Skin Care'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      const LaserSettingsTab(),
                      ListSettingsTab(type: CosmeticServiceType.botox),
                      ListSettingsTab(type: CosmeticServiceType.filler),
                      ListSettingsTab(type: CosmeticServiceType.skinCare),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          ],
        ),
      ),
    ).then((_) => setState(() {})); // Refresh sheet when settings close
  }
}
