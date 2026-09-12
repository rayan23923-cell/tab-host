import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';

/// Thrown for any non-2xx response from the clinic-system API, carrying the
/// server's own `{success:false,error:{code,message}}` envelope.
class ClinicSystemApiException implements Exception {
  final String code;
  final String message;
  final int? statusCode;
  ClinicSystemApiException(this.code, this.message, {this.statusCode});
  @override
  String toString() => 'ClinicSystemApiException($code): $message';
}

/// Keys the Flutter client's `Patient` model keeps as deeply nested,
/// never-queried-individually data — dental chart, tooth surfaces,
/// radiograph tags, anamnesis, treatment plans, ratings, follow-ups,
/// image/drive references. clinic-system stores all of these as one opaque
/// `clinicalData` JSON object per patient rather than typed columns, exactly
/// mirroring how this app already treats them locally. Every other
/// `Patient.toJson()` key is a typed, queryable field on the server. See
/// clinic-system/README.md for the full rationale.
const List<String> kPatientClinicalDataKeys = [
  'imagePaths',
  'radiographPaths',
  'imageDriveIds',
  'radiographDriveIds',
  'dentalChart',
  'dentalSurfaces',
  'surfaceStatuses',
  'radiographTags',
  'toothDoctors',
  'primaryTeeth',
  'anamnesis',
  'serviceIds',
  'treatmentPlans',
  'oralExamination',
  'oralAnamnesis',
  'ratings',
  'followUps',
];

/// HTTP client for the clinic-system Ktor backend (`clinic-system/` in this
/// repository), which replaces Firebase Auth + Firestore for login and
/// patient data. Every other domain (pharmacy, lab, x-ray, cosmetic, finance,
/// ...) still goes through Firestore for now — clinic-system only covers
/// Auth + Clinics + Users + Patients so far; see its README for what's next.
class ClinicSystemApiService {
  static final ClinicSystemApiService _instance = ClinicSystemApiService._internal();
  factory ClinicSystemApiService() => _instance;
  ClinicSystemApiService._internal();

  static const String _accessTokenKey = 'clinic_system_access_token';
  static const String _refreshTokenKey = 'clinic_system_refresh_token';

  String? _accessToken;
  String? _refreshToken;
  bool _tokensLoaded = false;

  Uri _uri(String path) => Uri.parse('${ApiConfig.baseUrl}$path');

  Map<String, String> get _jsonHeaders => const {'Content-Type': 'application/json'};

  Map<String, String> get _authHeaders => {
        ..._jsonHeaders,
        if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
      };

  Future<void> _loadTokens() async {
    if (_tokensLoaded) return;
    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString(_accessTokenKey);
    _refreshToken = prefs.getString(_refreshTokenKey);
    _tokensLoaded = true;
  }

