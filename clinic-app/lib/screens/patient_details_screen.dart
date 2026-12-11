import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:azo_clinic/widgets/dicom_viewer_widget.dart';
import 'package:azo_clinic/widgets/dicom_thumbnail_widget.dart';
import '../widgets/pdf_zoom_viewer_widget.dart';
import '../widgets/full_screen_text_editor.dart';
import 'package:uuid/uuid.dart';
import 'package:provider/provider.dart';
import '../utils/widget_capture.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import '../models/patient.dart';
import 'package:azo_clinic/providers/patient_provider.dart';
import 'package:azo_clinic/providers/laboratory_provider.dart';
import 'package:azo_clinic/providers/l10n_provider.dart';
import 'package:azo_clinic/providers/cost_provider.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import '../providers/message_provider.dart';
import '../models/chat_message.dart';
import '../models/cost.dart';
import 'package:intl/intl.dart';
import '../models/treatment_plan.dart';
import '../providers/service_provider.dart';
import '../models/service_item.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:image_cropper/image_cropper.dart';
import '../services/messaging_service.dart';
import '../widgets/message_compose_dialog.dart';
import '../providers/ticket_provider.dart';
import '../providers/medical_condition_provider.dart';
import '../providers/prescription_history_provider.dart';
import '../models/patient_anamnesis.dart';
import 'image_markup_screen.dart';
import '../widgets/dental_chart_widget.dart';
import '../widgets/tooth_selection_chart.dart';
import 'prescription_screen.dart';
import 'image_comparison_screen.dart';
import 'patient_report_screen.dart';
import '../models/photo_template.dart';
import '../widgets/photo_template_settings_sheet.dart';
import '../widgets/guided_capture_camera_screen.dart';
import '../widgets/anesok_live_camera_tab.dart';
import '../widgets/patient_models_tab.dart';
import 'package:url_launcher/url_launcher.dart';
import '../providers/queue_provider.dart';
import '../models/queue_item.dart';
import '../providers/xray_provider.dart';
import '../models/xray_request.dart';
import '../models/xray_type.dart';
import '../widgets/xray_selectors.dart';
import '../providers/oral_condition_provider.dart';
import '../providers/clinic_provider.dart';
import '../providers/printer_provider.dart';
import '../models/ticket_template.dart';
import '../widgets/ticket_renderer.dart';
import '../utils/number_formatter.dart';
import '../providers/cosmetic_provider.dart';
import '../widgets/cosmetic/cosmetic_session_card.dart';
import '../widgets/cosmetic/cosmetic_session_sheet.dart';
import '../models/cosmetic_service.dart';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:ui' as ui;
import '../models/oral_condition.dart';
import '../models/medical_condition.dart';
import '../models/service_rating.dart';
import '../models/follow_up.dart';
import '../models/lab_request.dart';
import '../models/lab_test.dart';
import '../utils/formatters.dart';
import '../models/ticket_template.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../utils/pdf_utils.dart';
import '../utils/speech_error_messages.dart';
import '../services/clinic_system_api_service.dart';
import '../widgets/collage_editor_screen.dart';

/// Sentinel for the Folio tab's case-label filter chip that groups guided-capture photos with
/// no case label at all, distinct from `null` (which means "All Photos", no filter).
const String _kFolioUncategorized = '__folio_uncategorized__';
const String _kFolioCollages = '__folio_collages__';

/// Renders a patient photo/radiograph whether [path] is still only on local device storage or
/// has been uploaded to clinic-system (see `PatientProvider._uploadToServer`) — the one place
/// that distinction should matter, since every other call site just has a path string.
Widget _patientFileImage(
  String path, {
  BoxFit? fit,
  double? width,
  double? height,
  Widget Function(BuildContext, Object, StackTrace?)? errorBuilder,
}) {
  if (ClinicSystemApiService.isRemoteFileRef(path)) {
    final api = ClinicSystemApiService();
    return Image.network(
      api.absoluteFileUrl(path),
      fit: fit,
      width: width,
      height: height,
      headers: api.fileAuthHeaders,
      errorBuilder: errorBuilder,
    );
  }
  if (kIsWeb) {
    // A path on another device's storage (a picture that hasn't reached the server yet) can't
    // be opened from the browser.
    return SizedBox(
      width: width,
      height: height,
      child: const ColoredBox(
        color: Color(0xFFECEFF1),
        child: Center(child: Icon(Icons.cloud_off, color: Colors.black38)),
      ),
    );
  }
  return Image.file(File(path), fit: fit, width: width, height: height, errorBuilder: errorBuilder);
}

class PatientDetailsScreen extends StatefulWidget {
  final String patientId;

  const PatientDetailsScreen({super.key, required this.patientId});

  @override
  State<PatientDetailsScreen> createState() => _PatientDetailsScreenState();
}

class _PatientDetailsScreenState extends State<PatientDetailsScreen> with TickerProviderStateMixin {
  late TabController _mainTabController;
  late TabController _innerPatientTabController;
  final _picker = ImagePicker();
  final MessagingService _messagingService = MessagingService();
  final GlobalKey _printKey = GlobalKey();
  Map<String, String>? _currentPrintData;
  
  late stt.SpeechToText _speech;
  bool _isListening = false;
  
  int _lastTabIndex = 0;
  bool _isControllerInitialized = false;
  int _currentTabCount = 0;
  final Set<String> _selectedForComparison = {};

  // Folio tab state: which case-label chip is active (null = "All Photos", _kFolioUncategorized
  // groups tagged photos with no case label), and multi-select for building a collage.
  String? _folioFilter;
  bool _folioSelectionMode = false;
  final Set<String> _folioSelected = {};

  @override
  void initState() {
    super.initState();
    _speech = stt.SpeechToText();
    // Temporary initialization, will be refined in didChangeDependencies
    _mainTabController = TabController(length: 11, vsync: this);
    _innerPatientTabController = TabController(length: 2, vsync: this);
    
    // Listen to tab changes to save status
    _mainTabController.addListener(() {
      if (!_mainTabController.indexIsChanging && _mainTabController.index < _mainTabController.length) {
         setState(() {
           _lastTabIndex = _mainTabController.index;
         });
      }
    });
  }

  // ... (keep existing _getAllowedTabs)

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final permissions = context.watch<PermissionProvider>();
    final l10n = context.read<L10nProvider>();
    final provider = context.read<PatientProvider>();
    final patient = provider.getPatientById(widget.patientId);

    if (patient != null) {
      final allowedTabs = _getAllowedTabs(permissions, l10n, patient);
      if (!_isControllerInitialized || _currentTabCount != allowedTabs.length) {
        if (_isControllerInitialized) {
          _mainTabController.dispose();
        }
        _currentTabCount = allowedTabs.length;
        _mainTabController = TabController(length: _currentTabCount, vsync: this, initialIndex: (_lastTabIndex < _currentTabCount) ? _lastTabIndex : 0);
        _isControllerInitialized = true;
        
        // Re-attach listener to new controller
        _mainTabController.addListener(() {
          if (!_mainTabController.indexIsChanging && _mainTabController.index < _mainTabController.length) {
             _lastTabIndex = _mainTabController.index;
          }
        });
      }
    }
  }
// ...

