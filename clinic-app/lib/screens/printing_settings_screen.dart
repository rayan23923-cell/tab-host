import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import '../providers/permission_provider.dart';
import '../providers/l10n_provider.dart';
import '../services/google_drive_service.dart';
import '../models/clinic_user.dart';
import 'package:printing/printing.dart';

class PrintingSettingsScreen extends StatefulWidget {
  const PrintingSettingsScreen({super.key});

  @override
  State<PrintingSettingsScreen> createState() => _PrintingSettingsScreenState();
}

class _PrintingSettingsScreenState extends State<PrintingSettingsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final GoogleDriveService _driveService = GoogleDriveService();
  bool _isUploading = false;
  ClinicUser? _selectedDoctor;

  // Prescription Controllers
  final TextEditingController _prescHeaderController = TextEditingController();
  final TextEditingController _prescFooterController = TextEditingController();
  String? _prescHeaderImage;
  String? _prescFooterImage;
  String? _prescStyle;

  // Laboratory Controllers
  final TextEditingController _labHeaderController = TextEditingController();
  final TextEditingController _labFooterController = TextEditingController();
  String? _labHeaderImage;
  String? _labFooterImage;

  // Receipt Controllers
  String? _receiptFormat;
  final TextEditingController _receiptCopiesController = TextEditingController(text: '1');
  bool _silentThermal = false;
  bool _silentA4 = false;
  String? _a4PrinterName;
  List<Printer> _systemPrinters = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    final user = context.read<PermissionProvider>().currentUser;
    if (user != null && user.defaultRole == UserRole.doctor) {
      _selectedDoctor = user;
      _loadCurrentSettings();
    }
    _loadSystemPrinters();
  }

  Future<void> _loadSystemPrinters() async {
    try {
      final printers = await Printing.listPrinters();
      setState(() => _systemPrinters = printers);
    } catch (e) {
      debugPrint('Error listing system printers: $e');
    }
  }

  void _loadCurrentSettings() {
    if (_selectedDoctor != null) {
      final prefs = _selectedDoctor!.preferences;
      
      // Prescription
      _prescHeaderController.text = prefs['presc_header_text'] ?? '';
      _prescFooterController.text = prefs['presc_footer_text'] ?? '';
      _prescHeaderImage = prefs['presc_header_image'];
      _prescFooterImage = prefs['presc_footer_image'];
      _prescStyle = prefs['presc_style'] ?? 'Standard';

      // Laboratory
      _labHeaderController.text = prefs['lab_header_text'] ?? '';
      _labFooterController.text = prefs['lab_footer_text'] ?? '';
      _labHeaderImage = prefs['lab_header_image'];
      _labFooterImage = prefs['lab_footer_image'];

      // Receipt
      _receiptFormat = prefs['receipt_format'] ?? 'Thermal';
      _receiptCopiesController.text = (prefs['receipt_copies'] ?? 1).toString();
      _silentThermal = prefs['silent_thermal'] ?? false;
      _silentA4 = prefs['silent_a4'] ?? false;
      _a4PrinterName = prefs['a4_printer_name'];
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _prescHeaderController.dispose();
    _prescFooterController.dispose();
    _labHeaderController.dispose();
    _labFooterController.dispose();
    _receiptCopiesController.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadImage(String key) async {
    final picker = ImagePicker();
    final image = await picker.pickImage(source: ImageSource.gallery, imageQuality: 70);

    if (image == null) return;

    setState(() => _isUploading = true);

    try {
      final signedIn = await _driveService.signIn();
      if (!signedIn) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Please sign in to Google Drive to upload images')),
          );
        }
        setState(() => _isUploading = false);
        return;
      }

      final fileId = await _driveService.uploadFile(File(image.path));
      if (fileId != null && mounted) {
        setState(() {
          if (key == 'presc_header') _prescHeaderImage = fileId;
          if (key == 'presc_footer') _prescFooterImage = fileId;
          if (key == 'lab_header') _labHeaderImage = fileId;
          if (key == 'lab_footer') _labFooterImage = fileId;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Upload failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _saveSettings() async {
    if (_selectedDoctor == null) return;
    final provider = context.read<PermissionProvider>();

    final updatedPrefs = Map<String, dynamic>.from(_selectedDoctor!.preferences);
    
    // Prescription
    updatedPrefs['presc_header_text'] = _prescHeaderController.text;
    updatedPrefs['presc_footer_text'] = _prescFooterController.text;
    updatedPrefs['presc_header_image'] = _prescHeaderImage;
    updatedPrefs['presc_footer_image'] = _prescFooterImage;
    updatedPrefs['presc_style'] = _prescStyle;

    // Laboratory
    updatedPrefs['lab_header_text'] = _labHeaderController.text;
    updatedPrefs['lab_footer_text'] = _labFooterController.text;
    _labHeaderImage = _labHeaderImage;
    updatedPrefs['lab_footer_image'] = _labFooterImage;

    // Receipt
    updatedPrefs['receipt_format'] = _receiptFormat;
    updatedPrefs['receipt_copies'] = int.tryParse(_receiptCopiesController.text) ?? 1;
    updatedPrefs['silent_thermal'] = _silentThermal;
    updatedPrefs['silent_a4'] = _silentA4;
    updatedPrefs['a4_printer_name'] = _a4PrinterName;

    final updatedUser = _selectedDoctor!.copyWith(preferences: updatedPrefs);
    
    try {
      await provider.updateUser(updatedUser);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Printing settings saved successfully')),
        );
        // If the user isn't an admin, pop back to settings. 
        // If they ARE an admin, maybe stay so they can pick another doctor? 
        // User said "show doctors select doctor and open options", suggesting a list.
        setState(() {
          _selectedDoctor = null;
          _clearControllers();
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save: $e')),
        );
      }
    }
  }

  void _clearControllers() {
    _prescHeaderController.clear();
    _prescFooterController.clear();
    _prescHeaderImage = null;
    _prescFooterImage = null;
    _prescStyle = 'Standard';
    _labHeaderController.clear();
    _labFooterController.clear();
    _labHeaderImage = null;
    _labFooterImage = null;
    _receiptFormat = 'Thermal';
    _receiptCopiesController.text = '1';
    _silentThermal = false;
    _silentA4 = false;
    _a4PrinterName = null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.watch<L10nProvider>();
    final permissionProvider = context.watch<PermissionProvider>();
    final currentUser = permissionProvider.currentUser;
    final isAdmin = currentUser?.defaultRole == UserRole.admin;

    if (isAdmin && _selectedDoctor == null) {
      return _buildDoctorList(permissionProvider, l10n);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_selectedDoctor != null ? 'Edit: ${_selectedDoctor!.username}' : l10n.translate('printing_settings')),
        leading: isAdmin ? IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => setState(() {
            _selectedDoctor = null;
            _clearControllers();
          }),
        ) : null,
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          dividerColor: Colors.transparent,
          tabs: [
            Tab(text: l10n.translate('prescription')),
            Tab(text: l10n.translate('laboratory')),
            Tab(text: l10n.translate('receipt_settings')),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildSettingsTab(
            headerController: _prescHeaderController,
            footerController: _prescFooterController,
            headerImage: _prescHeaderImage,
            footerImage: _prescFooterImage,
            prefix: 'presc',
            l10n: l10n,
          ),
          _buildSettingsTab(
            headerController: _labHeaderController,
            footerController: _labFooterController,
            headerImage: _labHeaderImage,
            footerImage: _labFooterImage,
            prefix: 'lab',
            l10n: l10n,
          ),
          _buildReceiptSettingsTab(l10n),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isUploading ? null : _saveSettings,
        label: Text(l10n.translate('save')),
        icon: const Icon(Icons.save),
      ),
    );
  }

  Widget _buildDoctorList(PermissionProvider permissionProvider, L10nProvider l10n) {
    final doctors = permissionProvider.users.where((u) => u.defaultRole == UserRole.doctor).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Select Doctor for Printing Settings'),
      ),
      body: doctors.isEmpty
          ? const Center(child: Text('No doctors found in the system.'))
          : ListView.builder(
              itemCount: doctors.length,
              itemBuilder: (context, index) {
                final doctor = doctors[index];
                return ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.person)),
                  title: Text(doctor.username),
                  subtitle: Text(doctor.email),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    setState(() {
                      _selectedDoctor = doctor;
                      _loadCurrentSettings();
                    });
                  },
                );
              },
            ),
    );
  }

  Widget _buildSettingsTab({
    required TextEditingController headerController,
    required TextEditingController footerController,
    String? headerImage,
    String? footerImage,
    required String prefix,
    required L10nProvider l10n,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle('Header Design'),
          _buildImagePicker(prefix + '_header', headerImage),
          const SizedBox(height: 16),
          _buildVariableTextArea('Header Text', headerController),
          const SizedBox(height: 16),
          if (prefix == 'presc') ...[
            _buildSectionTitle('Layout Style'),
            DropdownButtonFormField<String>(
              value: _prescStyle ?? 'Standard',
              decoration: const InputDecoration(border: OutlineInputBorder()),
              items: ['Standard', 'Modern', 'Minimal'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
              onChanged: (val) => setState(() => _prescStyle = val),
            ),
            const SizedBox(height: 16),
          ],
          
          const Divider(height: 48),
          
          _buildSectionTitle('Footer Design'),
          _buildImagePicker(prefix + '_footer', footerImage),
          const SizedBox(height: 16),
          _buildVariableTextArea('Footer Text', footerController),
          
          const SizedBox(height: 24),
          _buildHelperCard(),
          const SizedBox(height: 80), // Space for FAB
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildImagePicker(String key, String? imageId) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        children: [
          if (imageId != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              height: 100,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                image: DecorationImage(
                  image: NetworkImage('https://drive.google.com/uc?id=$imageId&export=download'),
                  fit: BoxFit.contain,
                ),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ElevatedButton.icon(
                onPressed: () => _pickAndUploadImage(key),
                icon: const Icon(Icons.upload),
                label: Text(imageId == null ? 'Upload' : 'Change'),
              ),
              if (imageId != null)
                IconButton(
                  onPressed: () => setState(() {
                    if (key == 'presc_header') _prescHeaderImage = null;
                    if (key == 'presc_footer') _prescFooterImage = null;
                    if (key == 'lab_header') _labHeaderImage = null;
                    if (key == 'lab_footer') _labFooterImage = null;
                  }),
                  icon: const Icon(Icons.delete, color: Colors.red),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVariableTextArea(String label, TextEditingController controller) {
    return TextField(
      controller: controller,
      maxLines: 4,
      decoration: InputDecoration(
        labelText: label,
        alignLabelWithHint: true,
        border: const OutlineInputBorder(),
        hintText: 'Enter text with variables...',
      ),
    );
  }

  Widget _buildHelperCard() {
    return Card(
      color: Colors.blue.shade50,
      child: const Padding(
        padding: EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
             Text(
              'Variables Tip:',
              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.blue),
            ),
             SizedBox(height: 4),
             Text(
              'Use these placeholders to auto-fill info:\n'
              '{\$doctor_name} - Your name\n'
              '{\$patient_name} - Patient name\n'
              '{\$date} - Current Date\n'
              '{\$clinic_name} - Clinic Name',
              style: TextStyle(fontSize: 12, color: Colors.blue),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReceiptSettingsTab(L10nProvider l10n) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle(l10n.translate('receipt_settings') ?? 'Receipt Settings'),
          const SizedBox(height: 16),
          _buildSectionTitle(l10n.translate('print_format') ?? 'Print Format'),
          DropdownButtonFormField<String>(
            value: _receiptFormat ?? 'Thermal',
            decoration: const InputDecoration(border: OutlineInputBorder()),
            items: [
              DropdownMenuItem(value: 'Thermal', child: Text(l10n.translate('thermal') ?? 'Thermal')),
              DropdownMenuItem(value: 'A4', child: Text(l10n.translate('a4_a5') ?? 'A4 / A5')),
            ],
            onChanged: (val) => setState(() => _receiptFormat = val),
          ),
          const SizedBox(height: 24),
          _buildSectionTitle(l10n.translate('print_copies') ?? 'Number of Copies'),
          TextField(
            controller: _receiptCopiesController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              suffixIcon: Icon(Icons.copy),
            ),
          ),
          const SizedBox(height: 32),
          _buildSectionTitle(l10n.translate('silent_printing') ?? 'Silent Printing (No Dialog)'),
          SwitchListTile(
            title: Text(l10n.translate('silent_thermal') ?? 'Silent Thermal Print'),
            subtitle: Text(l10n.translate('silent_thermal_sub') ?? 'Skip dialog for thermal Bluetooth/USB'),
            value: _silentThermal,
            onChanged: (val) => setState(() => _silentThermal = val),
            secondary: const Icon(Icons.vibration),
          ),
          SwitchListTile(
            title: Text(l10n.translate('silent_a4') ?? 'Silent A4/A5 Print'),
            subtitle: Text(l10n.translate('silent_a4_sub') ?? 'Skip dialog for Windows system printer'),
            value: _silentA4,
            onChanged: (val) => setState(() => _silentA4 = val),
            secondary: const Icon(Icons.print_disabled),
          ),
          if (_silentA4) ...[
            const SizedBox(height: 16),
            _buildSectionTitle(l10n.translate('select_windows_printer') ?? 'Select Windows Printer'),
            DropdownButtonFormField<String>(
              isExpanded: true,
              value: _a4PrinterName,
              decoration: const InputDecoration(border: OutlineInputBorder()),
              items: _systemPrinters.map<DropdownMenuItem<String>>((p) => DropdownMenuItem<String>(value: p.name, child: Text(p.name))).toList(),
              onChanged: (val) => setState(() => _a4PrinterName = val),
              hint: Text(l10n.translate('choose_printer') ?? 'Choose Printer'),
            ),
          ],
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}