  Future<void> _saveTokens(String accessToken, String refreshToken) async {
    _accessToken = accessToken;
    _refreshToken = refreshToken;
    _tokensLoaded = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accessTokenKey, accessToken);
    await prefs.setString(_refreshTokenKey, refreshToken);
  }

  Future<void> _clearTokens() async {
    _accessToken = null;
    _refreshToken = null;
    _tokensLoaded = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_accessTokenKey);
    await prefs.remove(_refreshTokenKey);
  }

  bool get isLoggedIn => _accessToken != null;

  dynamic _decode(http.Response response) {
    final decoded = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded;
    }
    final error = (decoded is Map ? decoded['error'] : null) as Map?;
    throw ClinicSystemApiException(
      (error?['code'] as String?) ?? 'UNKNOWN_ERROR',
      (error?['message'] as String?) ?? 'Request failed with status ${response.statusCode}',
      statusCode: response.statusCode,
    );
  }

  /// Logs in and stores the resulting tokens. Returns the raw `user` object
  /// from the response (`id`, `clinicId`, `username`, `email`, `defaultRole`,
  /// `permissions`, `isSuperAdmin`) for the caller to build a `ClinicUser`.
  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await http.post(
      _uri('/api/v1/auth/login'),
      headers: _jsonHeaders,
      body: jsonEncode({'email': email, 'password': password}),
    );
    final body = _decode(response) as Map<String, dynamic>;
    await _saveTokens(body['accessToken'] as String, body['refreshToken'] as String);
    return Map<String, dynamic>.from(body['user'] as Map);
  }

  /// Returns false (and clears any stored tokens) if there is no refresh
  /// token to use, or the server rejects it.
  Future<bool> refresh() async {
    await _loadTokens();
    final currentRefreshToken = _refreshToken;
    if (currentRefreshToken == null) return false;
    try {
      final response = await http.post(
        _uri('/api/v1/auth/refresh'),
        headers: _jsonHeaders,
        body: jsonEncode({'refreshToken': currentRefreshToken}),
      );
      final body = _decode(response) as Map<String, dynamic>;
      await _saveTokens(body['accessToken'] as String, body['refreshToken'] as String);
      return true;
    } catch (_) {
      await _clearTokens();
      return false;
    }
  }

  Future<void> logout() async {
    await _loadTokens();
    final currentRefreshToken = _refreshToken;
    if (currentRefreshToken != null) {
      try {
        await http.post(
          _uri('/api/v1/auth/logout'),
          headers: _jsonHeaders,
          body: jsonEncode({'refreshToken': currentRefreshToken}),
        );
      } catch (_) {
        // Best-effort: an unreachable server shouldn't block a local logout.
      }
    }
    await _clearTokens();
  }

  /// Runs [call] with the current access token, retrying exactly once after
  /// a token refresh if the server reports the token is no longer valid —
  /// mirrors the "never trust the token, re-check on every request" model
  /// clinic-system's own auth is built around.
  Future<T> _authorized<T>(Future<T> Function() call) async {
    await _loadTokens();
    try {
      return await call();
    } on ClinicSystemApiException catch (e) {
      if (e.statusCode == 401 && await refresh()) {
        return await call();
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> listPatients(String clinicId, {bool includeArchived = false}) {
    return _authorized(() async {
      final response = await http.get(
        _uri('/api/v1/clinics/$clinicId/patients?includeArchived=$includeArchived'),
        headers: _authHeaders,
      );
      final body = _decode(response) as List;
      return body.cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> createPatient({
    required String clinicId,
    required String id,
    required String name,
    required String age,
    required String sex,
  }) {
    return _authorized(() async {
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/patients'),
        headers: _authHeaders,
        body: jsonEncode({'id': id, 'name': name, 'age': age, 'sex': sex}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// [patientJson] is a full `Patient.toJson()` map; this splits it into the
  /// server's typed fields plus the opaque `clinicalData` blob automatically,
  /// so callers never have to know which key goes where.
  Future<Map<String, dynamic>> updatePatient({
    required String clinicId,
    required String patientId,
    required Map<String, dynamic> patientJson,
  }) {
    return _authorized(() async {
      final clinicalData = <String, dynamic>{};
      for (final key in kPatientClinicalDataKeys) {
        if (patientJson.containsKey(key)) clinicalData[key] = patientJson[key];
      }
      final body = <String, dynamic>{
        'name': patientJson['name'],
        'age': patientJson['age'],
        'sex': patientJson['sex'],
        'phone': patientJson['phone'] ?? '',
        'address': patientJson['address'] ?? '',
        'email': patientJson['email'] ?? '',
        'medicalHistory': patientJson['medicalHistory'] ?? '',
        'allergies': patientJson['allergies'] ?? '',
        'currentMedications': patientJson['currentMedications'] ?? '',
        'chiefComplaint': patientJson['chiefComplaint'] ?? '',
        'diagnosis': patientJson['diagnosis'] ?? '',
        'additionalExamNotes': patientJson['additionalExamNotes'] ?? '',
        'maritalStatus': patientJson['maritalStatus'] ?? 'Single',
        'isPregnant': patientJson['isPregnant'] ?? false,
        'occupation': patientJson['occupation'] ?? '',
        'referralDoctor': patientJson['referralDoctor'] ?? '',
        'drugSensitivity': patientJson['drugSensitivity'] ?? '',
        'appointmentDoctor': patientJson['appointmentDoctor'] ?? '',
        'appointmentDoctorId': patientJson['appointmentDoctorId'],
        'appointmentStatus': patientJson['appointmentStatus'] ?? 'pending',
        'appointmentNotes': patientJson['appointmentNotes'] ?? '',
        'appointmentRoom': patientJson['appointmentRoom'],
        'isArchived': patientJson['isArchived'] ?? false,
        'nextVisit': patientJson['nextVisit'],
        'nextVisitEnd': patientJson['nextVisitEnd'],
        'clinicalData': clinicalData,
      };
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/patients/$patientId'),
        headers: _authHeaders,
        body: jsonEncode(body),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> getPatient(String clinicId, String patientId) {
    return _authorized(() async {
      final response = await http.get(
        _uri('/api/v1/clinics/$clinicId/patients/$patientId'),
        headers: _authHeaders,
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// Flattens a `PatientResponse` (typed fields + one `clinicalData` object)
  /// back into the single flat map `Patient.fromJson` expects, and marks it
  /// synced.
  static Map<String, dynamic> patientResponseToJson(Map<String, dynamic> response) {
    final flat = Map<String, dynamic>.from(response);
    final clinicalData = flat.remove('clinicalData');
    if (clinicalData is Map) {
      flat.addAll(Map<String, dynamic>.from(clinicalData));
    }
    flat['isSynced'] = true;
    return flat;
  }

  Future<List<Map<String, dynamic>>> listPrescriptions(String clinicId) {
    return _authorized(() async {
      final response = await http.get(
        _uri('/api/v1/clinics/$clinicId/prescriptions'),
        headers: _authHeaders,
      );
      final body = _decode(response) as List;
      return body.cast<Map<String, dynamic>>();
    });
  }

  /// [prescriptionJson] is a full `Prescription.toJson()` map; `drugs` is sent
  /// through as-is (the server stores it as one opaque JSON array, exactly as
  /// `clinicalData` does for patients).
  Future<Map<String, dynamic>> createPrescription({
    required String clinicId,
    required Map<String, dynamic> prescriptionJson,
  }) {
    return _authorized(() async {
      final body = {
        'id': prescriptionJson['id'],
        'patientId': prescriptionJson['patientId'],
        'patientName': prescriptionJson['patientName'],
        'age': prescriptionJson['age'] ?? '',
        'sex': prescriptionJson['sex'] ?? '',
        'notes': prescriptionJson['notes'] ?? '',
        'prefix': prescriptionJson['prefix'] ?? '',
        'suffix': prescriptionJson['suffix'] ?? '',
        'requestedByDoctorId': prescriptionJson['requestedByDoctorId'],
        'requestedByDoctorName': prescriptionJson['requestedByDoctorName'],
        'date': prescriptionJson['date'],
        'drugs': prescriptionJson['drugs'] ?? [],
      };
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/prescriptions'),
        headers: _authHeaders,
        body: jsonEncode(body),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> getPrescription(String prescriptionId, {required String clinicId}) {
    return _authorized(() async {
      final response = await http.get(
        _uri('/api/v1/clinics/$clinicId/prescriptions/$prescriptionId'),
        headers: _authHeaders,
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updatePrescriptionStatus({
    required String clinicId,
    required String prescriptionId,
    required String status,
  }) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/prescriptions/$prescriptionId/status'),
        headers: _authHeaders,
        body: jsonEncode({'status': status}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deletePrescription({required String clinicId, required String prescriptionId}) {
    return _authorized(() async {
      final response = await http.delete(
        _uri('/api/v1/clinics/$clinicId/prescriptions/$prescriptionId'),
        headers: _authHeaders,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  /// [drugs] on the response is a raw JSON list of the same shape
  /// `Drug.toJson()` produces, so `Prescription.fromJson` can consume this
  /// map directly once `date` is already an ISO string (it is).
  static Map<String, dynamic> prescriptionResponseToJson(Map<String, dynamic> response) =>
      Map<String, dynamic>.from(response);

  Future<List<Map<String, dynamic>>> listCosts(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/costs'), headers: _authHeaders);
      final body = _decode(response) as List;
      return body.cast<Map<String, dynamic>>();
    });
  }

  Map<String, dynamic> _costRequestBody(Map<String, dynamic> costJson) => {
        'patientId': costJson['patientId'],
        'serviceName': costJson['serviceName'],
        'totalAmount': costJson['totalAmount'],
        'paidAmount': costJson['paidAmount'],
        'date': costJson['date'],
        'department': costJson['department'],
        'doctorId': costJson['doctorId'],
        'technicianId': costJson['technicianId'],
        'isDevice': costJson['isDevice'] ?? false,
        'isMaterial': costJson['isMaterial'] ?? false,
      };

  /// [costJson] is a full `Cost.toJson()` map.
  Future<Map<String, dynamic>> createCost({required String clinicId, required Map<String, dynamic> costJson}) {
    return _authorized(() async {
      final body = {..._costRequestBody(costJson), 'id': costJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/costs'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateCost({
    required String clinicId,
    required String costId,
    required Map<String, dynamic> costJson,
  }) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/costs/$costId'),
        headers: _authHeaders,
        body: jsonEncode(_costRequestBody(costJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteCost({required String clinicId, required String costId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/costs/$costId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  /// `Cost.fromJson`/`toJson` already use the same flat field names clinic-system's
  /// `CostEntryResponse` returns, so no key remapping is needed here (unlike patients).
  static Map<String, dynamic> costResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  Future<List<Map<String, dynamic>>> listExpenses(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/expenses'), headers: _authHeaders);
      final body = _decode(response) as List;
      return body.cast<Map<String, dynamic>>();
    });
  }

  Map<String, dynamic> _expenseRequestBody(Map<String, dynamic> expenseJson) => {
        'description': expenseJson['description'],
        'amount': expenseJson['amount'],
        'date': expenseJson['date'],
        // Server stores/returns the enum's *name* (e.g. "supplies"), matching
        // ExpenseCategory.values[expenseJson['category']].name below.
        'category': _expenseCategoryNames[expenseJson['category'] as int? ?? 0],
        'paymentMethod': _paymentMethodNames[expenseJson['paymentMethod'] as int? ?? 0],
        'notes': expenseJson['notes'] ?? '',
        'attachmentPaths': expenseJson['attachmentPaths'] ?? [],
        'department': expenseJson['department'],
        'staffId': expenseJson['staffId'],
      };

  /// Mirrors `ExpenseCategory`/`PaymentMethod`'s declaration order in
  /// `lib/models/expense.dart` — `Expense.toMap`/`fromMap` store the enum's
  /// *index*, but the server stores/returns a stable *name* instead (indices
  /// aren't safe to persist across app versions if the enum is ever reordered).
  static const List<String> _expenseCategoryNames = [
    'rent', 'utilities', 'salaries', 'supplies', 'equipment', 'marketing', 'maintenance', 'taxes', 'other',
  ];
  static const List<String> _paymentMethodNames = ['cash', 'card', 'bankTransfer', 'other'];

  Future<Map<String, dynamic>> createExpense({required String clinicId, required Map<String, dynamic> expenseJson}) {
    return _authorized(() async {
      final body = {..._expenseRequestBody(expenseJson), 'id': expenseJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/expenses'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateExpense({
    required String clinicId,
    required String expenseId,
    required Map<String, dynamic> expenseJson,
  }) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/expenses/$expenseId'),
        headers: _authHeaders,
        body: jsonEncode(_expenseRequestBody(expenseJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteExpense({required String clinicId, required String expenseId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/expenses/$expenseId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  /// Flattens an `ExpenseEntryResponse` back into the shape `Expense.fromMap`
  /// expects: `category`/`paymentMethod` come back from the server as names,
  /// converted here back to the enum indices `Expense.fromMap` reads.
  static Map<String, dynamic> expenseResponseToJson(Map<String, dynamic> response) {
    final flat = Map<String, dynamic>.from(response);
    flat['category'] = _expenseCategoryNames.indexOf(flat['category'] as String).clamp(0, _expenseCategoryNames.length - 1);
    flat['paymentMethod'] = _paymentMethodNames.indexOf(flat['paymentMethod'] as String).clamp(0, _paymentMethodNames.length - 1);
    return flat;
  }

  Future<List<Map<String, dynamic>>> listQueueEntries(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/queue'), headers: _authHeaders);
      final body = _decode(response) as List;
      return body.cast<Map<String, dynamic>>();
    });
  }

  /// [queueItemJson] is a full `QueueItem.toJson()` map.
  Future<Map<String, dynamic>> createQueueEntry({required String clinicId, required Map<String, dynamic> queueItemJson}) {
    return _authorized(() async {
      final body = {
        'id': queueItemJson['id'],
        'patientName': queueItemJson['patientName'],
        'serviceType': queueItemJson['serviceType'] ?? '',
        'timestamp': queueItemJson['timestamp'],
        'sequenceNumber': queueItemJson['sequenceNumber'],
        'base64Audio': queueItemJson['base64Audio'],
      };
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/queue'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> markQueueEntryCalled({required String clinicId, required String queueEntryId}) {
    return _authorized(() async {
      final response = await http.put(_uri('/api/v1/clinics/$clinicId/queue/$queueEntryId/called'), headers: _authHeaders);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteQueueEntry({required String clinicId, required String queueEntryId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/queue/$queueEntryId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  /// `QueueItem.fromJson`/`toJson` already use the same flat field names
  /// clinic-system's `QueueEntryResponse` returns, so no key remapping is
  /// needed here (unlike patients/expenses).
  static Map<String, dynamic> queueEntryResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);
}