// Update the toggle button logic in build
  @override
  Widget build(BuildContext context) {
    return Consumer<PatientProvider>(
      builder: (context, provider, child) {
        final patient = provider.getPatientById(widget.patientId);
        if (patient == null) {
          final l10n = context.read<L10nProvider>();
          return Scaffold(body: Center(child: Text(l10n.translate('no_patients'))));
        }

        final l10n = context.watch<L10nProvider>();
        final permissions = context.watch<PermissionProvider>();
        final clinic = context.watch<ClinicProvider>();
        // Re-calculate allowed tabs here to ensure UI matches permissions
        final allowedTabs = _getAllowedTabs(permissions, l10n, patient);
        final isGridMode = clinic.patientViewMode == 'grid';

        // Ensure controller length matches
        if (_mainTabController.length != allowedTabs.length) {
             // This might trigger a rebuild loop if not careful, but didChangeDependencies handles it mostly.
             // Just proceed; didChangeDependencies will catch up next frame if length changed.
        }

        return Stack(
          children: [
            Scaffold(
            backgroundColor: Colors.grey[50],
            appBar: AppBar(
              backgroundColor: Colors.white,
              elevation: 0,
              centerTitle: true,
              iconTheme: const IconThemeData(color: Colors.black87),
              title: Text(
                patient.name,
                style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold),
              ),
                actions: [
                IconButton(
                  onPressed: () {
                    // Navigate to Prescription Screen with pre-filled info
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PrescriptionScreen(
                          patientId: patient.id,
                          patientName: patient.name,
                          age: patient.age.toString(),
                          sex: patient.sex,
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.receipt_long, color: Colors.indigo),
                  tooltip: l10n.translate('new_prescription'),
                ),
                IconButton(
                  icon: Icon(isGridMode ? Icons.view_list : Icons.grid_view, color: Colors.indigo),
                  onPressed: () {
                     if (isGridMode) {
                        // Switching to Tabs
                        clinic.setPatientViewMode('tabs');
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                           if (_mainTabController.index != _lastTabIndex && _lastTabIndex < _mainTabController.length) {
                               _mainTabController.animateTo(_lastTabIndex);
                           }
                        });
                     } else {
                        // Switching to Grid
                        _lastTabIndex = _mainTabController.index;
                        clinic.setPatientViewMode('grid');
                     }
                  },
                  tooltip: isGridMode ? 'Switch to Tabs' : 'Switch to Grid View',
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: Colors.black87),
                  onSelected: (value) {
                    switch (value) {
                      case 'edit':
                        _showEditPatientInfoDialog(context, patient);
                        break;
                      case 'queue':
                        _showAddToQueueDialog(context, patient);
                        break;
                      case 'share':
                        _showShareCaseDialog(context, provider, patient);
                        break;
                      case 'report':
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (context) => PatientReportScreen(patientId: widget.patientId)),
                        );
                        break;
                      case 'delete':
                        _confirmArchivePatient(context, provider);
                        break;
                    }
                  },
                  itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(
                      value: 'edit',
                      enabled: permissions.canModifyData,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [Icon(Icons.edit, color: permissions.canModifyData ? Colors.black54 : Colors.grey), const SizedBox(width: 12), Text(l10n.translate('edit_info'))],
                          ),
                          Text(l10n.translate('edit_info_desc'), style: const TextStyle(fontSize: 10, color: Colors.grey)),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'queue',
                      enabled: permissions.canModifyData,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [Icon(Icons.queue, color: permissions.canModifyData ? Colors.blue : Colors.grey), const SizedBox(width: 12), Text(l10n.translate('add_to_queue_btn'))],
                          ),
                          Text(l10n.translate('add_to_queue_desc'), style: const TextStyle(fontSize: 10, color: Colors.grey)),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'share',
                      enabled: permissions.canModifyData,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.groups, color: permissions.canModifyData ? Colors.teal : Colors.grey),
                              const SizedBox(width: 12),
                              Text(l10n.translate('share_case')),
                              if (patient.sharedWithDoctorIds.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                CircleAvatar(radius: 9, backgroundColor: Colors.teal, child: Text('${patient.sharedWithDoctorIds.length}', style: const TextStyle(fontSize: 10, color: Colors.white))),
                              ],
                            ],
                          ),
                          Text(l10n.translate('share_case_desc'), style: const TextStyle(fontSize: 10, color: Colors.grey)),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'report',
                      child: Row(
                        children: [Icon(Icons.picture_as_pdf, color: Colors.blue), SizedBox(width: 12), Text(l10n.translate('build_report'))],
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem<String>(
                      value: 'delete',
                      enabled: permissions.canModifyData,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [Icon(Icons.delete, color: permissions.canModifyData ? Colors.red : Colors.grey), const SizedBox(width: 12), Text(l10n.translate('delete_patient'))],
                          ),
                          Text(l10n.translate('delete_patient_desc'), style: const TextStyle(fontSize: 10, color: Colors.grey)),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
              bottom: isGridMode ? null : TabBar(
                controller: _mainTabController,
                isScrollable: true,
                indicatorColor: Colors.black87,
                labelColor: Colors.black87,
                unselectedLabelColor: Colors.grey,
                indicatorSize: TabBarIndicatorSize.label,
                tabs: allowedTabs.map<Tab>((t) => t['tab'] as Tab).toList(),
              ),
            ),
            body: isGridMode 
                ? _buildGridNavigation(context, allowedTabs)
                : TabBarView(
                  controller: _mainTabController,
                  children: [for (var i = 0; i < allowedTabs.length; i++) _tabView(allowedTabs[i], i)],
                ),
          ),
          if (_currentPrintData != null)
            Positioned(
              left: -1000, 
              child: Consumer<TicketProvider>(
                builder: (context, ticketProvider, child) {
                  final template = ticketProvider.getEffectiveTemplate(TicketTemplateType.treatmentPlan);
                  if (template == null) return const SizedBox.shrink();
                  
                  return RepaintBoundary(
                    key: _printKey,
                    child: TicketRenderer(
                      template: template,
                      data: _currentPrintData!,
                    ),
                  );
                },
              ),
            ),
      ],
    );
      },
    );
  }

  /// Grid view of the patient's sections: two columns of large coloured cards, the same look as
  /// the report settings screen. Tapping a card opens that section in tab view.
  Widget _buildGridNavigation(BuildContext context, List<Map<String, dynamic>> tabs) {
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.4,
      ),
      itemCount: tabs.length,
      itemBuilder: (context, index) {
        final tabInfo = tabs[index];
        final Tab tab = tabInfo['tab'] as Tab;
        final Color color = (tabInfo['color'] as Color?) ?? Theme.of(context).primaryColor;

        return Card(
          elevation: 3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: color, width: 2),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              _lastTabIndex = index;
              context.read<ClinicProvider>().setPatientViewMode('tabs');
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (_mainTabController.index != index) {
                  _mainTabController.animateTo(index);
                }
              });
            },
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: color.withOpacity(0.05),
              ),
              padding: const EdgeInsets.all(8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconTheme(
                    data: IconThemeData(size: 32, color: color),
                    child: tab.icon ?? const Icon(Icons.circle),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    tab.text ?? '',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// The "Photos" main tab: Photos, Live camera, 3D models and Guided imaging as sub-tabs, each
  /// kept to its own permission. Null when the user may see none of them.
  Map<String, dynamic>? _mediaGroupTab(PermissionProvider permissions, L10nProvider l10n, Patient patient) {
    final canPhotos = permissions.canAccess('patient_tabs_photos');
    final canStl = permissions.canAccess('patient_tabs_stl');
    final subTabs = <_MediaSubTab>[
      if (canPhotos)
        _MediaSubTab(
          Tab(icon: const Icon(Icons.photo_library), text: l10n.translate('photos')),
          (_) => _buildPhotosTab(context, patient),
        ),
      if (canPhotos)
        // Live view of the WiFi camera through its own protocol (services/anesok_camera), no vendor
        // app needed. Captures go straight into this patient's photos. `active` is true only while
        // this sub-tab is on screen, so the camera socket and the camera's physical button are only
        // live while the doctor is looking at it.
        _MediaSubTab(
          Tab(icon: const Icon(Icons.videocam), text: l10n.translate('tab_live_camera')),
          (active) => AnesokLiveCameraTab(patientId: patient.id, active: active),
        ),
      if (canStl)
        // STL scans (intraoral scanner / lab): stored in the patient record, viewed in 3D.
        _MediaSubTab(
          Tab(icon: const Icon(Icons.view_in_ar_outlined), text: l10n.translate('tab_models_3d')),
          (_) => PatientModelsTab(patientId: patient.id),
        ),
      if (canPhotos)
        // Same permission as Photos: a guided way to capture the same kind of patient photo.
        _MediaSubTab(
          Tab(icon: const Icon(Icons.face_retouching_natural_outlined), text: l10n.translate('tab_folio')),
          (_) => _buildFolioTab(context, patient),
        ),
    ];
    if (subTabs.isEmpty) return null;
    return {
      'permission': null,
      'tab': Tab(icon: const Icon(Icons.photo_library), text: l10n.translate('photos')),
      'color': Colors.indigo,
      'view': KeepAliveWrapper(child: _MediaGroupView(subTabs: subTabs, active: true)),
      'activeView': (bool active) => _MediaGroupView(subTabs: subTabs, active: active),
    };
  }

  List<Map<String, dynamic>> _getAllowedTabs(PermissionProvider permissions, L10nProvider l10n, Patient patient) {
    final List<Map<String, dynamic>?> allTabs = [
      {
        'permission': 'patient_tabs_basic',
        'tab': Tab(icon: const Icon(Icons.person), text: l10n.translate('basic_info')),
        'color': Colors.blue,
        'view': KeepAliveWrapper(child: _buildPatientInfoSubTabs(patient)),
      },
      {
        'permission': 'patient_tabs_anamnesis',
        'tab': Tab(icon: const Icon(Icons.healing), text: l10n.translate('tab_medical_anamnesis')),
        'color': Colors.orange,
        'view': KeepAliveWrapper(child: _buildHealthSubTabs(context, patient)),
      },
      // Photos, live camera, 3D models and guided imaging share one main tab, with their own
      // sub-tab bar inside it (like Basic Info's Basic/Contact), instead of four main tabs.
      _mediaGroupTab(permissions, l10n, patient),
      {
        'permission': 'patient_tabs_radiographs',
        'tab': Tab(icon: const Icon(Icons.visibility), text: l10n.translate('tab_radiographs')),
        'color': Colors.brown,
        'view': KeepAliveWrapper(child: _buildRadiographsTab(context, patient)),
      },
      {
        'permission': 'patient_tabs_dental_chart',
        'tab': Tab(icon: const Icon(Icons.grid_on), text: l10n.translate('tab_dental_chart')),
        'color': Colors.teal,
        'view': KeepAliveWrapper(child: _buildDentalChartTab(context, patient)),
      },
      {
        'permission': 'patient_tabs_oral_exam',
        'tab': Tab(icon: const Icon(Icons.remove_red_eye), text: l10n.translate('tab_oral_exam')),
        'color': Colors.cyan,
        'view': _buildOralExaminationTab(context, patient),
      },
      {
        'permission': 'patient_tabs_treatment_plan',
        'tab': Tab(icon: const Icon(Icons.assignment), text: l10n.translate('tab_treatment_plan')),
        'color': Colors.green,
        'view': _buildTreatmentPlanTab(context, patient),
      },
      {
        'permission': 'patient_tabs_prescription',
        'tab': Tab(icon: const Icon(Icons.receipt_long), text: l10n.translate('tab_prescriptions')),
        'color': Colors.red,
        'view': _buildPrescriptionTab(context, patient),
      },
      {
        'permission': 'patient_tabs_ratings',
        'tab': Tab(icon: const Icon(Icons.star_rate), text: l10n.translate('tab_ratings')),
        'color': Colors.amber,
        'view': KeepAliveWrapper(child: _buildRatingsTab(context, patient)),
      },
      {
        'permission': 'patient_tabs_follow_ups',
        'tab': Tab(icon: const Icon(Icons.alarm), text: l10n.translate('tab_follow_ups')),
        'color': Colors.deepOrange,
        'view': KeepAliveWrapper(child: _buildFollowUpTab(context, patient)),
      },
      {
        'permission': 'patient_tabs_costs',
        'tab': Tab(icon: const Icon(Icons.attach_money), text: l10n.translate('cost')),
        'color': Colors.purple,
        'view': _buildCostsTab(context, widget.patientId),
      },
      {
        'permission': 'patient_tabs_xray',
        'tab': Tab(icon: const Icon(Icons.document_scanner), text: l10n.translate('tab_xray_lab')),
        'color': Colors.blueGrey,
        'view': _buildXRayLabTab(context, widget.patientId),
      },
      {
        'permission': 'laboratory_view',
        'tab': Tab(icon: const Icon(Icons.biotech_outlined), text: l10n.translate('tab_laboratory')),
        'color': Colors.lightGreen,
        'view': _buildLaboratoryTab(context, widget.patientId),
      },
      {
        'permission': 'cosmetic_view',
        'tab': Tab(icon: const Icon(Icons.face_retouching_natural), text: l10n.translate('tab_cosmetic')),
        'color': Colors.pink,
        'view': _buildCosmeticTab(context, widget.patientId),
      },
    ];

    return allTabs
        .whereType<Map<String, dynamic>>()
        .where((t) => t['permission'] == null || permissions.canAccess(t['permission']))
        .toList();
  }


  /// The page for [tab]. Tabs that declare an 'activeView' builder (the live camera) are told whether
  /// they are the selected one and rebuilt when the selection changes; all others are used as built.
  Widget _tabView(Map<String, dynamic> tab, int index) {
    final activeView = tab['activeView'] as Widget Function(bool active)?;
    if (activeView == null) return tab['view'] as Widget;
    return KeepAliveWrapper(
      child: AnimatedBuilder(
        animation: _mainTabController,
        builder: (context, _) => activeView(_mainTabController.index == index),
      ),
    );
  }

  @override
  void dispose() {
    _mainTabController.dispose();
    _innerPatientTabController.dispose();
    super.dispose();
  }

  Future<void> _listen(TextEditingController controller) async {
    if (!_isListening) {
      try {
        bool available = await _speech.initialize(
          onStatus: (val) {
            debugPrint('STT Status: $val');
            if (val == 'done' || val == 'notListening') {
              setState(() => _isListening = false);
            }
          },
          onError: (val) {
            debugPrint('STT Error: $val');
            setState(() => _isListening = false);
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(speechErrorMessage(context.read<L10nProvider>(), val.errorMsg))),
              );
            }
          },
        );
        if (available) {
          setState(() => _isListening = true);
          _speech.listen(
            listenFor: const Duration(seconds: 30),
            pauseFor: const Duration(seconds: 5),
            onResult: (val) {
              if (mounted) {
                setState(() {
                  if (val.recognizedWords.isNotEmpty) {
                    controller.text = val.recognizedWords;
                  }
                });
              }
            },
          );
        } else {
          debugPrint('STT not available');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.read<L10nProvider>().translate('speech_not_available'))),
            );
          }
        }
      } catch (e) {
        debugPrint('STT initialization error: $e');
        setState(() => _isListening = false);
      }
    } else {
      _speech.stop();
      setState(() => _isListening = false);
    }
  }

  Future<void> _pickImage(BuildContext context, {bool isRadiograph = false}) async {
    final ImageSource? source = await showDialog<ImageSource>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.read<L10nProvider>().translate('select_source')),
        children: [
        SimpleDialogOption(
            onPressed: context.read<PermissionProvider>().canModifyData ? () => Navigator.pop(context, ImageSource.camera) : null,
            child: Row(children: [const Icon(Icons.camera_alt, size: 24), const SizedBox(width: 12), Text(context.read<L10nProvider>().translate('camera'), style: const TextStyle(fontSize: 16))]),
          ),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: const Divider()),
          SimpleDialogOption(
            onPressed: context.read<PermissionProvider>().canModifyData ? () => Navigator.pop(context, ImageSource.gallery) : null,
            child: Row(children: [const Icon(Icons.photo_library, size: 24), const SizedBox(width: 12), Text(context.read<L10nProvider>().translate('gallery'), style: const TextStyle(fontSize: 16))]),
          ),
        ],
      ),
    );

    if (source == null) return;

    final XFile? image = await _picker.pickImage(source: source);
    if (image != null) {
      if (!context.mounted) return;
      if (kIsWeb) {
        await _uploadPickedBytes(context, kind: 'photo', filename: image.name, read: image.readAsBytes);
      } else {
        await context.read<PatientProvider>().uploadImage(widget.patientId, File(image.path));
      }
    }
  }

  /// Browser upload: the picked file only exists as bytes, so it goes straight to the server.
  /// Shows progress and the result, since a failed upload would otherwise just look like nothing.
  Future<void> _uploadPickedBytes(
    BuildContext context, {
    required String kind,
    required String filename,
    required Future<Uint8List> Function() read,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final isArabic = context.read<L10nProvider>().isArabic;
    final provider = context.read<PatientProvider>();
    messenger.showSnackBar(SnackBar(
      content: Text(isArabic ? 'جارٍ رفع الصورة...' : 'Uploading...'),
      duration: const Duration(seconds: 30),
    ));
    try {
      final bytes = await read();
      await provider.addPatientFileFromBytes(widget.patientId, kind: kind, bytes: bytes, filename: filename);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(isArabic ? 'تم رفع الصورة' : 'Uploaded')));
      if (mounted) setState(() {});
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          backgroundColor: Colors.red.shade700,
          content: Text(isArabic ? 'تعذر رفع الصورة: $e' : 'Upload failed: $e'),
        ));
    }
  }

  // New _pickRadiograph function for .dcm files
  Future<void> _pickRadiograph() async {
    try {
      final FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'dcm'],
        withData: kIsWeb,
      );

      if (kIsWeb && result != null && result.files.single.bytes != null) {
        final picked = result.files.single;
        if (!mounted) return;
        await _uploadPickedBytes(context, kind: 'radiograph', filename: picked.name, read: () async => picked.bytes!);
        return;
      }
      if (result != null && result.files.single.path != null) {
        final file = File(result.files.single.path!);
        await context.read<PatientProvider>().uploadRadiograph(widget.patientId, file);
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error picking image: $e')));
    }
  }


  Widget _buildPatientInfoSubTabs(Patient patient) {
    return Column(
      children: [
        TabBar(
          controller: _innerPatientTabController,
          labelColor: Colors.blue,
          unselectedLabelColor: Colors.grey,
          indicatorColor: Colors.blue,
          tabs: [
            Tab(text: context.read<L10nProvider>().translate('tab_basic')),
            Tab(text: context.read<L10nProvider>().translate('tab_contact')),
          ],
        ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is OverscrollNotification) {
                if (notification.overscroll > 10 && _innerPatientTabController.index == 1) {
                  // Swipe right from "Contact" -> Switch to outer tab: Medical Anamnesis
                  if (!_mainTabController.indexIsChanging) {
                    _mainTabController.animateTo(1);
                  }
                } else if (notification.overscroll < -10 && _innerPatientTabController.index == 0) {
                  // Swipe left from "Basic" -> (Implicitly stays or moves back if there were previous outer tabs)
                  // No previous tabs for now as Patient Info is the first one.
                }
              } else if (notification is ScrollUpdateNotification) {
                 // Backup detection for swipe-through
                 if (notification.metrics.extentAfter == 0 && notification.scrollDelta! > 10 && _innerPatientTabController.index == 1) {
                    if (!_mainTabController.indexIsChanging) {
                      _mainTabController.animateTo(1);
                    }
                 }
              }
              return false;
            },
            child: TabBarView(
              controller: _innerPatientTabController,
              children: [
                _buildBasicInfoTab(patient),
                _buildContactInfoTab(patient),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBasicInfoTab(Patient patient) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildDetailTile(context, Icons.person, 'name', patient.name, onTap: context.read<PermissionProvider>().canModifyData ? () => _showEditPatientInfoDialog(context, patient) : null),
        _buildDetailTile(context, Icons.cake, 'age', patient.age, onTap: context.read<PermissionProvider>().canModifyData ? () => _showEditPatientInfoDialog(context, patient) : null),
        _buildDetailTile(context, Icons.wc, 'sex', patient.sex, onTap: context.read<PermissionProvider>().canModifyData ? () => _showEditPatientInfoDialog(context, patient) : null),
        _buildDetailTile(context, Icons.favorite, 'marital_status', patient.maritalStatus, onTap: context.read<PermissionProvider>().canModifyData ? () => _showEditPatientInfoDialog(context, patient) : null),
        if (patient.sex == 'Female' && patient.maritalStatus == 'Married')
          _buildDetailTile(
            context, 
            Icons.pregnant_woman, 
            'pregnant', 
            patient.isPregnant ? 'Yes' : 'No',
            onTap: context.read<PermissionProvider>().canModifyData ? () => _showEditPatientInfoDialog(context, patient) : null,
          ),
        _buildDetailTile(context, Icons.work, 'occupation', patient.occupation, onTap: context.read<PermissionProvider>().canModifyData ? () => _showEditPatientInfoDialog(context, patient) : null),
        Consumer<ClinicProvider>(
          builder: (context, clinic, child) {
            if (!clinic.showReferralField) return const SizedBox.shrink();
            return _buildDetailTile(context, Icons.person_pin, 'referral_doctor', patient.referralDoctor, onTap: context.read<PermissionProvider>().canModifyData ? () => _showEditPatientInfoDialog(context, patient) : null);
          },
        ),
        _buildDetailTile(context, Icons.warning_amber_rounded, 'drug_sensitivity', patient.drugSensitivity, onTap: context.read<PermissionProvider>().canModifyData ? () => _showEditPatientInfoDialog(context, patient) : null),
        _buildDetailTile(context, Icons.calendar_today, 'registered', 
            '${patient.createdAt.day}/${patient.createdAt.month}/${patient.createdAt.year}'),
        const Divider(),
        _buildNextVisitTile(context, patient),
      ],
    );
  }

  Widget _buildContactInfoTab(Patient patient) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (patient.phone.isEmpty && patient.address.isEmpty && patient.email.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Icon(Icons.contact_phone_outlined, size: 64, color: Colors.grey[300]),
                  const SizedBox(height: 16),
                  Text(context.read<L10nProvider>().translate('no_contact_info'), style: const TextStyle(color: Colors.grey)),
                  const SizedBox(height: 24),
                  TextButton.icon(
                    onPressed: context.read<PermissionProvider>().canModifyData ? () => _showEditPatientInfoDialog(context, patient) : null,
                    icon: const Icon(Icons.edit_note),
                    label: Text(context.read<L10nProvider>().translate('update_contact_info')),
                  ),
                ],
              ),
            ),
          )
        else ...[
          _buildDetailTile(
            context, 
            Icons.phone, 
            'phone', 
            patient.phone, 
            onTap: () => _showEditPatientInfoDialog(context, patient),
            trailing: patient.phone.isNotEmpty 
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.chat, color: Colors.green),
                        onPressed: () => _messagingService.sendWhatsApp(
                          phoneNumber: patient.phone, 
                          message: "Hello ${patient.name},",
                        ),
                        tooltip: 'Direct WhatsApp',
                      ),
                      IconButton(
                        icon: const Icon(Icons.sms, color: Colors.blue),
                        onPressed: () => showMessageComposeDialog(
                          context,
                          phoneNumber: patient.phone,
                          clinicId: patient.clinicId.isEmpty ? 'main_clinic' : patient.clinicId,
                        ),
                        tooltip: 'Send SMS',
                      ),
                    ],
                  )
                : null,
          ),
          _buildDetailTile(context, Icons.location_on, 'address', patient.address, onTap: () => _showEditPatientInfoDialog(context, patient)),
          _buildDetailTile(context, Icons.email, 'email', patient.email, onTap: () => _showEditPatientInfoDialog(context, patient)),
          const SizedBox(height: 24),
          Center(
            child: TextButton.icon(
              onPressed: context.read<PermissionProvider>().canModifyData ? () => _showEditPatientInfoDialog(context, patient) : null,
              icon: const Icon(Icons.edit_note),
              label: Text(context.read<L10nProvider>().translate('update_contact_info')),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildHealthSubTabs(BuildContext context, Patient patient) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildSectionTitle(context.read<L10nProvider>().translate('diseases_conditions')),
        const SizedBox(height: 8),
        _buildMedicalConditionChips(context, patient),
        const SizedBox(height: 16),
        const SizedBox(height: 24),
        const Divider(),
        _buildSectionTitle(context.read<L10nProvider>().translate('allergies')),
        _buildEditableField(
          context,
          patient,
          patient.allergies,
          'allergies',
          (val) => patient.copyWith(allergies: val),
        ),
        const SizedBox(height: 24),
        const Divider(),
        _buildSectionTitle(context.read<L10nProvider>().translate('meds')),
        _buildEditableField(
          context,
          patient,
          patient.currentMedications,
          'medications',
          (val) => patient.copyWith(currentMedications: val),
        ),
        const SizedBox(height: 24),
        const Divider(),
        _buildSectionTitle(context.read<L10nProvider>().translate('medical_history')),
        _buildEditableField(
          context,
          patient,
          patient.medicalHistory,
          'medical_history',
          (val) => patient.copyWith(medicalHistory: val),
        ),
      ],
    );
  }

  Widget _buildMedicalConditionChips(BuildContext context, Patient patient) {
    return Consumer<MedicalConditionProvider>(
      builder: (context, provider, child) {
        if (provider.isLoading) return const CircularProgressIndicator();
        
        return Column(
          children: [
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                childAspectRatio: 3.5,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: provider.conditions.length,
              itemBuilder: (context, index) {
                final condition = provider.conditions[index];
                final isSelected = patient.anamnesis.any((PatientAnamnesis a) => a.conditionId == condition.id);
                
                return FilterChip(
                  label: SizedBox(
                    width: double.infinity,
                    child: Text(
                      condition.name,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  selected: isSelected,
                  onSelected: (selected) {
                    if (!context.read<PermissionProvider>().canModifyData) return;
                    List<PatientAnamnesis> updatedAnamnesis = List.from(patient.anamnesis);
                    if (selected) {
                      updatedAnamnesis.add(PatientAnamnesis(
                        conditionId: condition.id,
                        conditionName: condition.name,
                        dateAdded: DateTime.now(),
                        notes: '',
                      ));
                    } else {
                      updatedAnamnesis.removeWhere((a) => a.conditionId == condition.id);
                    }
                    context.read<PatientProvider>().updatePatient(
                      patient.copyWith(anamnesis: updatedAnamnesis)
                    );
                  },
                  selectedColor: Colors.red.shade100,
                  checkmarkColor: Colors.red,
                  labelStyle: TextStyle(
                    color: isSelected ? Colors.red.shade900 : Colors.black87,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: context.read<PermissionProvider>().canModifyData ? () => Navigator.pushNamed(context, '/medical_conditions') : null,
              icon: const Icon(Icons.settings),
              label: const Text('Manage Medical Catalog'),
            ),
          ],
        );
      },
    );
  }


  Widget _buildOralConditionChips(BuildContext context, Patient patient) {
    return Consumer<OralConditionProvider>(
      builder: (context, provider, child) {
        if (provider.isLoading) return const CircularProgressIndicator();
        
        return Column(
          children: [
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                childAspectRatio: 3.5,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: provider.conditions.length,
              itemBuilder: (context, index) {
                final condition = provider.conditions[index];
                final isSelected = patient.oralAnamnesis.any((PatientAnamnesis a) => a.conditionId == condition.id);
                
                return FilterChip(
                  label: SizedBox(
                    width: double.infinity,
                    child: Text(
                      condition.name,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  selected: isSelected,
                  onSelected: (selected) {
                    List<PatientAnamnesis> updatedAnamnesis = List.from(patient.oralAnamnesis);
                    if (selected) {
                      updatedAnamnesis.add(PatientAnamnesis(
                        conditionId: condition.id,
                        conditionName: condition.name,
                        dateAdded: DateTime.now(),
                        notes: '',
                      ));
                    } else {
                      updatedAnamnesis.removeWhere((a) => a.conditionId == condition.id);
                    }
                    context.read<PatientProvider>().updatePatient(
                      patient.copyWith(oralAnamnesis: updatedAnamnesis)
                    );
                  },
                  selectedColor: Colors.blue.shade100,
                  checkmarkColor: Colors.blue,
                  labelStyle: TextStyle(
                    color: isSelected ? Colors.blue.shade900 : Colors.black87,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: context.read<PermissionProvider>().canModifyData ? () => Navigator.pushNamed(context, '/oral_conditions') : null,
              icon: const Icon(Icons.settings),
              label: const Text('Manage Oral Catalog'),
            ),
          ],
        );
      },
    );
  }



  /// Same photo storage as the Photos tab (`patient.imagePaths`/`uploadImage`) — this tab just
  /// shows the subset tagged with a guided-capture shot type (`photoTemplateTags`), filterable
  /// by the free-text case label typed once per session (`photoCaseTags`), and is the entry
  /// point for starting a new tagged session or building a collage from a multi-selection.
  Widget _buildFolioTab(BuildContext context, Patient patient) {
    final l10n = context.watch<L10nProvider>();
    final allTagged = patient.imagePaths.where((path) => patient.photoTemplateTags.containsKey(path)).toList();

    final caseLabels = <String>[];
    bool hasUncategorized = false;
    for (final path in allTagged) {
      final label = patient.photoCaseTags[path];
      if (label == null || label.isEmpty) {
        hasUncategorized = true;
      } else if (!caseLabels.contains(label)) {
        caseLabels.add(label);
      }
    }

    final collagePaths = allTagged.where((p) => patient.photoTemplateTags[p] == 'Collage').toList();

    final tagged = _folioFilter == null
        ? allTagged
        : _folioFilter == _kFolioCollages
            ? collagePaths
            : allTagged.where((path) {
                final label = patient.photoCaseTags[path] ?? '';
                return _folioFilter == _kFolioUncategorized ? label.isEmpty : label == _folioFilter;
              }).toList();

    return Column(
      children: [
        if (allTagged.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _folioFilterChip(l10n.translate('all_photos'), allTagged.length, null),
                        ...caseLabels.map((label) => _folioFilterChip(
                              label,
                              allTagged.where((p) => patient.photoCaseTags[p] == label).length,
                              label,
                            )),
                        if (collagePaths.isNotEmpty)
                          _folioFilterChip(l10n.translate('collage_title'), collagePaths.length, _kFolioCollages),
                        if (hasUncategorized)
                          _folioFilterChip(
                            l10n.translate('uncategorized'),
                            allTagged.where((p) => (patient.photoCaseTags[p] ?? '').isEmpty).length,
                            _kFolioUncategorized,
                          ),
                      ],
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _folioSelectionMode = !_folioSelectionMode;
                    _folioSelected.clear();
                  }),
                  child: Text(l10n.translate(_folioSelectionMode ? 'cancel_selection' : 'select_photos_action')),
                ),
              ],
            ),
          ),
        Expanded(
          child: tagged.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.face_retouching_natural_outlined, size: 56, color: Colors.grey.shade300),
                        const SizedBox(height: 12),
                        Text(l10n.translate('folio_empty_title'), style: TextStyle(color: Colors.grey.shade600)),
                      ],
                    ),
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: tagged.length,
                  itemBuilder: (context, index) {
                    final path = tagged[index];
                    final isSelected = _folioSelected.contains(path);
                    return GestureDetector(
                      onLongPress: _folioSelectionMode || !context.read<PermissionProvider>().canModifyData
                          ? null
                          : () => _showGuidedPhotoActions(context, patient, path),
                      onTap: () {
                        if (_folioSelectionMode) {
                          setState(() {
                            if (isSelected) {
                              _folioSelected.remove(path);
                            } else {
                              _folioSelected.add(path);
                            }
                          });
                        } else {
                          _showFullImage(context, path);
                        }
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Container(
                            decoration: isSelected
                                ? BoxDecoration(border: Border.all(color: Colors.teal, width: 3), borderRadius: BorderRadius.circular(8))
                                : null,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(isSelected ? 4 : 8),
                              child: _patientFileImage(path, fit: BoxFit.cover),
                            ),
                          ),
                          Positioned(
                            left: 4,
                            right: 4,
                            bottom: 4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                              child: Text(
                                patient.photoTemplateTags[path] ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 10),
                              ),
                            ),
                          ),
                          if (isSelected)
                            const Positioned(top: 6, right: 6, child: Icon(Icons.check_circle, color: Colors.teal, size: 22)),
                        ],
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: _folioSelectionMode
              ? Row(
                  children: [
                    if (_folioSelected.length == 2)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ElevatedButton.icon(
                            onPressed: () => _compareFolioSelection(context),
                            icon: const Icon(Icons.compare_arrows, color: Colors.white),
                            label: Text(l10n.translate('compare'), style: const TextStyle(color: Colors.white)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.black87,
                              minimumSize: const Size.fromHeight(50),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                      ),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _folioSelected.length >= 2 ? () => _createCollageFromSelection(context) : null,
                        icon: const Icon(Icons.auto_awesome_mosaic, color: Colors.white),
                        label: Text(
                          '${l10n.translate('create_collage')} (${_folioSelected.length})',
                          style: const TextStyle(color: Colors.white),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.teal,
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: context.read<PermissionProvider>().canModifyData ? () => _startGuidedCaptureSession(context) : null,
                        icon: const Icon(Icons.camera_alt, color: Colors.white),
                        label: Text(l10n.translate('start_guided_session'), style: const TextStyle(color: Colors.white)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.black87,
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Once "show this every time" was turned off, the pose picker never came back,
                    // so the chosen poses could not be changed. This opens it on demand.
                    SizedBox(
                      height: 50,
                      child: OutlinedButton.icon(
                        onPressed: () => PhotoTemplateSettingsSheet.show(context),
                        icon: const Icon(Icons.tune),
                        label: Text(l10n.isArabic ? 'الوضعيات' : 'Poses'),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _folioFilterChip(String label, int count, String? filterValue) {
    final isSelected = _folioFilter == filterValue;
    return Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 8),
      child: ChoiceChip(
        label: Text('$label ($count)'),
        selected: isSelected,
        onSelected: (_) => setState(() => _folioFilter = filterValue),
      ),
    );
  }

  Future<String?> _promptCaseLabel(BuildContext context) async {
    final l10n = context.read<L10nProvider>();
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(scrollable: true, 
        title: Text(l10n.translate('case_label_optional')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: l10n.translate('case_label_hint')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(l10n.translate('cancel'))),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(l10n.translate('continue_button')),
          ),
        ],
      ),
    );
  }

  /// Long-press menu on a guided photo: retake that pose, file it under another pose, or delete
  /// it. Before this a captured pose could not be changed afterwards.
  Future<void> _showGuidedPhotoActions(BuildContext context, Patient patient, String path) async {
    final ar = context.read<L10nProvider>().isArabic;
    final currentTag = patient.photoTemplateTags[path];
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(currentTag ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(ar ? 'صورة التصوير الموجّه' : 'Guided photo'),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.camera_alt_outlined),
            title: Text(ar ? 'إعادة التقاط هذه الوضعية' : 'Retake this pose'),
            onTap: () => Navigator.pop(ctx, 'retake'),
          ),
          ListTile(
            leading: const Icon(Icons.swap_horiz),
            title: Text(ar ? 'تغيير الوضعية' : 'Change pose'),
            onTap: () => Navigator.pop(ctx, 'retag'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.red),
            title: Text(ar ? 'حذف الصورة' : 'Delete photo', style: const TextStyle(color: Colors.red)),
            onTap: () => Navigator.pop(ctx, 'delete'),
          ),
        ]),
      ),
    );
    if (action == null || !context.mounted) return;
    final provider = context.read<PatientProvider>();

    switch (action) {
      case 'retag':
        final picked = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(ar ? 'اختر الوضعية' : 'Choose the pose'),
            children: [
              for (final t in kPhotoTemplates)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, t.label),
                  child: Row(children: [
                    Icon(t.label == currentTag ? Icons.radio_button_checked : Icons.radio_button_off, size: 20),
                    const SizedBox(width: 12),
                    Expanded(child: Text(t.label)),
                  ]),
                ),
            ],
          ),
        );
        if (picked != null && picked != currentTag) {
          await provider.setPhotoTemplateTag(widget.patientId, path, picked);
          if (mounted) setState(() {});
        }
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            content: Text(ar ? 'حذف هذه الصورة نهائياً؟' : 'Delete this photo?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ar ? 'إلغاء' : 'Cancel')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(ar ? 'حذف' : 'Delete'),
              ),
            ],
          ),
        );
        if (ok == true) {
          await provider.deleteImage(widget.patientId, path);
          if (mounted) setState(() {});
        }
      case 'retake':
        final template = kPhotoTemplates.where((t) => t.label == currentTag).toList();
        final results = await Navigator.of(context).push<List<GuidedCaptureResult>>(
          MaterialPageRoute(
            builder: (_) => GuidedCaptureCameraScreen(templates: template.isEmpty ? [kPhotoTemplates.last] : template),
            fullscreenDialog: true,
          ),
        );
        if (results == null || results.isEmpty || !context.mounted) return;
        final result = results.first;
        final caseTag = patient.photoCaseTags[path];
        try {
          if (kIsWeb) {
            await provider.addPatientFileFromBytes(
              widget.patientId,
              kind: 'photo',
              bytes: await result.photo.readAsBytes(),
              filename: result.photo.name.isNotEmpty ? result.photo.name : 'guided_${DateTime.now().millisecondsSinceEpoch}.jpg',
              templateTag: currentTag ?? result.templateLabel,
              caseTag: caseTag,
            );
          } else {
            await provider.uploadImage(widget.patientId, result.file, templateTag: currentTag ?? result.templateLabel, caseTag: caseTag);
          }
          // The new photo is saved; only now remove the one it replaces.
          await provider.deleteImage(widget.patientId, path);
          if (mounted) setState(() {});
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              backgroundColor: Colors.red.shade700,
              content: Text(ar ? 'تعذر حفظ الصورة الجديدة: $e' : 'Could not save the new photo: $e'),
            ));
          }
        }
    }
  }

  Future<void> _startGuidedCaptureSession(BuildContext context) async {
    final caseLabel = await _promptCaseLabel(context);
    if (caseLabel == null || !context.mounted) return; // dialog cancelled

    final showPrompt = await shouldPromptForPhotoTemplates();
    if (!context.mounted) return;

    List<PhotoTemplate> templates;
    if (showPrompt) {
      final selected = await PhotoTemplateSettingsSheet.show(context);
      if (selected == null || !context.mounted) return; // cancelled
      templates = selected;
    } else {
      templates = await loadSavedPhotoTemplateSelection();
    }
    if (!context.mounted) return;

    final results = await Navigator.of(context).push<List<GuidedCaptureResult>>(
      MaterialPageRoute(builder: (_) => GuidedCaptureCameraScreen(templates: templates), fullscreenDialog: true),
    );
    if (results == null || results.isEmpty || !context.mounted) return;

    final provider = context.read<PatientProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.read<L10nProvider>();
    var failed = 0;
    for (final result in results) {
      if (kIsWeb) {
        // The browser has no device storage for a local copy: send the photo's bytes straight
        // to the server (uploadImage below needs a real file path).
        try {
          await provider.addPatientFileFromBytes(
            widget.patientId,
            kind: 'photo',
            bytes: await result.photo.readAsBytes(),
            filename: result.photo.name.isNotEmpty ? result.photo.name : 'guided_${DateTime.now().millisecondsSinceEpoch}.jpg',
            templateTag: result.templateLabel,
            caseTag: caseLabel.isEmpty ? null : caseLabel,
          );
        } catch (e) {
          debugPrint('Guided capture upload failed: $e');
          failed++;
        }
        continue;
      }
      await provider.uploadImage(
        widget.patientId,
        result.file,
        templateTag: result.templateLabel,
        caseTag: caseLabel.isEmpty ? null : caseLabel,
      );
    }
    if (mounted) setState(() {});
    messenger.showSnackBar(SnackBar(
      backgroundColor: failed > 0 ? Colors.red.shade700 : null,
      content: Text(failed > 0
          ? (l10n.isArabic ? 'تعذر رفع $failed من ${results.length} صور' : 'Could not upload $failed of ${results.length} photos')
          : l10n.translate('guided_session_saved')),
    ));
  }

  void _compareFolioSelection(BuildContext context) {
    final list = _folioSelected.toList();
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ImageComparisonScreen(beforeImagePath: list[0], afterImagePath: list[1])),
    );
  }

  Future<void> _createCollageFromSelection(BuildContext context) async {
    final selectedPaths = _folioSelected.toList();
    final resultFile = await Navigator.of(context).push<File>(
      MaterialPageRoute(builder: (_) => CollageEditorScreen(imagePaths: selectedPaths)),
    );
    if (resultFile == null || !context.mounted) return;

    await context.read<PatientProvider>().uploadImage(widget.patientId, resultFile, templateTag: 'Collage');
    if (context.mounted) {
      setState(() {
        _folioSelectionMode = false;
        _folioSelected.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.read<L10nProvider>().translate('collage_saved'))),
      );
    }
  }

  Widget _buildPhotosTab(BuildContext context, Patient patient) {
    return Column(
      children: [
        if (_selectedForComparison.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            color: Colors.teal.shade50,
            child: Row(
              children: [
                Text(
                  context.watch<L10nProvider>().translate('selected_for_comparison') + ': ${_selectedForComparison.length}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                if (_selectedForComparison.length == 2)
                   ElevatedButton.icon(
                    onPressed: () {
                      final list = _selectedForComparison.toList();
                      Navigator.push(context, MaterialPageRoute(builder: (_) => ImageComparisonScreen(beforeImagePath: list[0], afterImagePath: list[1])));
                    },
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
                    icon: const Icon(Icons.compare_arrows, size: 18),
                    label: Text(context.watch<L10nProvider>().translate('compare')),
                   ),
                 const SizedBox(width: 8),
                 IconButton(
                    icon: const Icon(Icons.clear), 
                    onPressed: () => setState(() => _selectedForComparison.clear()),
                    tooltip: context.watch<L10nProvider>().translate('clear_selection'),
                 ),
              ],
            ),
          ),
        Expanded(
          child: patient.imagePaths.isEmpty
              ? Center(child: Text(context.watch<L10nProvider>().translate('no_images')))
              : GridView.builder(
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: patient.imagePaths.length,
                  itemBuilder: (context, index) {
                    final path = patient.imagePaths[index];
                    final isSelected = _selectedForComparison.contains(path);
                    return Stack(
                      children: [
                        InkWell(
                          onTap: () {
                             if (_selectedForComparison.isNotEmpty || isSelected) {
                               setState(() {
                                 if (isSelected) {
                                    _selectedForComparison.remove(path);
                                 } else if (_selectedForComparison.length < 2) {
                                    _selectedForComparison.add(path);
                                 } else {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(context.read<L10nProvider>().translate('select_only_two_images'))),
                                    );
                                 }
                               });
                             } else {
                               // Patient photos are always plain images (never .dcm), unlike the
                               // Radiographs tab — routing them through _viewDicomFile filtered
                               // allPaths down to .dcm only, leaving an empty list and index -1,
                               // so it always showed "Failed to load DICOM image" here.
                               _showFullImage(context, path);
                             }
                          },
                          onLongPress: () {
                             setState(() {
                               if (isSelected) {
                                  _selectedForComparison.remove(path);
                               } else if (_selectedForComparison.length < 2) {
                                  _selectedForComparison.add(path);
                               }
                             });
                          },
                          child: Container(
                            decoration: isSelected 
                                ? BoxDecoration(border: Border.all(color: Colors.teal, width: 4), borderRadius: BorderRadius.circular(8)) 
                                : null,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(isSelected ? 4 : 8),
                              child: _patientFileImage(
                                path,
                                fit: BoxFit.cover,
                                width: double.infinity,
                                height: double.infinity,
                              ),
                            ),
                          ),
                        ),
                        if (isSelected)
                           const Positioned(top: 8, right: 8, child: Icon(Icons.check_circle, color: Colors.teal, size: 24)),
                        if (!isSelected && _selectedForComparison.isEmpty)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: PopupMenuButton<String>(
                            enabled: context.watch<PermissionProvider>().canModifyData,
                            onSelected: (val) async {
                              if (val == 'edit') {
                                final result = await Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (context) => ImageMarkupScreen(imagePath: path)),
                                );
                                if (result == true) {
                                  if (!kIsWeb) await FileImage(File(path)).evict();
                                  setState(() {});
                                }
                              } else if (val == 'crop') {
                                final croppedFile = await ImageCropper().cropImage(
                                  sourcePath: path,
                                  uiSettings: [
                                    AndroidUiSettings(
                                      toolbarTitle: 'Crop Photo',
                                      toolbarColor: Colors.black,
                                      toolbarWidgetColor: Colors.white,
                                      lockAspectRatio: false,
                                    ),
                                  ],
                                );
                                if (croppedFile != null) {
                                  await File(croppedFile.path).copy(path);
                                  if (!kIsWeb) await FileImage(File(path)).evict();
                                  setState(() {});
                                }
                              } else if (val == 'share') {
                                Share.shareXFiles([XFile(path)], text: 'Patient Photo');
                              } else if (val == 'delete') {
                                context.read<PatientProvider>().deleteImage(widget.patientId, path);
                              } else if (val == 'replace') {
                                _replaceImage(context, path, false);
                              }
                            },
                            itemBuilder: (context) => [
                              const PopupMenuItem(value: 'edit', child: Row(children: [Icon(Icons.edit, size: 18), SizedBox(width: 8), Text('Edit/Mark')])),
                              const PopupMenuItem(value: 'crop', child: Row(children: [Icon(Icons.crop, size: 18), SizedBox(width: 8), Text('Crop')])),
                              const PopupMenuItem(value: 'replace', child: Row(children: [Icon(Icons.cached, size: 18), SizedBox(width: 8), Text('Replace')])),
                              const PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.delete, size: 18, color: Colors.red), SizedBox(width: 8), Text('Delete')])),
                              const PopupMenuItem(value: 'share', child: Row(children: [Icon(Icons.share, size: 18), SizedBox(width: 8), Text('Share')])),
                            ],
                            icon: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(color: Colors.black.withOpacity(0.6), shape: BoxShape.circle),
                              child: const Icon(Icons.more_vert, color: Colors.white, size: 20),
                            ),
                          ),
                        ),
                      ],
                    );

                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: ElevatedButton.icon(
            onPressed: context.read<PermissionProvider>().canModifyData ? () => _pickImage(context, isRadiograph: false) : null,
            icon: const Icon(Icons.add_a_photo, color: Colors.white),
            label: Text(context.watch<L10nProvider>().translate('upload_image'), style: const TextStyle(color: Colors.white)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.black87,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRadiographsTab(BuildContext context, Patient patient) {
    return Column(
      children: [
        Expanded(
          child: patient.radiographPaths.isEmpty
              ? const Center(child: Text('No radiographs uploaded yet'))
              : GridView.builder(
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: patient.radiographPaths.length,
                  itemBuilder: (context, index) {
                    final path = patient.radiographPaths[index];
                    return Stack(
                      children: [
                        InkWell(
                          onTap: () => _openRadiographFile(context, path, patient.radiographPaths),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: _buildRadiographThumbnail(path),
                          ),
                        ),
                        if (patient.radiographTags.containsKey(path))
                          Positioned(
                            bottom: 4,
                            left: 4,
                            right: 4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.6),
                                borderRadius: BorderRadius.circular(4),
                              ),
                               child: Text(
                                'Teeth: ${patient.radiographTags[path]?.map((t) => _getToothLabel(t)).join(", ") ?? ""}',
                                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        Positioned(
                          right: 0,
                          top: 0,
                          child: PopupMenuButton<String>(
                            enabled: context.read<PermissionProvider>().canModifyData,
                            itemBuilder: (context) {
                              final isDicom = path.toLowerCase().endsWith('.dcm');
                              return [
                                if (!isDicom)
                                  const PopupMenuItem(value: 'edit', child: Row(children: [Icon(Icons.edit, size: 18), SizedBox(width: 8), Text('Edit / Markup')])),
                                const PopupMenuItem(value: 'share', child: Row(children: [Icon(Icons.share, size: 18), SizedBox(width: 8), Text('Share')])),
                                if (!isDicom)
                                  const PopupMenuItem(value: 'crop', child: Row(children: [Icon(Icons.crop, size: 18), SizedBox(width: 8), Text('Crop')])),
                                const PopupMenuItem(value: 'tag', child: Row(children: [Icon(Icons.tag, size: 18), SizedBox(width: 8), Text('Tag Teeth')])),
                                const PopupMenuItem(value: 'replace', child: Row(children: [Icon(Icons.cached, size: 18), SizedBox(width: 8), Text('Replace')])),
                                const PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.delete, size: 18, color: Colors.red), SizedBox(width: 8), Text('Delete')])),
                              ];
                            },
                            onSelected: (val) async {
                              if (val == 'edit') {
                                // Double check (though UI should hide it)
                                if (path.toLowerCase().endsWith('.dcm')) {
                                   ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('DICOM files cannot be edited')));
                                   return;
                                }
                                final result = await Navigator.push(
                                  context, 
                                  MaterialPageRoute(builder: (context) => ImageMarkupScreen(imagePath: path))
                                );
                                if (result == true) {
                                  if (!kIsWeb) await FileImage(File(path)).evict();
                                  setState(() {});
                                }
                              } else if (val == 'share') {
                                Share.shareXFiles([XFile(path)], text: 'Patient Radiograph');
                              } else if (val == 'crop') {
                                final croppedFile = await ImageCropper().cropImage(
                                  sourcePath: path,
                                  uiSettings: [
                                    AndroidUiSettings(
                                      toolbarTitle: 'Crop Radiograph',
                                      toolbarColor: Colors.black,
                                      toolbarWidgetColor: Colors.white,
                                      lockAspectRatio: false,
                                    ),
                                  ],
                                );
                                if (croppedFile != null) {
                                  await File(croppedFile.path).copy(path);
                                  if (!kIsWeb) await FileImage(File(path)).evict();
                                  setState(() {});
                                }
                              } else if (val == 'tag') {
                                _showTagTeethModal(context, path, patient.radiographTags[path] ?? []);
                              } else if (val == 'delete') {
                                context.read<PatientProvider>().deleteRadiograph(widget.patientId, path);
                              } else if (val == 'replace') {
                                _replaceImage(context, path, true);
                              }
                            },

                            icon: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(color: Colors.black.withOpacity(0.6), shape: BoxShape.circle),
                              child: const Icon(Icons.more_vert, color: Colors.white, size: 20),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: ElevatedButton.icon(
            onPressed: context.read<PermissionProvider>().canModifyData ? () => _pickRadiograph() : null,
            icon: const Icon(Icons.upload_file, color: Colors.white),
            label: const Text('Upload Radiograph (.jpg, .png, .dcm)', style: TextStyle(color: Colors.white)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.black87,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ],
    );
  }

  void _showTagTeethModal(BuildContext context, String radiographPath, List<String> currentTags) {
    final List<String> selectedTeeth = List.from(currentTags);
    final List<int> allTeeth = [
      18, 17, 16, 15, 14, 13, 12, 11, 21, 22, 23, 24, 25, 26, 27, 28,
      48, 47, 46, 45, 44, 43, 42, 41, 31, 32, 33, 34, 35, 36, 37, 38,
      55, 54, 53, 52, 51, 61, 62, 63, 64, 65,
      85, 84, 83, 82, 81, 71, 72, 73, 74, 75
    ];

    showModalBottomSheet(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Container(
          padding: const EdgeInsets.all(16),
          height: MediaQuery.of(context).size.height * 0.7,
          child: Column(
            children: [
              const Text('Tag Teeth in Radiograph', 
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(height: 16),
              ToothSelectionChart(
                isMultiSelect: true,
                showAllOption: true,
                selectedTeeth: selectedTeeth,
                onSelectionChanged: (selection) {
                  setModalState(() {
                    selectedTeeth.clear();
                    selectedTeeth.addAll(selection);
                  });
                },
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: context.read<PermissionProvider>().canModifyData ? () {
                  context.read<PatientProvider>().updateRadiographTags(widget.patientId, radiographPath, selectedTeeth);
                  Navigator.pop(context);
                } : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.black87,
                  minimumSize: const Size.fromHeight(50),
                ),
                child: const Text('Save Tags', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDentalChartTab(BuildContext context, Patient patient) {
    // Collect all teeth IDs that have been tagged in radiographs
    final Set<String> teethWithRadiographs = {};
    patient.radiographTags.forEach((key, tags) {
      teethWithRadiographs.addAll(tags);
    });

    final permissions = context.watch<PermissionProvider>();
    final canUseAi = permissions.canAccess('ai_assistant') && permissions.canModifyData;

    return Stack(
      children: [
        DentalChartWidget(
          dentalChart: patient.dentalChart,
          dentalSurfaces: patient.dentalSurfaces,
          surfaceStatuses: patient.surfaceStatuses ?? {},
          teethWithRadiographs: teethWithRadiographs,
          primaryTeeth: patient.primaryTeeth,
          toothDoctors: patient.toothDoctors,
          treatmentPlans: patient.treatmentPlans,
          onToothTap: (toothId, currentStatus) => _showUnifiedToothModal(context, toothId, currentStatus),
          onStatusChange: permissions.canModifyData
              ? (toothId, status) => context.read<PatientProvider>().updateDentalChart(widget.patientId, toothId, status)
              : null,
          onSurfaceTap: (toothId, surface) {
            _showSurfaceStatusModal(context, toothId, surface);
          },
          onRadiographTap: (toothId) {
            _showRadiographForTooth(context, toothId);
          },
        ),
        if (canUseAi)
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton.extended(
              heroTag: 'dentalChartAiAssist',
              backgroundColor: Colors.teal,
              icon: const Icon(Icons.auto_awesome, color: Colors.white),
              label: Text(
                context.watch<L10nProvider>().translate('ai_assistant_button'),
                style: const TextStyle(color: Colors.white),
              ),
              onPressed: () => _showAiDentalAssistSheet(context, patient),
            ),
          ),
      ],
    );
  }

  /// A free-text-note -> structured-suggestions assist for the dental chart (see
  /// `ClinicSystemApiService.extractDentalChartSuggestions`). Never writes anything itself —
  /// every accepted suggestion goes through the exact same [PatientProvider.updateDentalChart]/
  /// [PatientProvider.updateSurfaceStatus] calls a manual tap on the chart already makes, so it's
  /// no less offline-safe than editing the chart by hand. If AI isn't enabled on this server (or
  /// the request simply can't reach it), extraction fails with a message and nothing else in this
  /// screen is affected.
  void _showAiDentalAssistSheet(BuildContext context, Patient patient) {
    final l10n = context.read<L10nProvider>();
    final textController = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _AiDentalAssistSheetBody(
        l10n: l10n,
        textController: textController,
        onExtract: (text) {
          final clinicId = patient.clinicId.isEmpty ? 'main_clinic' : patient.clinicId;
          return ClinicSystemApiService().extractDentalChartSuggestions(clinicId: clinicId, text: text);
        },
        onApply: (accepted) {
          final provider = context.read<PatientProvider>();
          for (final suggestion in accepted) {
            final toothId = suggestion['toothId'] as String;
            final condition = suggestion['condition'] as String;
            provider.updateDentalChart(patient.id, toothId, condition);
            final surfaces = (suggestion['surfaces'] as List?)?.cast<String>() ?? const [];
            for (final surface in surfaces) {
              provider.updateSurfaceStatus(patient.id, toothId, surface, condition);
            }
          }
          Navigator.pop(sheetContext);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.translate('ai_assistant_applied'))));
        },
      ),
    );
  }

  void _showSurfaceStatusModal(BuildContext context, String toothId, String initialSurface) {
    final surfaceNames = {
      'O': 'Occlusal',
      'B': 'Buccal',
      'L': 'Lingual',
      'M': 'Mesial',
      'D': 'Distal',
    };
    
    // Order of surfaces to display
    final surfaces = ['O', 'B', 'L', 'M', 'D'];
    
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          final provider = context.watch<PatientProvider>();
          final patient = provider.getPatientById(widget.patientId);
          if (patient == null) return const SizedBox.shrink();

          final toothStatuses = patient.surfaceStatuses?[toothId] ?? {};

          return Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            padding: const EdgeInsets.symmetric(vertical: 20),
            height: MediaQuery.of(context).size.height * 0.7,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Tooth #$toothId Surfaces',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                      ),
                      IconButton(
                         icon: const Icon(Icons.close),
                         onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: surfaces.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final surfaceCode = surfaces[index];
                      final surfaceName = surfaceNames[surfaceCode]!;
                      final currentStatus = toothStatuses[surfaceCode];
                      final isSelected = currentStatus != null && currentStatus != 'healthy' && currentStatus != 'clear';
                      
                      Color statusColor;
                      String statusText;
                      
                      switch (currentStatus) {
                        case 'decayed': statusColor = Colors.red; statusText = 'Decayed'; break;
                        case 'filled': statusColor = Colors.blue; statusText = 'Filled'; break;
                        default: statusColor = Colors.grey; statusText = 'Healthy'; break;
                      }

                      return Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade300),
                          borderRadius: BorderRadius.circular(12),
                          color: isSelected ? statusColor.withOpacity(0.1) : Colors.white,
                        ),
                        child: ExpansionTile(
                          leading: CircleAvatar(
                            backgroundColor: isSelected ? statusColor : Colors.grey.shade200,
                            child: Text(
                              surfaceCode, 
                              style: TextStyle(
                                color: isSelected ? Colors.white : Colors.grey.shade700,
                                fontWeight: FontWeight.bold
                              )
                            ),
                          ),
                          title: Text(surfaceName, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(statusText, style: TextStyle(color: statusColor)),
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(8.0),
                              child: Wrap(
                                spacing: 8,
                                children: [
                                  _buildStatusChip(
                                    label: 'Healthy', 
                                    color: Colors.grey, 
                                    isSelected: currentStatus == null || currentStatus == 'healthy',
                                    onTap: context.read<PermissionProvider>().canModifyData ? () => provider.clearSurfaceStatus(widget.patientId, toothId, surfaceCode) : () {},
                                  ),
                                  _buildStatusChip(
                                    label: 'Decayed', 
                                    color: Colors.red, 
                                    isSelected: currentStatus == 'decayed',
                                    onTap: context.read<PermissionProvider>().canModifyData ? () => provider.updateSurfaceStatus(widget.patientId, toothId, surfaceCode, 'decayed') : () {},
                                  ),
                                  _buildStatusChip(
                                    label: 'Filled', 
                                    color: Colors.blue, 
                                    isSelected: currentStatus == 'filled',
                                    onTap: context.read<PermissionProvider>().canModifyData ? () => provider.updateSurfaceStatus(widget.patientId, toothId, surfaceCode, 'filled') : () {},
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        }
      ),
    );
  }

  Widget _buildStatusChip({
    required String label, 
    required Color color, 
    required bool isSelected, 
    required VoidCallback onTap
  }) {
    return FilterChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => onTap(),
      backgroundColor: Colors.white,
      selectedColor: color.withOpacity(0.2),
      checkmarkColor: color,
      labelStyle: TextStyle(
        color: isSelected ? color : Colors.black87,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: isSelected ? color : Colors.grey.shade300),
      ),
    );
  }

  void _showUnifiedToothModal(BuildContext context, String toothId, String currentStatus) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DefaultTabController(
        length: 3,
        initialIndex: 0,
        child: Container(
          height: MediaQuery.of(context).size.height * 0.85,
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              Container(
                margin: const EdgeInsets.symmetric(vertical: 12),
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
              ),
              TabBar(
                labelColor: Colors.blue,
                unselectedLabelColor: Colors.grey,
                indicatorColor: Colors.blue,
                tabs: [
                  const Tab(icon: Icon(Icons.info_outline), text: 'Status'),
                  const Tab(icon: Icon(Icons.history), text: 'History'),
                  const Tab(icon: Icon(Icons.add_task), text: 'Add Plan'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildToothStatusTab(context, toothId, currentStatus),
                    _buildToothHistoryTab(context, toothId),
                    _buildToothAddPlanTab(context, toothId),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildToothStatusTab(BuildContext context, String toothId, String currentStatus) {
    final statusOptions = ['healthy', 'decayed', 'filled', 'missing', 'crowned', 'bridge', 'to_be_extracted', 'implant', 'non_vital', 'root_canal'];
    final TextEditingController doctorController = TextEditingController();
    
    final patient = context.read<PatientProvider>().getPatientById(widget.patientId);
    if (patient != null && patient.toothDoctors.containsKey(toothId)) {
      doctorController.text = patient.toothDoctors[toothId]!;
    }

    return StatefulBuilder(
      builder: (context, setState) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Tooth #$toothId', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                TextButton.icon(
                  onPressed: () => _showSurfaceStatusModal(context, toothId, 'O'),
                  icon: const Icon(Icons.layers),
                  label: const Text('Surfaces'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Consumer<PatientProvider>(
              builder: (context, provider, child) {
                final patient = provider.getPatientById(widget.patientId);
                final isPrimary = patient?.primaryTeeth.contains(toothId) ?? false;
                return SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Primary Tooth'),
                  subtitle: const Text('Show as smaller deciduous tooth'),
                  value: isPrimary,
                  onChanged: context.watch<PermissionProvider>().canModifyData ? (val) => provider.togglePrimaryTooth(widget.patientId, toothId) : null,
                );
              },
            ),
            const SizedBox(height: 16),
            TextField(
              controller: doctorController,
              decoration: InputDecoration(
                labelText: 'Treating Doctor',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.save),
                  onPressed: context.read<PermissionProvider>().canModifyData ? () {
                    context.read<PatientProvider>().updateToothDoctor(widget.patientId, toothId, doctorController.text);
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Doctor updated')));
                  } : null,
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text('Clinical Status', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: statusOptions.map((status) {
                final isSelected = currentStatus == status;
                return ChoiceChip(
                  label: Text(ToothStatusInfo.of(status).label),
                  selected: isSelected,
                  onSelected: (val) {
                    if (val && context.read<PermissionProvider>().canModifyData) {
                      context.read<PatientProvider>().updateDentalChart(widget.patientId, toothId, status);
                      Navigator.pop(context); // Close modal on status change for quick feedback
                    }
                  },
                  selectedColor: Colors.blue.withOpacity(0.2),
                  labelStyle: TextStyle(color: isSelected ? Colors.blue : Colors.black, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToothHistoryTab(BuildContext context, String toothId) {
    final patient = context.watch<PatientProvider>().getPatientById(widget.patientId);
    final plans = patient?.treatmentPlans.where((p) => p.toothIds.contains(toothId)).toList() ?? [];

    if (plans.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.history, size: 64, color: Colors.grey[300]),
            const SizedBox(height: 16),
            Text('No treatment history for this tooth', style: TextStyle(color: Colors.grey[500])),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(20),
      itemCount: plans.length,
      itemBuilder: (context, index) {
        final plan = plans[index];
        final totalExpense = plan.services.fold(0.0, (sum, s) => sum + s.expense);
        final totalDoctorShare = plan.services.fold(0.0, (sum, s) => sum + s.doctorShare);
        final netIncome = plan.totalCost - totalExpense - totalDoctorShare;
        
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(plan.type, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue)),
                    Text(DateFormat('dd/MM/yyyy').format(plan.date), style: TextStyle(color: Colors.grey[600], fontSize: 12)),
                  ],
                ),
                const Divider(height: 20),
                Text('Doctor: Dr. ${plan.doctorName}', style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Total Price:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    Text('\$${plan.totalCost.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black)),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Clinic Expense:', style: TextStyle(fontSize: 12, color: Colors.red)),
                    Text('-\$${totalExpense.toStringAsFixed(0)}', style: const TextStyle(fontSize: 12, color: Colors.red)),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Doctor Share:', style: TextStyle(fontSize: 12, color: Colors.orange)),
                    Text('-\$${totalDoctorShare.toStringAsFixed(0)}', style: const TextStyle(fontSize: 12, color: Colors.orange)),
                  ],
                ),
                 Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Net Income:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.green)),
                    Text('\$${netIncome.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 13)),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Remaining', style: TextStyle(fontSize: 12, color: Colors.grey)),
                    Text('${(plan.totalCost - plan.totalPaid).toStringAsFixed(0)}', style: TextStyle(fontSize: 12, color: (plan.totalCost - plan.totalPaid) > 0 ? Colors.red : Colors.green)),
                  ],
                ),
                const Divider(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: context.read<PermissionProvider>().canModifyData ? () {
                        Navigator.pop(context);
                        _showTreatmentPlanDialog(context, existingPlan: plan);
                      } : null,
                      icon: const Icon(Icons.edit, size: 18),
                      label: const Text('Edit'),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: context.read<PermissionProvider>().canModifyData ? () => _confirmDeletePlan(context, plan) : null,
                      icon: const Icon(Icons.delete, size: 18, color: Colors.red),
                      label: const Text('Delete', style: TextStyle(color: Colors.red)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _confirmDeletePlan(BuildContext context, TreatmentPlan plan) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Treatment Plan'),
        content: Text('Are you sure you want to delete the "${plan.type}" plan for this tooth?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              context.read<PatientProvider>().deleteTreatmentPlan(widget.patientId, plan.id);
              Navigator.pop(context); // Close dialog
              // No need to close modal, ListView.builder will refresh if wrapped in Consumer or using context.watch
            }, 
            child: const Text('Delete', style: TextStyle(color: Colors.red))
          ),
        ],
      ),
    );
  }

  void _showEditPatientInfoDialog(BuildContext context, Patient patient) {
    final nameController = TextEditingController(text: patient.name);
    final ageController = TextEditingController(text: patient.age);
    final phoneController = TextEditingController(text: patient.phone);
    final addressController = TextEditingController(text: patient.address);
    final emailController = TextEditingController(text: patient.email);
    final occupationController = TextEditingController(text: patient.occupation);
    final referralController = TextEditingController(text: patient.referralDoctor);
    final drugSensitivityController = TextEditingController(text: patient.drugSensitivity);
    String selectedSex = patient.sex;
    String selectedMaritalStatus = patient.maritalStatus;
    bool isPregnant = patient.isPregnant;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Edit Patient Info'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedSex,
                  decoration: const InputDecoration(labelText: 'Sex'),
                  items: ['Male', 'Female'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                  onChanged: (val) => setState(() {
                    selectedSex = val!;
                    // Reset pregnancy if not female
                    if (selectedSex != 'Female') {
                      isPregnant = false;
                    }
                  }),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedMaritalStatus,
                  decoration: const InputDecoration(labelText: 'Marital Status'),
                  items: ['Single', 'Married', 'Other'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                  onChanged: (val) => setState(() {
                    selectedMaritalStatus = val!;
                    // Reset pregnancy if not married
                    if (selectedMaritalStatus != 'Married') {
                      isPregnant = false;
                    }
                  }),
                ),
                // Show pregnancy checkbox only for married females
                if (selectedSex == 'Female' && selectedMaritalStatus == 'Married') ...[
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    title: const Text('Pregnant'),
                    value: isPregnant,
                    onChanged: (val) => setState(() => isPregnant = val ?? false),
                    contentPadding: EdgeInsets.zero,
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: ageController,
                  decoration: const InputDecoration(labelText: 'Age'),
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneController,
                  decoration: const InputDecoration(labelText: 'Phone Number'),
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: addressController,
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailController,
                  decoration: const InputDecoration(labelText: 'Email'),
                  keyboardType: TextInputType.emailAddress,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: occupationController,
                  decoration: const InputDecoration(labelText: 'Occupation'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: referralController,
                  decoration: const InputDecoration(labelText: 'Referral Doctor'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: drugSensitivityController,
                  decoration: const InputDecoration(labelText: 'Drug Sensitivity'),
                  maxLines: 2,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                final updatedPatient = patient.copyWith(
                  name: nameController.text,
                  sex: selectedSex,
                  age: ageController.text,
                  phone: Formatters.formatIraqPhoneNumber(phoneController.text),
                  address: addressController.text,
                  email: emailController.text,
                  maritalStatus: selectedMaritalStatus,
                  isPregnant: isPregnant,
                  occupation: occupationController.text,
                  referralDoctor: referralController.text,
                  drugSensitivity: drugSensitivityController.text,
                );
                context.read<PatientProvider>().updatePatient(updatedPatient);
                Navigator.pop(context);
              } : null,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToothAddPlanTab(BuildContext context, String toothId) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add_chart, size: 64, color: Colors.blue[100]),
            const SizedBox(height: 24),
            const Text('Start a new treatment plan for this tooth', textAlign: TextAlign.center),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                Navigator.pop(context);
                _showTreatmentPlanDialog(context, initialToothId: toothId);
              } : null,
              icon: const Icon(Icons.add, color: Colors.white),
              label: const Text('Record New Visit', style: TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blue, padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12)),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmArchivePatient(BuildContext context, PatientProvider provider) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive Patient'),
        content: const Text('Are you sure you want to archive this patient? They will be moved to the Archived Patients list and hidden from the main view.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              provider.archivePatient(widget.patientId);
              Navigator.pop(context); // Close dialog
              Navigator.pop(context); // Go back from details
            } : null, 
            child: const Text('Archive', style: TextStyle(color: Colors.orange))
          ),
        ],
      ),
    );
  }


  Future<void> _replaceImage(BuildContext context, String oldPath, bool isRadiograph) async {
    final ImageSource? source = await showDialog<ImageSource>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.read<L10nProvider>().translate('select_source') ?? 'Select Source'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, ImageSource.camera),
            child: const Row(children: [Icon(Icons.camera_alt, size: 24), SizedBox(width: 12), Text('Camera', style: TextStyle(fontSize: 16))]),
          ),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: const Divider()),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, ImageSource.gallery),
            child: const Row(children: [Icon(Icons.photo_library, size: 24), SizedBox(width: 12), Text('Gallery', style: TextStyle(fontSize: 16))]),
          ),
        ],
      ),
    );

    if (source == null) return;

    final XFile? image = await _picker.pickImage(source: source);
    if (image != null && context.mounted) {
      if (isRadiograph) {
        await context.read<PatientProvider>().replaceRadiograph(widget.patientId, oldPath, File(image.path));
      } else {
        await context.read<PatientProvider>().replaceImage(widget.patientId, oldPath, File(image.path));
      }
      setState(() {});
    }
  }

  Widget _buildNextVisitTile(BuildContext context, Patient patient) {
    final l10n = context.watch<L10nProvider>();
    final dateStr = patient.nextVisit != null 
        ? DateFormat('yyyy-MM-dd HH:mm').format(patient.nextVisit!) 
        : l10n.translate('not_provided');

    return ListTile(
      leading: const Icon(Icons.event, color: Colors.blue),
      title: Text(l10n.translate('next_visit'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
      subtitle: Text(dateStr, style: const TextStyle(fontSize: 16)),
      trailing: IconButton(
        icon: const Icon(Icons.edit_calendar),
        onPressed: context.read<PermissionProvider>().canModifyData ? () => _pickNextVisit(context, patient) : null,
      ),
    );
  }

  Future<void> _pickNextVisit(BuildContext context, Patient patient) async {
    final l10n = context.read<L10nProvider>();
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: patient.nextVisit ?? DateTime.now().add(const Duration(days: 7)),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );

    if (date != null && context.mounted) {
      final TimeOfDay? startTime = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(patient.nextVisit ?? DateTime.now()),
        helpText: 'Select Start Time',
      );

      if (startTime != null && context.mounted) {
        // Pick end time
        final TimeOfDay? endTime = await showTimePicker(
          context: context,
          initialTime: TimeOfDay(
            hour: (startTime.hour + 1) % 24,
            minute: startTime.minute,
          ),
          helpText: 'Select End Time',
        );

        if (endTime != null && context.mounted) {
          String? selectedRoom = patient.appointmentRoom;
          final TextEditingController notesController = TextEditingController(
            text: patient.appointmentNotes,
          );

          showDialog(
            context: context,
            builder: (ctx) => StatefulBuilder(
              builder: (ctx, setDialogState) => AlertDialog(scrollable: true, 
                title: const Text('Appointment Notes'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Date: ${DateFormat('yyyy-MM-dd').format(date)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Time: ${startTime.format(context)} - ${endTime.format(context)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    DropdownButtonFormField<String>(
                      value: selectedRoom,
                      decoration: InputDecoration(
                        labelText: l10n.translate('room_label'),
                        border: const OutlineInputBorder(),
                      ),
                      items: ['Room 1', 'Room 2', 'Room 3', 'Cabin A', 'Cabin B'].map((r) => DropdownMenuItem(value: r, child: Text(r))).toList(),
                      onChanged: (v) => setDialogState(() => selectedRoom = v),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: notesController,
                      decoration: const InputDecoration(
                        labelText: 'Notes (Optional)',
                        hintText: 'Add any notes about this appointment...',
                        border: OutlineInputBorder(),
                      ),
                      maxLines: 3,
                    ),
                  ],
                ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: context.read<PermissionProvider>().canModifyData ? () {
                    final nextVisit = DateTime(
                      date.year,
                      date.month,
                      date.day,
                      startTime.hour,
                      startTime.minute,
                    );
                    final nextVisitEnd = DateTime(
                      date.year,
                      date.month,
                      date.day,
                      endTime.hour,
                      endTime.minute,
                    );

                    if (selectedRoom != null) {
                      final provider = context.read<PatientProvider>();
                      final isAvailable = provider.isRoomAvailable(
                        selectedRoom!, 
                        nextVisit, 
                        nextVisitEnd, 
                        excludePatientId: patient.id
                      );

                      if (!isAvailable) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(l10n.translate('room_unavailable')),
                            backgroundColor: Colors.red,
                          ),
                        );
                        return;
                      }

                      final cosmeticProvider = context.read<CosmeticProvider>();
                      if (!cosmeticProvider.isRoomFunctional(selectedRoom)) {
                        final machine = cosmeticProvider.allMachineSettings.values.firstWhere((m) => m.defaultRoom == selectedRoom);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(l10n.translate('machine_unavailable_error').replaceFirst('{status}', l10n.translate('status_${machine.status.name}'))),
                            backgroundColor: Colors.orange,
                          ),
                        );
                        // We still allow saving but warn because a room might have other uses, 
                        // but for Laser it's a warning.
                      }
                    }

                    context.read<PatientProvider>().updatePatient(
                      patient.copyWith(
                        nextVisit: nextVisit,
                        nextVisitEnd: nextVisitEnd,
                        appointmentNotes: notesController.text,
                        appointmentRoom: selectedRoom,
                      ),
                    );
                    Navigator.pop(ctx);
                  } : null,
                  child: const Text('Save'),
                ),
              ],
            ),
          ),
        );
        }
      }
    }
  }

  Widget _buildDetailTile(BuildContext context, IconData icon, String labelKey, String value, {Widget? trailing, VoidCallback? onTap}) {
    final l10n = context.watch<L10nProvider>();
    String displayValue = value.isEmpty ? l10n.translate('not_provided') : value;
    
    // Translate specific keys
    if (labelKey == 'sex') {
      displayValue = l10n.translate(value.toLowerCase());
    } else if (labelKey == 'marital_status') {
      displayValue = l10n.translate(value.toLowerCase());
    } else if (labelKey == 'pregnant') {
      displayValue = value; // Already translated (Yes/No)
    }

    return ListTile(
      leading: Icon(icon, color: Colors.blue),
      title: Text(l10n.translate(labelKey), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
      subtitle: Text(displayValue, style: const TextStyle(fontSize: 16)),
      trailing: trailing,
      onTap: onTap,
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
    );
  }

  Widget _buildConditionsSelector(BuildContext context, Patient patient) {
    final conditionProvider = context.watch<MedicalConditionProvider>();
    if (conditionProvider.isLoading) return const Center(child: CircularProgressIndicator());

    return Card(
      child: ListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: conditionProvider.conditions.length,
        itemBuilder: (context, index) {
          final condition = conditionProvider.conditions[index];
          return ListTile(
            title: Text(condition.name),
            subtitle: Text(condition.category),
          );
        },
      ),
    );
  }

  Widget _buildEditableField(BuildContext context, Patient patient, String value, String labelKey, Patient Function(String) onSave) {
    final l10n = context.watch<L10nProvider>();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey[100],
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey[300]!),
      ),
      child: InkWell(
        onTap: context.read<PermissionProvider>().canModifyData ? () => _showEditDialog(context, patient, value, labelKey, onSave) : null,
        child: Text(
          value.isEmpty ? '${l10n.translate('add')} ${l10n.translate(labelKey)}...' : value,
          style: TextStyle(color: value.isEmpty ? Colors.grey : Colors.black87),
        ),
      ),
    );
  }

  void _showEditDialog(BuildContext context, Patient patient, String initialValue, String labelKey, Patient Function(String) onSave) {
    final l10n = context.read<L10nProvider>();
    final controller = TextEditingController(text: initialValue);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(scrollable: true, 
        title: Text('${l10n.translate('add')} ${l10n.translate(labelKey)}'),
        content: TextFormField(
          controller: controller,
          minLines: 3,
          maxLines: 8,
          keyboardType: TextInputType.multiline,
          decoration: InputDecoration(
            hintText: l10n.translate('add'),
            suffixIcon: ExpandEditorButton(controller: controller, title: l10n.translate(labelKey)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
          TextButton(
            onPressed: () {
              context.read<PatientProvider>().updatePatient(onSave(controller.text));
              Navigator.pop(context);
            },
            child: Text(l10n.translate('save')),
          ),
        ],
      ),
    );
  }

  void _openRadiographFile(BuildContext context, String path, List<String> allPaths) {
    final ext = p.extension(path).toLowerCase();
    if (ext == '.dcm') {
      _viewDicomFile(context, path, allPaths);
    } else if (ext == '.pdf') {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PdfZoomViewerWidget(path: path)),
      );
    } else if (ext == '.zip') {
      launchUrl(Uri.file(path), mode: LaunchMode.externalApplication);
    } else {
      _showFullImage(context, path);
    }
  }

  Widget _buildRadiographThumbnail(String path) {
    final ext = p.extension(path).toLowerCase();

    if (ClinicSystemApiService.isRemoteFileRef(path)) {
      return _patientFileImage(
        path,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          color: Colors.red.shade50,
          child: const Center(child: Icon(Icons.cloud_off, color: Colors.red, size: 24)),
        ),
      );
    }

    final file = File(path);
    return FutureBuilder<bool>(
      future: file.exists(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(color: Colors.grey.shade100);
        }

        final exists = snapshot.data ?? false;

        if (!exists) {
          return Container(
            color: Colors.red.shade50,
            child: const Center(child: Icon(Icons.cloud_off, color: Colors.red, size: 24)),
          );
        }

        return _buildValidThumbnail(path, ext);
      },
    );
  }

  Widget _buildValidThumbnail(String path, String ext) {
    if (ext == '.dcm') {
      return DicomThumbnailWidget(
        path: path,
        width: double.infinity,
        height: double.infinity,
      );
    }
    if (ext == '.pdf') {
      return Container(
        color: Colors.red.withOpacity(0.05),
        child: const Center(child: Icon(Icons.picture_as_pdf, color: Colors.red, size: 48)),
      );
    }
    if (ext == '.zip') {
      return Container(
        color: Colors.orange.withOpacity(0.05),
        child: const Center(child: Icon(Icons.folder_zip, color: Colors.orange, size: 48)),
      );
    }
    return _patientFileImage(
      path,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (context, error, stackTrace) => const Center(child: Icon(Icons.broken_image, color: Colors.grey)),
    );
  }

  void _viewDicomFile(BuildContext context, String path, List<String> allPaths) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DicomViewerWidget(
          paths: allPaths.where((p) => p.toLowerCase().endsWith('.dcm')).toList(),
          initialIndex: allPaths.where((p) => p.toLowerCase().endsWith('.dcm')).toList().indexOf(path),
          onSave: (file) async {
             if (!context.read<PermissionProvider>().canModifyData) return;
             await context.read<PatientProvider>().uploadRadiograph(widget.patientId, file);
             setState(() {});
          },
        ),
      ),
    );
  }

  void _showFullImage(BuildContext context, String path) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        child: Stack(
          children: [
            _patientFileImage(path),
            Positioned(
              right: 0,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, shadows: [Shadow(blurRadius: 2)]),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRatingsTab(BuildContext context, Patient patient) {
    return Column(
      children: [
        Expanded(
          child: patient.ratings.isEmpty
              ? const Center(child: Text('No service ratings yet'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: patient.ratings.length,
                  itemBuilder: (context, index) {
                    final rating = patient.ratings[index];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      elevation: 1,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(16),
                        title: Text(rating.serviceName, style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 8),
                            Row(
                              children: List.generate(5, (i) => Icon(
                                i < rating.rating ? Icons.star : Icons.star_border,
                                color: Colors.amber,
                                size: 20,
                              )),
                            ),
                            if (rating.comment.isNotEmpty) 
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8.0),
                                child: Text(rating.comment, style: const TextStyle(fontStyle: FontStyle.italic)),
                              ),
                            const SizedBox(height: 4),
                            Text(DateFormat('yyyy-MM-dd HH:mm').format(rating.date), style: TextStyle(color: Colors.grey[500], fontSize: 11)),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit, color: Colors.blue),
                              onPressed: context.read<PermissionProvider>().canModifyData ? () => _showEditRatingDialog(context, patient, rating) : null,
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                                 context.read<PatientProvider>().deleteRating(patient.id, rating.id);
                              } : null,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: ElevatedButton.icon(
            onPressed: context.read<PermissionProvider>().canModifyData ? () => _showAddRatingDialog(context, patient) : null,
            icon: const Icon(Icons.star, color: Colors.white),
            label: const Text('Add Service Rating', style: TextStyle(color: Colors.white)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.amber[700],
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ],
    );
  }

  void _showAddRatingDialog(BuildContext context, Patient patient) {
    final TextEditingController serviceController = TextEditingController();
    final TextEditingController commentController = TextEditingController();
    double currentRating = 5.0;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Add Service Rating'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: serviceController,
                  decoration: const InputDecoration(labelText: 'Service Name', hintText: 'Ex: Scaling, Filling...'),
                ),
                const SizedBox(height: 20),
                const Text('Rating'),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (i) => IconButton(
                      icon: Icon(
                        i < currentRating ? Icons.star : Icons.star_border,
                        color: Colors.amber,
                        size: 32,
                      ),
                      onPressed: () => setState(() => currentRating = i + 1.0),
                    )),
                  ),
                ),
                TextField(
                  controller: commentController,
                  decoration: const InputDecoration(labelText: 'Comment (Optional)'),
                  maxLines: 2,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                if (serviceController.text.isEmpty) return;
                final rating = ServiceRating.create(
                  serviceName: serviceController.text,
                  rating: currentRating,
                  comment: commentController.text,
                );
                context.read<PatientProvider>().addRating(patient.id, rating);
                Navigator.pop(context);
              } : null,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditRatingDialog(BuildContext context, Patient patient, ServiceRating rating) {
    final TextEditingController serviceController = TextEditingController(text: rating.serviceName);
    final TextEditingController commentController = TextEditingController(text: rating.comment);
    double currentRating = rating.rating;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Edit Service Rating'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: serviceController,
                  decoration: const InputDecoration(labelText: 'Service Name'),
                ),
                const SizedBox(height: 20),
                const Text('Rating'),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (i) => IconButton(
                      icon: Icon(
                        i < currentRating ? Icons.star : Icons.star_border,
                        color: Colors.amber,
                        size: 32,
                      ),
                      onPressed: () => setState(() => currentRating = i + 1.0),
                    )),
                  ),
                ),
                TextField(
                  controller: commentController,
                  decoration: const InputDecoration(labelText: 'Comment (Optional)'),
                  maxLines: 2,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                if (serviceController.text.isEmpty) return;
                final updatedRating = rating.copyWith(
                  serviceName: serviceController.text,
                  rating: currentRating,
                  comment: commentController.text,
                  date: DateTime.now(), // Update date or keep original? keeping original usually preferred but creating new version here
                );
                // Actually let's keep the original date to maintain history, or update it?
                // User requirement said "edit", implies modifying existing record.
                context.read<PatientProvider>().updateRating(patient.id, updatedRating);
                Navigator.pop(context);
              } : null,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFollowUpTab(BuildContext context, Patient patient) {
    return Column(
      children: [
        Expanded(
          child: patient.followUps.isEmpty
              ? const Center(child: Text('No follow-ups scheduled'))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: patient.followUps.length,
                  itemBuilder: (context, index) {
                    final followUp = patient.followUps[index];
                    final isOverdue = followUp.scheduledDate.isBefore(DateTime.now()) && !followUp.isCompleted;
                    
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      elevation: 1,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: CheckboxListTile(
                        value: followUp.isCompleted,
                        onChanged: context.watch<PermissionProvider>().canModifyData ? (val) {
                          final updatedFollowUp = followUp.copyWith(isCompleted: val ?? false);
                          context.read<PatientProvider>().updateFollowUp(patient.id, updatedFollowUp);
                        } : null,
                        title: Text(followUp.title, style: TextStyle(
                          fontWeight: FontWeight.bold,
                          decoration: followUp.isCompleted ? TextDecoration.lineThrough : null,
                          color: isOverdue ? Colors.red : null,
                        )),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (followUp.description.isNotEmpty) Text(followUp.description),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Icon(Icons.calendar_today, size: 12, color: isOverdue ? Colors.red : Colors.grey),
                                const SizedBox(width: 4),
                                Text(
                                  DateFormat('yyyy-MM-dd HH:mm').format(followUp.scheduledDate),
                                  style: TextStyle(fontSize: 11, color: isOverdue ? Colors.red : Colors.grey[600]),
                                ),
                              ],
                            ),
                            if (patient.phone.isNotEmpty) 
                              Padding(
                                padding: const EdgeInsets.only(top: 8.0),
                                child: TextButton.icon(
                                  onPressed: () {
                                    final date = DateFormat('yyyy-MM-dd').format(followUp.scheduledDate);
                                    final time = DateFormat('HH:mm').format(followUp.scheduledDate);
                                    _messagingService.sendWhatsApp(
                                      phoneNumber: patient.phone,
                                      message: "Hi ${patient.name}, this is a reminder for your follow-up '${followUp.title}' on $date at $time.",
                                    );
                                  },
                                  icon: const Icon(Icons.chat, size: 16, color: Colors.green),
                                  label: const Text('WhatsApp', style: TextStyle(fontSize: 12, color: Colors.green)),
                                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: Size.zero),
                                ),
                              ),
                          ],
                        ),
                        secondary: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.edit, color: Colors.blue),
                              onPressed: context.read<PermissionProvider>().canModifyData ? () => _showEditFollowUpDialog(context, patient, followUp) : null,
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                                 context.read<PatientProvider>().deleteFollowUp(patient.id, followUp.id);
                              } : null,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: ElevatedButton.icon(
            onPressed: context.read<PermissionProvider>().canModifyData ? () => _showAddFollowUpDialog(context, patient) : null,
            icon: const Icon(Icons.add_alarm, color: Colors.white),
            label: const Text('Schedule Follow-up', style: TextStyle(color: Colors.white)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blueAccent,
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ],
    );
  }

  void _showAddFollowUpDialog(BuildContext context, Patient patient) {
    final TextEditingController titleController = TextEditingController();
    final TextEditingController descController = TextEditingController();
    DateTime selectedDate = DateTime.now().add(const Duration(days: 7));
    TimeOfDay selectedTime = const TimeOfDay(hour: 10, minute: 0);

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Schedule Follow-up'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'Title', hintText: 'Check-up, Suture Removal...'),
                ),
                TextField(
                  controller: descController,
                  decoration: const InputDecoration(labelText: 'Description (Optional)'),
                  maxLines: 2,
                ),
                const SizedBox(height: 20),
                ListTile(
                  title: const Text('Date'),
                  trailing: Text(DateFormat('yyyy-MM-dd').format(selectedDate)),
                  onTap: () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: selectedDate,
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (date != null) setState(() => selectedDate = date);
                  },
                ),
                ListTile(
                  title: const Text('Time'),
                  trailing: Text(selectedTime.format(context)),
                  onTap: () async {
                    final time = await showTimePicker(context: context, initialTime: selectedTime);
                    if (time != null) setState(() => selectedTime = time);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                if (titleController.text.isEmpty) return;
                final scheduledDateTime = DateTime(
                  selectedDate.year,
                  selectedDate.month,
                  selectedDate.day,
                  selectedTime.hour,
                  selectedTime.minute,
                );
                
                final followUp = FollowUp.create(
                  title: titleController.text,
                  description: descController.text,
                  scheduledDate: scheduledDateTime,
                );
                
                context.read<PatientProvider>().addFollowUp(patient.id, followUp);
                Navigator.pop(context);
              } : null,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showEditFollowUpDialog(BuildContext context, Patient patient, FollowUp followUp) {
    final TextEditingController titleController = TextEditingController(text: followUp.title);
    final TextEditingController descController = TextEditingController(text: followUp.description);
    DateTime selectedDate = followUp.scheduledDate;
    TimeOfDay selectedTime = TimeOfDay.fromDateTime(followUp.scheduledDate);

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Edit Follow-up'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                TextField(
                  controller: descController,
                  decoration: const InputDecoration(labelText: 'Description (Optional)'),
                  maxLines: 2,
                ),
                const SizedBox(height: 20),
                ListTile(
                  title: const Text('Date'),
                  trailing: Text(DateFormat('yyyy-MM-dd').format(selectedDate)),
                  onTap: () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: selectedDate,
                      firstDate: DateTime.now().subtract(const Duration(days: 365)), // Allow past dates for editing
                      lastDate: DateTime.now().add(const Duration(days: 365)),
                    );
                    if (date != null) setState(() => selectedDate = date);
                  },
                ),
                ListTile(
                  title: const Text('Time'),
                  trailing: Text(selectedTime.format(context)),
                  onTap: () async {
                    final time = await showTimePicker(context: context, initialTime: selectedTime);
                    if (time != null) setState(() => selectedTime = time);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                if (titleController.text.isEmpty) return;
                final scheduledDateTime = DateTime(
                  selectedDate.year,
                  selectedDate.month,
                  selectedDate.day,
                  selectedTime.hour,
                  selectedTime.minute,
                );
                
                final updatedFollowUp = followUp.copyWith(
                  title: titleController.text,
                  description: descController.text,
                  scheduledDate: scheduledDateTime,
                );
                
                context.read<PatientProvider>().updateFollowUp(patient.id, updatedFollowUp);
                Navigator.pop(context);
              } : null,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCostsTab(BuildContext context, String patientId) {
    return Consumer<CostProvider>(
      builder: (context, costProvider, child) {
        final l10n = context.watch<L10nProvider>();
        final patientCosts = costProvider.getCostsForPatient(patientId);
        final total = costProvider.getTotalAmountForPatient(patientId);
        final paid = costProvider.getPaidAmountForPatient(patientId);
        final remaining = costProvider.getRemainingAmountForPatient(patientId);
        final currency = costProvider.currency;

        return Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              color: Colors.blue.shade50,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Expanded(child: _buildSummaryItem(l10n.translate('total'), total, currency, Colors.black)),
                  Expanded(child: _buildSummaryItem(l10n.translate('paid'), paid, currency, Colors.green)),
                  Expanded(child: _buildSummaryItem(l10n.translate('remaining'), remaining, currency, Colors.red)),
                ],
              ),
            ),
            Expanded(
              child: patientCosts.isEmpty
                  ? Center(child: Text(l10n.translate('no_patients'))) // Or add 'no_costs'
                  : ListView.builder(
                      itemCount: patientCosts.length,
                      itemBuilder: (context, index) {
                        final cost = patientCosts[index];
                        return Card(
                          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: ListTile(
                            title: Text(cost.serviceName, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text(DateFormat('yyyy-MM-dd HH:mm').format(cost.date)),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('${cost.totalAmount} $currency', style: const TextStyle(fontWeight: FontWeight.bold)),
                                Text('${l10n.translate('paid')}: ${cost.paidAmount} $currency', style: const TextStyle(fontSize: 12, color: Colors.green)),
                              ],
                            ),
                            onTap: () => _showCostDetailsModal(context, cost, currency),
                            onLongPress: context.read<PermissionProvider>().canModifyData ? () => _showDeleteCostDialog(context, cost) : null,
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: ElevatedButton.icon(
                onPressed: context.read<PermissionProvider>().canModifyData ? () => _showAddCostDialog(context, patientId) : null,
                icon: const Icon(Icons.add),
                label: Text(l10n.translate('add_service')),
                style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSummaryItem(String label, double value, String currency, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey), overflow: TextOverflow.ellipsis),
        Text('${formatCurrency(value)} $currency', 
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color),
          overflow: TextOverflow.ellipsis),
      ],
    );
  }

  Widget _buildXRayLabTab(BuildContext context, String patientId) {
    return Consumer<XRayProvider>(
      builder: (context, provider, child) {
        final pending = provider.pendingRequests.where((r) => r.patientId == patientId).toList();
        final completed = provider.completedRequests.where((r) => r.patientId == patientId).toList();

        if (pending.isEmpty && completed.isEmpty) {
          return Column(
            children: [
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.assignment_outlined, size: 64, color: Colors.grey.shade300),
                      const SizedBox(height: 16),
                      Text(context.read<L10nProvider>().translate('no_xray_activity'), style: const TextStyle(color: Colors.grey)),
                    ],
                  ),
                ),
              ),
              _buildNewRequestButton(context, patientId),
            ],
          );
        }

        return Column(
          children: [
            Expanded(
              child: ListView(
                children: [
                  if (pending.isNotEmpty) ...[
                    _buildSectionHeader(context.read<L10nProvider>().translate('pending_requests'), Colors.orange.shade700, Colors.orange.shade50),
                    ...pending.map((req) => _buildRequestTile(context, provider, req)),
                  ],
                  if (completed.isNotEmpty) ...[
                    _buildSectionHeader(context.read<L10nProvider>().translate('completed_diagnostics'), Colors.green.shade700, Colors.green.shade50),
                    ...completed.map((req) => _buildRequestTile(context, provider, req)),
                  ],
                ],
              ),
            ),
            _buildNewRequestButton(context, patientId),
          ],
        );
      },
    );
  }

  Widget _buildSectionHeader(String title, Color textColor, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: bgColor,
      width: double.infinity,
      child: Text(title, style: TextStyle(fontWeight: FontWeight.bold, color: textColor, fontSize: 13)),
    );
  }

  Widget _buildRequestTile(BuildContext context, XRayProvider provider, XRayRequest req) {
    final isCompleted = req.status == 'completed';
    final l10n = context.read<L10nProvider>();
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: isCompleted ? Colors.green.shade100 : Colors.indigo.shade100,
          child: Icon(
            isCompleted ? Icons.check_circle : Icons.document_scanner, 
            size: 20, 
            color: isCompleted ? Colors.green.shade700 : Colors.indigo.shade700
          ),
        ),
        title: Text(req.xrayTypeName, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${req.category} | ${DateFormat('MMM dd, HH:mm').format(req.date)}'),
            Row(
              children: [
                if (req.sentToAccountant) ...[
                  Text('\$${req.totalPrice.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 12)),
                  const SizedBox(width: 8),
                  Text(
                    l10n.translate(req.paymentStatus) ?? req.paymentStatus.toUpperCase(),
                    style: TextStyle(
                      color: req.paymentStatus == 'paid' ? Colors.green : Colors.orange,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ] else
                  Text(l10n.translate('not_sent_to_accountant') ?? 'Waiting for pricing', style: const TextStyle(fontSize: 11, color: Colors.grey)),
              ],
            ),
            if (isCompleted)
              Text(
                '${req.resultFilePaths?.length ?? 0} files uploaded', 
                style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 11)
              ),
          ],
        ),
        trailing: !isCompleted ? Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit_outlined, color: Colors.indigo),
              onPressed: context.read<PermissionProvider>().canModifyData ? () => _showEditRequestDialog(context, provider, req) : null,
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              onPressed: context.read<PermissionProvider>().canModifyData ? () => provider.deleteRequest(req.id) : null,
            ),
          ],
        ) : const Icon(Icons.chevron_right),
        onTap: isCompleted ? () => _showCompletedRequestDetails(context, req) : null,
      ),
    );
  }

  void _showEditRequestDialog(BuildContext context, XRayProvider provider, XRayRequest req) {
    final TextEditingController notesController = TextEditingController(text: req.notes);
    List<int> selectedTeeth = req.teeth != null ? List.from(req.teeth!) : [];
    String? selectedSide = req.side;
    String? selectedArch = req.arch;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Text('Edit ${req.xrayTypeName}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: notesController,
                    decoration: const InputDecoration(
                      labelText: 'Clinical Notes',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 16),
                  if (req.teeth != null) ...[
                    const Text('Select Teeth:', style: TextStyle(fontWeight: FontWeight.bold)),
                    ToothSelector(
                      selectedTeeth: selectedTeeth,
                      mode: 'multiple',
                      onChanged: (val) => setDialogState(() => selectedTeeth = val),
                    ),
                  ],
                  if (req.side != null) ...[
                    const Text('Select Side:', style: TextStyle(fontWeight: FontWeight.bold)),
                    SideSelector(
                      selectedSide: selectedSide!,
                      mode: 'single',
                      onChanged: (val) => setDialogState(() => selectedSide = val),
                    ),
                  ],
                  if (req.arch != null) ...[
                    const Text('Select Arch:', style: TextStyle(fontWeight: FontWeight.bold)),
                    ArchSelector(
                      selectedArch: selectedArch!,
                      onChanged: (val) => setDialogState(() => selectedArch = val),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: Text(context.read<L10nProvider>().translate('cancel'))),
              ElevatedButton(
                onPressed: context.read<PermissionProvider>().canModifyData ? () async {
                  final updated = req.copyWith(
                    notes: notesController.text,
                    teeth: selectedTeeth,
                    side: selectedSide,
                    arch: selectedArch,
                  );
                  
                  await provider.updateRequest(updated);
                  
                  if (!mounted) return;
                  Navigator.pop(context); // Close dialog
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(context.read<L10nProvider>().translate('xray_request_updated')), backgroundColor: Colors.indigo),
                  );
                } : null,
                style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo, foregroundColor: Colors.white),
                child: Text(context.read<L10nProvider>().translate('save')),
              ),
            ],
          );
        }
      ),
    );
  }




  Future<void> _generateAndShowLabPdf(LabRequest req) async {
    final pdf = pw.Document();
    final theme = await PdfUtils.getPdfTheme();
    final clinic = context.read<ClinicProvider>();
    final l10n = context.read<L10nProvider>();
    final isArabic = l10n.locale.languageCode == 'ar';
    final labProvider = context.read<LaboratoryProvider>();

    final logoImage = clinic.logoPath != null && File(clinic.logoPath!).existsSync()
        ? pw.MemoryImage(File(clinic.logoPath!).readAsBytesSync())
        : null;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        theme: theme,
        header: (pw.Context context) => PdfUtils.buildHeader(
          clinicName: clinic.name,
          clinicAddress: clinic.address,
          clinicPhone: clinic.phone,
          logo: logoImage,
          isArabic: isArabic,
          barcodeData: 'AZO:LAB:${req.id}',
        ),
        footer: (pw.Context context) => PdfUtils.buildFooter(
          pageNumber: context.pageNumber,
          totalPages: context.pagesCount,
          isArabic: isArabic,
        ),
        build: (context) => [
          pw.SizedBox(height: 20),
          pw.Center(child: pw.Text(PdfUtils.reshape(isArabic ? 'تقارير المختبر' : 'LABORATORY REPORT', reverse: isArabic), style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold))),
          pw.SizedBox(height: 20),
          _buildPatientInfoForPdf(req.patientName, isArabic),
          pw.SizedBox(height: 20),
           pw.Container(
             decoration: pw.BoxDecoration(border: pw.Border.all()),
             child: pw.Column(
               children: [
                 pw.Container(
                   color: PdfColors.grey200,
                   padding: const pw.EdgeInsets.all(5),
                   child: pw.Row(
                     children: [
                       pw.Expanded(child: pw.Text(PdfUtils.reshape(isArabic ? 'اسم الفحص' : 'Test Name', reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold))),
                       pw.Expanded(child: pw.Text(PdfUtils.reshape(isArabic ? 'النتيجة' : 'Result', reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold))),
                       pw.Expanded(child: pw.Text(PdfUtils.reshape(isArabic ? 'الوحدة' : 'Unit', reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold))),
                       pw.Expanded(child: pw.Text(PdfUtils.reshape(isArabic ? 'المعدل الطبيعي' : 'Normal Range', reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold))),
                     ],
                   ),
                 ),
                 ...req.results.entries.map((e) {
                    final test = labProvider.tests.firstWhere((t) => t.id == e.key, orElse: () => LabTest(id: '?', name: 'Unknown', department: '', sampleType: '', unit: '', normalRange: ''));
                   
                   return pw.Container(
                     padding: const pw.EdgeInsets.all(5),
                     decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: PdfColors.grey300))),
                     child: pw.Row(
                       children: [
                         pw.Expanded(child: pw.Text(PdfUtils.reshape(test.name, reverse: isArabic))),
                         pw.Expanded(child: pw.Text(PdfUtils.reshape(e.value, reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold))),
                         pw.Expanded(child: pw.Text(PdfUtils.reshape(test.unit, reverse: isArabic))),
                         pw.Expanded(child: pw.Text(PdfUtils.reshape(test.normalRange, reverse: isArabic), style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700))),
                       ],
                     ),
                   );
                 }).toList(),
               ],
             ),
           ),
           if (req.technicianNotes != null && req.technicianNotes!.isNotEmpty) ...[
             pw.SizedBox(height: 20),
             pw.Text(PdfUtils.reshape(isArabic ? 'ملاحظات:' : 'Notes:', reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
             pw.Text(PdfUtils.reshape(req.technicianNotes!, reverse: isArabic)),
           ],
        ],
      ),
    );

    await _saveAndOpenPdf(pdf, 'Lab_Report_${req.patientName}.pdf');
  }

  Future<void> _generateAndShowXRayPdf(XRayRequest req) async {
    final pdf = pw.Document();
    final theme = await PdfUtils.getPdfTheme();
    final clinic = context.read<ClinicProvider>();
    final l10n = context.read<L10nProvider>();
    final isArabic = l10n.locale.languageCode == 'ar';

    final logoImage = clinic.logoPath != null && File(clinic.logoPath!).existsSync()
        ? pw.MemoryImage(File(clinic.logoPath!).readAsBytesSync())
        : null;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        theme: theme,
        header: (pw.Context context) => PdfUtils.buildHeader(
          clinicName: clinic.name,
          clinicAddress: clinic.address,
          clinicPhone: clinic.phone,
          logo: logoImage,
          isArabic: isArabic,
          barcodeData: 'AZO:XRAY:${req.id}',
        ),
        footer: (pw.Context context) => PdfUtils.buildFooter(
          pageNumber: context.pageNumber,
          totalPages: context.pagesCount,
          isArabic: isArabic,
        ),
        build: (context) => [
          pw.SizedBox(height: 20),
          pw.Center(child: pw.Text(PdfUtils.reshape(isArabic ? 'تقارير الأشعة' : 'RADIOLOGY REPORT', reverse: isArabic), style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold))),
          pw.SizedBox(height: 10),
          pw.Center(child: pw.Text(PdfUtils.reshape(req.xrayTypeName, reverse: isArabic), style: const pw.TextStyle(fontSize: 18))),
          pw.SizedBox(height: 20),
          _buildPatientInfoForPdf(req.patientName, isArabic),
          pw.SizedBox(height: 20),
          if (req.technicianNotes != null && req.technicianNotes!.isNotEmpty) ...[
             pw.Text(PdfUtils.reshape(isArabic ? 'الملاحظات والنتائج:' : 'Report/Findings:', reverse: isArabic), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
             pw.SizedBox(height: 5),
             pw.Text(PdfUtils.reshape(req.technicianNotes!, reverse: isArabic)),
             pw.SizedBox(height: 20),
           ],
           if (req.resultFilePaths != null && req.resultFilePaths!.isNotEmpty)
             pw.Wrap(
               spacing: 10,
               runSpacing: 10,
               children: req.resultFilePaths!.take(4).map((path) { // Limit to 4 images for PDF to avoid overflow issues
                 if (File(path).existsSync()) {
                   return pw.Image(
                     pw.MemoryImage(File(path).readAsBytesSync()),
                     width: 200,
                     height: 200,
                     fit: pw.BoxFit.contain,
                   );
                 }
                 return pw.Container();
               }).toList(),
             ),
        ],
      ),
    );

    await _saveAndOpenPdf(pdf, 'XRay_Report_${req.patientName}.pdf');
  }

  pw.Widget _buildPdfHeader(ClinicProvider c, pw.MemoryImage? logo, bool isArabic) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
         if (logo != null) pw.Image(logo, width: 60, height: 60),
         pw.Column(
            crossAxisAlignment: isArabic ? pw.CrossAxisAlignment.end : pw.CrossAxisAlignment.start,
            children: [
              pw.Text(PdfUtils.reshape(c.name, reverse: isArabic), style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
              pw.Text(PdfUtils.reshape(c.address, reverse: isArabic), style: const pw.TextStyle(fontSize: 10)),
              pw.Text(PdfUtils.reshape(c.phone, reverse: isArabic), style: const pw.TextStyle(fontSize: 10)),
            ],
         ),
      ],
    );
  }

  pw.Widget _buildPatientInfoForPdf(String name, bool isArabic) {
     return pw.Row(
       children: [
         pw.Text(PdfUtils.reshape(isArabic ? 'اسم المريض: ' : 'Patient Name: ', reverse: isArabic), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
         pw.Text(PdfUtils.reshape(name, reverse: isArabic)),
       ],
     );
  }

  Future<void> _saveAndOpenPdf(pw.Document pdf, String fileName) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(await pdf.save());
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => PdfZoomViewerWidget(path: file.path, title: fileName)),
        );
      }
    } catch (e) {
      debugPrint('Error generating PDF: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error creating PDF: $e')));
      }
    }
  }

  void _showCompletedRequestDetails(BuildContext context, XRayRequest request) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(request.xrayTypeName),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.read<L10nProvider>().translate('technician_notes'), style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(request.technicianNotes ?? context.read<L10nProvider>().translate('not_provided'), style: const TextStyle(fontStyle: FontStyle.italic)),
              const SizedBox(height: 16),
              Text(context.read<L10nProvider>().translate('files_uploaded'), style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (request.resultFilePaths != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: request.resultFilePaths!.map((path) => 
                    InkWell(
                      onTap: () => _openRadiographFile(context, path, []),
                      child: SizedBox(width: 80, height: 80, child: _buildRadiographThumbnail(path))
                    )
                  ).toList(),
                )
              else
                Text(context.read<L10nProvider>().translate('no_images')),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('View Report'),
            onPressed: () {
               Navigator.pop(context);
               _generateAndShowXRayPdf(request);
            },
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _buildNewRequestButton(BuildContext context, String patientId) {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Tooltip(
        message: context.read<L10nProvider>().translate('new_xray_desc'),
        child: ElevatedButton.icon(
          onPressed: context.read<PermissionProvider>().canModifyData ? () => _showNewXRayRequestFlow(context, patientId) : null,
          icon: const Icon(Icons.add),
          label: Text(context.read<L10nProvider>().translate('new_xray_request')),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            backgroundColor: Colors.indigo,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
    );
  }

  void _showNewXRayRequestFlow(BuildContext context, String patientId) {
    // We'll reuse the category selection logic from XRayScreen, 
    // but in a bottom sheet for the patient context.
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _NewXRayRequestSheet(patientId: patientId),
    );
  }

  void _showAddCostDialog(BuildContext context, String patientId) {
    final serviceController = TextEditingController();
    final totalController = TextEditingController();
    final paidController = TextEditingController();
    String? selectedDepartment;
    ServiceItem? selectedService;
    String? docId;
    String? techId;
    bool isDevice = false;
    bool isMaterial = false;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final l10n = context.read<L10nProvider>();
          final services = context.read<ServiceProvider>().services;
          final departments = ['Clinic', 'Pharmacy', 'Laboratory', 'X-Ray'];
          final deptLabels = {
            'Clinic': 'dept_clinic',
            'Pharmacy': 'dept_pharmacy',
            'Laboratory': 'tab_laboratory',
            'X-Ray': 'dept_xray',
          };
          
          return AlertDialog(
            title: Text(l10n.translate('fin_add_service')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: selectedDepartment,
                    decoration: InputDecoration(labelText: l10n.translate('fin_dept_required')),
                    items: departments.map((d) => DropdownMenuItem(value: d, child: Text(l10n.translate(deptLabels[d] ?? d)))).toList(),
                    onChanged: (val) => setState(() => selectedDepartment = val),
                    validator: (val) => val == null ? l10n.translate('required_field') : null,
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<ServiceItem>(
                    value: selectedService,
                    decoration: InputDecoration(labelText: l10n.translate('fin_select_service')),
                    items: services.map((s) => DropdownMenuItem(
                      value: s,
                      child: Text('${s.name} (${context.read<CostProvider>().currency}${s.cost})'),
                    )).toList(),
                    onChanged: (val) {
                      setState(() {
                        selectedService = val;
                        if (val != null) {
                          serviceController.text = val.name;
                          totalController.text = val.cost.toString();
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  TextField(controller: serviceController, decoration: InputDecoration(labelText: l10n.translate('fin_service_name'))),
                  TextField(
                    controller: totalController, 
                    decoration: InputDecoration(labelText: l10n.translate('fin_total_amount')), 
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      TextInputFormatter.withFunction((oldValue, newValue) {
                        try {
                          final text = newValue.text;
                          if (text.isEmpty) return newValue;
                          if (text.split('.').length > 2) return oldValue;
                          return newValue;
                        } catch (e) { return oldValue; }
                      }),
                    ],
                    onChanged: (val) => setState(() {}),
                  ),
                  TextField(
                    controller: paidController, 
                    decoration: InputDecoration(labelText: l10n.translate('fin_paid_amount')), 
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      TextInputFormatter.withFunction((oldValue, newValue) {
                        try {
                          final text = newValue.text;
                          if (text.isEmpty) return newValue;
                          if (text.split('.').length > 2) return oldValue;
                          return newValue;
                        } catch (e) { return oldValue; }
                      }),
                    ],
                    onChanged: (val) => setState(() {}),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: CheckboxListTile(
                          title: Text(l10n.translate('fin_device'), style: const TextStyle(fontSize: 12)),
                          value: isDevice,
                          onChanged: (val) => setState(() => isDevice = val ?? false),
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      Expanded(
                        child: CheckboxListTile(
                          title: Text(l10n.translate('fin_material'), style: const TextStyle(fontSize: 12)),
                          value: isMaterial,
                          onChanged: (val) => setState(() => isMaterial = val ?? false),
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                  Builder(builder: (context) {
                    // Pick the doctor from the clinic's doctors so their percentage
                    // (dental clinic accounts screen) adds up; free text never matched anyone.
                    final perms = context.read<PermissionProvider>();
                    final doctors = perms.users
                        .where((u) => u.isActive && (u.defaultRole == UserRole.doctor || u.defaultRole == UserRole.dentist))
                        .toList();
                    final me = perms.currentUser;
                    if (docId == null && me != null && doctors.any((d) => d.id == me.id)) docId = me.id;
                    if (doctors.isEmpty) {
                      return TextField(
                        decoration: InputDecoration(labelText: l10n.translate('fin_doctor_id')),
                        onChanged: (val) => docId = val,
                      );
                    }
                    return DropdownButtonFormField<String>(
                      value: doctors.any((d) => d.id == docId) ? docId : null,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: l10n.isArabic ? 'الطبيب' : 'Doctor'),
                      items: [
                        DropdownMenuItem<String>(value: null, child: Text(l10n.isArabic ? 'بدون طبيب' : 'No doctor')),
                        for (final d in doctors) DropdownMenuItem<String>(value: d.id, child: Text(d.username, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (val) => setState(() => docId = val),
                    );
                  }),
                  TextField(
                    decoration: InputDecoration(labelText: l10n.translate('fin_technician_id')),
                    onChanged: (val) => techId = val,
                  ),
                  const SizedBox(height: 16),
                  Builder(
                    builder: (context) {
                      final total = double.tryParse(totalController.text) ?? 0;
                      final paid = double.tryParse(paidController.text) ?? 0;
                      final remaining = total - paid;
                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('${l10n.translate('fin_remaining')}:', style: const TextStyle(fontWeight: FontWeight.bold)),
                          Text(
                            '${remaining.toStringAsFixed(2)} ${context.read<CostProvider>().currency}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: remaining > 0 ? Colors.red : Colors.green,
                            ),
                          ),
                        ],
                      );
                    }
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
              TextButton(
                onPressed: context.read<PermissionProvider>().canModifyData ? () {
                  if (selectedDepartment == null) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please select a department')));
                    return;
                  }
                  final cost = Cost(
                    id: DateTime.now().millisecondsSinceEpoch.toString(),
                    patientId: patientId,
                    serviceName: serviceController.text,
                    totalAmount: double.tryParse(totalController.text) ?? 0,
                    paidAmount: double.tryParse(paidController.text) ?? 0,
                    date: DateTime.now(),
                    department: selectedDepartment,
                    doctorId: docId,
                    technicianId: techId,
                    isDevice: isDevice,
                    isMaterial: isMaterial,
                  );
                  context.read<CostProvider>().addCost(cost);
                  Navigator.pop(context);
                } : null,
                child: const Text('Add'),
              ),
            ],
          );
        }
      ),
    );
  }

  void _showCostDetailsModal(BuildContext context, Cost cost, String currency) {
    final l10n = context.read<L10nProvider>();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.receipt_long, color: Colors.blue),
            const SizedBox(width: 12),
            Expanded(child: Text(cost.serviceName, style: const TextStyle(fontSize: 18))),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildDetailRow(Icons.calendar_today, 'Date', DateFormat('yyyy-MM-dd HH:mm').format(cost.date)),
              const Divider(),
              _buildDetailRow(Icons.attach_money, 'Total Amount', '${cost.totalAmount.toStringAsFixed(2)} $currency', color: Colors.blue),
              _buildDetailRow(Icons.check_circle, 'Paid Amount', '${cost.paidAmount.toStringAsFixed(2)} $currency', color: Colors.green),
              _buildDetailRow(Icons.pending, 'Remaining', '${cost.remainingAmount.toStringAsFixed(2)} $currency', 
                color: cost.remainingAmount > 0 ? Colors.red : Colors.green),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          TextButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              Navigator.pop(context);
              _showDeleteCostDialog(context, cost);
            } : null,
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(IconData icon, String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color ?? Colors.grey),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showDeleteCostDialog(BuildContext context, Cost cost) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Record'),
        content: Text('Are you sure you want to delete the record for "${cost.serviceName}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: context.read<PermissionProvider>().canModifyData ? () {
              context.read<CostProvider>().deleteCost(cost.id);
              Navigator.pop(context);
            } : null,
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  void _showAddToQueueDialog(BuildContext context, Patient patient) {
    final l10n = context.read<L10nProvider>();
    String selectedService = 'consultation';
    
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: Text(l10n.translate('add_to_queue')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Add ${patient.name} to queue?'),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                value: selectedService,
                decoration: InputDecoration(
                  labelText: l10n.translate('service_type'),
                  border: const OutlineInputBorder(),
                ),
                items: ['consultation', 'checkup', 'emergency', 'surgery', 'other']
                    .map((s) => DropdownMenuItem(
                          value: s,
                          child: Text(l10n.translate(s)),
                        ))
                    .toList(),
                onChanged: (value) => setModalState(() => selectedService = value!),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.translate('cancel'))),
            ElevatedButton(
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                context.read<QueueProvider>().addToQueue(patient.name, selectedService);
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Patient added to queue')),
                );
              } : null,
              child: Text(l10n.translate('add')),
            ),
          ],
        ),
      ),
    );
  }

  /// Lets a doctor grant one or more colleagues collaborative access to this patient's case —
  /// the doctor-scoped patient list filter (`PatientProvider._fetchPatients`) already treats a
  /// shared doctor the same as the assigned/creating one, so this is a real access grant, not
  /// just a cosmetic tag. The target doctor gets a notification the moment it happens (see
  /// `PatientProvider._handleCaseShared`) — no need to tell them separately.
  void _showShareCaseDialog(BuildContext context, PatientProvider provider, Patient patient) {
    final l10n = context.read<L10nProvider>();
    final currentUserId = context.read<PermissionProvider>().currentUser?.id;
    final staff = context.read<MessageProvider>().staff;
    final doctors = staff.where((s) =>
        (s.defaultRole == 'DOCTOR' || s.defaultRole == 'DENTIST') && s.id != currentUserId).toList();

    final Set<String> selected = {};

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setModalState) {
          final alreadyShared = doctors.where((d) => patient.sharedWithDoctorIds.contains(d.id)).toList();
          final notYetShared = doctors.where((d) => !patient.sharedWithDoctorIds.contains(d.id)).toList();

          return AlertDialog(
            title: Text(l10n.translate('share_case')),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.translate('share_case_desc'), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    const SizedBox(height: 12),
                    if (alreadyShared.isNotEmpty) ...[
                      Text(l10n.translate('shared_with'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ...alreadyShared.map((d) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.check_circle, color: Colors.teal, size: 20),
                            title: Text(d.username),
                            trailing: IconButton(
                              icon: const Icon(Icons.close, size: 18, color: Colors.red),
                              tooltip: l10n.translate('unshare'),
                              onPressed: () {
                                provider.unshareWithDoctor(patient.id, d.id);
                                setModalState(() {});
                              },
                            ),
                          )),
                      const Divider(),
                    ],
                    if (notYetShared.isEmpty && alreadyShared.isEmpty)
                      Text(l10n.translate('no_other_doctors'), style: const TextStyle(color: Colors.grey))
                    else if (notYetShared.isNotEmpty) ...[
                      Text(l10n.translate('select_doctors'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ...notYetShared.map((d) => CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(d.username),
                            value: selected.contains(d.id),
                            onChanged: (checked) => setModalState(() {
                              if (checked == true) {
                                selected.add(d.id);
                              } else {
                                selected.remove(d.id);
                              }
                            }),
                          )),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(l10n.translate('cancel'))),
              ElevatedButton(
                onPressed: selected.isEmpty
                    ? null
                    : () {
                        provider.shareWithDoctors(patient.id, selected.toList());
                        Navigator.pop(dialogContext);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n.translate('case_shared_confirmation'))),
                        );
                      },
                child: Text(l10n.translate('share')),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPrescriptionTab(BuildContext context, Patient patient) {
    return Consumer<PrescriptionHistoryProvider>(
      builder: (context, prescriptionProvider, child) {
        final prescriptions = prescriptionProvider.search(patient.name);
        
        if (prescriptions.isEmpty) {
          return Center(
            child: Text(context.read<L10nProvider>().translate('no_prescriptions')),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: prescriptions.length,
          itemBuilder: (context, index) {
            final prescription = prescriptions[index];
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: ListTile(
                leading: const Icon(Icons.receipt_long, color: Colors.blue),
                title: Text(
                  DateFormat('yyyy-MM-dd HH:mm').format(prescription.date),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text('${prescription.drugs.length} ${context.read<L10nProvider>().translate('medications')}'),
                trailing: IconButton(
                  icon: const Icon(Icons.visibility),
                  onPressed: () {
                    // Show prescription details
                    showDialog(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text(context.read<L10nProvider>().translate('prescription_details')),
                        content: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (prescription.notes.isNotEmpty) ...[
                                Text('${context.read<L10nProvider>().translate('notes')}: ${prescription.notes}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                              ],
                              Text('${context.read<L10nProvider>().translate('medications')}:', style: const TextStyle(fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4),
                              ...prescription.drugs.map((drug) {
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 4.0),
                                  child: Text('• ${drug.name}${drug.instructions.isNotEmpty ? " - ${drug.instructions}" : ""}'),
                                );
                              }).toList(),
                            ],
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: Text(context.read<L10nProvider>().translate('close')),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showRadiographForTooth(BuildContext context, String toothId) {
    final patient = context.read<PatientProvider>().getPatientById(widget.patientId);
    if (patient == null) return;

    final matchingRadiographs = <String>[];
    patient.radiographTags.forEach((path, tags) {
      if (tags.contains(toothId)) {
        matchingRadiographs.add(path);
      }
    });

    if (matchingRadiographs.isEmpty) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => Container(
        height: MediaQuery.of(context).size.height * 0.8,
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text('Radiographs for Tooth #$toothId', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 16),
            Expanded(
              child: ListView.builder(
                itemCount: matchingRadiographs.length,
                itemBuilder: (context, index) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16.0),
                    child: InteractiveViewer(
                      child: _patientFileImage(matchingRadiographs[index]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
     );
  }

  Widget _buildTreatmentPlanTab(BuildContext context, Patient patient) {
    return Column(
      children: [
        Expanded(
          child: patient.treatmentPlans.isEmpty
              ? Center(child: Text(context.read<L10nProvider>().translate('history_empty')))
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: patient.treatmentPlans.length,
                  itemBuilder: (context, index) {
                    final plan = patient.treatmentPlans[index];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      elevation: 2,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    plan.type,
                                    style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold),
                                  ),
                                ),
                                Text(
                                  DateFormat('yyyy-MM-dd HH:mm').format(plan.date),
                                  style: TextStyle(color: Colors.grey[500], fontSize: 12),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (plan.toothIds.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8.0),
                                child: Text(context.read<L10nProvider>().translate('teeth_label', arguments: {'teeth': plan.toothIds.map((id) => '#${_getToothLabel(id)}').join(", ")}), style: const TextStyle(fontWeight: FontWeight.bold)),
                              ),
                            Text(context.read<L10nProvider>().translate('doctor_label', arguments: {'name': plan.doctorName}), style: const TextStyle(fontWeight: FontWeight.w500)),
                            const SizedBox(height: 12),
                            Text(context.read<L10nProvider>().translate('services_label'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            const SizedBox(height: 4),
                            ...plan.services.map((s) => Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('• ${s.name}${s.toothId != null ? " (#${_getToothLabel(s.toothId!)})" : ""}', style: const TextStyle(fontSize: 13)),
                                  Text('\$${s.cost.toStringAsFixed(2)}', style: const TextStyle(fontSize: 13)),
                                ],
                              ),
                            )),
                            const Divider(height: 24),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(context.read<L10nProvider>().translate('total_cost_label'), style: const TextStyle(fontWeight: FontWeight.bold)),
                                Text(
                                  '\$${NumberFormat("#,###.##").format(plan.totalCost)}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.green),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Paid Amount', style: TextStyle(fontSize: 13, color: Colors.grey)),
                              Text('\$${plan.totalPaid.toStringAsFixed(2)}', style: const TextStyle(fontSize: 13, color: Colors.blue)),
                            ],
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Remaining', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                              Text(
                                '\$${(plan.totalCost - plan.totalPaid).toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: (plan.totalCost - plan.totalPaid) > 0 ? Colors.red : Colors.green,
                                ),
                              ),
                            ],
                          ),
                          if (plan.payments.isNotEmpty) ...[
                            const Divider(),
                            Text(context.read<L10nProvider>().translate('payment_history_label'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            Column(
                              children: plan.payments.map((p) => Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(DateFormat('yyyy-MM-dd').format(p.date), style: const TextStyle(fontSize: 10)),
                                  Text('\$${p.amount.toStringAsFixed(2)}', style: const TextStyle(fontSize: 10)),
                                ],
                              )).toList(),
                            ),
                          ],
                            if (plan.notes.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text('${context.read<L10nProvider>().translate('notes')}: ${plan.notes}', style: TextStyle(color: Colors.grey[600], fontStyle: FontStyle.italic)),
                            ],
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined, color: Colors.blue),
                                  onPressed: context.read<PermissionProvider>().canModifyData ? () => _showTreatmentPlanDialog(context, existingPlan: plan) : null,
                                ),
                                IconButton(
                                  icon: const Icon(Icons.print_outlined, color: Colors.green),
                                  onPressed: () => _printTreatmentPlanThermal(plan, patient),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                                  onPressed: context.read<PermissionProvider>().canModifyData ? () => _confirmDeleteTreatmentPlan(context, plan.id) : null,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: Tooltip(
            message: context.read<L10nProvider>().translate('add_treatment_plan_desc'),
            child: ElevatedButton.icon(
              onPressed: context.read<PermissionProvider>().canModifyData ? () => _showTreatmentPlanDialog(context) : null,
              icon: const Icon(Icons.add, color: Colors.white),
              label: Text(context.read<L10nProvider>().translate('add_treatment_plan'), style: const TextStyle(color: Colors.white)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blueAccent,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _printTreatmentPlanThermal(TreatmentPlan plan, Patient patient) async {
    final printerProvider = context.read<PrinterProvider>();
    
    setState(() {
      _currentPrintData = {
        'patient': patient.name,
        'doctor': 'Dr. ${plan.doctorName}',
        'treatment_type': plan.type,
        'teeth': plan.toothIds.isEmpty ? '-' : plan.toothIds.map((id) => '#${_getToothLabel(id)}').join(", "),
        'services': plan.services.map((s) => '• ${s.name}: \$${s.cost.toStringAsFixed(2)}').join('\n'),
        'total_cost': '\$${plan.totalCost.toStringAsFixed(2)}',
        'amount_paid': '\$${plan.totalPaid.toStringAsFixed(2)}',
        'amount_remaining': '\$${(plan.totalCost - plan.totalPaid).toStringAsFixed(2)}',
      };
    });

    try {
      final pngBytes = await captureBoundaryPng(_printKey, settle: const Duration(milliseconds: 400));
      if (pngBytes == null) return;
      final ok = await printerProvider.printReceiptImage(pngBytes);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ok ? 'Sent to thermal printer!' : 'Could not reach the printer'),
        ));
      }
    } catch (e) {
      debugPrint('Error printing treatment plan: $e');
    }
  }

  void _confirmDeleteTreatmentPlan(BuildContext context, String planId) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Treatment Plan'),
        content: const Text('Are you sure you want to delete this treatment plan?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              context.read<PatientProvider>().deleteTreatmentPlan(widget.patientId, planId);
              Navigator.pop(context);
            },
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  void _showTreatmentPlanDialog(BuildContext context, {String? initialToothId, TreatmentPlan? existingPlan}) {
    final TextEditingController doctorController = TextEditingController(text: existingPlan?.doctorName ?? '');
    final TextEditingController typeController = TextEditingController(text: existingPlan?.type ?? '');
    final TextEditingController notesController = TextEditingController(text: existingPlan?.notes ?? '');
    final TextEditingController remainingController = TextEditingController();
    
    List<ServicePerformed> selectedServices = existingPlan != null ? List.from(existingPlan.services) : [];
    List<Payment> payments = existingPlan != null ? List.from(existingPlan.payments) : [];
    final Map<int, Map<String, dynamic>> rowStates = {};

    List<String> selectedToothIds = initialToothId != null 
        ? [initialToothId] 
        : (existingPlan?.toothIds ?? []);
    
    final patient = context.read<PatientProvider>().getPatientById(widget.patientId);
    if (existingPlan == null && initialToothId != null && patient != null) {
      doctorController.text = patient.toothDoctors[initialToothId] ?? '';
    }

    void updateRemaining(double total) {
      final totalPaid = payments.fold(0.0, (sum, p) => sum + p.amount);
      final remaining = total - totalPaid;
      remainingController.text = NumberFormat("#,###.##").format(remaining);
    }

    void showEditServiceFinancials(BuildContext ctx, int index, ServicePerformed service, Function(ServicePerformed) onUpdate) {
      final priceCtrl = TextEditingController(text: service.cost.toString());
      final expenseCtrl = TextEditingController(text: service.expense.toString());
      final pctCtrl = TextEditingController(text: service.doctorPercentage.toString());

      showDialog(
        context: ctx,
        builder: (dCtx) => AlertDialog(scrollable: true, 
          title: Text('Edit Service Financials: ${service.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: priceCtrl,
                decoration: const InputDecoration(labelText: 'Price (Patient Pays)', suffixText: 'IQD'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: expenseCtrl,
                decoration: const InputDecoration(labelText: 'Clinic Expense (Cost)', suffixText: 'IQD'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pctCtrl,
                decoration: const InputDecoration(labelText: 'Doctor Percentage', suffixText: '%'),
                keyboardType: TextInputType.number,
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () {
                final newService = ServicePerformed(
                  name: service.name,
                  toothId: service.toothId,
                  cost: double.tryParse(priceCtrl.text) ?? 0,
                  expense: double.tryParse(expenseCtrl.text) ?? 0,
                  doctorPercentage: double.tryParse(pctCtrl.text) ?? 0,
                );
                onUpdate(newService);
                Navigator.pop(dCtx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
    }

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          final services = context.read<ServiceProvider>().services;
          final totalCost = selectedServices.fold(0.0, (sum, s) => sum + s.cost);
          final totalExpense = selectedServices.fold(0.0, (sum, s) => sum + s.expense);
          final totalIncome = totalCost - totalExpense;
          final totalDoctorShare = selectedServices.fold(0.0, (sum, s) => sum + s.doctorShare);
          final netIncome = totalIncome - totalDoctorShare;
          
          if (remainingController.text.isEmpty) {
            updateRemaining(totalCost);
          }

          return Dialog(
            insetPadding: const EdgeInsets.all(16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(existingPlan != null ? 'Edit Treatment Details' : 'Add Treatment Details', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 20),
                    TextField(
                      controller: typeController,
                      decoration: const InputDecoration(labelText: 'Treatment Type (Ex: Exo, Endo, Cleaning...)', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 16),
                    Consumer<PermissionProvider>(
                       builder: (context, permissionProvider, child) {
                        final doctors = permissionProvider.users.where((u) => u.defaultRole == UserRole.doctor).toList();
                        final doctorNames = doctors.map((u) => u.username).toList();
                        if (doctorController.text.isEmpty && doctorNames.isNotEmpty) {
                          doctorController.text = doctorNames.first;
                        }
                        return DropdownButtonFormField<String>(
                          value: doctorNames.contains(doctorController.text) ? doctorController.text : (doctorNames.isNotEmpty ? doctorNames.first : null),
                          decoration: const InputDecoration(labelText: 'Doctor Name', border: OutlineInputBorder(), prefixIcon: Icon(Icons.person)),
                          items: doctorNames.map((name) => DropdownMenuItem(value: name, child: Text(name))).toList(),
                          onChanged: (value) { if (value != null) doctorController.text = value; },
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    ToothSelectionChart(
                      isMultiSelect: true,
                      selectedTeeth: selectedToothIds,
                      onSelectionChanged: context.read<PermissionProvider>().canModifyData ? (List<String> selection) => setModalState(() => selectedToothIds = List.from(selection)) : null,
                    ),
                    const SizedBox(height: 20),
                    const Text('Select Services', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: services.map((s) {
                        final isSelected = selectedServices.any((item) => item.name == s.name);
                        return FilterChip(
                          label: Text('${s.name} (\$${s.cost})'),
                          selected: isSelected,
                          onSelected: context.read<PermissionProvider>().canModifyData ? (selected) {
                            setModalState(() {
                              if (selected) {
                                if (selectedToothIds.isEmpty) {
                                  selectedServices.add(ServicePerformed(name: s.name, cost: s.cost));
                                } else {
                                  for (final toothId in selectedToothIds) {
                                    selectedServices.add(ServicePerformed(name: s.name, cost: s.cost, toothId: toothId));
                                  }
                                }
                              } else {
                                selectedServices.removeWhere((item) => item.name == s.name);
                              }
                              updateRemaining(totalCost);
                            });
                          } : null,
                        );
                      }).toList(),
                    ),
                    if (selectedServices.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text('Applied Services (Tap to Edit Financials):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const SizedBox(height: 8),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 250),
                        decoration: BoxDecoration(
                          color: Colors.grey[100], 
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.grey[300]!),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: selectedServices.length,
                          separatorBuilder: (ctx, i) => const Divider(height: 1),
                          itemBuilder: (context, idx) {
                            final s = selectedServices[idx];
                            return ListTile(
                              dense: true,
                              title: Text('${s.name} ${s.toothId != null ? "(#${_getToothLabel(s.toothId!)})" : ""}'),
                              subtitle: Text(
                                'Exp: \$${s.expense.toStringAsFixed(0)} | Dr: ${s.doctorPercentage.toStringAsFixed(0)}% (\$${s.doctorShare.toStringAsFixed(0)})',
                                style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('\$${s.cost.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    icon: const Icon(Icons.edit, size: 18, color: Colors.blue),
                                    onPressed: context.read<PermissionProvider>().canModifyData ? () => showEditServiceFinancials(context, idx, s, (updated) {
                                      setModalState(() {
                                        selectedServices[idx] = updated;
                                        updateRemaining(selectedServices.fold(0.0, (sum, s) => sum + s.cost));
                                      });
                                    }) : null,
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.remove_circle_outline, size: 18, color: Colors.red),
                                    onPressed: context.read<PermissionProvider>().canModifyData ? () {
                                      setModalState(() {
                                        selectedServices.removeAt(idx);
                                        updateRemaining(selectedServices.fold(0.0, (sum, s) => sum + s.cost));
                                      });
                                    } : null,
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.teal.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.teal.shade200),
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Total Rev (Patient Pays):', style: TextStyle(fontSize: 12)),
                                Text('\$${totalCost.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                              ],
                            ),
                             Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Total Clinic Expense:', style: TextStyle(fontSize: 12, color: Colors.red)),
                                Text('-\$${totalExpense.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
                              ],
                            ),
                            const Divider(),
                             Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Est. Doctor Share:', style: TextStyle(fontSize: 12, color: Colors.orange)),
                                Text('-\$${totalDoctorShare.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orange)),
                              ],
                            ),
                             Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Net Clinic Income:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.green)),
                                Text('\$${netIncome.toStringAsFixed(0)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 13)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    TextField(
                      controller: notesController,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 24),
                    const Text('Payments', style: TextStyle(fontWeight: FontWeight.bold)),
                         IconButton(
                          icon: const Icon(Icons.add_circle, color: Colors.green),
                          onPressed: context.read<PermissionProvider>().canModifyData ? () {
                            setModalState(() {
                              payments.add(Payment(amount: 0, date: DateTime.now()));
                              updateRemaining(totalCost);
                            });
                          } : null,
                        ),
                    ...payments.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final p = entry.value;
                      final NumberFormat formatter = NumberFormat("#,###.##");
                      final initialText = p.amount == 0 ? '' : formatter.format(p.amount);
                      final amtController = TextEditingController(text: initialText);
                      
                      rowStates.putIfAbsent(idx, () => {'isUSD': false, 'exchangeRate': 1.0, 'usdAmount': 0.0});

                      return StatefulBuilder(
                        builder: (context, setRowState) {
                          final state = rowStates[idx]!;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12.0),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    const Text('IQD'),
                                    Switch(
                                      value: state['isUSD'],
                                      onChanged: (val) => setRowState(() => state['isUSD'] = val),
                                    ),
                                    const Text('USD'),
                                    const Spacer(),
                                    IconButton(
                                      icon: const Icon(Icons.remove_circle, color: Colors.red),
                                      onPressed: context.read<PermissionProvider>().canModifyData ? () {
                                        setModalState(() {
                                          payments.removeAt(idx);
                                          rowStates.remove(idx);
                                          updateRemaining(totalCost);
                                        });
                                      } : null,
                                    ),
                                  ],
                                ),
                                if (state['isUSD'])
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          decoration: const InputDecoration(labelText: 'USD \$', border: OutlineInputBorder()),
                                          keyboardType: TextInputType.number,
                                          onChanged: (val) {
                                            state['usdAmount'] = double.tryParse(val.replaceAll(',', '')) ?? 0;
                                            final calculatedIQD = state['usdAmount'] * state['exchangeRate'];
                                            amtController.text = formatter.format(calculatedIQD);
                                            payments[idx] = Payment(amount: calculatedIQD, date: p.date, currency: 'USD', exchangeRate: state['exchangeRate'], originalAmount: state['usdAmount']);
                                            setModalState(() => updateRemaining(totalCost));
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: TextField(
                                          decoration: const InputDecoration(labelText: 'Rate', border: OutlineInputBorder()),
                                          keyboardType: TextInputType.number,
                                          onChanged: (val) {
                                            state['exchangeRate'] = double.tryParse(val.replaceAll(',', '')) ?? 1.0;
                                            final calculatedIQD = state['usdAmount'] * state['exchangeRate'];
                                            amtController.text = formatter.format(calculatedIQD);
                                            payments[idx] = Payment(amount: calculatedIQD, date: p.date, currency: 'USD', exchangeRate: state['exchangeRate'], originalAmount: state['usdAmount']);
                                            setModalState(() => updateRemaining(totalCost));
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: amtController,
                                  keyboardType: TextInputType.number,
                                  readOnly: state['isUSD'], 
                                  decoration: const InputDecoration(labelText: 'Amount (IQD)', border: OutlineInputBorder()),
                                  onChanged: (val) {
                                    if (!state['isUSD']) {
                                      final numericVal = double.tryParse(val.replaceAll(',', '')) ?? 0;
                                      payments[idx] = Payment(amount: numericVal, date: p.date, currency: 'IQD');
                                      setModalState(() => updateRemaining(totalCost));
                                    }
                                  },
                                ),
                                OutlinedButton(
                                  onPressed: () async {
                                    final picked = await showDatePicker(context: context, initialDate: p.date, firstDate: DateTime(2000), lastDate: DateTime(2100));
                                    if (picked != null) setModalState(() => payments[idx] = Payment(amount: p.amount, date: picked, currency: p.currency));
                                  },
                                  child: Text(DateFormat('yyyy-MM-dd').format(p.date)),
                                ),
                                const Divider(),
                              ],
                            ),
                          );
                        }
                      );
                    }).toList(),
                    const SizedBox(height: 16),
                    TextField(
                      controller: remainingController,
                      readOnly: true,
                      decoration: const InputDecoration(labelText: 'Remaining Balance (Auto)', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))),
                        const SizedBox(width: 16),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: context.read<PermissionProvider>().canModifyData ? () {
                              if (typeController.text.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter treatment type')));
                                return;
                              }
                              final plan = TreatmentPlan(
                                id: existingPlan?.id ?? const Uuid().v4(),
                                patientId: widget.patientId,
                                type: typeController.text,
                                toothIds: selectedToothIds,
                                doctorName: doctorController.text,
                                services: selectedServices,
                                totalCost: totalCost,
                                notes: notesController.text,
                                payments: payments,
                                date: existingPlan?.date ?? DateTime.now(),
                              );

                              if (existingPlan == null) context.read<PatientProvider>().addTreatmentPlan(widget.patientId, plan);
                              else context.read<PatientProvider>().updateTreatmentPlan(widget.patientId, plan);
                              
                              if (initialToothId == null) {
                                // Logic updating cost records (omitted for brevity)
                              }
                              Navigator.pop(context);
                            } : null,
                            style: ElevatedButton.styleFrom(backgroundColor: Colors.blue),
                            child: const Text('Save Details', style: TextStyle(color: Colors.white)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildOralExaminationTab(BuildContext context, Patient patient) {
    final examinationItems = [
      'Salivary Gland',
      'Mucosa',
      'Palate',
      'Occlusion',
      'Gingiva',
      'Tongue',
      'Lips'
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.read<L10nProvider>().translate('soft_tissue_exam'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Card(
            child: Column(
              children: examinationItems.map((item) {
                final status = patient.oralExamination[item] ?? 'healthy';
                return ListTile(
                  title: Text(item),
                  trailing: _buildStatusBatch(context, status),
                  onTap: () {
                    if (!context.read<PermissionProvider>().canModifyData) return;
                    final nextStatus = _getNextStatus(status);
                    final updatedExams = Map<String, String>.from(patient.oralExamination);
                    updatedExams[item] = nextStatus;
                    context.read<PatientProvider>().updatePatient(patient.copyWith(oralExamination: updatedExams));
                  },
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 20),
          const Text('Chief Complaint', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          _buildNoteField('Chief Complaint', TextEditingController(text: patient.chiefComplaint), (val) {
             context.read<PatientProvider>().updatePatient(patient.copyWith(chiefComplaint: val));
          }),
          const SizedBox(height: 15),
          const Text('Diagnosis', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          _buildNoteField('Diagnosis', TextEditingController(text: patient.diagnosis), (val) {
             context.read<PatientProvider>().updatePatient(patient.copyWith(diagnosis: val));
          }),
          const SizedBox(height: 15),
          const Text('Additional Notes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          _buildNoteField('Additional Notes', TextEditingController(text: patient.additionalExamNotes), (val) {
             context.read<PatientProvider>().updatePatient(patient.copyWith(additionalExamNotes: val));
          }),
          const SizedBox(height: 20),
          const Text('Diseases and Conditions of Mouth', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _buildOralConditionChips(context, patient),
          const SizedBox(height: 12),
          const SizedBox(height: 12),
          // Button is already inside _buildOralConditionChips
        ],
      ),
    );
  }



  Widget _buildStatusBatch(BuildContext context, String status) {
    Color color;
    String label;
    switch (status) {
      case 'pathological':
        color = Colors.red;
        label = 'Pathological';
        break;
      case 'need_attention':
        color = Colors.orange;
        label = 'Need Attention';
        break;
      default:
        color = Colors.green;
        label = 'Healthy';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: color),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold)),
    );
  }

  String _getNextStatus(String current) {
    if (current == 'healthy') return 'pathological';
    if (current == 'pathological') return 'need_attention';
    return 'healthy';
  }

  Widget _buildNoteField(String title, TextEditingController controller, Function(String) onSave) {
    return StatefulBuilder(
      builder: (context, setState) {
        final canEdit = context.watch<PermissionProvider>().canModifyData;
        return Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 2,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                enabled: canEdit,
                // Scroll the field well clear of the keyboard, not just its last line.
                scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  suffixIcon: ExpandEditorButton(
                    controller: controller,
                    title: title,
                    enabled: canEdit,
                    onSaved: onSave,
                  ),
                ),
                onChanged: onSave,
              ),
            ),
            IconButton(
              icon: Icon(_isListening ? Icons.mic : Icons.mic_none, color: _isListening ? Colors.red : Colors.blue),
              onPressed: context.read<PermissionProvider>().canModifyData ? () {
                _listen(controller).then((_) {
                  onSave(controller.text);
                  setState(() {});
                });
              } : null,
            ),
          ],
        );
      },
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

  // --- Laboratory Tab ---

  Widget _buildLaboratoryTab(BuildContext context, String patientId) {
    return Consumer<LaboratoryProvider>(
      builder: (context, provider, child) {
        final pending = provider.pendingRequests.where((r) => r.patientId == patientId).toList();
        final completed = provider.completedRequests.where((r) => r.patientId == patientId).toList();

        if (pending.isEmpty && completed.isEmpty) {
          return Column(
            children: [
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.biotech_outlined, size: 64, color: Colors.grey.shade300),
                      const SizedBox(height: 16),
                      Text(context.read<L10nProvider>().translate('no_lab_activity'), style: const TextStyle(color: Colors.grey)),
                    ],
                  ),
                ),
              ),
              _buildNewLabRequestButton(context, patientId),
            ],
          );
        }

        return Column(
          children: [
            Expanded(
              child: ListView(
                children: [
                  if (pending.isNotEmpty) ...[
                    _buildLabSectionHeader(context.read<L10nProvider>().translate('pending_lab_tests'), Colors.orange.shade700, Colors.orange.shade50),
                    ...pending.map((req) => _buildLabRequestTile(context, provider, req)),
                  ],
                  if (completed.isNotEmpty) ...[
                    _buildLabSectionHeader(context.read<L10nProvider>().translate('completed_lab_tests'), Colors.green.shade700, Colors.green.shade50),
                    ...completed.map((req) => _buildLabRequestTile(context, provider, req)),
                  ],
                ],
              ),
            ),
            _buildNewLabRequestButton(context, patientId),
          ],
        );
      },
    );
  }

  Widget _buildLabRequestTile(BuildContext context, LaboratoryProvider provider, LabRequest req) {
    final isCompleted = req.status == 'completed';
    final l10n = context.read<L10nProvider>();
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: isCompleted ? Colors.green.shade100 : Colors.indigo.shade100,
          child: Icon(
            isCompleted ? Icons.check_circle : Icons.biotech, 
            size: 20, 
            color: isCompleted ? Colors.green.shade700 : Colors.indigo.shade700
          ),
        ),
        title: Text(req.groupName ?? context.read<L10nProvider>().translate('general_lab_tests'), style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${req.testIds.length} ${l10n.translate('tests_count_label')} | ${DateFormat('MMM dd, HH:mm').format(req.date)}'),
            Row(
              children: [
                if (req.sentToAccountant) ...[
                  Text('\$${req.totalPrice.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green, fontSize: 12)),
                  const SizedBox(width: 8),
                  Text(
                    l10n.translate(req.paymentStatus) ?? req.paymentStatus.toUpperCase(),
                    style: TextStyle(
                      color: req.paymentStatus == 'paid' ? Colors.green : Colors.orange,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ] else
                  Text(l10n.translate('not_sent_to_accountant') ?? 'Waiting for pricing', style: const TextStyle(fontSize: 11, color: Colors.grey)),
              ],
            ),
          ],
        ),
        trailing: !isCompleted ? IconButton(
          icon: const Icon(Icons.delete_outline, color: Colors.red),
          onPressed: context.read<PermissionProvider>().canModifyData ? () => provider.deleteRequest(req.id) : null,
        ) : const Icon(Icons.chevron_right),
        onTap: isCompleted ? () {
           // Show results summary
           showDialog(
             context: context,
             builder: (ctx) => AlertDialog(
               title: Text('${context.read<L10nProvider>().translate('lab_results_title')}: ${req.groupName ?? context.read<L10nProvider>().translate('tests_count_label')}'),
               content: Column(
                 mainAxisSize: MainAxisSize.min,
                 children: req.results.entries.map((e) {
                    final test = provider.tests.firstWhere((t) => t.id == e.key, orElse: () => LabTest(id: '?', name: req.testIds.contains(e.key) ? context.read<L10nProvider>().translate('test_label') : context.read<L10nProvider>().translate('unknown_label'), department: '', sampleType: '', unit: '', normalRange: ''));
                    return ListTile(
                      dense: true,
                      title: Text(test.name),
                      trailing: Text('${e.value} ${test.unit}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    );
                 }).toList(),

               ),
               actions: [
                 TextButton.icon(
                   icon: const Icon(Icons.picture_as_pdf),
                   label: Text(context.read<L10nProvider>().translate('view_report')),
                   onPressed: () {
                      Navigator.pop(ctx);
                      _generateAndShowLabPdf(req);
                   },
                 ),
                 TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.read<L10nProvider>().translate('close')))
               ],
             ),
           );
        } : null,
      ),
    );
  }

  Widget _buildNewLabRequestButton(BuildContext context, String patientId) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Tooltip(
        message: context.read<L10nProvider>().translate('order_lab_desc'),
        child: ElevatedButton.icon(
          onPressed: context.read<PermissionProvider>().canModifyData ? () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (context) => _NewLabOrderSheet(patientId: patientId),
          ) : null,
          icon: const Icon(Icons.add),
          label: Text(context.read<L10nProvider>().translate('order_lab_tests')),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            backgroundColor: Colors.indigo,
            foregroundColor: Colors.white,
          ),
        ),
      ),
    );
  }

  Widget _buildLabSectionHeader(String title, Color textColor, Color bgColor) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      margin: const EdgeInsets.only(top: 16, bottom: 8),
      decoration: BoxDecoration(color: bgColor),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(color: textColor, fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 1.1),
      ),
    );
  }

  Widget _buildCosmeticTab(BuildContext context, String patientId) {
    final patient = context.read<PatientProvider>().getPatientById(patientId);
    if (patient == null) return const Center(child: Text('Patient not found'));

    return Consumer<CosmeticProvider>(
      builder: (context, provider, child) {
        final sessions = provider.sessions.where((s) => s.patientId == patientId).toList();

        if (sessions.isEmpty) {
          return Column(
            children: [
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.face_retouching_natural, size: 64, color: Colors.grey.shade300),
                      const SizedBox(height: 16),
                      Text(context.read<L10nProvider>().translate('no_cosmetic_sessions_msg'), style: const TextStyle(color: Colors.grey)),
                    ],
                  ),
                ),
              ),
              _buildNewCosmeticRequestButton(context, patientId),
            ],
          );
        }

        final permissions = context.watch<PermissionProvider>();
        final currentUser = permissions.currentUser;
        final bool isStaffRestricted = currentUser != null && 
            currentUser.defaultRole != UserRole.admin && 
            currentUser.defaultRole != UserRole.doctor;

        final filteredSessions = sessions.where((s) {
          if (!isStaffRestricted) return true;
          return (s.visits).any((v) => v.staffId == currentUser.id);
        }).toList();

        final laserSessions = filteredSessions.where((s) => s is LaserSession).toList();
        final botoxSessions = filteredSessions.where((s) => s is BotoxSession).toList();
        final fillerSessions = filteredSessions.where((s) => s is FillerSession).toList();
        final skinCareSessions = filteredSessions.where((s) => s is SkinCareSession).toList();

        return Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (botoxSessions.isNotEmpty) ...[
                    _buildCosmeticSectionHeader('Botox Sessions (جلسات البوتوكس)', Colors.deepPurple.shade700, Colors.deepPurple.shade50),
                    ...botoxSessions.map((s) => CosmeticSessionCard(session: s, provider: provider, patientSex: patient.sex)),
                  ],
                  if (fillerSessions.isNotEmpty) ...[
                    _buildCosmeticSectionHeader('Filler Sessions (جلسات الفيلر)', Colors.blue.shade700, Colors.blue.shade50),
                    ...fillerSessions.map((s) => CosmeticSessionCard(session: s, provider: provider, patientSex: patient.sex)),
                  ],
                  if (laserSessions.isNotEmpty) ...[
                    _buildCosmeticSectionHeader('Laser Sessions (جلسات الليزر)', Colors.red.shade700, Colors.red.shade50),
                    ...laserSessions.map((s) => CosmeticSessionCard(session: s, provider: provider, patientSex: patient.sex)),
                  ],
                  if (skinCareSessions.isNotEmpty) ...[
                    _buildCosmeticSectionHeader('Skin Care Sessions (جلسات العناية بالبشرة)', Colors.green.shade700, Colors.green.shade50),
                    ...skinCareSessions.map((s) => CosmeticSessionCard(session: s, provider: provider, patientSex: patient.sex)),
                  ],
                ],
              ),
            ),
            _buildNewCosmeticRequestButton(context, patientId),
          ],
        );
      },
    );
  }

  Widget _buildCosmeticSectionHeader(String title, Color textColor, Color bgColor) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        title,
        style: TextStyle(color: textColor, fontWeight: FontWeight.bold, fontSize: 13),
      ),
    );
  }

  Widget _buildNewCosmeticRequestButton(BuildContext context, String patientId) {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: SizedBox(
        width: double.infinity,
        height: 50,
        child: ElevatedButton.icon(
          onPressed: context.read<PermissionProvider>().canModifyData ? () {
            showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              builder: (context) => Container(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(context.read<L10nProvider>().translate('select_service_type'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(context.read<L10nProvider>().translate('new_cosmetic_desc'), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    const SizedBox(height: 24),
                    ListTile(
                      leading: const Icon(Icons.bolt, color: Colors.orange),
                      title: Text(context.read<L10nProvider>().translate('laser_tab')),
                      onTap: () {
                        final provider = context.read<PatientProvider>();
                        final patient = provider.getPatientById(patientId);
                        Navigator.pop(context);
                        _showCosmeticCreationSheet(CosmeticServiceType.laser, patientId, patient?.sex ?? 'female');
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.face_retouching_natural, color: Colors.purple),
                      title: Text(context.read<L10nProvider>().translate('botox_tab')),
                      onTap: () {
                        final provider = context.read<PatientProvider>();
                        final patient = provider.getPatientById(patientId);
                        Navigator.pop(context);
                        _showCosmeticCreationSheet(CosmeticServiceType.botox, patientId, patient?.sex ?? 'female');
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.opacity, color: Colors.blue),
                      title: Text(context.read<L10nProvider>().translate('filler_tab')),
                      onTap: () {
                        final provider = context.read<PatientProvider>();
                        final patient = provider.getPatientById(patientId);
                        Navigator.pop(context);
                        _showCosmeticCreationSheet(CosmeticServiceType.filler, patientId, patient?.sex ?? 'female');
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.auto_awesome, color: Colors.green),
                      title: Text(context.read<L10nProvider>().translate('skin_care_tab')),
                      onTap: () {
                        final provider = context.read<PatientProvider>();
                        final patient = provider.getPatientById(patientId);
                        Navigator.pop(context);
                        _showCosmeticCreationSheet(CosmeticServiceType.skinCare, patientId, patient?.sex ?? 'female');
                      },
                    ),
                  ],
                ),
              ),
            );
          } : null,
          icon: const Icon(Icons.add),
          label: Text(context.read<L10nProvider>().translate('new_cosmetic_session_btn')),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.teal,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
    );
  }

  void _showCosmeticCreationSheet(CosmeticServiceType type, String patientId, String sex) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => CosmeticSessionSheet(
        type: type, 
        provider: context.read<CosmeticProvider>(),
        patientId: patientId,
        patientSex: sex,
      ),
    );
  }
}

