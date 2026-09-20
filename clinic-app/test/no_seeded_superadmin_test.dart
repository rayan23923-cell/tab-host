import 'dart:convert';

import 'package:azo_clinic/models/clinic_user.dart';
import 'package:azo_clinic/providers/permission_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ClinicUser _seeded() => ClinicUser(
      id: 'superadmin_id',
      username: 'superadmin',
      email: 'master.superadmin@azo-clinic.com',
      password: 'superpassword',
      defaultRole: UserRole.admin,
      permissions: const ['patients'],
      isSuperAdmin: true,
    );

ClinicUser _realServerSuperAdmin() => ClinicUser(
      id: 'server-uuid-1',
      username: 'owner',
      email: 'owner@clinic.example',
      password: '',
      defaultRole: UserRole.admin,
      permissions: const ['patients'],
      isSuperAdmin: true,
    );

String _json(List<ClinicUser> users) => jsonEncode(users.map((u) => u.toMap()).toList());

void main() {
  test('a fresh install has no built-in superadmin account', () async {
    SharedPreferences.setMockInitialValues({});
    final permissions = PermissionProvider();
    await permissions.initialize();

    expect(permissions.users.any((u) => u.username == 'superadmin' || u.email == 'master.superadmin@azo-clinic.com'), isFalse);
    expect(permissions.users.any((u) => u.password == 'superpassword'), isFalse);
    expect(permissions.findUserByUsernameOrEmail('superadmin'), isNull);
    expect(permissions.findUserByUsernameOrEmail('master.superadmin@azo-clinic.com'), isNull);
  });

  test('an install that already has the seeded account loses it, also from the saved logins and from storage', () async {
    SharedPreferences.setMockInitialValues({
      'clinic_users_main_clinic': _json([_seeded(), _realServerSuperAdmin()]),
      'saved_user_sessions_main_clinic': _json([_seeded()]),
    });
    final permissions = PermissionProvider();
    await permissions.initialize();

    expect(permissions.findUserByUsernameOrEmail('superadmin'), isNull);
    expect(permissions.savedUsers, isEmpty, reason: 'the "recently logged in" list must not offer it either');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('clinic_users_main_clinic'), isNot(contains('superpassword')));
    expect(prefs.getString('saved_user_sessions_main_clinic'), isNot(contains('superpassword')));
  });

  test('a real superadmin that comes from the server is left alone', () async {
    SharedPreferences.setMockInitialValues({
      'clinic_users_main_clinic': _json([_seeded(), _realServerSuperAdmin()]),
    });
    final permissions = PermissionProvider();
    await permissions.initialize();

    final owner = permissions.findUserByUsernameOrEmail('owner@clinic.example');
    expect(owner, isNotNull);
    expect(owner!.isSuperAdmin, isTrue);
  });

  test('the account is removed under the last used clinic id, not just main_clinic', () async {
    SharedPreferences.setMockInitialValues({
      'last_clinic_id': 'clinic_b',
      'clinic_users_clinic_b': _json([_seeded()]),
      'saved_user_sessions_clinic_b': _json([_seeded()]),
    });
    final permissions = PermissionProvider();
    await permissions.initialize();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('clinic_users_clinic_b'), isNot(contains('superpassword')));
    expect(prefs.getString('saved_user_sessions_clinic_b'), isNot(contains('superpassword')));
  });
}
