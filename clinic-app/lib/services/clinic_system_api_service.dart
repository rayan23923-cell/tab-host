import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'connection_monitor.dart';
import 'server_license.dart';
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
/// Maps this app's local `UserRole` enum names (declared in `permission_provider.dart`, e.g.
/// `xrayTechnician`) to clinic-system's own `UserRole` enum names (e.g. `XRAY_TECHNICIAN`).
/// Both list the same 9 roles in the same order, but the wire format is always the server's
/// own upper-snake-case name — never an index, since the DTOs carry it as a plain string.
const Map<String, String> kDartRoleNameToServerRoleName = {
  'admin': 'ADMIN',
  'doctor': 'DOCTOR',
  'reception': 'RECEPTION',
  'accountant': 'ACCOUNTANT',
  'pharmacist': 'PHARMACIST',
  'laboratory': 'LABORATORY',
  'cosmetic': 'COSMETIC',
  'xrayTechnician': 'XRAY_TECHNICIAN',
  'dentist': 'DENTIST',
};

/// This app's local `UserRole` enum values in their declared order — used to convert a role
/// name back into the plain `int` index `ClinicUser.fromMap`/`UserRole.values[...]` expect.
const List<String> kDartRoleOrder = [
  'admin', 'doctor', 'reception', 'accountant', 'pharmacist', 'laboratory', 'cosmetic', 'xrayTechnician', 'dentist',
];

const List<String> kPatientClinicalDataKeys = [
  'imagePaths',
  'radiographPaths',
  'modelPaths',
  'modelNames',
  'imageDriveIds',
  'radiographDriveIds',
  'dentalChart',
  'dentalSurfaces',
  'surfaceStatuses',
  'radiographTags',
  'photoTemplateTags',
  'photoCaseTags',
  'toothDoctors',
  'primaryTeeth',
  'anamnesis',
  'serviceIds',
  'treatmentPlans',
  'oralExamination',
  'oralAnamnesis',
  'ratings',
  'followUps',
  'perioExams',
  'orthoRecord',
];

/// HTTP client for the clinic-system Ktor backend (`clinic-system/` in this
/// repository), which replaces Firebase Auth + Firestore for login and every
/// domain wired below (patients, prescriptions, finance, queue, laboratory,
/// x-ray, pharmacy, conditions, notes/todos, cosmetic); see its README for
/// what's next.
class ClinicSystemApiService {
  static final ClinicSystemApiService _instance = ClinicSystemApiService._internal();
  factory ClinicSystemApiService() => _instance;
  ClinicSystemApiService._internal();

  static const String _accessTokenKey = 'clinic_system_access_token';
  static const String _refreshTokenKey = 'clinic_system_refresh_token';

  String? _accessToken;
  String? _refreshToken;
  bool _tokensLoaded = false;

  /// The signed-in user's email and password, kept on this device for the offline login. Used
  /// to sign in again when the server no longer has a session for this device.
  static ({String email, String password})? Function()? sessionCredentials;
  Future<bool>? _restoreInFlight;
  DateTime? _lastRestoreFailure;

  /// Loads the saved tokens and, if there are none, signs in again with the saved credentials.
  /// Returns whether a session is ready.
  Future<bool> ensureSession() async {
    await _loadTokens();
    if (_accessToken != null) return true;
    return restoreSession();
  }

  /// Signs in again with the current user's saved credentials. At most one attempt at a time,
  /// and after a failure not again for 30 seconds, so a wrong password can't flood the server.
  Future<bool> restoreSession() {
    final last = _lastRestoreFailure;
    if (last != null && DateTime.now().difference(last) < const Duration(seconds: 30)) return Future.value(false);
    return _restoreInFlight ??= () async {
      try {
        final creds = sessionCredentials?.call();
        if (creds == null) return false;
        await login(creds.email, creds.password);
        _lastRestoreFailure = null;
        return true;
      } catch (e) {
        _lastRestoreFailure = DateTime.now();
        debugPrint('ClinicSystemApiService: signing in again failed: $e');
        return false;
      }
    }()
        .whenComplete(() => _restoreInFlight = null);
  }

  Uri _uri(String path) => Uri.parse('${ApiConfig.baseUrl}$path');

  Map<String, String> get _jsonHeaders => const {'Content-Type': 'application/json'};

  Map<String, String> get _authHeaders => {
        ..._jsonHeaders,
        if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
      };