// --- X-Ray Sub-tabs & Sheet ---

class _NewXRayRequestSheet extends StatefulWidget {
  final String patientId;
  const _NewXRayRequestSheet({required this.patientId});

  @override
  State<_NewXRayRequestSheet> createState() => _NewXRayRequestSheetState();
}

class _NewXRayRequestSheetState extends State<_NewXRayRequestSheet> {
  String? _selectedCategory;
  bool _isManualEntry = false;
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _manualNameController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  String _manualModality = '2D X-Ray';

  @override
  void dispose() {
    _searchController.dispose();
    _manualNameController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final xrayProvider = context.watch<XRayProvider>();
    final l10n = context.watch<L10nProvider>();
    final patientProvider = context.watch<PatientProvider>();
    final patient = patientProvider.getPatientById(widget.patientId);
    final provider = xrayProvider;

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Container(
          // Lift the sheet's content above the on-screen keyboard (phones and the web version).
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
          ),
          child: Column(
            children: [
              _buildHandle(),
              _buildHeader(l10n),
              _buildSearchBar(provider, l10n),
              Expanded(
                child: _isManualEntry
                    ? _buildManualEntryForm(provider, l10n, patient!)
                    : (provider.searchQuery.isNotEmpty 
                        ? _buildTypeList(provider, l10n, scrollController, patient!)
                        : (_selectedCategory == null
                            ? _buildCategoryGrid(provider, l10n, scrollController)
                            : _buildTypeList(provider, l10n, scrollController, patient!))),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHandle() {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8), // Reduced from 12
      width: 40,
      height: 4,
      decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
    );
  }

  Widget _buildHeader(L10nProvider l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), // Reduced from 24, 8
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text(l10n.translate(_selectedCategory ?? 'select_diagnostic_cat'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)), // Reduced font
          if (_selectedCategory != null || _isManualEntry)
            TextButton(
              onPressed: () => setState(() {
                _selectedCategory = null;
                _isManualEntry = false;
              }),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact), // Compact density
              child: Text(l10n.translate('back')),
            )
          else
            IconButton(
              icon: const Icon(Icons.close, size: 20), // Smaller icon
              visualDensity: VisualDensity.compact,
              onPressed: () => Navigator.pop(context),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(XRayProvider provider, L10nProvider l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), // Reduced from 16, 8
      child: SizedBox(
        height: 36, // Fixed height for search bar
        child: TextField(
          controller: _searchController,
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            hintText: l10n.translate('search'),
            prefixIcon: const Icon(Icons.search, size: 18),
            filled: true,
            fillColor: Colors.grey.shade100,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
            contentPadding: EdgeInsets.zero,
          ),
          onChanged: (val) => provider.setSearchQuery(val),
        ),
      ),
    );
  }

  Widget _buildCategoryGrid(XRayProvider provider, L10nProvider l10n, ScrollController scrollController) {
    final categories = provider.categories.where((c) => c != 'All').toList();
    return GridView.builder(
      controller: scrollController,
      padding: const EdgeInsets.all(4), // Reduced padding
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4, // Increased from 2
        childAspectRatio: 1.8, // Shorter cards (flatter)
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
      ),
      itemCount: categories.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) { // Manual Entry first
          return _buildCategoryCard(l10n.translate('manual_entry'), Icons.edit_note, Colors.indigo, isManual: true);
        }
        final cat = categories[index - 1];
        return _buildCategoryCard(l10n.translate(cat), _getIconForCategory(cat), _getColorForCategory(cat));
      },
    );
  }

  Widget _buildCategoryCard(String title, IconData icon, Color color, {bool isManual = false}) {
    return InkWell(
      onTap: () => setState(() {
        if (isManual) {
          _isManualEntry = true;
          _selectedCategory = 'Manual Entry';
        } else {
          _selectedCategory = title;
        }
      }),
      borderRadius: BorderRadius.circular(12), // Smaller radius
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.2), width: 1), // Thinner border
          boxShadow: [BoxShadow(color: color.withOpacity(0.05), blurRadius: 4, offset: const Offset(0, 2))],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 24, color: color), // Smaller icon
            const SizedBox(height: 4), // Less spacing
            Text(
              title, 
              textAlign: TextAlign.center, 
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold) // Smaller font
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTypeList(XRayProvider provider, L10nProvider l10n, ScrollController scrollController, Patient patient) {
    final types = provider.filteredTypes.whereType<XRayType>().where((t) => _selectedCategory == null || t.category == _selectedCategory).toList();
    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.all(4), // Reduced from 8
      itemCount: types.length + 1,
      itemBuilder: (context, index) {
        if (index == types.length) {
          return ListTile(
            leading: const CircleAvatar(child: Icon(Icons.add, size: 20)),
            title: Text(l10n.translate('other_custom_view'), style: const TextStyle(fontStyle: FontStyle.italic)),
            subtitle: Text(l10n.translate('manual_input_in_cat')),
            onTap: () => setState(() {
              _isManualEntry = true;
              _manualNameController.text = ''; // Reset for fresh entry
            }),
          );
        }
        final type = types[index];
        return ListTile(
          title: Text(type.name, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(type.modality),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _handleTypeSelection(context, provider, type, patient),
        );
      },
    );
  }

  Widget _buildManualEntryForm(XRayProvider provider, L10nProvider l10n, Patient patient) {
  // Scrolls so the name field and the Next button stay reachable while the keyboard is up.
  return SingleChildScrollView(
    padding: const EdgeInsets.all(12.0), // Reduced from 24
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 45, // Reduced height for TextField
          child: TextField(
            controller: _manualNameController,
            style: const TextStyle(fontSize: 14),
            decoration: const InputDecoration(
              labelText: 'Diagnostic Name',
              hintText: 'e.g. Lateral Cephalogram',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
          ),
        ),
        const SizedBox(height: 8), // Reduced from 16
        SizedBox(
          height: 45, // Reduced height for Dropdown
          child: DropdownButtonFormField<String>(
            value: _manualModality,
            style: const TextStyle(fontSize: 14, color: Colors.black),
            decoration: const InputDecoration(
              labelText: 'Modality',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            items: provider.modalities.where((m) => m != 'All').map((m) => DropdownMenuItem(value: m, child: Text(m))).toList(),
            onChanged: (val) => setState(() => _manualModality = val!),
          ),
        ),
        const SizedBox(height: 16),
        ElevatedButton(
          onPressed: context.read<PermissionProvider>().canModifyData ? () {
            if (_manualNameController.text.isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please enter a name')));
              return;
            }
            final tempType = XRayType(
              id: 'manual_${DateTime.now().millisecondsSinceEpoch}',
              name: _manualNameController.text,
              category: 'Manual',
              modality: _manualModality ?? 'X-Ray',
              basePrice: 0,
              reportPrice: 0,
              tags: ['manual'],
              inputRequired: {'type': 'none'},
            );
            _confirmAndCreateRequest(provider, tempType, patient);
          } : null, 
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(40), // Reduced from 54
            backgroundColor: Colors.indigo,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          ),
          child: Text(l10n.translate('next_clinical_notes')),
        ),
      ],
    ),
  );
}

  // Reuse logic from XRayScreen but with different confirmation logic
  void _handleTypeSelection(BuildContext context, XRayProvider provider, XRayType type, Patient patient) {
    final input = type.inputRequired;
    final typeStr = input['type'] ?? 'none';

    if (typeStr == 'none') {
      _confirmAndCreateRequest(provider, type, patient);
      return;
    }

    _showSpecializedSelector(context, provider, type, patient);
  }

  void _showSpecializedSelector(BuildContext context, XRayProvider provider, XRayType type, Patient patient) {
    final input = type.inputRequired;
    final typeStr = input['type'] ?? 'none';
    final mode = input['mode'] ?? '';

    List<int> selectedTeeth = [];
    String selectedSide = 'Left';
    String selectedArch = 'Maxilla (Upper)';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), // Reduced from 24
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHandle(),
                  Text(type.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)), // Reduced font
                  const SizedBox(height: 4),
                  Text(input['instruction'] ?? 'Select details', style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                  const Divider(height: 16), // Reduced from 32
                  if (typeStr == 'tooth_selector')
                    ToothSelector(
                      selectedTeeth: selectedTeeth,
                      mode: mode,
                      onChanged: (val) => setModalState(() => selectedTeeth = val),
                    )
                  else if (typeStr == 'side_selector')
                    SideSelector(
                      selectedSide: selectedSide,
                      mode: mode,
                      onChanged: (val) => setModalState(() => selectedSide = val),
                    )
                  else if (typeStr == 'arch_selector')
                    ArchSelector(
                      selectedArch: selectedArch,
                      onChanged: (val) => setModalState(() => selectedArch = val),
                    ),
                  const SizedBox(height: 16), // Reduced from 32
                  ElevatedButton(
                    onPressed: context.read<PermissionProvider>().canModifyData ? () {
                      Navigator.pop(context); // Close selector
                      _confirmAndCreateRequest(
                        provider, 
                        type, 
                        patient,
                        side: typeStr == 'side_selector' ? selectedSide : null,
                        teeth: typeStr == 'tooth_selector' ? selectedTeeth : null,
                        arch: typeStr == 'arch_selector' ? selectedArch : null,
                      );
                    } : null,
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 40), // Reduced from 54
                      backgroundColor: Colors.indigo,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    child: FittedBox(fit: BoxFit.scaleDown, child: const Text('Confirm Order', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold))),
                  ),
                  const SizedBox(height: 4),
                ],
              ),
            );
          },
        );
      },
    );
  }


  Future<void> _confirmAndCreateRequest(XRayProvider provider, XRayType type, Patient patient, {String? side, List<int>? teeth, String? arch}) async {
    _notesController.clear();
    bool includeReport = false;
    double totalCost = type.basePrice;

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Confirm Order'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Diagnostic: ${type.name}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('Category: ${type.category}'),
                  Text('Modality: ${type.modality}'),
                  if (side != null) Text('Side: $side'),
                  if (teeth != null) Text('Teeth: ${teeth.join(", ")}'),
                  if (arch != null) Text('Arch: $arch'),
                  const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Base Price:'),
                      Text('\$${type.basePrice.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Include Report (+\$${type.reportPrice.toStringAsFixed(2)})'),
                    value: includeReport,
                    onChanged: (val) {
                      setDialogState(() {
                        includeReport = val ?? false;
                        totalCost = type.basePrice + (includeReport ? type.reportPrice : 0);
                      });
                    },
                  ),
                  const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total Estimated Cost:', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      Text('\$${totalCost.toStringAsFixed(2)}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.indigo)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _notesController,
                    decoration: const InputDecoration(
                      labelText: 'Clinical Notes (Optional)',
                      hintText: 'Add instructions for technician...',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 3,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: context.read<PermissionProvider>().canModifyData ? () => Navigator.pop(context, true) : null,
                style: ElevatedButton.styleFrom(backgroundColor: Colors.indigo, foregroundColor: Colors.white),
                child: const Text('Send Order'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed == true) {
      final request = XRayRequest(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        patientId: patient.id,
        patientName: patient.name,
        xrayTypeId: type.id,
        xrayTypeName: type.name,
        category: type.category,
        modality: type.modality,
        side: side,
        teeth: teeth,
        arch: arch,
        notes: _notesController.text,
        date: DateTime.now(),
        withReport: includeReport,
        totalPrice: totalCost,
        requestedByDoctorId: context.read<PermissionProvider>().currentUser?.id,
        requestedByDoctorName: context.read<PermissionProvider>().currentUser?.username,
      );

      provider.createRequest(request);
      
      // Auto-create Cost entry
      if (totalCost > 0) {
        context.read<CostProvider>().addCost(Cost(
          id: DateTime.now().millisecondsSinceEpoch.toString() + "_xray",
          patientId: patient.id,
          serviceName: "X-Ray: ${type.name}",
          totalAmount: totalCost,
          paidAmount: 0,
          date: DateTime.now(),
          department: 'X-Ray',
          isDevice: true,
        ));
      }
      
      if (!mounted) return;
      Navigator.pop(context); // Close sheet
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('X-Ray Request Sent: ${type.name}'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  IconData _getIconForCategory(String cat) {
    switch (cat.toLowerCase()) {
      case 'dental': return Icons.medical_services_outlined;
      case 'head & neck': return Icons.face;
      case 'spine': return Icons.accessibility_new;
      case 'upper limb': return Icons.sports_handball;
      case 'lower limb': return Icons.directions_walk;
      case 'chest & abdomen': return Icons.shutter_speed_outlined;
      case 'contrast/functional': return Icons.opacity;
      case "women's health": return Icons.woman;
      default: return Icons.category;
    }
  }

  Color _getColorForCategory(String cat) {
    switch (cat.toLowerCase()) {
      case 'dental': return Colors.teal;
      case 'head & neck': return Colors.blue;
      case 'spine': return Colors.indigo;
      case 'upper limb': return Colors.orange;
      case 'lower limb': return Colors.green;
      case 'chest & abdomen': return Colors.red;
      case 'contrast/functional': return Colors.purple;
      case "women's health": return Colors.pink;
      default: return Colors.blueGrey;
    }
  }

  Widget _buildSectionHeader(String title, Color textColor, Color bgColor) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      margin: const EdgeInsets.only(top: 16, bottom: 8),
      decoration: BoxDecoration(color: bgColor),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(color: textColor, fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 1.1),
      ),
    );
  }
}

