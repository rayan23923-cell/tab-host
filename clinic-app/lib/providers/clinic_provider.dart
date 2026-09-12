import 'dart:async'; // Added
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../services/firebase_sync_service.dart';
import '../services/google_drive_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/clinic_user.dart';

class ClinicProvider with ChangeNotifier {
  String _name = 'My Clinic';
  String _address = '';
  String _phone = '';
  String _email = '';
  String? _signaturePath;
  String? _logoPath;
  String? _headerLogoPath;
  String? _footerLogoPath;
  String _facebook = '';
  String _instagram = '';
  String _whatsapp = '';
  String _website = '';
  bool _showReferralField = true;
  String _prescriptionPaperType = 'Thermal'; // Thermal, A4, A5
  String _prescriptionTemplate = 'Standard'; // Standard, Modern, Minimal
  String _patientViewMode = 'tabs'; // 'tabs', 'grid'
  
  // App-wide Settings (Consolidated for sync)
  int _queueRepeatCount = 1;
  String _queueVoiceGender = 'female';
  String _queueRingtone = 'none';
  bool _speakPatientName = true;
  String _pharmacyReportPaperType = 'Thermal';
  String _accountantReportPaperType = 'Thermal';

  String get name => _name;
  String get address => _address;
  String get phone => _phone;
  String get email => _email;
  String? get signaturePath => _signaturePath;
  String? get logoPath => _logoPath;
  String? get headerLogoPath => _headerLogoPath;
  String? get footerLogoPath => _footerLogoPath;
  String get facebook => _facebook;
  String get instagram => _instagram;
  String get whatsapp => _whatsapp;
  String get website => _website;
  bool get showReferralField => _showReferralField;
  String get prescriptionPaperType => _prescriptionPaperType;
  String get prescriptionTemplate => _prescriptionTemplate;
  String get patientViewMode => _patientViewMode;

  int get queueRepeatCount => _queueRepeatCount;
  String get queueVoiceGender => _queueVoiceGender;
  String get queueRingtone => _queueRingtone;
  bool get speakPatientName => _speakPatientName;
  String get pharmacyReportPaperType => _pharmacyReportPaperType;
  String get accountantReportPaperType => _accountantReportPaperType;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  final GoogleDriveService _googleDrive = GoogleDriveService();
  StreamSubscription? _cloudSub;
  
  // Drive ID binding
  String? _signatureDriveId;
  String? _logoDriveId;
  String? _headerLogoDriveId;
  String? _footerLogoDriveId;
  ClinicUser? _currentUser;

  void updateCurrentUser(ClinicUser? user) {
    if (_currentUser?.id != user?.id || _currentUser?.clinicId != user?.clinicId) {
      _currentUser = user;
      _loadData(); // Load local settings for the new clinic
      _initCloudListener();
      syncWithCloudBidirectional();
    }
  }

  ClinicProvider() {
    _loadData();
    _initCloudListener();
  }

  void _initCloudListener() {
    _cloudSub?.cancel();
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || FirebaseAuth.instance.currentUser == null) {
      debugPrint('ClinicProvider: Skipping cloud listener (No Auth/Clinic context)');
      return;
    }
    