  /// Reads the saved tokens, so [isLoggedIn] is right from the first frame.
  Future<void> loadSavedTokens() => _loadTokens();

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
    final code = (error?['code'] as String?) ?? 'UNKNOWN_ERROR';
    final message = (error?['message'] as String?) ?? 'Request failed with status ${response.statusCode}';
    // The server's licence refused it (trial over, or stopped from the licensing portal): every screen shows why.
    if (response.statusCode == 403) ServerLicense.instance.reportBlocked(code, message);
    throw ClinicSystemApiException(code, message, statusCode: response.statusCode);
  }

  /// Activates the server with a code from the licensing portal (an admin). Returns the new licence status.
  Future<Map<String, dynamic>> activateServerLicense(String code) {
    return _authorized(() async {
      final response = await http
          .post(_uri('/api/v1/license/activate'), headers: _authHeaders, body: jsonEncode({'code': code}))
          .timeout(const Duration(seconds: 40));
      final body = Map<String, dynamic>.from(_decode(response) as Map);
      ServerLicense.instance.set(body);
      return body;
    });
  }

  /// Asks the server to check its licence with the licensing portal now.
  Future<Map<String, dynamic>> checkServerLicense() {
    return _authorized(() async {
      final response = await http
          .post(_uri('/api/v1/license/check'), headers: _authHeaders)
          .timeout(const Duration(seconds: 40));
      final body = Map<String, dynamic>.from(_decode(response) as Map);
      ServerLicense.instance.set(body);
      return body;
    });
  }

  /// Logs in and stores the resulting tokens. Returns the raw `user` object
  /// from the response (`id`, `clinicId`, `username`, `email`, `defaultRole`,
  /// `permissions`, `isSuperAdmin`) for the caller to build a `ClinicUser`.
  Future<Map<String, dynamic>> login(String email, String password) async {
    // Callers now always attempt this before falling back to a local/offline login (see
    // login_screen.dart) instead of gating it on connectivity_plus, which reports "no network"
    // on a same-device deployment with Wi-Fi off even though loopback to localhost works fine.
    // A bounded timeout keeps that fallback fast for callers who really are offline.
    final response = await http
        .post(
          _uri('/api/v1/auth/login'),
          headers: _jsonHeaders,
          body: jsonEncode({'email': email, 'password': password}),
        )
        .timeout(const Duration(seconds: 6));
    final body = _decode(response) as Map<String, dynamic>;
    await _saveTokens(body['accessToken'] as String, body['refreshToken'] as String);
    return Map<String, dynamic>.from(body['user'] as Map);
  }

  /// Whether the server at [baseUrl] is this clinic's: it accepts this device's session, or the
  /// signed-in user's saved credentials. Null when there is no session to tell by. Changes nothing
  /// here, so a wrong server can never cost the session.
  Future<bool?> isOurServer(String baseUrl) async {
    await _loadTokens();
    final token = _accessToken;
    final creds = sessionCredentials?.call();
    if (token == null && creds == null) return null;
    try {
      if (token != null) {
        final res = await http
            .get(Uri.parse('$baseUrl/api/v1/clinics'), headers: {'Authorization': 'Bearer $token'})
            .timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) return true;
        // Signed by this server, only not allowed to list the clinics. A server stopped by its
        // licence refuses everyone, whoever signed the token, so that proves nothing.
        if (res.statusCode == 403 && !res.body.contains('SERVER_STOPPED')) return true;
      }
      if (creds == null) return false;
      final res = await http
          .post(
            Uri.parse('$baseUrl/api/v1/auth/login'),
            headers: _jsonHeaders,
            body: jsonEncode({'email': creds.email, 'password': creds.password}),
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<bool>? _refreshInFlight;

  /// Forgets everything held in memory, so a test starts from the stored tokens again.
  @visibleForTesting
  void resetForTest() {
    _accessToken = null;
    _refreshToken = null;
    _tokensLoaded = false;
    _refreshInFlight = null;
  }

  /// Swaps the refresh token for a new pair. Returns true when new tokens are stored.
  ///
  /// Refresh tokens are single-use: the server rotates them. A screen that loads several lists at once
  /// gets several 401s at the same moment, and if each of them refreshed with the same token, the first
  /// would win and every other one would be rejected. The old code then wiped the freshly saved tokens
  /// and the whole session was lost, which is exactly what stopped the synchronisation. So callers that
  /// arrive while a refresh is running share that one attempt.
  ///
  /// Tokens are cleared only when the server definitely refuses the token that was used (401/403) and
  /// nobody has replaced it meanwhile. A network error, a timeout or a 5xx keeps the session, so a
  /// dropped connection can never log the user out.
  Future<bool> refresh() {
    return _refreshInFlight ??= _refreshOnce().whenComplete(() => _refreshInFlight = null);
  }

  Future<bool> _refreshOnce() async {
    await _loadTokens();
    final used = _refreshToken;
    if (used == null) return false;
    try {
      final response = await http
          .post(
            _uri('/api/v1/auth/refresh'),
            headers: _jsonHeaders,
            body: jsonEncode({'refreshToken': used}),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        await _saveTokens(body['accessToken'] as String, body['refreshToken'] as String);
        return true;
      }
      if ((response.statusCode == 401 || response.statusCode == 403) && _refreshToken == used) {
        await _clearTokens();
      }
      return false;
    } catch (_) {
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
    // No session at all (it was dropped earlier): sign in again before asking.
    if (_accessToken == null) await restoreSession();
    final tokenUsed = _accessToken;
    try {
      return await call();
    } on ClinicSystemApiException catch (e) {
      if (e.statusCode == 401) {
        // Another request already refreshed while this one was failing: just retry with the new token.
        if (_accessToken != null && _accessToken != tokenUsed) return await call();
        if (await refresh()) return await call();
        if (await restoreSession()) return await call();
      }
      rethrow;
    } catch (e) {
      // Server unreachable: the connection banner shows at once and reconnecting starts.
      if (ConnectionMonitor.isUnreachable(e)) ConnectionMonitor.instance.reportUnreachable();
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

  /// Grants [doctorIds] collaborative access to this case, additive to whoever already has it.
  Future<Map<String, dynamic>> shareCaseWithDoctors({
    required String clinicId,
    required String patientId,
    required List<String> doctorIds,
  }) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/patients/$patientId/share'),
        headers: _authHeaders,
        body: jsonEncode({'doctorIds': doctorIds}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> unshareCaseWithDoctor({
    required String clinicId,
    required String patientId,
    required String doctorId,
  }) {
    return _authorized(() async {
      final response = await http.delete(
        _uri('/api/v1/clinics/$clinicId/patients/$patientId/share/$doctorId'),
        headers: _authHeaders,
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
        'windowId': queueItemJson['windowId'],
      };
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/queue'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> assignQueueEntryWindow({required String clinicId, required String queueEntryId, required String? windowId}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/queue/$queueEntryId/window'),
        headers: _authHeaders,
        body: jsonEncode({'windowId': windowId}),
      );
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

  Future<List<Map<String, dynamic>>> listQueueWindows(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/queue-windows'), headers: _authHeaders);
      final body = _decode(response) as List;
      return body.cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> createQueueWindow({required String clinicId, required String name, int sortOrder = 0}) {
    return _authorized(() async {
      final body = {'name': name, 'sortOrder': sortOrder};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/queue-windows'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateQueueWindow({required String clinicId, required String windowId, required String name, required int sortOrder}) {
    return _authorized(() async {
      final body = {'name': name, 'sortOrder': sortOrder};
      final response = await http.put(_uri('/api/v1/clinics/$clinicId/queue-windows/$windowId'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateQueueWindowStatus({required String clinicId, required String windowId, required String status, String? statusNote}) {
    return _authorized(() async {
      final body = {'status': status, 'statusNote': statusNote};
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/queue-windows/$windowId/status'),
        headers: _authHeaders,
        body: jsonEncode(body),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> callAtQueueWindow({required String clinicId, required String windowId, required String entryId}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/queue-windows/$windowId/call'),
        headers: _authHeaders,
        body: jsonEncode({'entryId': entryId}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteQueueWindow({required String clinicId, required String windowId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/queue-windows/$windowId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  /// `QueueWindow.fromJson`/`toJson` already use the same flat field names clinic-system's
  /// `QueueWindowResponse` returns, so no key remapping is needed here.
  static Map<String, dynamic> queueWindowResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  // --- Laboratory ---

  Future<List<Map<String, dynamic>>> listLabTests(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/lab-tests'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Map<String, dynamic> _labTestRequestBody(Map<String, dynamic> testJson) => {
        'name': testJson['name'],
        'department': testJson['department'] ?? '',
        'category': testJson['category'] ?? '',
        'sampleType': testJson['sampleType'] ?? '',
        'unit': testJson['unit'] ?? '',
        'normalRange': testJson['normalRange'] ?? '',
        'price': testJson['price'] ?? 0.0,
        'inputType': testJson['inputType'] ?? 'text',
        'extra': {
          for (final key in _labTestExtraKeys)
            if (testJson.containsKey(key)) key: testJson[key],
        },
      };

  /// Keys `LabTest.toMap()` keeps as optional, never-queried-individually
  /// metadata — round-tripped as one opaque `extra` object server-side.
  static const List<String> _labTestExtraKeys = [
    'normalRangeMale', 'normalRangeFemale', 'panicLow', 'panicHigh',
    'reagentType', 'notes', 'formula', 'description', 'options', 'defaultValue', 'abnormalFindings',
  ];

  Future<Map<String, dynamic>> createLabTest({required String clinicId, required Map<String, dynamic> testJson}) {
    return _authorized(() async {
      final body = {..._labTestRequestBody(testJson), 'id': testJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/lab-tests'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateLabTest({required String clinicId, required String testId, required Map<String, dynamic> testJson}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/lab-tests/$testId'),
        headers: _authHeaders,
        body: jsonEncode(_labTestRequestBody(testJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteLabTest({required String clinicId, required String testId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/lab-tests/$testId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  /// Flattens a `LabTestResponse` back into the shape `LabTest.fromMap` expects.
  static Map<String, dynamic> labTestResponseToJson(Map<String, dynamic> response) {
    final flat = Map<String, dynamic>.from(response);
    final extra = flat.remove('extra');
    if (extra is Map) flat.addAll(Map<String, dynamic>.from(extra));
    return flat;
  }

  Future<List<Map<String, dynamic>>> listLabGroups(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/lab-groups'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Map<String, dynamic> _labGroupRequestBody(Map<String, dynamic> groupJson) => {
        'name': groupJson['name'],
        'type': groupJson['type'] ?? 'group',
        'price': groupJson['price'] ?? 0.0,
        'description': groupJson['description'] ?? '',
        'testIds': groupJson['testIds'] ?? [],
      };

  Future<Map<String, dynamic>> createLabGroup({required String clinicId, required Map<String, dynamic> groupJson}) {
    return _authorized(() async {
      final body = {..._labGroupRequestBody(groupJson), 'id': groupJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/lab-groups'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateLabGroup({required String clinicId, required String groupId, required Map<String, dynamic> groupJson}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/lab-groups/$groupId'),
        headers: _authHeaders,
        body: jsonEncode(_labGroupRequestBody(groupJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteLabGroup({required String clinicId, required String groupId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/lab-groups/$groupId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  static Map<String, dynamic> labGroupResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  Future<List<Map<String, dynamic>>> listLabRequests(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/lab-requests'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> createLabRequest({required String clinicId, required Map<String, dynamic> requestJson}) {
    return _authorized(() async {
      final body = {
        'id': requestJson['id'],
        'patientId': requestJson['patientId'],
        'patientName': requestJson['patientName'],
        'testIds': requestJson['testIds'] ?? [],
        'groupId': requestJson['groupId'],
        'groupName': requestJson['groupName'],
        'type': requestJson['type'] ?? 'single',
        'date': requestJson['date'],
        'requestedByDoctorId': requestJson['requestedByDoctorId'],
        'requestedByDoctorName': requestJson['requestedByDoctorName'],
        'basePrice': requestJson['basePrice'] ?? 0.0,
        'totalPrice': requestJson['totalPrice'] ?? 0.0,
        'discount': requestJson['discount'] ?? 0.0,
      };
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/lab-requests'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// [requestJson] is a full `LabRequest.toMap()` map — used for every mutation
  /// after creation (status/results/payment/sent-to-accountant), matching how
  /// the client's own `LabRequest.copyWith` is used for all of these.
  Future<Map<String, dynamic>> updateLabRequest({required String clinicId, required String requestId, required Map<String, dynamic> requestJson}) {
    return _authorized(() async {
      final body = {
        'status': requestJson['status'] ?? 'pending',
        'results': requestJson['results'] ?? {},
        'technicianNotes': requestJson['technicianNotes'],
        'sampleType': requestJson['sampleType'],
        'sentToAccountant': requestJson['sentToAccountant'] ?? false,
        'paymentStatus': requestJson['paymentStatus'] ?? 'unpaid',
        'paidAmount': requestJson['paidAmount'] ?? 0.0,
        'totalPrice': requestJson['totalPrice'],
      };
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/lab-requests/$requestId'),
        headers: _authHeaders,
        body: jsonEncode(body),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteLabRequest({required String clinicId, required String requestId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/lab-requests/$requestId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  static Map<String, dynamic> labRequestResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  // --- X-Ray ---

  Future<List<Map<String, dynamic>>> listXRayTypes(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/xray-types'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Map<String, dynamic> _xrayTypeRequestBody(Map<String, dynamic> typeJson) => {
        'name': typeJson['name'],
        'category': typeJson['category'] ?? '',
        'modality': typeJson['modality'] ?? '',
        'basePrice': typeJson['basePrice'] ?? 0.0,
        'reportPrice': typeJson['reportPrice'] ?? 0.0,
        'extra': {
          for (final key in _xrayTypeExtraKeys)
            if (typeJson.containsKey(key)) key: typeJson[key],
        },
      };

  /// Keys `XRayType.toMap()` keeps as small config lists/maps, round-tripped
  /// as one opaque `extra` object server-side.
  static const List<String> _xrayTypeExtraKeys = ['views', 'tags', 'inputRequired'];

  Future<Map<String, dynamic>> createXRayType({required String clinicId, required Map<String, dynamic> typeJson}) {
    return _authorized(() async {
      final body = {..._xrayTypeRequestBody(typeJson), 'id': typeJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/xray-types'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateXRayType({required String clinicId, required String typeId, required Map<String, dynamic> typeJson}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/xray-types/$typeId'),
        headers: _authHeaders,
        body: jsonEncode(_xrayTypeRequestBody(typeJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteXRayType({required String clinicId, required String typeId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/xray-types/$typeId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  static Map<String, dynamic> xrayTypeResponseToJson(Map<String, dynamic> response) {
    final flat = Map<String, dynamic>.from(response);
    final extra = flat.remove('extra');
    if (extra is Map) flat.addAll(Map<String, dynamic>.from(extra));
    return flat;
  }

  Future<List<Map<String, dynamic>>> listXRayRequests(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/xray-requests'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> createXRayRequest({required String clinicId, required Map<String, dynamic> requestJson}) {
    return _authorized(() async {
      final body = {
        'id': requestJson['id'],
        'patientId': requestJson['patientId'],
        'patientName': requestJson['patientName'],
        'xrayTypeId': requestJson['xrayTypeId'],
        'xrayTypeName': requestJson['xrayTypeName'],
        'category': requestJson['category'] ?? '',
        'modality': requestJson['modality'] ?? '',
        'side': requestJson['side'],
        'teeth': requestJson['teeth'],
        'arch': requestJson['arch'],
        'notes': requestJson['notes'] ?? '',
        'date': requestJson['date'],
        'withReport': requestJson['withReport'] ?? false,
        'totalPrice': requestJson['totalPrice'] ?? 0.0,
        'basePrice': requestJson['basePrice'] ?? 0.0,
        'discount': requestJson['discount'] ?? 0.0,
        'requestedByDoctorId': requestJson['requestedByDoctorId'],
        'requestedByDoctorName': requestJson['requestedByDoctorName'],
      };
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/xray-requests'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// [requestJson] is a full `XRayRequest.toJson()` map — used for every
  /// mutation after creation, matching how the client's own
  /// `XRayRequest.copyWith` is used for all of these.
  Future<Map<String, dynamic>> updateXRayRequest({required String clinicId, required String requestId, required Map<String, dynamic> requestJson}) {
    return _authorized(() async {
      final body = {
        'status': requestJson['status'] ?? 'pending',
        'resultFilePaths': requestJson['resultFilePaths'],
        'technicianNotes': requestJson['technicianNotes'],
        'notes': requestJson['notes'] ?? '',
        'teeth': requestJson['teeth'],
        'side': requestJson['side'],
        'arch': requestJson['arch'],
        'withReport': requestJson['withReport'] ?? false,
        'totalPrice': requestJson['totalPrice'],
        'basePrice': requestJson['basePrice'],
        'discount': requestJson['discount'] ?? 0.0,
        'isManualSend': requestJson['isManualSend'] ?? false,
        'sentToAccountant': requestJson['sentToAccountant'] ?? false,
        'paymentStatus': requestJson['paymentStatus'] ?? 'unpaid',
        'paidAmount': requestJson['paidAmount'] ?? 0.0,
        'manualSendNotes': requestJson['manualSendNotes'],
      };
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/xray-requests/$requestId'),
        headers: _authHeaders,
        body: jsonEncode(body),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteXRayRequest({required String clinicId, required String requestId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/xray-requests/$requestId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  static Map<String, dynamic> xrayRequestResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  // --- Pharmacy ---
  //
  // Covers the drug catalog and sale/purchase transactions only — suppliers,
  // form/drug categories, storage boxes, and the in-memory cart-session state
  // stay local/Firestore-backed for now (reference data + ephemeral UI state,
  // not core clinical/financial records). See clinic-system/README.md.

  Future<List<Map<String, dynamic>>> listPharmacyDrugs(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-drugs'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Map<String, dynamic> _pharmacyDrugRequestBody(Map<String, dynamic> drugJson) => {
        'name': drugJson['name'],
        'category': drugJson['category'] ?? 'Other',
        'formCategory': drugJson['formCategory'] ?? 'Other',
        'batchNumber': drugJson['batchNumber'],
        'expirationDate': drugJson['expirationDate'],
        'quantity': drugJson['quantity'] ?? 0,
        'purchasePrice': drugJson['purchasePrice'] ?? 0.0,
        'sellingPrice': drugJson['sellingPrice'] ?? 0.0,
        'barcode': drugJson['barcode'],
        'manufacturer': drugJson['manufacturer'],
        'box': drugJson['box'],
        'boxPosition': drugJson['boxPosition'],
        'lowStockThreshold': drugJson['lowStockThreshold'] ?? 10,
        // Not settable here — the server only ever sets this via uploadPharmacyDrugImage,
        // same as ClinicUser.profileImage.
        'supplierId': drugJson['supplierId'],
        'code': drugJson['code'],
        'strength': drugJson['strength'],
        'usageAr': drugJson['usageAr'],
        'genericName': drugJson['genericName'],
        'unitsPerPack': drugJson['unitsPerPack'] ?? 1,
        'unitName': drugJson['unitName'],
        'unitPrice': drugJson['unitPrice'],
      };

  Future<Map<String, dynamic>> createPharmacyDrug({required String clinicId, required Map<String, dynamic> drugJson}) {
    return _authorized(() async {
      final body = {..._pharmacyDrugRequestBody(drugJson), 'id': drugJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-drugs'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updatePharmacyDrug({required String clinicId, required String drugId, required Map<String, dynamic> drugJson}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/pharmacy-drugs/$drugId'),
        headers: _authHeaders,
        body: jsonEncode(_pharmacyDrugRequestBody(drugJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deletePharmacyDrug({required String clinicId, required String drugId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/pharmacy-drugs/$drugId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  static Map<String, dynamic> pharmacyDrugResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  /// Uploads/replaces a drug's photo. Returns the updated `PharmacyDrugResponse` map, whose
  /// `imagePath` is a path relative to this server, resolved via [absoluteFileUrl] wherever
  /// it's rendered — same "multipart upload, plain-bytes download" shape as patient files and
  /// the user profile image above.
  Future<Map<String, dynamic>> uploadPharmacyDrugImage({required String clinicId, required String drugId, required File file}) {
    return _authorized(() async {
      final request = http.MultipartRequest('PUT', _uri('/api/v1/clinics/$clinicId/pharmacy-drugs/$drugId/image'));
      request.headers.addAll(fileAuthHeaders);
      request.files.add(await http.MultipartFile.fromPath('file', file.path));
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deletePharmacyDrugImage({required String clinicId, required String drugId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/pharmacy-drugs/$drugId/image'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  Future<List<Map<String, dynamic>>> listPharmacyTransactions(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-transactions'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  /// [transactionJson] is a full `PharmacyTransaction.toMap()` map; `items`
  /// is sent through as-is (the server stores it as one opaque JSON array,
  /// exactly as `clinicalData` does for patients).
  Future<Map<String, dynamic>> createPharmacyTransaction({required String clinicId, required Map<String, dynamic> transactionJson}) {
    return _authorized(() async {
      final body = {
        'id': transactionJson['id'],
        'type': transactionJson['type'],
        'items': transactionJson['items'] ?? [],
        'totalAmount': transactionJson['totalAmount'] ?? 0.0,
        'date': transactionJson['date'],
        'customerName': transactionJson['customerName'],
        'handledBy': transactionJson['handledBy'],
      };
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-transactions'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  static Map<String, dynamic> pharmacyTransactionResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  // --- Pharmacy stock (batches, receipts, sales, returns, movements) ---

  Future<List<Map<String, dynamic>>> listPharmacyBatches(String clinicId, {String? drugId, bool includeEmpty = false}) {
    return _authorized(() async {
      final query = <String, String>{
        if (drugId != null) 'drugId': drugId,
        if (includeEmpty) 'includeEmpty': 'true',
      };
      final uri = _uri('/api/v1/clinics/$clinicId/pharmacy-batches').replace(queryParameters: query.isEmpty ? null : query);
      final response = await http.get(uri, headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<List<Map<String, dynamic>>> listExpiringPharmacyBatches(String clinicId, {int days = 90}) {
    return _authorized(() async {
      final uri = _uri('/api/v1/clinics/$clinicId/pharmacy-batches/expiring').replace(queryParameters: {'days': '$days'});
      final response = await http.get(uri, headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> updatePharmacyBatch({
    required String clinicId,
    required String batchId,
    String? batchNumber,
    String? expiryDate,
    double? purchasePrice,
  }) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/pharmacy-batches/$batchId'),
        headers: _authHeaders,
        body: jsonEncode({'batchNumber': batchNumber, 'expiryDate': expiryDate, 'purchasePrice': purchasePrice}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// [type] is "adjust" (count correction) or "dispose" (expired / damaged).
  Future<Map<String, dynamic>> adjustPharmacyBatch({
    required String clinicId,
    required String batchId,
    required String type,
    required int newQuantity,
    required String reason,
  }) {
    return _authorized(() async {
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/pharmacy-batches/$batchId/adjust'),
        headers: _authHeaders,
        body: jsonEncode({'type': type, 'newQuantity': newQuantity, 'reason': reason}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// Returns `PharmacyStockOperationResponse`: transaction, allocations, shortfalls, duplicate, drugs.
  Future<Map<String, dynamic>> createPharmacyReceipt({required String clinicId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-receipts'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> createPharmacySale({required String clinicId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-sales'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> createPharmacyReturn({required String clinicId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-returns'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<List<Map<String, dynamic>>> listPharmacyMovements(String clinicId, {String? drugId, int limit = 200}) {
    return _authorized(() async {
      final uri = _uri('/api/v1/clinics/$clinicId/pharmacy-movements')
          .replace(queryParameters: {if (drugId != null) 'drugId': drugId, 'limit': '$limit'});
      final response = await http.get(uri, headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  /// The drug a scanned barcode belongs to, or null if none does.
  Future<Map<String, dynamic>?> lookupPharmacyBarcode({required String clinicId, required String barcode}) {
    return _authorized(() async {
      final response = await http.get(
        _uri('/api/v1/clinics/$clinicId/pharmacy-barcodes/${Uri.encodeComponent(barcode)}'),
        headers: _authHeaders,
      );
      if (response.statusCode == 404) return null;
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<List<String>> listPharmacyDrugBarcodes({required String clinicId, required String drugId}) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-drugs/$drugId/barcodes'), headers: _authHeaders);
      return (_decode(response) as List).cast<String>();
    });
  }

  Future<List<String>> addPharmacyDrugBarcode({required String clinicId, required String drugId, required String barcode}) {
    return _authorized(() async {
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/pharmacy-drugs/$drugId/barcodes'),
        headers: _authHeaders,
        body: jsonEncode({'barcode': barcode}),
      );
      return (_decode(response) as List).cast<String>();
    });
  }

  Future<void> removePharmacyDrugBarcode({required String clinicId, required String drugId, required String barcode}) {
    return _authorized(() async {
      final response = await http.delete(
        _uri('/api/v1/clinics/$clinicId/pharmacy-drugs/$drugId/barcodes/${Uri.encodeComponent(barcode)}'),
        headers: _authHeaders,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  // --- Pharmacy credit customers ---

  Future<List<Map<String, dynamic>>> listPharmacyCustomers(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-customers'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> createPharmacyCustomer({required String clinicId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-customers'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updatePharmacyCustomer({required String clinicId, required String customerId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.put(_uri('/api/v1/clinics/$clinicId/pharmacy-customers/$customerId'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deletePharmacyCustomer({required String clinicId, required String customerId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/pharmacy-customers/$customerId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  Future<Map<String, dynamic>> pharmacyCustomerStatement({required String clinicId, required String customerId}) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-customers/$customerId/statement'), headers: _authHeaders);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> addPharmacyCustomerPayment({required String clinicId, required String customerId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/pharmacy-customers/$customerId/payments'),
        headers: _authHeaders,
        body: jsonEncode(body),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  // ---------------------------------------------------------------- supplier accounts and shifts

  Future<List<Map<String, dynamic>>> listPharmacySupplierAccounts(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-supplier-accounts'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> pharmacySupplierStatement({required String clinicId, required String supplierId}) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-supplier-accounts/$supplierId/statement'), headers: _authHeaders);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> addPharmacySupplierPayment({required String clinicId, required String supplierId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/pharmacy-supplier-accounts/$supplierId/payments'),
        headers: _authHeaders,
        body: jsonEncode(body),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> pharmacyStockCount({required String clinicId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-stock-counts'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> pharmacySupplierReturn({required String clinicId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-supplier-returns'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<List<Map<String, dynamic>>> pharmacyReprice({required String clinicId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-reprice'), headers: _authHeaders, body: jsonEncode(body));
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, String>> pharmacySettings(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-settings'), headers: _authHeaders);
      return (_decode(response) as Map).map((k, v) => MapEntry('$k', '$v'));
    });
  }

  Future<Map<String, String>> savePharmacySettings({required String clinicId, required Map<String, String?> values}) {
    return _authorized(() async {
      final response = await http.put(_uri('/api/v1/clinics/$clinicId/pharmacy-settings'), headers: _authHeaders, body: jsonEncode(values));
      return (_decode(response) as Map).map((k, v) => MapEntry('$k', '$v'));
    });
  }

  /// The open cash shift, or null when none is open.
  Future<Map<String, dynamic>?> currentPharmacyShift(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-shifts/current'), headers: _authHeaders);
      if (response.statusCode == 204) return null;
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<List<Map<String, dynamic>>> listPharmacyShifts(String clinicId, {int limit = 60}) {
    return _authorized(() async {
      final uri = _uri('/api/v1/clinics/$clinicId/pharmacy-shifts').replace(queryParameters: {'limit': '$limit'});
      final response = await http.get(uri, headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> openPharmacyShift({required String clinicId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-shifts'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> closePharmacyShift({required String clinicId, required String shiftId, required Map<String, dynamic> body}) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-shifts/$shiftId/close'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> pharmacySalesSummary({required String clinicId, String? from, String? to}) {
    return _authorized(() async {
      final uri = _uri('/api/v1/clinics/$clinicId/pharmacy-reports/summary')
          .replace(queryParameters: {if (from != null) 'from': from, if (to != null) 'to': to});
      final response = await http.get(uri, headers: _authHeaders);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  // --- Pharmacy suppliers ---

  Future<List<Map<String, dynamic>>> listPharmacySuppliers(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-suppliers'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Map<String, dynamic> _pharmacySupplierRequestBody(Map<String, dynamic> supplierJson) => {
        'name': supplierJson['name'],
        'contactNumber': supplierJson['contactNumber'],
        'email': supplierJson['email'],
        'address': supplierJson['address'],
        'notes': supplierJson['notes'],
      };

  Future<Map<String, dynamic>> createPharmacySupplier({required String clinicId, required Map<String, dynamic> supplierJson}) {
    return _authorized(() async {
      final body = {..._pharmacySupplierRequestBody(supplierJson), 'id': supplierJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/pharmacy-suppliers'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updatePharmacySupplier({required String clinicId, required String supplierId, required Map<String, dynamic> supplierJson}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/pharmacy-suppliers/$supplierId'),
        headers: _authHeaders,
        body: jsonEncode(_pharmacySupplierRequestBody(supplierJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deletePharmacySupplier({required String clinicId, required String supplierId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/pharmacy-suppliers/$supplierId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  static Map<String, dynamic> pharmacySupplierResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  // --- Pharmacy form/drug categories ---
  //
  // The server unifies both of the client's local string lists (`formCategories` and
  // `drugCategories`) into one `pharmacy-categories` resource distinguished by `type`
  // ('form'|'drug') — the same shape the client's own local SQLite cache already uses.
  // `name` is the natural key (a drug references its category by name, not id), so these
  // endpoints are named-based rather than id-based like every other resource here.

  Future<List<Map<String, dynamic>>> listPharmacyCategories({required String clinicId, required String type}) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-categories?type=$type'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<void> createPharmacyCategory({required String clinicId, required String type, required String name}) {
    return _authorized(() async {
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/pharmacy-categories'),
        headers: _authHeaders,
        body: jsonEncode({'type': type, 'name': name}),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  Future<void> renamePharmacyCategory({required String clinicId, required String type, required String oldName, required String newName}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/pharmacy-categories/${Uri.encodeComponent(oldName)}?type=$type'),
        headers: _authHeaders,
        body: jsonEncode({'name': newName}),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  Future<void> deletePharmacyCategory({required String clinicId, required String type, required String name}) {
    return _authorized(() async {
      final response = await http.delete(
        _uri('/api/v1/clinics/$clinicId/pharmacy-categories/${Uri.encodeComponent(name)}?type=$type'),
        headers: _authHeaders,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  // --- Pharmacy storage boxes ---
  //
  // Same named-key reasoning as pharmacy-categories above (a drug references its `box` by
  // name), just without a `type` split since there's only one list of boxes.

  Future<List<Map<String, dynamic>>> listPharmacyBoxes(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/pharmacy-boxes'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<void> createPharmacyBox({required String clinicId, required String name}) {
    return _authorized(() async {
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/pharmacy-boxes'),
        headers: _authHeaders,
        body: jsonEncode({'name': name}),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  Future<void> renamePharmacyBox({required String clinicId, required String oldName, required String newName}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/pharmacy-boxes/${Uri.encodeComponent(oldName)}'),
        headers: _authHeaders,
        body: jsonEncode({'name': newName}),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  Future<void> deletePharmacyBox({required String clinicId, required String name}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/pharmacy-boxes/${Uri.encodeComponent(name)}'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  // --- Medical / oral conditions ---
  //
  // Both catalogs share the client's single `medical_conditions` permission group — there is
  // no separate one for oral conditions in permission_constants.dart.

  Future<List<Map<String, dynamic>>> listMedicalConditions(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/medical-conditions'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Map<String, dynamic> _conditionRequestBody(Map<String, dynamic> conditionJson) => {
        'name': conditionJson['name'],
        'category': conditionJson['category'] ?? 'General',
        'imagePath': conditionJson['imagePath'],
        'isLocked': conditionJson['isLocked'] ?? false,
      };

  Future<Map<String, dynamic>> createMedicalCondition({required String clinicId, required Map<String, dynamic> conditionJson}) {
    return _authorized(() async {
      final body = {..._conditionRequestBody(conditionJson), 'id': conditionJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/medical-conditions'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateMedicalCondition({required String clinicId, required String conditionId, required Map<String, dynamic> conditionJson}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/medical-conditions/$conditionId'),
        headers: _authHeaders,
        body: jsonEncode(_conditionRequestBody(conditionJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteMedicalCondition({required String clinicId, required String conditionId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/medical-conditions/$conditionId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  static Map<String, dynamic> medicalConditionResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  Future<List<Map<String, dynamic>>> listOralConditions(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/oral-conditions'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> createOralCondition({required String clinicId, required Map<String, dynamic> conditionJson}) {
    return _authorized(() async {
      final body = {..._conditionRequestBody(conditionJson), 'id': conditionJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/oral-conditions'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateOralCondition({required String clinicId, required String conditionId, required Map<String, dynamic> conditionJson}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/oral-conditions/$conditionId'),
        headers: _authHeaders,
        body: jsonEncode(_conditionRequestBody(conditionJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteOralCondition({required String clinicId, required String conditionId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/oral-conditions/$conditionId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  static Map<String, dynamic> oralConditionResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  // --- Notes ---

  Future<List<Map<String, dynamic>>> listNotes(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/notes'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> createNote({required String clinicId, required Map<String, dynamic> noteJson}) {
    return _authorized(() async {
      final body = {'id': noteJson['id'], 'title': noteJson['title'], 'content': noteJson['content']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/notes'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateNote({required String clinicId, required String noteId, required String title, required String content}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/notes/$noteId'),
        headers: _authHeaders,
        body: jsonEncode({'title': title, 'content': content}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteNote({required String clinicId, required String noteId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/notes/$noteId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  static Map<String, dynamic> noteResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  // --- To-do items ---

  Future<List<Map<String, dynamic>>> listTodoItems(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/todos'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> createTodoItem({required String clinicId, required Map<String, dynamic> itemJson}) {
    return _authorized(() async {
      final body = {'id': itemJson['id'], 'title': itemJson['title']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/todos'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateTodoItemCompleted({required String clinicId, required String itemId, required bool isCompleted}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/todos/$itemId'),
        headers: _authHeaders,
        body: jsonEncode({'isCompleted': isCompleted}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteTodoItem({required String clinicId, required String itemId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/todos/$itemId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  static Map<String, dynamic> todoItemResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  // --- Cosmetic ---

  Future<List<Map<String, dynamic>>> listCosmeticSessions(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/cosmetic-sessions'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  /// Keys `CosmeticSession.toJson()` (across all four subtypes — laser,
  /// botox, filler, skin-care) keeps as type-specific fields (machine/
  /// fluence/wavelength, brand/areas, volume/batch, treatmentType/cocktail),
  /// plus the shared `visits` list and before/after image paths —
  /// round-tripped as one opaque `details` object server-side, since which
  /// fields exist depends entirely on `type`.
  static const List<String> _cosmeticSessionTypedKeys = [
    'id', 'patientId', 'patientName', 'date', 'priceIQD', 'priceUSD',
    'paidIQD', 'paidUSD', 'doctorId', 'notes', 'type',
  ];

  Map<String, dynamic> _cosmeticSessionRequestBody(Map<String, dynamic> sessionJson) {
    final details = <String, dynamic>{};
    sessionJson.forEach((key, value) {
      if (!_cosmeticSessionTypedKeys.contains(key)) details[key] = value;
    });
    return {
      'patientId': sessionJson['patientId'],
      'patientName': sessionJson['patientName'],
      'date': sessionJson['date'],
      'priceIQD': sessionJson['priceIQD'] ?? 0.0,
      'priceUSD': sessionJson['priceUSD'] ?? 0.0,
      'paidIQD': sessionJson['paidIQD'] ?? 0.0,
      'paidUSD': sessionJson['paidUSD'] ?? 0.0,
      'doctorId': sessionJson['doctorId'],
      'notes': sessionJson['notes'],
      'type': sessionJson['type'],
      'details': details,
    };
  }

  Future<Map<String, dynamic>> createCosmeticSession({required String clinicId, required Map<String, dynamic> sessionJson}) {
    return _authorized(() async {
      final body = {..._cosmeticSessionRequestBody(sessionJson), 'id': sessionJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/cosmetic-sessions'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateCosmeticSession({required String clinicId, required String sessionId, required Map<String, dynamic> sessionJson}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/cosmetic-sessions/$sessionId'),
        headers: _authHeaders,
        body: jsonEncode(_cosmeticSessionRequestBody(sessionJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  static Map<String, dynamic> cosmeticSessionResponseToJson(Map<String, dynamic> response) {
    final flat = Map<String, dynamic>.from(response);
    final details = flat.remove('details');
    if (details is Map) flat.addAll(Map<String, dynamic>.from(details));
    return flat;
  }

  // --- Cosmetic session before/after photos ---
  //
  // Session/visit `beforeImagePaths`/`afterImagePaths` live inside the opaque `details` blob
  // above and are never queried server-side — but the bytes themselves need an actual home, so
  // they're uploaded here (keyed by the owning session's id, kind `"before"`/`"after"`) and the
  // returned `url` replaces the local path in those lists. Same shape as patient files.

  /// [kind] is `"before"` or `"after"`, matching the server's own `CosmeticSessionFile.kind`.
  Future<Map<String, dynamic>> uploadCosmeticSessionFile({
    required String clinicId,
    required String sessionId,
    required String kind,
    required File file,
  }) {
    return _authorized(() async {
      final request = http.MultipartRequest(
        'POST',
        _uri('/api/v1/clinics/$clinicId/cosmetic-sessions/$sessionId/files?kind=$kind'),
      );
      request.headers.addAll(fileAuthHeaders);
      request.files.add(await http.MultipartFile.fromPath('file', file.path));
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteCosmeticSessionFile({required String clinicId, required String fileId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/cosmetic-files/$fileId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  Future<List<Map<String, dynamic>>> listCosmeticPackages(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/cosmetic-packages'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Map<String, dynamic> _cosmeticPackageRequestBody(Map<String, dynamic> packageJson) => {
        'patientId': packageJson['patientId'],
        'name': packageJson['name'],
        'type': packageJson['type'],
        'totalSessions': packageJson['totalSessions'],
        'usedSessions': packageJson['usedSessions'] ?? 0,
        'totalPriceIQD': packageJson['totalPriceIQD'] ?? 0.0,
        'totalPriceUSD': packageJson['totalPriceUSD'] ?? 0.0,
        'purchaseDate': packageJson['purchaseDate'],
      };

  Future<Map<String, dynamic>> createCosmeticPackage({required String clinicId, required Map<String, dynamic> packageJson}) {
    return _authorized(() async {
      final body = {..._cosmeticPackageRequestBody(packageJson), 'id': packageJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/cosmetic-packages'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// clinic-system has no delete endpoint for packages — matches this app's
  /// own `CosmeticProvider`, which never removes a package once purchased,
  /// only deducts sessions from it via this same update call.
  Future<Map<String, dynamic>> updateCosmeticPackage({required String clinicId, required String packageId, required Map<String, dynamic> packageJson}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/cosmetic-packages/$packageId'),
        headers: _authHeaders,
        body: jsonEncode(_cosmeticPackageRequestBody(packageJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  static Map<String, dynamic> cosmeticPackageResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  Future<List<Map<String, dynamic>>> listCosmeticCatalogServices(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/cosmetic-catalog'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Map<String, dynamic> _cosmeticCatalogServiceRequestBody(Map<String, dynamic> serviceJson) => {
        'name': serviceJson['name'],
        'type': serviceJson['type'],
        'price': serviceJson['price'] ?? 0.0,
        'cost': serviceJson['cost'] ?? 0.0,
        'doctorPercentage': serviceJson['doctorPercentage'] ?? 0.0,
      };

  Future<Map<String, dynamic>> createCosmeticCatalogService({required String clinicId, required Map<String, dynamic> serviceJson}) {
    return _authorized(() async {
      final body = {..._cosmeticCatalogServiceRequestBody(serviceJson), 'id': serviceJson['id']};
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/cosmetic-catalog'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> updateCosmeticCatalogService({required String clinicId, required String serviceId, required Map<String, dynamic> serviceJson}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/cosmetic-catalog/$serviceId'),
        headers: _authHeaders,
        body: jsonEncode(_cosmeticCatalogServiceRequestBody(serviceJson)),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteCosmeticCatalogService({required String clinicId, required String serviceId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/cosmetic-catalog/$serviceId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  static Map<String, dynamic> cosmeticCatalogServiceResponseToJson(Map<String, dynamic> response) => Map<String, dynamic>.from(response);

  /// One row per clinic. Returns null when nothing has been saved yet (the
  /// server responds 204 rather than a default row), matching this app's own
  /// in-memory defaults (1500 IQD/USD, the three seeded laser machines, ...)
  /// until the clinic explicitly saves settings once.
  Future<Map<String, dynamic>?> getCosmeticSettings(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/cosmetic-settings'), headers: _authHeaders);
      if (response.statusCode == 204) return null;
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// [details] holds laser machine settings, botox/filler brand lists,
  /// skin-care treatment/serum lists, and per-patient laser defaults — one
  /// opaque object the server never interprets.
  Future<Map<String, dynamic>> upsertCosmeticSettings({required String clinicId, required double exchangeRate, required Map<String, dynamic> details}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/cosmetic-settings'),
        headers: _authHeaders,
        body: jsonEncode({'exchangeRate': exchangeRate, 'details': details}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  static Map<String, dynamic> cosmeticSettingsResponseToJson(Map<String, dynamic> response) {
    final flat = Map<String, dynamic>.from(response);
    final details = flat.remove('details');
    if (details is Map) flat.addAll(Map<String, dynamic>.from(details));
    return flat;
  }

  // --- Clinic users (staff accounts) ---

  Future<List<Map<String, dynamic>>> listClinicUsers(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/users'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> createClinicUser({
    required String clinicId,
    required String username,
    required String email,
    required String password,
    required String defaultRole,
    required List<String> permissions,
  }) {
    return _authorized(() async {
      final body = {
        'username': username,
        'email': email,
        'password': password,
        'defaultRole': kDartRoleNameToServerRoleName[defaultRole] ?? defaultRole.toUpperCase(),
        'permissions': permissions,
      };
      final response = await http.post(_uri('/api/v1/clinics/$clinicId/users'), headers: _authHeaders, body: jsonEncode(body));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// clinic-system has no hard-delete for staff accounts (their id may be referenced by
  /// patients, prescriptions, ...) — pass `isActive: false` to deactivate instead, matching the
  /// server's own design; see `PermissionProvider.deleteUser`.
  Future<Map<String, dynamic>> updateClinicUser({
    required String clinicId,
    required String userId,
    required String username,
    required String email,
    required String defaultRole,
    required List<String> permissions,
    required bool isActive,
    String language = 'en',
  }) {
    return _authorized(() async {
      final body = {
        'username': username,
        'email': email,
        'defaultRole': kDartRoleNameToServerRoleName[defaultRole] ?? defaultRole.toUpperCase(),
        'permissions': permissions,
        'isActive': isActive,
        'language': language,
      };
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/users/$userId'),
        headers: _authHeaders,
        body: jsonEncode(body),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// Flattens a `ClinicUserResponse` into the shape `ClinicUser.fromMap` expects — `defaultRole`
  /// becomes this app's local enum index rather than the server's upper-snake-case name string.
  /// The server never returns a plaintext password (it only ever stores a hash), so the caller
  /// is responsible for preserving any locally-cached password for an existing user; a user
  /// synced down for the first time on this device has no cached password until it logs in here.
  static Map<String, dynamic> clinicUserResponseToJson(Map<String, dynamic> response) {
    final flat = Map<String, dynamic>.from(response);
    final serverRole = flat.remove('defaultRole') as String?;
    final dartRoleName = kDartRoleNameToServerRoleName.entries
        .firstWhere((e) => e.value == serverRole, orElse: () => const MapEntry('reception', 'RECEPTION'))
        .key;
    flat['defaultRole'] = kDartRoleOrder.indexOf(dartRoleName);
    return flat;
  }

  // --- Profile image ---
  //
  // Same "multipart upload, plain-bytes download" shape as patient files below — a user's own
  // avatar (or, for a `system_users` admin, anyone else's) lives on this server, not Google
  // Drive.

  /// Uploads/replaces an avatar. Any active user may call this for their own [userId]; only a
  /// `system_users` admin may call it for someone else's — the server enforces that, this just
  /// sends the bytes. Returns the updated `ClinicUserResponse` map, whose `profileImage` is a
  /// path relative to this server, resolved via [absoluteFileUrl] wherever it's rendered.
  Future<Map<String, dynamic>> uploadUserProfileImage({
    required String clinicId,
    required String userId,
    required File file,
  }) {
    return _authorized(() async {
      final request = http.MultipartRequest(
        'PUT',
        _uri('/api/v1/clinics/$clinicId/users/$userId/profile-image'),
      );
      request.headers.addAll(fileAuthHeaders);
      request.files.add(await http.MultipartFile.fromPath('file', file.path));
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteUserProfileImage({required String clinicId, required String userId}) {
    return _authorized(() async {
      final response = await http.delete(
        _uri('/api/v1/clinics/$clinicId/users/$userId/profile-image'),
        headers: _authHeaders,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  // --- Roles & role templates ---

  Future<List<String>> listRoles() {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/roles'), headers: _authHeaders);
      final list = _decode(response) as List;
      return list.map((item) => (item as Map)['name'] as String).toList();
    });
  }

  /// Only a clinic's own *customizations* live server-side (one row per clinic + role) — a
  /// role nobody has customized yet simply has no row, and the caller should fall back to this
  /// app's own built-in default template for it (`PermissionProvider._loadRoleTemplates`'s
  /// hardcoded map), same as `getCosmeticSettings` returning nothing until a clinic saves once.
  Future<List<Map<String, dynamic>>> listRoleTemplates(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/role-templates'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> upsertRoleTemplate({required String clinicId, required String role, required List<String> permissions}) {
    return _authorized(() async {
      final serverRole = kDartRoleNameToServerRoleName[role] ?? role.toUpperCase();
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/role-templates/$serverRole'),
        headers: _authHeaders,
        body: jsonEncode({'permissions': permissions}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// Converts a `RoleTemplateResponse.role` (the server's upper-snake-case name) back to this
  /// app's local `UserRole` enum name.
  static String serverRoleNameToDartName(String serverRoleName) => kDartRoleNameToServerRoleName.entries
      .firstWhere((e) => e.value == serverRoleName, orElse: () => MapEntry(serverRoleName.toLowerCase(), serverRoleName))
      .key;

  // --- Patient files (photos/radiographs) ---
  //
  // Unlike every other resource here, uploads are multipart, not JSON, and downloads return raw
  // bytes rather than a `{success,...}` envelope — so these don't go through `_decode`/
  // `_authorized`'s JSON assumptions the same way; see each method's own handling below.

  Future<List<Map<String, dynamic>>> listPatientFiles({required String clinicId, required String patientId}) {
    return _authorized(() async {
      final response = await http.get(
        _uri('/api/v1/clinics/$clinicId/patients/$patientId/files'),
        headers: _authHeaders,
      );
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  /// [kind] is `"photo"`, `"radiograph"` or `"model3d"` (STL scans; needs a server that knows the
  /// kind, older ones answer INVALID_FILE_KIND), matching the server's own `PatientFile.kind`.
  /// Returns the created `PatientFileResponse` map — the `url` field is a path relative to this
  /// server, resolved via [absoluteFileUrl] wherever it's rendered (e.g. `Image.network`).
  Future<Map<String, dynamic>> uploadPatientFile({
    required String clinicId,
    required String patientId,
    required String kind,
    required File file,
  }) {
    return _authorized(() async {
      final request = http.MultipartRequest(
        'POST',
        _uri('/api/v1/clinics/$clinicId/patients/$patientId/files?kind=$kind'),
      );
      request.headers.addAll(fileAuthHeaders);
      request.files.add(await http.MultipartFile.fromPath('file', file.path));
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// [uploadPatientFile] for bytes rather than a file on disk: the browser version has no file
  /// paths, only the picked file's bytes and name.
  Future<Map<String, dynamic>> uploadPatientFileBytes({
    required String clinicId,
    required String patientId,
    required String kind,
    required Uint8List bytes,
    required String filename,
  }) {
    return _authorized(() async {
      final request = http.MultipartRequest(
        'POST',
        _uri('/api/v1/clinics/$clinicId/patients/$patientId/files?kind=$kind'),
      );
      request.headers.addAll(fileAuthHeaders);
      request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deletePatientFile({required String clinicId, required String fileId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/files/$fileId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  /// Resolves a `PatientFileResponse.url` (a path relative to this server, e.g.
  /// `/api/v1/clinics/c1/files/f1`) into an absolute URL for `Image.network`/`http.get`.
  String absoluteFileUrl(String relativeUrl) => _uri(relativeUrl).toString();

  /// Downloads the bytes of a remote patient file (`PatientFileResponse.url`). Throws
  /// [ClinicSystemApiException] on a non-2xx answer instead of returning an error page as if it were data.
  Future<Uint8List> downloadFileBytes(String relativeUrl) {
    return _authorized(() async {
      final response = await http.get(Uri.parse(absoluteFileUrl(relativeUrl)), headers: fileAuthHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ClinicSystemApiException('DOWNLOAD_FAILED', 'HTTP ${response.statusCode} while downloading $relativeUrl', statusCode: response.statusCode);
      }
      return response.bodyBytes;
    });
  }

  /// Headers for fetching a file's bytes directly (`Image.network(..., headers: ...)`), i.e.
  /// [_authHeaders] without the JSON `Content-Type` that doesn't belong on a GET/multipart POST.
  Map<String, String> get fileAuthHeaders => {if (_accessToken != null) 'Authorization': 'Bearer $_accessToken'};

  /// True when a patient's `imagePaths`/`radiographPaths` entry is a clinic-system file
  /// reference (`uploadPatientFile`'s returned `url`) rather than a path on local device
  /// storage — callers use this to pick `Image.network` vs `Image.file`.
  static bool isRemoteFileRef(String path) => path.startsWith('/api/v1/') || path.startsWith('http://') || path.startsWith('https://');

  // --- Messaging ---
  //
  // See clinic-system/README.md's realtime WebSocket entry: this is a LAN-only push channel
  // (no Firebase/FCM involved, since this server has no guaranteed real internet access), so
  // `RealtimeService` opens its own `ws://` connection directly rather than going through this
  // class's `http`-based `_authorized` helper — [currentAccessToken] below is what it uses to
  // authenticate that connection the same way every REST call here does.

  Future<List<Map<String, dynamic>>> fetchMessages(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/messages'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> sendMessage({required String clinicId, String? recipientId, required String body}) {
    return _authorized(() async {
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/messages'),
        headers: _authHeaders,
        body: jsonEncode({'recipientId': recipientId, 'body': body}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> markMessageRead({required String clinicId, required String messageId}) {
    return _authorized(() async {
      final response = await http.put(_uri('/api/v1/clinics/$clinicId/messages/$messageId/read'), headers: _authHeaders);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// Only the original sender may edit their own message — the server enforces this too
  /// (403 otherwise), this call just surfaces that same rule.
  Future<Map<String, dynamic>> editMessage({required String clinicId, required String messageId, required String body}) {
    return _authorized(() async {
      final response = await http.put(
        _uri('/api/v1/clinics/$clinicId/messages/$messageId'),
        headers: _authHeaders,
        body: jsonEncode({'body': body}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<void> deleteMessage({required String clinicId, required String messageId}) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/clinics/$clinicId/messages/$messageId'), headers: _authHeaders);
      if (response.statusCode < 200 || response.statusCode >= 300) _decode(response);
    });
  }

  Future<List<Map<String, dynamic>>> fetchStaffDirectory(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/staff-directory'), headers: _authHeaders);
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  /// The access token to authenticate the realtime WebSocket handshake with (see
  /// [RealtimeService]) — loads it from storage first if this is the first call this session,
  /// same as every other method here via [_authorized].
  Future<String?> currentAccessToken() async {
    await _loadTokens();
    return _accessToken;
  }

  // --- AI assistant (optional, server-gated — see clinic-system's AiService) ---

  /// Whether this account may currently use AI features: the server operator has AI turned on
  /// *and* this account holds the `ai_assistant` permission. Callers should treat any failure
  /// here (offline, server too old to have this route, ...) the same as `false` — the AI entry
  /// points are additive UI, never something the rest of the app waits on.
  Future<bool> getAiStatus(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/ai/status'), headers: _authHeaders);
      final body = _decode(response) as Map<String, dynamic>;
      return body['enabled'] == true;
    });
  }

  // --- Server-side SMS (optional, hardware-gated — see clinic-system's SmsSender) ---

  /// Whether this clinic-host install can send SMS through its own cellular radio. Only true on
  /// an Android device with telephony hardware (and, in practice, an active SIM); every other
  /// deployment — a Wi-Fi-only tablet, a plain-JVM/docker server — reports false. Same
  /// "additive, never blocking" contract as [getAiStatus]: callers should treat a thrown
  /// exception (offline, server too old to have this route) the same as `false` and fall back to
  /// the device-local compose flow in [MessagingService].
  Future<bool> getSmsStatus(String clinicId) {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/clinics/$clinicId/sms/status'), headers: _authHeaders);
      final body = _decode(response) as Map<String, dynamic>;
      return body['available'] == true;
    });
  }

  /// Asks the server to send [message] to [phoneNumber] over its own SIM. Returns the raw
  /// `status` string from the response (`"sent"`, `"failed"`, or `"unavailable"`); a `"failed"`
  /// status carries a human-readable `reason` alongside it. Only call this after [getSmsStatus]
  /// has reported `true` — the route itself already answers `"unavailable"` gracefully otherwise,
  /// but there's no point round-tripping to find that out.
  Future<Map<String, dynamic>> sendServerSms({
    required String clinicId,
    required String phoneNumber,
    required String message,
  }) {
    return _authorized(() async {
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/sms/send'),
        headers: _authHeaders,
        body: jsonEncode({'phoneNumber': phoneNumber, 'message': message}),
      );
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// Sends a doctor's free-text note (e.g. "upper right molar has occlusal caries") to Claude and
  /// gets back structured suggestions shaped like [Patient.dentalChart]/[Patient.dentalSurfaces]
  /// entries — one map per tooth, with `toothId`/`condition`/`surfaces`/`note` keys. Nothing is
  /// saved server-side; the caller applies an accepted suggestion through the normal
  /// [PatientProvider] update path, same as a manually-typed entry.
  ///
  /// Throws [ClinicSystemApiException] with code `AI_UNAVAILABLE` (503) if AI isn't enabled, or
  /// `TEXT_TOO_LONG` (400) if [text] is longer than the server's limit.
  Future<List<Map<String, dynamic>>> extractDentalChartSuggestions({required String clinicId, required String text}) {
    return _authorized(() async {
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/ai/dental-chart/extract'),
        headers: _authHeaders,
        body: jsonEncode({'text': text}),
      );
      final body = _decode(response) as Map<String, dynamic>;
      return (body['suggestions'] as List).cast<Map<String, dynamic>>();
    });
  }

  /// General "ask about anything in the system" assistant (see clinic-system's `AiRoutes.kt` ->
  /// `/ai/ask`). The server scopes which of this account's own data the answer can draw on to
  /// this exact caller's own permissions — there's nothing to configure client-side for that, a
  /// doctor without `cost` access simply gets an assistant that can't answer finance questions,
  /// same as they can't open the Finance screen itself.
  ///
  /// Throws [ClinicSystemApiException] with code `AI_UNAVAILABLE` (503) if AI isn't enabled, or
  /// `TEXT_TOO_LONG` (400) if [question] is longer than the server's limit.
  Future<String> askAssistant({required String clinicId, required String question}) {
    return _authorized(() async {
      final response = await http.post(
        _uri('/api/v1/clinics/$clinicId/ai/ask'),
        headers: _authHeaders,
        body: jsonEncode({'question': question}),
      );
      final body = _decode(response) as Map<String, dynamic>;
      return body['answer'] as String? ?? '';
    });
  }

  // ---------------------------------------------------------------------------------------------
  // Printing on the server machine's printers (clinic-system /api/v1/print). Used by the browser
  // version, which can't reach a USB/Bluetooth printer itself, and by any device that chooses it.

  Future<Map<String, dynamic>> getServerPrinters() {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/print/printers'), headers: _authHeaders).timeout(const Duration(seconds: 15));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<List<Map<String, dynamic>>> discoverServerPrinters({String? kind}) {
    return _authorized(() async {
      final q = kind == null ? '' : '?kind=${Uri.encodeQueryComponent(kind)}';
      final response = await http.get(_uri('/api/v1/print/discover$q'), headers: _authHeaders).timeout(const Duration(seconds: 90));
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }

  Future<Map<String, dynamic>> saveServerPrinter(Map<String, dynamic> printer) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/print/printers'), headers: _authHeaders, body: jsonEncode(printer));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> deleteServerPrinter(String id) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/print/printers/${Uri.encodeComponent(id)}'), headers: _authHeaders);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> setServerDefaultPrinter({required String role, required String? printerId}) {
    return _authorized(() async {
      final response = await http.put(_uri('/api/v1/print/defaults'), headers: _authHeaders, body: jsonEncode({'role': role, 'printerId': printerId}));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> testServerPrinter(String id) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/print/printers/${Uri.encodeComponent(id)}/test'), headers: _authHeaders).timeout(const Duration(seconds: 90));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// Sends one print job. [format] is `escpos` (receipt printers) or `pdf` (A4/A5 documents).
  Future<Map<String, dynamic>> submitServerPrintJob({
    required String role,
    required String format,
    required Uint8List bytes,
    String? printerId,
    String paper = 'A4',
    int copies = 1,
    String title = '',
  }) {
    return _authorized(() async {
      final request = http.MultipartRequest('POST', _uri('/api/v1/print/jobs'));
      request.headers.addAll(fileAuthHeaders);
      request.fields.addAll({
        'role': role,
        'format': format,
        'paper': paper,
        'copies': '$copies',
        'title': title,
        if (printerId != null) 'printerId': printerId,
      });
      request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: format == 'pdf' ? 'job.pdf' : 'job.bin'));
      final streamed = await request.send().timeout(const Duration(seconds: 120));
      final response = await http.Response.fromStream(streamed);
      return _decode(response) as Map<String, dynamic>;
    });
  }

  // ---------------------------------------------------------------------------------------------
  // Cameras relayed by the server machine (clinic-system /api/v1/cameras). The browser can't speak a
  // camera's own protocol, so the server reads the camera and passes the pictures on (live view over
  // the WebSocket `/api/v1/cameras/{id}/live`, see ServerCameraSocket).

  Future<Map<String, dynamic>> getServerCameras() {
    return _authorized(() async {
      final response = await http.get(_uri('/api/v1/cameras'), headers: _authHeaders).timeout(const Duration(seconds: 15));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> saveServerCamera(Map<String, dynamic> camera) {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/cameras'), headers: _authHeaders, body: jsonEncode(camera)).timeout(const Duration(seconds: 15));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> deleteServerCamera(String id) {
    return _authorized(() async {
      final response = await http.delete(_uri('/api/v1/cameras/${Uri.encodeComponent(id)}'), headers: _authHeaders).timeout(const Duration(seconds: 15));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> orderServerCameras(List<String> ids) {
    return _authorized(() async {
      final response = await http.put(_uri('/api/v1/cameras/order'), headers: _authHeaders, body: jsonEncode({'ids': ids})).timeout(const Duration(seconds: 15));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  /// Connection check of a saved camera ([id]) or of settings not saved yet ([camera]).
  Future<Map<String, dynamic>> checkServerCamera({String? id, Map<String, dynamic>? camera}) {
    return _authorized(() async {
      final response = id != null
          ? await http.post(_uri('/api/v1/cameras/${Uri.encodeComponent(id)}/check'), headers: _authHeaders).timeout(const Duration(seconds: 60))
          : await http.post(_uri('/api/v1/cameras/check'), headers: _authHeaders, body: jsonEncode(camera)).timeout(const Duration(seconds: 60));
      return _decode(response) as Map<String, dynamic>;
    });
  }

  Future<List<Map<String, dynamic>>> discoverServerCameras() {
    return _authorized(() async {
      final response = await http.post(_uri('/api/v1/cameras/discover'), headers: _authHeaders).timeout(const Duration(seconds: 90));
      return (_decode(response) as List).cast<Map<String, dynamic>>();
    });
  }
}