// --- Helper Widgets ---

class _MediaSubTab {
  final Tab tab;
  final Widget Function(bool active) builder;
  const _MediaSubTab(this.tab, this.builder);
}

/// Sub-tab bar plus pages for the grouped "Photos" tab. [active] says whether the group itself is
/// the visible main tab; each page is told it is active only when it is also the selected sub-tab.
class _MediaGroupView extends StatefulWidget {
  final List<_MediaSubTab> subTabs;
  final bool active;
  const _MediaGroupView({required this.subTabs, required this.active});

  @override
  State<_MediaGroupView> createState() => _MediaGroupViewState();
}

class _MediaGroupViewState extends State<_MediaGroupView> with TickerProviderStateMixin {
  late TabController _controller;

  @override
  void initState() {
    super.initState();
    _controller = _newController(0);
  }

  TabController _newController(int index) {
    final c = TabController(length: widget.subTabs.length, vsync: this, initialIndex: index);
    c.addListener(() => setState(() {}));
    return c;
  }

  @override
  void didUpdateWidget(_MediaGroupView old) {
    super.didUpdateWidget(old);
    if (old.subTabs.length != widget.subTabs.length) {
      final index = _controller.index.clamp(0, widget.subTabs.length - 1);
      _controller.dispose();
      _controller = _newController(index);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TabBar(
          controller: _controller,
          isScrollable: widget.subTabs.length > 3,
          labelColor: Colors.blue,
          unselectedLabelColor: Colors.grey,
          indicatorColor: Colors.blue,
          tabs: [
            for (final t in widget.subTabs) Tab(text: t.tab.text, icon: t.tab.icon, iconMargin: const EdgeInsets.only(bottom: 2)),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _controller,
            children: [
              for (var i = 0; i < widget.subTabs.length; i++)
                KeepAliveWrapper(child: widget.subTabs[i].builder(widget.active && _controller.index == i)),
            ],
          ),
        ),
      ],
    );
  }
}