    final docId = clinicId;
    _cloudSub = _firebaseSync.getCollectionStream('clinic_info').listen((data) {
      if (data.isNotEmpty) {
        final syncData = data.firstWhere((e) => e['id'] == docId, orElse: () => {});
        if (syncData.isNotEmpty) {
          final newName = syncData['name'];
          
          // Protection Logic: Don't overwrite with default/placeholder names if we already have a custom name
          bool shouldUpdateName = false;
          if (newName != null && newName != _name) {
            final lowerName = newName.toLowerCase().trim();
            final isDefault = lowerName == 'mikrotik manager' || 
                             lowerName == 'my clinic' || 
                             lowerName == 'a-zo' ||
                             lowerName == 'azo clinic';
            
            if (!isDefault || _name == 'My Clinic' || _name == 'A-ZO') {
              debugPrint('ClinicProvider: Updating clinic name from cloud: $_name -> $newName');
              _name = newName;
              shouldUpdateName = true;
            } else {
              debugPrint('ClinicProvider: Blocked cloud overwrite of custom name "$_name" with default: "$newName"');
            }
          }

          _address = syncData['address'] ?? _address;
          _phone = syncData['phone'] ?? _phone;
          _email = syncData['email'] ?? _email;
          _facebook = syncData['facebook'] ?? _facebook;
          _instagram = syncData['instagram'] ?? _instagram;
          _whatsapp = syncData['whatsapp'] ?? _whatsapp;
          _website = syncData['website'] ?? _website;
          _showReferralField = syncData['showReferralField'] ?? _showReferralField;
          _prescriptionPaperType = syncData['prescriptionPaperType'] ?? _prescriptionPaperType;
          _prescriptionTemplate = syncData['prescriptionTemplate'] ?? _prescriptionTemplate;
          _patientViewMode = syncData['patientViewMode'] ?? _patientViewMode;
          
          // Consolidated Settings
          _queueRepeatCount = syncData['queueRepeatCount'] ?? _queueRepeatCount;
          _queueVoiceGender = syncData['queueVoiceGender'] ?? _queueVoiceGender;
          _queueRingtone = syncData['queueRingtone'] ?? _queueRingtone;
          _speakPatientName = syncData['speakPatientName'] ?? _speakPatientName;
          _pharmacyReportPaperType = syncData['pharmacyReportPaperType'] ?? _pharmacyReportPaperType;
          _accountantReportPaperType = syncData['accountantReportPaperType'] ?? _accountantReportPaperType;
          
          _saveData(syncToCloud: false);
          notifyListeners();
        }
      }
    }, onError: (e) {
      debugPrint('ClinicProvider: Cloud stream error: $e');
      // Stream will automatically retry or we can re-init on dependency change
    });
  }

  Future<String> syncWithCloudBidirectional() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') {
      debugPrint('ClinicProvider: Skipping Cloud Sync (Clinic not ready)');
      return 'Sync Skipped: Clinic Not Ready';
    }

    _isLoading = true;
    notifyListeners();
    
    try {
      debugPrint('ClinicProvider: Starting bidirectional sync...');
      final docId = clinicId;
      final cloudData = await _firebaseSync.fetchDocument('clinic_info', docId);
      
      if (cloudData == null) {
        debugPrint('ClinicProvider: Cloud fetch failed, skipping sync to avoid data loss.');
        _isLoading = false;
        notifyListeners();
        return 'Sync Skip: Connection Error';
      }

      if (cloudData != null && cloudData.isNotEmpty) {
        final syncData = cloudData;
        final cloudName = syncData['name'];
        debugPrint('ClinicProvider: Cloud data found. Cloud Name: $cloudName, Local Name: $_name');

        // Protection Logic for pull
        if (cloudName != null && cloudName != _name) {
          final lowerCloudName = cloudName.toLowerCase().trim();
          final isCloudDefault = lowerCloudName == 'mikrotik manager' || 
                                lowerCloudName == 'my clinic' || 
                                lowerCloudName == 'a-zo';
          
          if (!isCloudDefault || _name == 'My Clinic' || _name == 'A-ZO') {
            _name = cloudName;
          } else {
            debugPrint('ClinicProvider: Preserving local custom name "$_name" over cloud default "$cloudName"');
          }
        }

        _address = syncData['address'] ?? _address;
        _phone = syncData['phone'] ?? _phone;
        _email = syncData['email'] ?? _email;
        _facebook = syncData['facebook'] ?? _facebook;
        _instagram = syncData['instagram'] ?? _instagram;
        _whatsapp = syncData['whatsapp'] ?? _whatsapp;
        _website = syncData['website'] ?? _website;
        _showReferralField = syncData['showReferralField'] ?? _showReferralField;
        _prescriptionPaperType = syncData['prescriptionPaperType'] ?? _prescriptionPaperType;
        _prescriptionTemplate = syncData['prescriptionTemplate'] ?? _prescriptionTemplate;
        _patientViewMode = syncData['patientViewMode'] ?? _patientViewMode;
        
        // Consolidated Settings
        _queueRepeatCount = syncData['queueRepeatCount'] ?? _queueRepeatCount;
        _queueVoiceGender = syncData['queueVoiceGender'] ?? _queueVoiceGender;
        _queueRingtone = syncData['queueRingtone'] ?? _queueRingtone;
        _speakPatientName = syncData['speakPatientName'] ?? _speakPatientName;
        _pharmacyReportPaperType = syncData['pharmacyReportPaperType'] ?? _pharmacyReportPaperType;
        _accountantReportPaperType = syncData['accountantReportPaperType'] ?? _accountantReportPaperType;
        
        await _saveData(syncToCloud: false);
      } else {
        debugPrint('ClinicProvider: No cloud data found, pushing local data.');
        await _pushToCloud();
      }
      
    } catch (e) {
      debugPrint('Bidirectional Cloud Sync Error (Clinic): $e');
      _isLoading = false;
      notifyListeners();
      return 'Sync Error: $e';
    }
    
    _isLoading = false;
    notifyListeners();
    return 'Clinic Info Synced';
  }

  Future<void> _pushToCloud() async {
    final clinicId = _currentUser?.clinicId;
    if (clinicId == null || clinicId == 'main_clinic') return;

    final docId = clinicId;
    final data = {
       'id': docId,
       'name': _name,
       'address': _address,
       'phone': _phone,
       'email': _email,
       'facebook': _facebook,
       'instagram': _instagram,
       'whatsapp': _whatsapp,
       'website': _website,
       'showReferralField': _showReferralField,
       'prescriptionPaperType': _prescriptionPaperType,
       'prescriptionTemplate': _prescriptionTemplate,
       'patientViewMode': _patientViewMode,
       'signatureDriveId': _signatureDriveId,
       'logoDriveId': _logoDriveId,
       'headerLogoDriveId': _headerLogoDriveId,
        'footerLogoDriveId': _footerLogoDriveId,
        'queueRepeatCount': _queueRepeatCount,
        'queueVoiceGender': _queueVoiceGender,
        'queueRingtone': _queueRingtone,
        'speakPatientName': _speakPatientName,
        'pharmacyReportPaperType': _pharmacyReportPaperType,
        'accountantReportPaperType': _accountantReportPaperType,
     };
    await _firebaseSync.syncData('clinic_info', docId, data);
  }

  Future<void> _loadData() async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    
    _name = prefs.getString('clinic_name_$clinicId') ?? 'A-ZO';
    _address = prefs.getString('clinic_address_$clinicId') ?? '';
    _phone = prefs.getString('clinic_phone_$clinicId') ?? '';
    _email = prefs.getString('clinic_email_$clinicId') ?? '';
    _signaturePath = prefs.getString('clinic_signature_path_$clinicId');
    _logoPath = prefs.getString('clinic_logo_path_$clinicId');
    _headerLogoPath = prefs.getString('clinic_header_logo_path_$clinicId');
    _footerLogoPath = prefs.getString('clinic_footer_logo_path_$clinicId');
    _facebook = prefs.getString('clinic_facebook_$clinicId') ?? '';
    _instagram = prefs.getString('clinic_instagram_$clinicId') ?? '';
    _whatsapp = prefs.getString('clinic_whatsapp_$clinicId') ?? '';
    _website = prefs.getString('clinic_website_$clinicId') ?? '';
    _showReferralField = prefs.getBool('show_referral_field_$clinicId') ?? true;
    _prescriptionPaperType = prefs.getString('prescription_paper_type_$clinicId') ?? 'Thermal';
    _prescriptionTemplate = prefs.getString('prescription_template_$clinicId') ?? 'Standard';
    _patientViewMode = prefs.getString('patient_view_mode_$clinicId') ?? 'tabs';
    
    _footerLogoDriveId = prefs.getString('clinic_footer_logo_drive_id_$clinicId');
    
    // Consolidated settings loads
    _queueRepeatCount = prefs.getInt('clinic_queue_repeat_$clinicId') ?? 1;
    _queueVoiceGender = prefs.getString('clinic_queue_voice_$clinicId') ?? 'female';
    _queueRingtone = prefs.getString('clinic_queue_ringtone_$clinicId') ?? 'none';
    _speakPatientName = prefs.getBool('clinic_queue_speak_name_$clinicId') ?? true;
    _pharmacyReportPaperType = prefs.getString('clinic_pharm_paper_$clinicId') ?? 'Thermal';
    _accountantReportPaperType = prefs.getString('clinic_acc_paper_$clinicId') ?? 'Thermal';
    
    notifyListeners();
  }

  Future<void> _saveData({bool syncToCloud = true}) async {
    final clinicId = _currentUser?.clinicId ?? 'main_clinic';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('clinic_name_$clinicId', _name);
    await prefs.setString('clinic_address_$clinicId', _address);
    await prefs.setString('clinic_phone_$clinicId', _phone);
    await prefs.setString('clinic_email_$clinicId', _email);
    await prefs.setString('clinic_facebook_$clinicId', _facebook);
    await prefs.setString('clinic_instagram_$clinicId', _instagram);
    await prefs.setString('clinic_whatsapp_$clinicId', _whatsapp);
    await prefs.setString('clinic_website_$clinicId', _website);
    await prefs.setBool('show_referral_field_$clinicId', _showReferralField);
    await prefs.setString('prescription_paper_type_$clinicId', _prescriptionPaperType);
    await prefs.setString('prescription_template_$clinicId', _prescriptionTemplate);
    await prefs.setString('patient_view_mode_$clinicId', _patientViewMode);

    if (_signatureDriveId != null) await prefs.setString('clinic_signature_drive_id_$clinicId', _signatureDriveId!);
    else await prefs.remove('clinic_signature_drive_id_$clinicId');

    if (_logoDriveId != null) await prefs.setString('clinic_logo_drive_id_$clinicId', _logoDriveId!);
    else await prefs.remove('clinic_logo_drive_id_$clinicId');

    if (_headerLogoDriveId != null) await prefs.setString('clinic_header_logo_drive_id_$clinicId', _headerLogoDriveId!);
    else await prefs.remove('clinic_header_logo_drive_id_$clinicId');

    if (_footerLogoDriveId != null) await prefs.setString('clinic_footer_logo_drive_id_$clinicId', _footerLogoDriveId!);
    else await prefs.remove('clinic_footer_logo_drive_id_$clinicId');

    await prefs.setInt('clinic_queue_repeat_$clinicId', _queueRepeatCount);
    await prefs.setString('clinic_queue_voice_$clinicId', _queueVoiceGender);
    await prefs.setString('clinic_queue_ringtone_$clinicId', _queueRingtone);
    await prefs.setBool('clinic_queue_speak_name_$clinicId', _speakPatientName);
    await prefs.setString('clinic_pharm_paper_$clinicId', _pharmacyReportPaperType);
    await prefs.setString('clinic_acc_paper_$clinicId', _accountantReportPaperType);
    
    if (syncToCloud) {
      await _pushToCloud();
    }
  }

  Future<void> updateInfo({
    String? name,
    String? address,
    String? phone,
    String? email,
    String? facebook,
    String? instagram,
    String? whatsapp,
    String? website,
  }) async {
    if (name != null) _name = name;
    if (address != null) _address = address;
    if (phone != null) _phone = phone;
    if (email != null) _email = email;
    if (facebook != null) _facebook = facebook;
    if (instagram != null) _instagram = instagram;
    if (whatsapp != null) _whatsapp = whatsapp;
    if (website != null) _website = website;

    await _saveData();
    notifyListeners();
  }

  Future<void> setSignature(File file) async {
    final appDir = await getApplicationDocumentsDirectory();
    final fileName = 'signature_${DateTime.now().millisecondsSinceEpoch}.png';
    final savedFile = await file.copy('${appDir.path}/$fileName');
    
    // Delete old signature if exists
    if (_signaturePath != null) {
      final oldFile = File(_signaturePath!);
      if (oldFile.existsSync()) {
        try { oldFile.deleteSync(); } catch (e) {}
      }
    }

    _signaturePath = savedFile.path;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('clinic_signature_path', _signaturePath!);
    
    // Upload to Drive
    _signatureDriveId = await _googleDrive.uploadFile(savedFile);
    if (_signatureDriveId != null) {
      await prefs.setString('clinic_signature_drive_id', _signatureDriveId!);
      await _pushToCloud();
    }

    notifyListeners();
  }

  Future<void> clearSignature() async {
    if (_signaturePath != null) {
      final oldFile = File(_signaturePath!);
      if (oldFile.existsSync()) {
        try { oldFile.deleteSync(); } catch (e) {}
      }
    }
    _signaturePath = null;
    _signatureDriveId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('clinic_signature_path');
    await prefs.remove('clinic_signature_drive_id');
    await _pushToCloud();
    notifyListeners();
  }

  Future<void> setLogo(File file) async {
    final appDir = await getApplicationDocumentsDirectory();
    final fileName = 'logo_${DateTime.now().millisecondsSinceEpoch}${file.path.substring(file.path.lastIndexOf('.'))}';
    final savedFile = await file.copy('${appDir.path}/$fileName');
    
    if (_logoPath != null) {
      final oldFile = File(_logoPath!);
      if (oldFile.existsSync()) {
        try { oldFile.deleteSync(); } catch (e) {}
      }
    }

    _logoPath = savedFile.path;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('clinic_logo_path', _logoPath!);

    // Upload to Drive
    _logoDriveId = await _googleDrive.uploadFile(savedFile);
    if (_logoDriveId != null) {
      await prefs.setString('clinic_logo_drive_id', _logoDriveId!);
      await _pushToCloud();
    }

    notifyListeners();
  }

  Future<void> setFooterLogo(File file) async {
    final appDir = await getApplicationDocumentsDirectory();
    final fileName = 'footer_logo_${DateTime.now().millisecondsSinceEpoch}${file.path.substring(file.path.lastIndexOf('.'))}';
    final savedFile = await file.copy('${appDir.path}/$fileName');
    
    if (_footerLogoPath != null) {
      final oldFile = File(_footerLogoPath!);
      if (oldFile.existsSync()) {
        try { oldFile.deleteSync(); } catch (e) {}
      }
    }

    _footerLogoPath = savedFile.path;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('clinic_footer_logo_path', _footerLogoPath!);

    // Upload to Drive
    _footerLogoDriveId = await _googleDrive.uploadFile(savedFile);
    if (_footerLogoDriveId != null) {
      await prefs.setString('clinic_footer_logo_drive_id', _footerLogoDriveId!);
      await _pushToCloud();
    }

    notifyListeners();
  }

  Future<void> clearFooterLogo() async {
    if (_footerLogoPath != null) {
      final oldFile = File(_footerLogoPath!);
      if (oldFile.existsSync()) {
        try { oldFile.deleteSync(); } catch (e) {}
      }
    }
    _footerLogoPath = null;
    _footerLogoDriveId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('clinic_footer_logo_path');
    await prefs.remove('clinic_footer_logo_drive_id');
    await _pushToCloud();
    notifyListeners();
  }

  Future<void> setHeaderLogo(File file) async {
    final appDir = await getApplicationDocumentsDirectory();
    final fileName = 'header_logo_${DateTime.now().millisecondsSinceEpoch}${file.path.substring(file.path.lastIndexOf('.'))}';
    final savedFile = await file.copy('${appDir.path}/$fileName');
    
    if (_headerLogoPath != null) {
      final oldFile = File(_headerLogoPath!);
      if (oldFile.existsSync()) {
        try { oldFile.deleteSync(); } catch (e) {}
      }
    }

    _headerLogoPath = savedFile.path;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('clinic_header_logo_path', _headerLogoPath!);

    // Upload to Drive
    _headerLogoDriveId = await _googleDrive.uploadFile(savedFile);
    if (_headerLogoDriveId != null) {
      await prefs.setString('clinic_header_logo_drive_id', _headerLogoDriveId!);
      await _pushToCloud();
    }

    notifyListeners();
  }

  Future<void> clearHeaderLogo() async {
    if (_headerLogoPath != null) {
      final oldFile = File(_headerLogoPath!);
      if (oldFile.existsSync()) {
        try { oldFile.deleteSync(); } catch (e) {}
      }
    }
    _headerLogoPath = null;
    _headerLogoDriveId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('clinic_header_logo_path');
    await prefs.remove('clinic_header_logo_drive_id');
    await _pushToCloud();
    notifyListeners();
  }

  Future<void> clearLogo() async {
    if (_logoPath != null) {
      final oldFile = File(_logoPath!);
      if (oldFile.existsSync()) {
        try { oldFile.deleteSync(); } catch (e) {}
      }
    }
    _logoPath = null;
    _logoDriveId = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('clinic_logo_path');
    await prefs.remove('clinic_logo_drive_id');
    await _pushToCloud();
    notifyListeners();
  }

  Future<void> setShowReferralField(bool value) async {
    _showReferralField = value;
    await _saveData();
    notifyListeners();
  }

  Future<void> setPrescriptionPaperType(String value) async {
    _prescriptionPaperType = value;
    await _saveData();
    notifyListeners();
  }

  Future<void> setPrescriptionTemplate(String value) async {
    _prescriptionTemplate = value;
    await _saveData();
    notifyListeners();
  }

  Future<void> setPatientViewMode(String value) async {
    _patientViewMode = value;
    await _saveData();
    notifyListeners();
  }

  Future<void> updateAppSetting(String key, dynamic value) async {
    bool changed = false;
    switch(key) {
      case 'queueRepeatCount': _queueRepeatCount = value as int; changed = true; break;
      case 'queueVoiceGender': _queueVoiceGender = value as String; changed = true; break;
      case 'queueRingtone': _queueRingtone = value as String; changed = true; break;
      case 'speakPatientName': _speakPatientName = value as bool; changed = true; break;
      case 'pharmacyReportPaperType': _pharmacyReportPaperType = value as String; changed = true; break;
      case 'accountantReportPaperType': _accountantReportPaperType = value as String; changed = true; break;
    }
    if (changed) {
      await _saveData();
      notifyListeners();
    }
  }
}
