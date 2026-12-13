import 'package:flutter_test/flutter_test.dart';
import 'package:azo_clinic/services/server_license.dart';

void main() {
  final license = ServerLicense.instance;

  setUp(() => license.set(null));

  test('an old server without licences shows nothing', () {
    expect(license.known, isFalse);
    expect(license.needsAttention, isFalse);
  });

  test('the strip shows in the trial\'s last 3 days and when blocked', () {
    license.set({'state': 'TRIAL', 'trialDaysLeft': 10, 'machineId': 'ABCD-1234-ABCD-1234', 'message': ''});
    expect(license.needsAttention, isFalse);
    license.set({'state': 'TRIAL', 'trialDaysLeft': 3, 'message': ''});
    expect(license.needsAttention, isTrue);
    license.set({'state': 'ACTIVE', 'message': ''});
    expect(license.needsAttention, isFalse);
    license.set({'state': 'STOPPED', 'message': ''});
    expect(license.needsAttention, isTrue);
  });

  test('a refused request updates the status at once', () {
    license.set({'state': 'ACTIVE', 'machineId': 'ABCD-1234-ABCD-1234', 'message': ''});
    license.reportBlocked('FORBIDDEN', 'x');
    expect(license.isActive, isTrue);
    license.reportBlocked('SERVER_STOPPED', 'السيرفر موقوف');
    expect(license.isStopped, isTrue);
    expect(license.machineId, 'ABCD-1234-ABCD-1234');
    license.reportBlocked('LICENSE_REQUIRED', 'انتهت');
    expect(license.isExpired, isTrue);
  });
}