class KeepAliveWrapper extends StatefulWidget {
  final Widget child;
  const KeepAliveWrapper({super.key, required this.child});
  @override
  State<KeepAliveWrapper> createState() => _KeepAliveWrapperState();
}

class _KeepAliveWrapperState extends State<KeepAliveWrapper> with AutomaticKeepAliveClientMixin {
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
  @override
  bool get wantKeepAlive => true;
}

class _NewLabOrderSheet extends StatefulWidget {
  final String patientId;
  const _NewLabOrderSheet({required this.patientId});

  @override
  State<_NewLabOrderSheet> createState() => _NewLabOrderSheetState();
}

class _NewLabOrderSheetState extends State<_NewLabOrderSheet> {
  String _activeTab = 'Tests'; // 'Tests', 'Groups', 'Offers'
  final TextEditingController _searchController = TextEditingController();
  List<String> _selectedTestIds = [];

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<LaboratoryProvider>();
    final patient = context.watch<PatientProvider>().getPatientById(widget.patientId);

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Container(
          // Lift the sheet's content above the on-screen keyboard (phones and the web version).
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2))),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('New Lab Order', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search...',
                    prefixIcon: const Icon(Icons.search),
                    filled: true,
                    fillColor: Colors.grey.shade100,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
                  ),
                  onChanged: (val) => setState(() {}),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: ['Tests', 'Groups', 'Offers'].map((t) {
                  final active = _activeTab == t;
                  return ChoiceChip(
                    label: Text(t),
                    selected: active,
                    onSelected: (val) => setState(() => _activeTab = t),
                  );
                }).toList(),
              ),
              Expanded(
                child: _activeTab == 'Tests' 
                   ? _buildTestsList(provider, scrollController)
                   : _buildGroupsList(provider, scrollController),
              ),
              if (_selectedTestIds.isNotEmpty || _activeTab != 'Tests')
              Padding(
                padding: const EdgeInsets.all(16),
                child: ElevatedButton(
                  onPressed: (_selectedTestIds.isEmpty || !context.read<PermissionProvider>().canModifyData) ? null : () => _confirmOrder(provider, patient!),
                  style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: Colors.indigo, foregroundColor: Colors.white),
                  child: Text('Confirm Order (${_selectedTestIds.length} tests)'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTestsList(LaboratoryProvider provider, ScrollController scroll) {
    final search = _searchController.text.toLowerCase();
    final tests = provider.tests.where((t) => t.name.toLowerCase().contains(search) || t.department.toLowerCase().contains(search)).toList();

    return ListView.builder(
      controller: scroll,
      itemCount: tests.length,
      itemBuilder: (context, index) {
        final test = tests[index];
        final isSelected = _selectedTestIds.contains(test.id);
        return CheckboxListTile(
          title: Text(test.name),
          subtitle: Text(test.department),
          value: isSelected,
          onChanged: (val) {
            setState(() {
              if (val == true) _selectedTestIds.add(test.id);
              else _selectedTestIds.remove(test.id);
            });
          },
        );
      },
    );
  }

  Widget _buildGroupsList(LaboratoryProvider provider, ScrollController scroll) {
    final search = _searchController.text.toLowerCase();
    final isOffer = _activeTab == 'Offers';
    final items = (isOffer ? provider.offers : provider.groups).where((g) => g.name.toLowerCase().contains(search)).toList();

    return ListView.builder(
      controller: scroll,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return ListTile(
          title: Text(item.name),
          subtitle: Text('${item.testIds.length} Tests | ${item.description}'),
          trailing: isOffer ? Text('\$${item.price}', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)) : null,
          onTap: context.read<PermissionProvider>().canModifyData ? () {
            setState(() {
              _selectedTestIds = List.from(item.testIds);
            });
            _confirmOrder(provider, context.read<PatientProvider>().getPatientById(widget.patientId)!, groupName: item.name, groupId: item.id);
          } : null,
        );
      },
    );
  }

  void _confirmOrder(LaboratoryProvider provider, Patient patient, {String? groupName, String? groupId}) {
     final req = LabRequest(
       id: DateTime.now().millisecondsSinceEpoch.toString(),
       patientId: patient.id,
       patientName: patient.name,
       testIds: _selectedTestIds,
       groupId: groupId,
       groupName: groupName,
       type: groupId != null ? (_activeTab == 'Offers' ? 'offer' : 'group') : 'single',
       date: DateTime.now(),
       requestedByDoctorId: context.read<PermissionProvider>().currentUser?.id,
       requestedByDoctorName: context.read<PermissionProvider>().currentUser?.username,
     );
     provider.addRequest(req);
     
     // Auto-create Cost entry
     double totalAmount = 0;
     if (groupId != null) {
       final group = _activeTab == 'Offers' 
         ? provider.offers.firstWhere((o) => o.id == groupId) 
         : provider.groups.firstWhere((g) => g.id == groupId);
       totalAmount = group.price ?? 0;
     } else {
       totalAmount = provider.getTestsTotal(_selectedTestIds);
     }

     if (totalAmount > 0) {
       context.read<CostProvider>().addCost(Cost(
         id: DateTime.now().millisecondsSinceEpoch.toString() + "_lab",
         patientId: patient.id,
         serviceName: "Laboratory: ${groupName ?? "Selected Tests"}",
         totalAmount: totalAmount,
         paidAmount: 0,
         date: DateTime.now(),
         department: 'Laboratory',
       ));
     }

     Navigator.pop(context);
     ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Lab Order Placed: ${groupName ?? "Selected Tests"}')));
  }
}

