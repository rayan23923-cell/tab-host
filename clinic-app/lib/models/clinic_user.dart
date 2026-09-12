import '../providers/permission_provider.dart';

class ClinicUser {
  final String id;
  final String username;
  final String email;
  final String password;
  final UserRole defaultRole;
  final List<String> permissions;
  final Map<String, dynamic> settings;
  final String language;
  final String? profileImage;
  final Map<String, dynamic> preferences;
  final String clinicId; // Clinic this user belongs to
  final bool isSuperAdmin; // Can manage multiple clinics
  final bool isActive; // clinic-system has no hard-delete for staff accounts — see PermissionProvider.deleteUser

  ClinicUser({
    required this.id,
    required this.username,
    required this.email,
    required this.password,
    required this.defaultRole,
    required this.permissions,
    this.settings = const {},
    this.language = 'en',
    this.profileImage,
    this.preferences = const {},
    this.clinicId = 'main_clinic', // Default to main clinic
    this.isSuperAdmin = false,
    this.isActive = true,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'username': username,
      'email': email,
      'password': password,
      'defaultRole': defaultRole.index,
      'permissions': permissions,
      'settings': settings,
      'language': language,
      'profileImage': profileImage,
      'preferences': preferences,
      'clinicId': clinicId,
      'isSuperAdmin': isSuperAdmin,
      'isActive': isActive,
    };
  }

  factory ClinicUser.fromMap(Map<String, dynamic> map) {
    return ClinicUser(
      id: map['id'] ?? '',
      username: map['username'] ?? '',
      email: map['email'] ?? '',
      password: map['password'] ?? '',
      defaultRole: UserRole.values[map['defaultRole'] ?? 0],
      permissions: List<String>.from(map['permissions'] ?? []),
      settings: Map<String, dynamic>.from(map['settings'] ?? {}),
      language: map['language'] ?? 'en',
      profileImage: map['profileImage'],
      preferences: Map<String, dynamic>.from(map['preferences'] ?? {}),
      clinicId: map['clinicId'] ?? 'main_clinic',
      isSuperAdmin: map['isSuperAdmin'] ?? false,
      isActive: map['isActive'] ?? true,
    );
  }

  ClinicUser copyWith({
    String? id,
    String? username,
    String? email,
    String? password,
    UserRole? defaultRole,
    List<String>? permissions,
    Map<String, dynamic>? settings,
    String? language,
    String? profileImage,
    Map<String, dynamic>? preferences,
    String? clinicId,
    bool? isSuperAdmin,
    bool? isActive,
  }) {
    return ClinicUser(
      id: id ?? this.id,
      username: username ?? this.username,
      email: email ?? this.email,
      password: password ?? this.password,
      defaultRole: defaultRole ?? this.defaultRole,
      permissions: permissions ?? this.permissions,
      settings: settings ?? this.settings,
      language: language ?? this.language,
      profileImage: profileImage ?? this.profileImage,
      preferences: preferences ?? this.preferences,
      clinicId: clinicId ?? this.clinicId,
      isSuperAdmin: isSuperAdmin ?? this.isSuperAdmin,
      isActive: isActive ?? this.isActive,
    );
  }
}