/// Body of the AI dental-chart-assist bottom sheet (see
/// `_PatientDetailsScreenState._showAiDentalAssistSheet`) — its own [StatefulWidget] rather than a
/// closure-captured [StatefulBuilder] so `suggestions`/`selected`/`isLoading`/`error` survive
/// rebuilds as real state instead of being reset by a rebuilding builder function.
class _AiDentalAssistSheetBody extends StatefulWidget {
  final L10nProvider l10n;
  final TextEditingController textController;
  final Future<List<Map<String, dynamic>>> Function(String text) onExtract;
  final void Function(List<Map<String, dynamic>> accepted) onApply;

  const _AiDentalAssistSheetBody({
    required this.l10n,
    required this.textController,
    required this.onExtract,
    required this.onApply,
  });

  @override
  State<_AiDentalAssistSheetBody> createState() => _AiDentalAssistSheetBodyState();
}

class _AiDentalAssistSheetBodyState extends State<_AiDentalAssistSheetBody> {
  List<Map<String, dynamic>> _suggestions = [];
  final Set<int> _selected = {};
  bool _isLoading = false;
  String? _error;

  // Same speech-to-text package/pattern as _PatientDetailsScreenState._listen — a separate
  // instance rather than reaching into the parent's, since the parent screen is inert while this
  // sheet is open anyway.
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;

  @override
  void dispose() {
    if (_isListening) _speech.stop();
    super.dispose();
  }

  Future<void> _toggleListening() async {
    if (_isListening) {
      await _speech.stop();
      if (mounted) setState(() => _isListening = false);
      return;
    }
    try {
      final available = await _speech.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            if (mounted) setState(() => _isListening = false);
          }
        },
        onError: (error) {
          if (mounted) setState(() => _isListening = false);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(speechErrorMessage(widget.l10n, error.errorMsg))),
            );
          }
        },
      );
      if (!available) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(widget.l10n.translate('speech_not_available'))),
          );
        }
        return;
      }
      setState(() => _isListening = true);
      _speech.listen(
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 5),
        onResult: (result) {
          if (mounted && result.recognizedWords.isNotEmpty) {
            widget.textController.text = result.recognizedWords;
          }
        },
      );
    } catch (_) {
      if (mounted) setState(() => _isListening = false);
    }
  }

  Future<void> _extract() async {
    final text = widget.textController.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final result = await widget.onExtract(text);
      if (!mounted) return;
      setState(() {
        _suggestions = result;
        _selected
          ..clear()
          ..addAll(List.generate(result.length, (i) => i));
        _isLoading = false;
        if (result.isEmpty) _error = widget.l10n.translate('ai_assistant_no_suggestions');
      });
    } on ClinicSystemApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.statusCode == 503 ? widget.l10n.translate('ai_assistant_unavailable') : e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = widget.l10n.translate('ai_assistant_error');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return Container(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome, color: Colors.teal),
                  const SizedBox(width: 8),
                  Text(l10n.translate('ai_assistant_title'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: widget.textController,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  hintText: l10n.translate('ai_assistant_hint'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  suffixIcon: IconButton(
                    icon: Icon(_isListening ? Icons.mic : Icons.mic_none, color: _isListening ? Colors.red : Colors.teal),
                    onPressed: _toggleListening,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _extract,
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, minimumSize: const Size.fromHeight(46)),
                  child: _isLoading
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : Text(l10n.translate('ai_assistant_extract'), style: const TextStyle(color: Colors.white)),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
              if (_suggestions.isNotEmpty) ...[
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.35),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _suggestions.length,
                    itemBuilder: (context, i) {
                      final suggestion = _suggestions[i];
                      final toothId = suggestion['toothId'] as String;
                      final condition = suggestion['condition'] as String;
                      final surfaces = (suggestion['surfaces'] as List?)?.cast<String>() ?? const [];
                      final note = suggestion['note'] as String?;
                      final subtitleParts = [
                        if (surfaces.isNotEmpty) '${l10n.translate('ai_assistant_surfaces')}: ${surfaces.join(', ')}',
                        if (note != null && note.isNotEmpty) note,
                      ];
                      return CheckboxListTile(
                        value: _selected.contains(i),
                        onChanged: (val) => setState(() {
                          if (val == true) {
                            _selected.add(i);
                          } else {
                            _selected.remove(i);
                          }
                        }),
                        title: Text('${l10n.translate('ai_assistant_tooth')} $toothId — ${condition.replaceAll('_', ' ')}'),
                        subtitle: subtitleParts.isEmpty ? null : Text(subtitleParts.join(' • ')),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _selected.isEmpty
                        ? null
                        : () => widget.onApply(_selected.map((i) => _suggestions[i]).toList()),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.black87, minimumSize: const Size.fromHeight(46)),
                    child: Text(
                      l10n.translate('ai_assistant_apply', arguments: {'n': _selected.length}),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}


